#!/bin/sh
# Toggle niri-master.py's automatic reordering.
flag="$XDG_RUNTIME_DIR/niri-master.paused"
if [ -e "$flag" ]; then
    rm -f "$flag"
    notify-send -t 1500 "Auto master" "on"
else
    touch "$flag"
    notify-send -t 1500 "Auto master" "off"
fi
