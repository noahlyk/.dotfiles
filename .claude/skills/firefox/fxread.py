#!/usr/bin/env python3
"""Read pages with the user's existing logins, headlessly (separate Firefox, nothing on their screen). Read-only.
  run.sh URL [URL...] [options]
    --chars N        max page-text characters per page (default 3000)
    --rows           also list list-rows by aria-label (Outlook inbox: sender, subject, date, preview)
    --links REGEX    list links whose text/url match
    --session REGEX  add session-only cookies for hosts matching REGEX from the live session file
    --pick-account   click the 'Signed in' tile on a Microsoft 'Pick an account' page
    --wait S         seconds to let each page load (default 8)
    --shot PATH      save a screenshot of the last page (PATH under $XDG_RUNTIME_DIR, not the project)
    --profile DIR    Firefox profile dir (default: the one written most recently)
"""
import argparse, os, sys
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from fxlib import Session

ap = argparse.ArgumentParser(); ap.add_argument("urls", nargs="+")
ap.add_argument("--chars", type=int, default=3000); ap.add_argument("--rows", action="store_true")
ap.add_argument("--links"); ap.add_argument("--session"); ap.add_argument("--pick-account", action="store_true")
ap.add_argument("--wait", type=float, default=8); ap.add_argument("--shot"); ap.add_argument("--profile")
a = ap.parse_args()
s = Session(profile=a.profile, session_hosts=a.session)
try:
    for u in a.urls:
        s.get(u, a.wait)
        if a.pick_account and s.pick_account(): pass
        print(f"== {s.url[:110]} | {s.title}")
        print(s.text(a.chars))
        if a.rows:
            for i, r in enumerate(s.rows()): print(f"  row {i}: {r[:200]}")
        if a.links is not None:
            for t, h in s.links(a.links): print(f"  link: {t[:60]} -> {h[:120]}")
    if a.shot: print("screenshot:", s.shot(a.shot))
finally:
    s.close()
