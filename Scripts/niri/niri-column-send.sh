#!/bin/bash
# niri-column-send.sh <index>
# "Put it there": move the focused column to <index>, then focus the master.

set -euo pipefail

index="${1:?usage: niri-column-send.sh <column-index>}"

# Do nothing from a floating window (read via the workspace: works in overview).
id=$(niri msg -j workspaces | jq -r '.[] | select(.is_focused) | .active_window_id // empty')
[ -n "$id" ] || exit 0
floating=$(niri msg -j windows | jq -r --argjson id "$id" '.[] | select(.id == $id) | .is_floating')
[ "$floating" = "false" ] || exit 0

touch "$XDG_RUNTIME_DIR/niri-master.peek"   # navigation: no auto-promote
niri msg action move-column-to-index "$index"
niri msg action focus-column 1
