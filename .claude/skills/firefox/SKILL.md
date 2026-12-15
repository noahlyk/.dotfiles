---
name: firefox
description: Read the user's logged-in web pages (email, school portal, bank/account pages, anything behind their login) or list their open Firefox tabs. Use when the user types /firefox or asks to check, read or summarize something that needs their login ("check my student email", "look at my portal"). Runs a separate headless Firefox that reuses their existing logins; read-only; nothing happens on their screen.
---

# /firefox

Not remote control of the user's browser. It copies the user's cookie store into a private temp profile, starts a SEPARATE headless Firefox on it (already logged in as them), reads pages, then deletes everything. Their real Firefox, tabs, screen and clipboard are never touched.

## Setup (once)

```
~/.claude/skills/firefox/setup.sh        # private venv + geckodriver under ~/.cache/firefox-skill, no sudo
```

## Read pages

```
~/.claude/skills/firefox/run.sh URL [URL...] [--rows] [--links REGEX] [--session HOSTREGEX] [--pick-account] [--chars N] [--wait S] [--shot PATH]
```

| Need | Use |
|---|---|
| Page text | `run.sh URL` |
| List rows (Outlook inbox: sender, subject, date, preview) | `--rows` |
| Links on the page | `--links REGEX` |
| Session-only logins (portals that log out on browser close) | `--session 'cccs\.edu|elluciancloud'` (needs the user to be logged in right now) |
| Microsoft "Pick an account" page | `--pick-account` |
| Screenshot (then `Read` it) | `--shot $XDG_RUNTIME_DIR/x.png`, delete after |
| Tabs the user has open | `python3 -I ~/.claude/skills/firefox/tabs.py` |

For multi-step reads write a short script with the library (`from fxlib import Session`):
`s = Session(session_hosts=None)`, then `s.get(url)`, `s.text()`, `s.rows()`, `s.pane()` (Outlook reading pane), `s.links(regex)`, `s.click_text("Offer")`, `s.click_xy(x, y)`, `s.shot(path)`, `s.close()`. Run it with `run.sh /abs/path/yourscript.py` (an absolute path or a script in this folder; `fxlib` is importable). The session always cleans up on exit.
`s.d` is the Selenium driver: `s.d.execute_script(js)` returns page values (use it to find a row's coordinates, or `document.body.innerText`). Pages need a few seconds after `s.get()` (`time.sleep(8)` after a hash route); `s.rows()` and `click_text` do not see Gmail rows, use the JS + `click_xy` recipe in the Gmail note.

## Hard rules

- **Read-only.** Never submit, accept, send, pay, delete, register, authorize or save. Go right up to the button and stop. `click_text` refuses those words unless `allow_write=True`, which you may only pass when the user explicitly said to do that exact action.
- **Only the user's own accounts, only for what they asked.** Visit only the sites the request needs. Tell the user plainly the first time in a session: "I'll use a hidden copy of your Firefox logins to read X."
- **Never print or save cookie or password values.** Passwords: only if the user hands you credentials in this session; pass them via an env var to a script, never put them in a file, memory or commit, and suggest they change it afterward. Do not read saved-password stores.
- **No traces.** The temp profile lives in `$XDG_RUNTIME_DIR` (RAM) and is deleted on exit. Delete any screenshot you made. Check `pgrep -x geckodriver` is empty when done.
- **Report, don't dump.** Summarize what you found. Do not paste private email or account text beyond what the answer needs.
- Do not open pages on the user's screen (`xdg-open`, `firefox --new-tab`) unless asked.

## Site notes (worked in practice)

- **Outlook (student/work, Microsoft login):** `run.sh https://outlook.cloud.microsoft/mail/inbox --pick-account --rows`. Message list rows have `role=option`; to read one, click its coordinates with `click_xy` then `s.pane()`. Folders: `/mail/sentitems`, `/mail/junkemail`, `/mail/archive`, `/mail/deleteditems`. If the inbox shows Focused/Other tabs, "Other" holds mail too (turn off in Settings > Mail > Message List).
- **Gmail:** the user's Gmail is the Firefox login, NOT necessarily the account of any Gmail connector: when a connector search is empty, try this. Search with the hash route: `run.sh 'https://mail.google.com/mail/u/0/#search/<urlencoded query>' --wait 9 --chars 6000` prints the result rows (sender, subject, preview, date); the `/h/?s=q&q=` URL redirects to the inbox and `--rows` finds nothing. Useful queries: `from:vendor`, `newer_than:3d`, an order number. Gmail also shows purchase/package cards at the top of the inbox. To read one message: a script that does `s.get(search url)`, `time.sleep(8)`, then `r = s.d.execute_script("const t=[...document.querySelectorAll('tr')].filter(x=>x.innerText.includes('SUBJECT TEXT')); const b=t[t.length-1].getBoundingClientRect(); return [b.x+b.width/2,b.y+b.height/2]")`, `s.click_xy(*r, wait=8)`, then print `s.d.execute_script('return document.body.innerText')` from the first line you need (for example 'Order Number'). Filter the output for what the answer needs (items, quantities, totals) and drop name, address, phone and card lines before showing anything. A PDF attachment link opens Firefox's PDF viewer: only the first page text is readable that way, and distributor datasheet PDFs may be a cover page only. Public shop pages (LCSC, Mouser product pages) render in this browser when plain fetch tools get 403 (`run.sh URL --chars N --wait 10`).
- **Colorado community college portals (eWOLF):** logins are session-only, so the user must be logged in, then add `--session 'cccs\.edu|elluciancloud'`. Home: `https://experience.elluciancloud.com/fcc141/`. Financial aid: take the card's link from `--links '^financial aid$'` (it carries `mepCode=FRCC`; the bare URL errors). The Offer tab needs a coordinate click.
- **Public class search needs no login:** `https://selfservice.cccs.edu/StudentRegistrationSsb/ssb` JSON endpoints (`classSearch/getTerms`, `searchResults/searchResults`), with `mepCode=FRCC`.

## Limits (say so rather than guess)

- Cookie copy is a snapshot: a login the user did in the last few seconds may be missing; ask them to log in and retry.
- Some sites show bot checks or MFA for the new browser; stop and tell the user, do not work around it.
- Passwords fields and cross-origin iframes may not show up in text.
