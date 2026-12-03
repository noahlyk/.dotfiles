#!/usr/bin/env bash
# System info popup: a floating kitty showing fastfetch. niri binds it to Mod+I.
#
#   popup.sh          toggle the popup (what the bind runs)
#   popup.sh --inner  runs inside the popup's kitty
#
# Keys inside the popup:
#   1-5   preset: 1 mini, 2 normal, 3 more, 4 big, 5 full (real fullscreen)
#   b     big (= 4)          f   full (= 5; f again goes back to 2)
#   c     copy the current info as plain text (no logo)
#   ?     show / hide this key list
#   q, Esc, Enter, Ctrl-C, any other key: close.  Losing focus closes too.
#
# Everything lives in this folder:
#   gen-presets.py      the presets (modules, logos, layout); run it after edits
#   presets/N.jsonc     generated; preset 5 has extra panes presets/5-2..5-4.jsonc
#   config.jsonc        generated = preset 2 (plain `fastfetch` uses it)
#
# All presets render in parallel when the popup opens, so a switch only blanks
# the window, refits size and position (normal sizes sit right of centre, a bit
# below the middle; bigger ones drift to the centre), waits until kitty has
# settled and draws once, centred. The font is never changed: every view uses
# kitty's own size. Preset 5 goes fullscreen (on a blurred copy of the
# wallpaper, since niri puts fullscreen windows on black) and lays its panes
# out as columns, logo pane first; overlong lines are clipped with "…".
#
# Close-on-unfocus: a watcher follows `niri msg event-stream`; once the popup's
# window (matched by kitty's pid) has had focus, the first focus change to
# anything else kills this script and kitty closes with it. Everything runs in
# this script's process group and is killed on exit, and the render cache is
# deleted, so nothing outlives the window.
#
# Testing hooks: POPUP_TRACE=/path/log (bash trace), POPUP_APP_ID=other-id,
# POPUP_NO_WATCH=1 (don't close on focus loss).
set -u
HERE=$(dirname "$(readlink -f "$0")")
PRESETS=$HERE/presets
APP_ID=${POPUP_APP_ID:-fetch-popup}

if [[ ${1:-} != --inner ]]; then
    id=$(niri msg --json windows | jq -r --arg a "$APP_ID" '.[] | select(.app_id == $a) | .id' | head -n1)
    if [[ -n $id ]]; then
        niri msg action close-window --id "$id"
        exit 0
    fi
    exec kitty --class "$APP_ID" --title "system info" \
        -o confirm_os_window_close=0 -o remember_window_size=no \
        -o window_padding_width=0 -o "resize_debounce_time=0 0" \
        -o dynamic_background_opacity=yes -o background_tint=0 \
        -o allow_remote_control=socket-only --listen-on "unix:@fetch-popup-$$" \
        "$0" --inner
fi

[[ -n ${POPUP_TRACE:-} ]] && { exec 2>"$POPUP_TRACE"; PS4='+$EPOCHREALTIME '; set -x; }
kitty_pid=${KITTY_PID:-$PPID}   # $PPID can be kitty's prewarm process
cache=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/fetch-popup.XXXXXX")
trap 'trap - EXIT HUP TERM INT; rm -rf "$cache"; kill 0 2>/dev/null; exit 0' EXIT HUP TERM INT

# ---- rendering ------------------------------------------------------------------
# Preset 2 (what opens) renders first, alone (~10 ms); the rest start only
# after it is on screen, at low priority, so they never slow the opening.
declare -A pid panes
render() {  # $1: preset/pane key; via zsh so the shell line reports zsh
    zsh -fc "fastfetch -c '$PRESETS/$1.jsonc' --pipe false; :" >"$cache/$1" 2>/dev/null
}
for f in "$PRESETS"/*-*.jsonc; do k=$(basename "$f" .jsonc); panes[${k%%-*}]+="$k "; done
render 2
# Full screen: niri puts fullscreen windows on black, so kitty gets a blurred,
# palette-dimmed copy of the wallpaper as its background image instead (made
# once per wallpaper + screen size, cached in ~/.cache/fastfetch-popup).
bg=""
make_bg() {
    local wp size dir out
    wp=$(jq -r '.wallpaperPath // empty' "${XDG_STATE_HOME:-$HOME/.local/state}/DankMaterialShell/session.json" 2>/dev/null)
    [[ -f $wp ]] || return
    size=$(niri msg --json focused-output | jq -r '"\(.logical.width)x\(.logical.height)"')
    dir=${XDG_CACHE_HOME:-$HOME/.cache}/fastfetch-popup; mkdir -p "$dir"
    out=$dir/bg-$(printf '%s %s %s' "$wp" "$(stat -c %Y "$wp")" "$size" | md5sum | cut -c1-12).png
    if [[ ! -f $out ]]; then
        find "$dir" -name 'bg-*.png' -delete
        magick "$wp" -resize "$size^" -gravity center -extent "$size" \
            -resize 25% -blur 0x8 -resize 400% -fill '#0f0e12' -colorize 45% "$out.tmp.png" &&
            mv "$out.tmp.png" "$out"
    fi
    echo "$out" >"$cache/bg"
}
opacity=$(awk '/^[[:space:]]*background_opacity/ { o = $2 } END { print o ? o : 1 }' "$HERE"/../kitty/*.conf 2>/dev/null)

render_rest() {
    local f k
    ( renice -n 10 "$BASHPID" >/dev/null; make_bg ) &
    for f in "$PRESETS"/*.jsonc; do
        k=$(basename "$f" .jsonc); [[ $k == 2 ]] && continue
        ( renice -n 10 "$BASHPID" >/dev/null; render "$k" ) &
        pid[$k]=$!
    done
}

# ---- close on focus loss -----------------------------------------------------
self_id=""
watch_focus() {
    local self="" seen=0 kind id focused
    niri msg --json event-stream 2>/dev/null | jq --unbuffered -r --argjson pid "$kitty_pid" '
        if .WindowsChanged then
            (.WindowsChanged.windows[] | select(.pid == $pid) | "self \(.id) \(.is_focused)")
        elif .WindowOpenedOrChanged then
            (.WindowOpenedOrChanged.window | select(.pid == $pid) | "self \(.id) \(.is_focused)")
        elif .WindowFocusChanged then "focus \(.WindowFocusChanged.id)"
        elif .WindowClosed then "closed \(.WindowClosed.id)"
        else empty end' |
    while read -r kind id focused; do
        case $kind in
            self)   self=$id; [[ $focused == true ]] && seen=1 ;;
            focus)  [[ -z $self ]] && continue
                    if [[ $id == "$self" ]]; then seen=1
                    elif (( seen )); then kill -TERM "$main_pid"; fi ;;
            closed) [[ $id == "$self" ]] && kill -TERM "$main_pid" ;;
        esac
    done
}
main_pid=$$
[[ -n ${POPUP_NO_WATCH:-} ]] || watch_focus &

# ---- measuring -----------------------------------------------------------------
declare -A rows cols first last off
measure() { # wait for pane $1's render, then measure it once: visible line
            # range, left offset and width (trailing spaces and blank edge
            # lines don't count, so centring is exact)
    local k=$1 wid
    if [[ -n ${pid[$k]:-} ]]; then wait "${pid[$k]}" 2>/dev/null; pid[$k]=""; fi
    [[ -n ${rows[$k]:-} ]] && return
    read -r first[$k] last[$k] off[$k] wid < <(sed 's/\x1b\[[0-9;]*m//g' "$cache/$k" | LC_ALL=C.UTF-8 gawk '
        { sub(/[ \t]+$/, "") }
        $0 != "" { if (!f) f = NR; l = NR; match($0, /^ */)
                   if (m == "" || RLENGTH < m) m = RLENGTH; if (length($0) > w) w = length($0) }
        END { print f + 0, l + 0, m + 0, w + 0 }')
    rows[$k]=$(( last[$k] - first[$k] + 1 )); cols[$k]=$(( wid - off[$k] ))
}
ready() {   # measure preset $1; sets need_c/need_r = its content size in cells
    local k p=($1 ${panes[$1]:-})
    for k in "${p[@]}"; do measure "$k"; done
    if [[ -z ${p[1]:-} ]]; then          # one pane
        need_c=${cols[$1]}; need_r=${rows[$1]}
    else                                 # columns side by side
        need_c=$(( 4 * (${#p[@]} - 1) )); need_r=0
        for k in "${p[@]}"; do
            need_c=$(( need_c + cols[$k] )); (( rows[$k] > need_r )) && need_r=${rows[$k]}
        done
    fi
}

# ---- drawing -------------------------------------------------------------------
HINT=$'\e[38;2;119;116;126m1-5 size \e[38;2;73;70;80m·\e[38;2;119;116;126m b big \e[38;2;73;70;80m·\e[38;2;119;116;126m f full \e[38;2;73;70;80m·\e[38;2;119;116;126m c copy \e[38;2;73;70;80m·\e[38;2;119;116;126m q close\e[m'
HINT_W=46
note="" help=0 busy=1

put() {     # put pane $1 with its visible top-left at row $2, col $3 (1-based);
            # $4: clip lines to that many cells (ending in "…"), escape-aware
    local k=$1 r=$2 c=$(( $3 - off[$1] )) max=${4:-0} line
    (( c < 1 )) && c=1
    while IFS= read -r line; do
        printf '\e[%d;%dH%s' $(( r++ )) "$c" "$line"
    done < <(sed -n "${first[$k]},${last[$k]}p" "$cache/$k" |
        if (( max > 0 )); then LC_ALL=C.UTF-8 gawk -v max=$(( max + off[$k] )) '{
            s = $0; out = ""; n = 0; cut = 0
            while (s != "") {
                if (match(s, /^\033\[[0-9;]*m/)) { if (!cut) out = out substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1); continue }
                ch = substr(s, 1, 1); s = substr(s, 2)
                if (cut) continue
                if (n == max - 1) { rest = s; gsub(/\033\[[0-9;]*m/, "", rest); sub(/[ \t]+$/, "", rest)
                                    if (rest != "") { out = out "…"; cut = 1; continue } }
                out = out ch; n++
            }
            print out "\033[m" }'
        else cat; fi)
}

draw() {    # absolute cursor moves, no newlines, no auto-wrap: nothing can
            # scroll or wrap even if the grid is a cell short
    local tc tl top left block hint=$HINT hw=$HINT_W p=($cur ${panes[$cur]:-})
    read -r tl tc < <(stty size)
    drawn="$tl $tc"
    [[ -n $note ]] && { hint=$note; hw=19; }
    {
        printf '\e[?25l\e[?7l\e[H\e[2J'
        if [[ -z ${p[1]:-} ]]; then      # one pane, centred
            block=${rows[$cur]}; (( help )) || [[ -n $note ]] && block=$(( block + 2 ))
            top=$(( (tl - block) / 2 + 1 )); (( top < 1 )) && top=1
            left=$(( (tc - cols[$cur]) / 2 + 1 )); (( left < 1 )) && left=1
            put "$cur" "$top" "$left"
        else                             # columns: equal share of the width
                                         # (long lines clipped), block centred
            local k gap=3 x mx=3 cap
            cap=$(( (tc - 2 * mx - gap * (${#p[@]} - 1)) / ${#p[@]} ))
            top=$(( (tl - need_r) / 2 + 1 )); (( top < 1 )) && top=1
            x=$mx
            for k in "${p[@]}"; do
                put "$k" "$top" "$x" "$cap"; x=$(( x + cap + gap ))
            done
            block=$need_r
        fi
        if (( help )) || [[ -n $note ]]; then
            local hr=$(( top + block - 1 )); [[ -n ${p[1]:-} ]] && hr=$tl
            printf '\e[%d;%dH%s' "$hr" $(( (tc - hw) / 2 > 0 ? (tc - hw) / 2 + 1 : 1 )) "$hint"
        fi
    } >/dev/tty
}

blank() { printf '\e[?25l\e[H\e[2J' >/dev/tty; }

# ---- window fitting ------------------------------------------------------------
cell() {    # cell size in px = window px / terminal cells (padding is 0).
            # No tty queries: their replies would land in the key loop.
    local tl tc ww wh
    read -r tl tc < <(stty size)
    read -r ww wh < <(niri msg --json windows | jq -r --argjson i "$self_id" '.[] | select(.id == $i) | .layout.window_size | "\(.[0]) \(.[1])"')
    cw=$(( ww / tc )); ch=$(( wh / tl ))
}

winsize() { niri msg --json windows | jq -r --argjson i "$self_id" '.[] | select(.id == $i) | .layout.window_size | "\(.[0])x\(.[1])"'; }

settle() {  # poll (10 ms, max ~0.6 s) until niri reports window size $1
            # ("WxH", or "!WxH" = anything but) and, if given, the terminal
            # grid is "$2" ("rows cols"). kitty resizes asynchronously and its
            # SIGWINCH reaches us lazily, so ask instead of waiting for it.
    local want=$1 grid=${2:-} i size
    for ((i = 0; i < 60; i++)); do
        size=$(winsize)
        if [[ $want == !* ]]; then [[ $size != "${want#!}" ]] && return
        elif [[ $size == "$want" && ( -z $grid || $(stty size) == "$grid" ) ]]; then return; fi
        sleep 0.01
    done
}

fs=0 cw="" ch=""
apply() {   # size and place the window for preset $cur (screen blank). The
            # font is never touched: every view uses kitty's own font size.
    local n=$cur w h W H x y t i
    for ((i = 0; i < 100; i++)); do  # window may not be mapped yet
        [[ -n $self_id ]] && break
        self_id=$(niri msg --json windows | jq -r --argjson p "$kitty_pid" '.[] | select(.pid == $p) | .id' | head -n1)
        [[ -z $self_id ]] && sleep 0.01
    done
    [[ -z $cw ]] && cell            # the cell size never changes, measure once
    read -r W H < <(niri msg --json focused-output | jq -r '"\(.logical.width) \(.logical.height)"')
    if (( n == 5 )); then           # real fullscreen
        [[ -z $bg && -s $cache/bg ]] && bg=$(<"$cache/bg")
        if [[ -n $bg ]] && (( ! fs )); then
            kitty @ --to "$KITTY_LISTEN_ON" set-background-image --layout scaled "$bg" >/dev/null 2>&1
            kitty @ --to "$KITTY_LISTEN_ON" set-background-opacity 1 >/dev/null 2>&1
        fi
        (( fs )) || { niri msg action fullscreen-window --id "$self_id"; fs=1; }
        settle "${W}x${H}" "$(( H / ch )) $(( W / cw ))"
        return
    fi
    w=$(( (need_c + 6) * cw )); h=$(( (need_r + 4) * ch ))
    (( w > W - 48 )) && w=$(( (W - 48) / cw * cw )); (( h > H - 96 )) && h=$(( (H - 96) / ch * ch ))
    if (( fs )); then
        niri msg action fullscreen-window --id "$self_id"; fs=0
        if [[ -n $bg ]]; then
            kitty @ --to "$KITTY_LISTEN_ON" set-background-image none >/dev/null 2>&1
            kitty @ --to "$KITTY_LISTEN_ON" set-background-opacity "$opacity" >/dev/null 2>&1
        fi
    fi
    # t: 0 = right side, a bit below middle (normal sizes); 100 = centred
    # (windows covering most of the screen); in between slides over
    t=$(( (100 * w * h / (W * H) - 25) * 100 / 35 )); (( t < 0 )) && t=0; (( t > 100 )) && t=100
    x=$(( ((W - w - 56) * (100 - t) + (W - w) / 2 * t) / 100 ))
    y=$(( ((H * 58 / 100 - h / 2) * (100 - t) + (H - h) / 2 * t) / 100 ))
    (( y + h > H - 72 )) && y=$(( H - 72 - h )); (( y < 48 )) && y=48
    niri msg action move-floating-window --id "$self_id" -x "$x" -y "$y"
    niri msg action set-window-width --id "$self_id" "$w"
    niri msg action set-window-height --id "$self_id" "$h"
    settle "${w}x${h}" "$(( h / ch )) $(( w / cw ))"
}

switch() {  # blank -> refit -> draw once, so nothing reflows on screen
    cur=$1; note="" help=0 busy=1
    ready "$cur"
    blank
    apply
    busy=0
    draw
}

trap 'winched=1; (( busy )) || draw' WINCH

# ---- run -----------------------------------------------------------------------
# Opening: kitty already has preset 2's size (from the niri window rule), so
# draw at once, then fit (normally a no-op) and redraw only if it moved.
cur=2
ready 2
busy=0
draw
busy=1
apply
busy=0
[[ $(stty size) != "$drawn" ]] && draw
render_rest

while :; do
    # an empty $key is Enter, unless the read was cut short by SIGWINCH
    # (kitty delivers it lazily, often together with the next key)
    key="" winched=0
    IFS= read -rsn1 key || { (( $? > 128 )) && continue; exit 0; }
    [[ -z $key ]] && (( winched )) && continue
    case $key in
        [1-5]) [[ $key != "$cur" ]] && switch "$key" ;;
        b|B)   [[ $cur != 4 ]] && switch 4 ;;
        f|F)   if [[ $cur == 5 ]]; then switch 2; else switch 5; fi ;;
        \?)    help=$(( !help )); draw ;;
        c|C)   for k in $cur ${panes[$cur]:-}; do
                   zsh -fc "fastfetch -c '$PRESETS/$k.jsonc' -l none --pipe true; :"
               done | sed 's/\x1b\[[0-9;]*m//g' | wl-copy
               note=$'\e[38;2;251;175;227mcopied to clipboard\e[m'; draw; note="" ;;
        *)     exit 0 ;;
    esac
done
