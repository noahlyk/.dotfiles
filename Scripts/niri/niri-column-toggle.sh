#!/bin/bash
# niri-column-toggle.sh
#
# One press, always does something:
#   focused column is not first -> make it the master (column 1)
#   focused column is the master -> swap with column 2 (the previous master)
#
# Reads the focused workspace's active window rather than `focused-window`,
# which is null while the overview is open.

set -euo pipefail

id=$(niri msg -j workspaces | jq -r '.[] | select(.is_focused) | .active_window_id // empty')
[ -n "$id" ] || exit 0
col=$(niri msg -j windows | jq -r --argjson id "$id" \
    '.[] | select(.id == $id) | .layout.pos_in_scrolling_layout[0] // empty')
[ -n "$col" ] || exit 0   # floating window

touch "$XDG_RUNTIME_DIR/niri-master.peek"
if [ "$col" = "1" ]; then
    niri msg action focus-column 2
fi
niri msg action move-column-to-index 1
