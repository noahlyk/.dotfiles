#!/usr/bin/env bash
# System info popup: a floating kitty showing fastfetch. niri binds it to Mod+I.
#
#   popup.sh          toggle the popup (what the bind runs)
#   popup.sh --inner  runs inside the popup's kitty
#
# Keys inside the popup:
#   1-4   floating view: 1 mini, 2 normal (opens with this), 3 more, 4 big
#   b     big (= 4)
#   f     fullscreen on/off: the full page (preset 5: banner + three columns
#         of everything); f again goes back to the view you were in
#   5-9, 0  nothing (they don't close it either)
#   c     copy what is shown as plain text (no logo)
#   ?     show / hide this key list
#   q, Esc, Enter, Ctrl-C, any other key: close.  Losing focus closes too.
#
# Everything lives in this folder:
#   gen-presets.py      the presets (modules, logos, layout); run it after edits
#   presets/N.jsonc     generated; the full page (5) also has 5-0 (banner header)
#                       and 5-2, 5-3 (columns 2 and 3)
#   config.jsonc        generated = preset 2 (plain `fastfetch` uses it)
#
# All presets render in parallel when the popup opens, so a switch only blanks
# the window, refits size and position (normal sizes sit right of centre, a bit
# below the middle; bigger ones drift to the centre), waits until kitty has
# settled and draws once, centred. The font is never changed: every view uses
# kitty's own size. Fullscreen (on a blurred copy of the wallpaper, since niri
# puts fullscreen windows on black) shows the full page: the banner header
# centred on top, three columns spread over the width and stretched down to
# the bottom margin (blank lines spread between their sections), so they all
# start and end on the same line; overlong lines are clipped with "…".
#
# Close-on-unfocus: a watcher follows `niri msg event-stream`; once the popup's
# window (matched by kitty's pid) has had focus, the first focus change to
# anything else kills this script and kitty closes with it. Everything runs in
# this script's process group and is killed on exit, and the render cache is
# deleted, so nothing outlives the window.
#
# Testing hooks: POPUP_TRACE=/path/log (bash trace), POPUP_APP_ID=other-id,
# POPUP_NO_WATCH=1 (don't close on focus loss), POPUP_NO_FULLSCREEN=1 (f makes
# a screen-sized floating window instead, so an unfocused test copy shows it).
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
ready() {   # measure preset $1 (and its panes); sets need_c/need_r
    local k p=($1 ${panes[$1]:-})
    for k in "${p[@]}"; do measure "$k"; done
    need_c=${cols[$1]}; need_r=${rows[$1]}
}

# ---- drawing -------------------------------------------------------------------
HINT=$'\e[38;2;119;116;126m1-4 size \e[38;2;73;70;80m·\e[38;2;119;116;126m b big \e[38;2;73;70;80m·\e[38;2;119;116;126m f fullscreen \e[38;2;73;70;80m·\e[38;2;119;116;126m c copy \e[38;2;73;70;80m·\e[38;2;119;116;126m q close\e[m'
HINT_W=52
note="" help=0 busy=1

clip() {    # $1: max visible cells (0 = no limit); escape-aware, ends in "…"
    if (( $1 > 0 )); then LC_ALL=C.UTF-8 gawk -v max="$1" '{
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
    else cat; fi
}

put() {     # put pane $1 with its visible top-left at row $2, col $3 (1-based)
            # $4: clip to that many cells; $5: stretch to that many rows by
            # spreading blank lines over the gaps before its sections ("╭─")
    local k=$1 r=$2 c=$(( $3 - off[$1] )) max=${4:-0} tall=${5:-0} line i=0 n gaps=0 extra
    local -a ls
    (( c < 1 )) && c=1
    mapfile -t ls < <(sed -n "${first[$k]},${last[$k]}p" "$cache/$k" | clip $(( max > 0 ? max + off[$k] : 0 )))
    for ((n = 1; n < ${#ls[@]}; n++)); do [[ ${ls[n]} == *╭─* ]] && (( gaps++ )); done
    extra=$(( tall > ${#ls[@]} ? tall - ${#ls[@]} : 0 ))
    for line in "${ls[@]}"; do
        if (( i > 0 && gaps > 0 )) && [[ $line == *╭─* ]]; then
            r=$(( r + extra / gaps )); extra=$(( extra - extra / gaps )); (( gaps-- ))
        fi
        printf '\e[%d;%dH%s' $(( r++ )) "$c" "$line"; (( i++ ))
    done
}

page() {    # full-screen page: header ($1-0) centred on top, the other panes
            # as columns spread over the width and stretched to the bottom
    local tl=$1 tc=$2 my=$(( $1 / 25 + 1 )) mx=$(( $2 / 40 + 2 )) h=5-0 k sum=0 n=0 gap cap=0 x top
    local -a colk=(5)
    for k in ${panes[5]}; do [[ $k != "$h" ]] && colk+=("$k"); done
    local need=$(( ${rows[$h]:-0} + 2 ))
    for k in "${colk[@]}"; do sum=$(( sum + cols[$k] )); (( rows[$k] + ${rows[$h]:-0} + 2 > need )) && need=$(( rows[$k] + ${rows[$h]:-0} + 2 )); done
    # vertical margin: the comfortable one if everything fits, else less
    (( (tl - need) / 2 < my )) && my=$(( (tl - need) / 2 )); (( my < 1 )) && my=1
    n=${#colk[@]}
    gap=$(( (tc - 2 * mx - sum) / (n - 1) ))
    if (( gap < 3 )); then                # too wide: equal clipped columns
        gap=3; cap=$(( (tc - 2 * mx - gap * (n - 1)) / n ))
    fi
    top=$my
    if [[ -n ${rows[$h]:-} ]]; then
        put "$h" "$top" $(( (tc - cols[$h]) / 2 + 1 ))
        top=$(( top + rows[$h] + 2 ))
    fi
    x=$mx
    for k in "${colk[@]}"; do
        put "$k" "$top" "$x" "$cap" $(( tl - my - top + 1 ))
        x=$(( x + (cap > 0 ? cap : cols[$k]) + gap ))
    done
}

draw() {    # absolute cursor moves, no newlines, no auto-wrap: nothing can
            # scroll or wrap even if the grid is a cell short
    local tc tl top left block hint=$HINT hw=$HINT_W hr
    read -r tl tc < <(stty size)
    drawn="$tl $tc"
    [[ -n $note ]] && { hint=$note; hw=19; }
    {
        printf '\e[?25l\e[?7l\e[H\e[2J'
        if (( fs )); then
            page "$tl" "$tc"; hr=$tl
        else                              # one pane, centred
            block=${rows[$cur]}; (( help )) || [[ -n $note ]] && block=$(( block + 2 ))
            top=$(( (tl - block) / 2 + 1 )); (( top < 1 )) && top=1
            left=$(( (tc - cols[$cur]) / 2 + 1 )); (( left < 1 )) && left=1
            put "$cur" "$top" "$left"
            hr=$(( top + block - 1 ))
        fi
        if (( help )) || [[ -n $note ]]; then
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
    if (( full )); then             # real fullscreen, showing the full page
        [[ -z $bg && -s $cache/bg ]] && bg=$(<"$cache/bg")
        if [[ -n $bg ]] && (( ! fs )); then
            kitty @ --to "$KITTY_LISTEN_ON" set-background-image --layout scaled "$bg" >/dev/null 2>&1
            kitty @ --to "$KITTY_LISTEN_ON" set-background-opacity 1 >/dev/null 2>&1
        fi
        if [[ -n ${POPUP_NO_FULLSCREEN:-} ]]; then  # testing: a screen-sized float instead
            niri msg action set-window-width --id "$self_id" 100%
            niri msg action set-window-height --id "$self_id" 100%
            niri msg action move-floating-window --id "$self_id" -x 0 -y 0
            fs=1; settle "!x"; sleep 0.3
            return
        fi
        (( fs )) || { niri msg action fullscreen-window --id "$self_id"; fs=1; }
        settle "${W}x${H}" "$(( H / ch )) $(( W / cw ))"
        return
    fi
    w=$(( (need_c + 6) * cw )); h=$(( (need_r + 4) * ch ))
    (( w > W - 48 )) && w=$(( (W - 48) / cw * cw )); (( h > H - 96 )) && h=$(( (H - 96) / ch * ch ))
    if (( fs )); then
        [[ -n ${POPUP_NO_FULLSCREEN:-} ]] || niri msg action fullscreen-window --id "$self_id"
        fs=0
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

switch() {  # $1: floating view 1-4 (leaves fullscreen). blank -> refit ->
            # draw once, so nothing reflows on screen
    cur=$1; full=0; note="" help=0 busy=1
    ready "$cur"
    blank
    apply
    busy=0
    draw
}

togglefull() {  # f: fullscreen on/off over the current view; the page shown
                # in fullscreen is preset 5 (header + three columns)
    full=$(( !full )); note="" help=0 busy=1
    if (( full )); then ready 5; else ready "$cur"; fi
    blank
    apply
    busy=0
    draw
}

trap 'winched=1; (( busy )) || draw' WINCH

# ---- run -----------------------------------------------------------------------
# Opening: kitty already has preset 2's size (from the niri window rule), so
# draw at once, then fit (normally a no-op) and redraw only if it moved.
cur=2 full=0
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
        [1-4]) [[ $key != "$cur" ]] || (( full )) && switch "$key" ;;
        b|B)   [[ $cur != 4 ]] || (( full )) && switch 4 ;;
        f|F)   togglefull ;;
        [5-90]) ;;                              # unbound, but don't close
        \?)    help=$(( !help )); draw ;;
        c|C)   if (( full )); then ks="5 ${panes[5]}"; else ks=$cur; fi
               for k in $ks; do
                   [[ $k == 5-0 ]] && continue      # the banner
                   zsh -fc "fastfetch -c '$PRESETS/$k.jsonc' -l none --pipe true; :"
               done | sed 's/\x1b\[[0-9;]*m//g' | wl-copy
               note=$'\e[38;2;251;175;227mcopied to clipboard\e[m'; draw; note="" ;;
        *)     exit 0 ;;
    esac
done
