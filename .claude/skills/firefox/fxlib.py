"""Headless, read-only Firefox sessions that reuse the user's existing logins.

How it works (nothing touches the user's real Firefox or screen):
  1. copy the cookie store (cookies.sqlite + wal) of the user's profile into a private RAM temp dir
  2. start a SEPARATE headless Firefox (geckodriver/selenium) on that temp profile, so it is already logged in
  3. optionally add session-only cookies from the live session file (logins that are not in cookies.sqlite)
  4. read pages, then delete the temp dir and quit (always, also on errors)

Cookie and password values are never printed or written anywhere except that temp dir.
"""
import atexit, glob, json, os, re, shutil, sys, tempfile, time

CACHE = os.path.expanduser("~/.cache/firefox-skill")
WRITE_WORDS = re.compile(r"(?i)^\s*(submit|accept|send|pay|delete|remove|confirm|authori[sz]e|apply|purchase|buy|agree|save|sign|register|enroll|cancel|decline|place order|checkout)\b")


def find_geckodriver():
    p = shutil.which("geckodriver") or os.path.join(CACHE, "geckodriver")
    if not os.path.exists(p):
        sys.exit("geckodriver missing: run ~/.claude/skills/firefox/setup.sh once")
    return p


def find_profile(explicit=None):
    if explicit:
        return explicit
    home = os.path.expanduser("~")
    c = glob.glob(f"{home}/.mozilla/firefox/*/cookies.sqlite") + glob.glob(f"{home}/.config/mozilla/firefox/*/cookies.sqlite")
    if not c:
        sys.exit("no Firefox profile with cookies.sqlite found (use --profile DIR)")
    return os.path.dirname(max(c, key=os.path.getmtime))   # the profile Firefox wrote to most recently


def session_cookies(profile, host_regex):
    """Cookies from the live session file whose host matches host_regex (these include session-only logins)."""
    import lz4.block
    f = os.path.join(profile, "sessionstore-backups", "recovery.jsonlz4")
    raw = open(f, "rb").read()
    data = json.loads(lz4.block.decompress(raw[8:]))
    rx = re.compile(host_regex)
    return [c for c in data.get("cookies", []) if rx.search(c["host"])]


class Session:
    def __init__(self, profile=None, session_hosts=None, width=1500, height=1800):
        from selenium import webdriver
        from selenium.webdriver.firefox.options import Options
        from selenium.webdriver.firefox.service import Service
        self.profile = find_profile(profile)
        base = os.environ.get("XDG_RUNTIME_DIR") or os.path.expanduser("~/.cache")   # RAM-backed when available
        self.dir = tempfile.mkdtemp(prefix="firefox-skill-", dir=base)
        os.chmod(self.dir, 0o700)
        self.d = None
        atexit.register(self.close)
        for name in ("cookies.sqlite", "cookies.sqlite-wal"):
            src = os.path.join(self.profile, name)
            if os.path.exists(src):
                shutil.copy2(src, self.dir)
                os.chmod(os.path.join(self.dir, name), 0o600)
        o = Options()
        o.add_argument("-headless"); o.add_argument("-profile"); o.add_argument(self.dir)
        self.d = webdriver.Firefox(options=o, service=Service(find_geckodriver()))
        self.d.set_window_size(width, height)
        if session_hosts:
            self._inject(session_cookies(self.profile, session_hosts))

    def _inject(self, cookies):
        for host in sorted({c["host"].lstrip(".") for c in cookies}):
            try:
                self.d.get("https://" + host + "/"); time.sleep(1.5)
            except Exception:
                continue
            for c in (c for c in cookies if c["host"].lstrip(".") == host):
                try:
                    self.d.add_cookie({"name": c["name"], "value": c["value"], "path": c.get("path", "/"), "secure": c.get("secure", False)})
                except Exception:
                    pass

    # ---- reading ----
    def get(self, url, wait=8):
        self.d.get(url); time.sleep(wait); return self

    @property
    def title(self): return self.d.title
    @property
    def url(self): return self.d.current_url

    def text(self, limit=4000):
        from selenium.webdriver.common.by import By
        return self.d.find_element(By.TAG_NAME, "body").text[:limit]

    def rows(self, css="[role=option][aria-label]", limit=200):
        """aria-labels of list rows (Outlook message list default). Gives sender, subject, date, preview."""
        return self.d.execute_script("return Array.from(document.querySelectorAll(arguments[0])).slice(0,arguments[1]).map(e=>e.getAttribute('aria-label').replace(/\\n/g,' '))", css, limit)

    def pane(self, css='[aria-label="Reading Pane"],[id*=ReadingPane]'):
        return self.d.execute_script("var p=document.querySelector(arguments[0]); return p ? p.innerText : ''", css)

    def links(self, regex=""):
        rx = re.compile(regex or ".")
        L = self.d.execute_script("return Array.from(document.querySelectorAll('a[href]')).map(a=>[a.innerText.trim(), a.href])")
        return [(t, h) for t, h in L if rx.search(t + " " + h)]

    def shot(self, path):
        self.d.save_screenshot(path); return path

    # ---- minimal interaction (navigation only; see WRITE_WORDS) ----
    def click_xy(self, x, y, wait=4):
        """Real pointer click at viewport coordinates. Needed for widgets that ignore element.click()."""
        from selenium.webdriver.common.actions.action_builder import ActionBuilder
        from selenium.webdriver.common.actions.pointer_input import PointerInput
        from selenium.webdriver.common.actions import interaction
        ab = ActionBuilder(self.d, mouse=PointerInput(interaction.POINTER_MOUSE, "mouse"))
        ab.pointer_action.move_to_location(int(x), int(y)); ab.pointer_action.pause(0.3); ab.pointer_action.click(); ab.perform()
        time.sleep(wait)

    def click_text(self, text, wait=6, allow_write=False):
        """Click the visible element whose text is exactly `text`. Refuses submit/accept/send/pay/delete-style
        buttons unless allow_write=True (only with the user's explicit go-ahead for that exact action)."""
        from selenium.webdriver.common.by import By
        if WRITE_WORDS.match(text) and not allow_write:
            raise PermissionError(f"refusing to click '{text}': it looks like a submission. Ask the user first.")
        els = [e for e in self.d.find_elements(By.XPATH, "//*[normalize-space(text())=%s]" % json.dumps(text)) if e.is_displayed()]
        if not els: raise LookupError(f"no visible element with text {text!r}")
        r = els[0].rect; self.click_xy(r["x"] + r["width"] / 2, r["y"] + r["height"] / 2, wait)

    def pick_account(self, wait=15):
        """Microsoft 'Pick an account' page: click the already 'Signed in' tile (no password involved)."""
        from selenium.webdriver.common.by import By
        if "Pick an account" not in self.text(400): return False
        el = [e for e in self.d.find_elements(By.XPATH, "//*[normalize-space(text())='Signed in']") if e.is_displayed()]
        if not el: return False
        r = el[0].rect; self.click_xy(r["x"] + 60, r["y"] - 8, wait); return True

    def close(self):
        d, self.d = self.d, None
        if d is not None:
            try: d.quit()
            except Exception: pass
        shutil.rmtree(getattr(self, "dir", ""), ignore_errors=True)
