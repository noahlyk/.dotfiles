#!/bin/sh
# Run a niri focus action without niri-master.py promoting the window it lands on.
# Usage: niri-peek.sh <niri action> [args...]
touch "$XDG_RUNTIME_DIR/niri-master.peek"
exec niri msg action "$@"
