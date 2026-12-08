#!/usr/bin/env python3
"""Keep the window you pick in column 1 (the master column).

A tiled window that gains focus by a click, a launch or a close is moved to
column 1; the rest of the columns stay in most-recently-used order.

A window opened while the overview is up closes the overview, so it is visible
and gets the keyboard (and is then promoted like any other new window).

Each promotion warps the pointer (warp-mouse-to-focus "center-xy-always"), so
it is followed by a neon ring from niri-flash.py.

On noahlyk's niri build (github.com/noahlyk/niri) the compositor draws the ring
and leaves the overview itself, so both are skipped here.

Not reordered:
  - keyboard/wheel navigation (those binds go through niri-peek.sh, which
    touches the peek file just before acting)
  - floating windows
  - refocusing the same window (e.g. closing overview or a launcher)
  - anything while paused (niri-master-pause.sh, Mod+Shift+Grave)
"""

import fcntl
import json
import os
import subprocess
import sys
import time

RUNTIME = os.environ["XDG_RUNTIME_DIR"]
PEEK = os.path.join(RUNTIME, "niri-master.peek")
PAUSED = os.path.join(RUNTIME, "niri-master.paused")
PEEK_SECONDS = 0.4
FLASH = os.path.join(os.path.dirname(os.path.realpath(__file__)), "niri-flash.py")


def peeking():
    try:
        return time.time() - os.stat(PEEK).st_mtime < PEEK_SECONDS
    except FileNotFoundError:
        return False


def query(what):
    out = subprocess.run(["niri", "msg", "-j", what], capture_output=True, text=True)
    return json.loads(out.stdout or "[]")


def action(*args):
    subprocess.run(["niri", "msg", "action", *args])


def main():
    lock = open(os.path.join(RUNTIME, "niri-master.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)

    patched = "noahlyk" in query("version").get("compositor", "")
    flash = None if patched else subprocess.Popen([FLASH], stdin=subprocess.PIPE)
    current = None  # focused window id
    picked = None  # last focused tiled window id
    known = set()  # open window ids, to tell new windows from changed ones
    overview = False

    stream = subprocess.Popen(["niri", "msg", "-j", "event-stream"], stdout=subprocess.PIPE, text=True)
    for line in stream.stdout:
        kind, data = next(iter(json.loads(line).items()))

        if kind == "WindowsChanged":  # initial snapshot: never reorder on startup
            known = {w["id"] for w in data["windows"]}
            for w in data["windows"]:
                if w["is_focused"]:
                    current = picked = w["id"]
            continue
        if kind == "OverviewOpenedOrClosed":
            overview = data["is_open"]
            continue
        if kind == "WindowClosed":
            known.discard(data["id"])
            continue
        if kind == "WindowOpenedOrChanged" and data["window"]["id"] not in known:
            new = data["window"]["id"]
            known.add(new)
            if overview and not patched and not os.path.exists(PAUSED):
                # Only if it landed where you are, not on some other workspace.
                if any(ws["is_focused"] and ws["active_window_id"] == new for ws in query("workspaces")):
                    action("close-overview")  # the focus event that follows promotes it
        if kind == "WindowFocusChanged":
            wid = data["id"]
        elif kind == "WindowOpenedOrChanged" and data["window"]["is_focused"]:
            wid = data["window"]["id"]
        else:
            continue

        if wid is None or wid == current:
            continue
        current = wid
        skip = peeking() or os.path.exists(PAUSED)

        win = next((w for w in query("windows") if w["id"] == wid), None)
        if not win or win["is_floating"]:
            continue
        previous, picked = picked, wid
        pos = win["layout"]["pos_in_scrolling_layout"]
        # move-column-to-index acts on whatever is focused, so re-check focus.
        if skip or wid == previous or not pos or pos[0] == 1 or not win["is_focused"]:
            continue
        action("move-column-to-index", "1")
        if not flash:
            continue
        try:
            flash.stdin.write(b"\n")
            flash.stdin.flush()
        except BrokenPipeError:
            pass  # the ring is cosmetic; keep managing windows


if __name__ == "__main__":
    main()
