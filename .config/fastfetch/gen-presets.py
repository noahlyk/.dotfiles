#!/usr/bin/env python3
"""Generate the fastfetch configs from one place.

  config.jsonc        preset 2 (plain `fastfetch`, and the popup's default view)
  presets/N.jsonc     presets 1-5 for the Mod+I popup (~/Scripts/niri/fetch-popup.sh):
                      1 mini, 2 normal, 3 more, 4 big (b), 5 full (f, fullscreen)

Edit the tables below, then run this script; do not hand-edit the generated files.
Palette = DMS/matugen dark: primary #ccbeff, secondary #fbafe3, tertiary #e6b8ff,
on_surface #e9e3ef, on_surface_variant #aea9b5, outline #77747e, outline_variant #494650.
Only local modules (no network lookups); the slow-ish ones (cpuusage ~200 ms,
opengl/vulkan ~50-80 ms) only appear in presets 4-5, which the popup renders
in the background.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def rgb(h):
    h = h.lstrip("#")
    return ";".join(str(int(h[i:i + 2], 16)) for i in (0, 2, 4))


PRIMARY, SECONDARY, TERTIARY = "#ccbeff", "#fbafe3", "#e6b8ff"
TEXT, DIM, LINE, MUTED, ERROR = "#e9e3ef", "#aea9b5", "#494650", "#77747e", "#f97386"
C = lambda h: "{#38;2;" + rgb(h) + "}"          # fastfetch inline colour
B = lambda h: "{#1;38;2;" + rgb(h) + "}"        # bold colour
R = "{#0;38;2;" + rgb(LINE) + "}"               # reset to box-line colour
D = C(DIM)

# name -> (icon, label, module dict without key). Icons are BMP nerd glyphs
# (single cell in kitty; the U+F0000 plane ones render double-width).
MODULES = {
    "os":       ("\uf303", "os",      {"type": "os", "format": "{name} " + D + "{arch}"}),
    "host":     ("\uf109", "host",    {"type": "board", "format": "{name}"}),
    "kernel":   ("\uf17c", "kernel",  {"type": "kernel", "format": "{release}"}),
    "pkgs":     ("\uf487", "pkgs",    {"type": "packages", "format": "{pacman} " + D + "pacman · " + C(TEXT) + "{flatpak-all} " + D + "flatpak"}),
    "uptime":   ("\uf017", "uptime",  {"type": "uptime"}),
    "boot":     ("\uf0e7", "boot",    {"type": "bootmgr", "format": "{name} " + D + "{firmware-name}"}),
    "locale":   ("\uf1ab", "locale",  {"type": "locale"}),
    "procs":    ("\uf085", "procs",   {"type": "processes"}),
    "load":     ("\uf0e4", "load",    {"type": "loadavg"}),
    "wm":       ("\uf2d2", "wm",      {"type": "wm", "format": "{pretty-name} " + D + "{version}"}),
    "shell":    ("\uf120", "shell",   {"type": "shell", "format": "{pretty-name} " + D + "{version}"}),
    "term":     ("\ue795", "term",    {"type": "terminal", "format": "{pretty-name} " + D + "{version}"}),
    # read from kitty's config, not queried from the terminal: the popup
    # renders presets in parallel and tty query replies would collide
    "font":     ("\uf031", "font",    {"type": "command", "format": "{result}", "text":
                 "awk '/^[[:space:]]*font_family/ { sub(/^[[:space:]]*font_family[[:space:]]*/, \"\"); f = $0 }"
                 " /^[[:space:]]*font_size/ { z = $2 }"
                 " END { gsub(/family=\"|\".*/, \"\", f); printf \"%s \\033[38;2;" + rgb(DIM) + "m%gpt\", f, z }'"
                 " ${XDG_CONFIG_HOME:-$HOME/.config}/kitty/*.conf"}),
    "editor":   ("\uf044", "editor",  {"type": "editor", "format": "{name} " + D + "{version}"}),
    "theme":    ("\uf1fc", "theme",   {"type": "theme"}),
    "icons":    ("\uf03e", "icons",   {"type": "icons"}),
    "cursor":   ("\uf245", "cursor",  {"type": "cursor", "format": "{theme} " + D + "{size}px"}),
    "display":  ("\uf108", "display", {"type": "display", "format": "{width}x{height} " + D + "@ {refresh-rate} Hz  {name}"}),
    "media":    ("\uf001", "media",   {"type": "media", "format": "{title} " + D + "{artist}"}),
    "sound":    ("\uf028", "sound",   {"type": "sound", "format": "{volume-percentage-bar}  {name}"}),
    "cpu":      ("\uf4bc", "cpu",     {"type": "cpu", "format": "{name} " + D + "{cores-logical}t"}),
    "cpu+":     ("\uf4bc", "cpu",     {"type": "cpu", "temp": True, "format": "{name} " + D + "{cores-logical}t @ {freq-max}  {temperature}"}),
    "usage":    ("\uf201", "usage",   {"type": "cpuusage", "format": "{avg}"}),
    "gpu":      ("\uf26c", "gpu",     {"type": "gpu", "format": "{name}"}),
    "gpu+":     ("\uf26c", "gpu",     {"type": "gpu", "temp": True, "format": "{name}  " + D + "{temperature}"}),
    "vulkan":   ("\uf1b2", "vulkan",  {"type": "vulkan", "format": "{api-version} " + D + "{driver}"}),
    "memory":   ("\uefc5", "memory",  {"type": "memory", "format": "{percentage-bar}  {used} " + D + "/ {total}"}),
    "swap":     ("\uf0ec", "swap",    {"type": "swap", "format": "{percentage-bar}  {used} " + D + "/ {total}"}),
    "disk":     ("\uf0a0", "disk",    {"type": "disk", "folders": "/", "format": "{size-percentage-bar}  {size-used} " + D + "/ {size-total}"}),
    "disks":    ("\uf0a0", "disk",    {"type": "disk", "format": "{size-percentage-bar}  {size-used} " + D + "/ {size-total}  {mountpoint}"}),
    "drives":   ("\uf1c0", "drive",   {"type": "physicaldisk", "format": "{name} " + D + "{size}"}),
    "ip":       ("\uf0e8", "lan ip",  {"type": "localip", "format": "{ipv4} " + D + "{ifname}"}),
    "chassis":  ("\uf108", "chassis", {"type": "chassis", "format": "{type}"}),
    "bios":     ("\uf2db", "bios",    {"type": "bios", "format": "{version} " + D + "{type}"}),
    "init":     ("\uf013", "init",    {"type": "initsystem", "format": "{name} " + D + "{version}"}),
    "tpm":      ("\uf023", "tpm",     {"type": "tpm", "format": "{version}"}),
    "cache":    ("\uf2db", "cache",   {"type": "cpucache", "format": "{result}"}),
    "ram":      ("\uefc5", "dimm",    {"type": "physicalmemory", "format": "{size} " + D + "{type}-{max-speed} {vendor}"}),
    "opengl":   ("\uf1b2", "opengl",  {"type": "opengl", "format": "{version} " + D + "{renderer}"}),
    "opencl":   ("\uf1b2", "opencl",  {"type": "opencl", "format": "{version} " + D + "{name}"}),
    "diskio":   ("\uf0a0", "disk io", {"type": "diskio", "format": "{size-read} " + D + "read  " + C(TEXT) + "{size-written} " + D + "write  {name}"}),
    "netio":    ("\uf0e8", "net io",  {"type": "netio", "format": "{rx-size} " + D + "in  " + C(TEXT) + "{tx-size} " + D + "out  {ifname}"}),
    "dns":      ("\uf0ac", "dns",     {"type": "dns"}),
    "monitor":  ("\uf108", "monitor", {"type": "monitor", "format": "{width}x{height} " + D + "@ {refresh-rate} Hz  {inch}\"  {name}"}),
    "bright":   ("\uf185", "bright",  {"type": "brightness", "format": "{percentage-bar}  {name}"}),
    "keyboard": ("\uf11c", "keyboard",{"type": "keyboard", "format": "{name}"}),
    "sounds":   ("\uf028", "audio",   {"type": "sound", "soundType": "all", "format": "{volume-percentage-bar}  {name}"}),
    "mouse":    ("\uf245", "mouse",   {"type": "mouse", "format": "{name}"}),
    "camera":   ("\uf030", "camera",  {"type": "camera", "format": "{name} " + D + "{width}x{height}"}),
    "users":    ("\uf007", "users",   {"type": "users", "format": "{name} " + D + "{session-name}"}),
    "lm":       ("\uf023", "login",   {"type": "lm", "format": "{service}"}),
    # command modules: local, run once per popup (in the background)
    "gpuuse":   ("\uf26c", "gpu use", {"type": "command", "format": "{result}", "text":
                 "nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,power.draw,clocks.gr,fan.speed "
                 "--format=csv,noheader,nounits | awk -F', *' '{printf \"%s%% \\033[38;2;" + rgb(DIM) + "mload  \\033[38;2;" + rgb(TEXT) + "m%.1f / %.1f GiB \\033[38;2;" + rgb(DIM) + "mvram  \\033[38;2;" + rgb(TEXT) + "m%.0f W  %s MHz  %s%% \\033[38;2;" + rgb(DIM) + "mfan\", $1, $2/1024, $3/1024, $4, $5, $6}'"}),
    "sched":    ("\uf013", "sched",   {"type": "command", "format": "{result}", "text":
                 "s=$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null); s=${s%%_*}; g=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null); "
                 "printf '%s \\033[38;2;" + rgb(DIM) + "mgovernor %s' \"${s:-eevdf}\" \"$g\""}),
    "booted":   ("\uf011", "booted",  {"type": "command", "format": "{result}", "text": "uptime -s"}),
    "failed":   ("\uf071", "failed",  {"type": "command", "format": "{result}", "text":
                 "n=$(systemctl --failed --no-legend | wc -l); u=$(systemctl --user --failed --no-legend | wc -l); printf '%s system  %s user units' $n $u"}),
    "explicit": ("\uf487", "explicit",{"type": "command", "format": "{result}", "text": "pacman -Qeq | wc -l"}),
    "foreign":  ("\uf487", "aur",     {"type": "command", "format": "{result}", "text": "pacman -Qmq | wc -l"}),
    "orphans":  ("\uf487", "orphans", {"type": "command", "format": "{result}", "text": "pacman -Qdtq | wc -l"}),
    "pkgcache": ("\uf487", "cached",{"type": "command", "format": "{result}", "text": "du -sh /var/cache/pacman/pkg 2>/dev/null | cut -f1"}),
    "niriwin":  ("\uf2d2", "windows", {"type": "command", "format": "{result}", "text":
                 "niri msg -j windows | jq -r '\"\\(length) open  \\(map(select(.is_floating)) | length) floating\"'"}),
    "niriws":   ("\uf009", "spaces",  {"type": "command", "format": "{result}", "text":
                 "niri msg -j workspaces | jq -r '\"\\(length) workspaces  \\(map(select(.active_window_id)) | length) in use\"'"}),
    "kver":     ("\uf17c", "build",   {"type": "kernel", "format": "{version}"}),
    "time":     ("\uf073", "date",    {"type": "datetime", "format": "{year}-{month-pretty}-{day-pretty} " + D + "{hour-pretty}:{minute-pretty}"}),
}

# top processes by cpu / by memory, one row each (minus our own process
# group, i.e. the popup's renders, and the popup's own kitty)
DIMESC = "\\033[38;2;" + rgb(DIM) + "m"
for i in (1, 2, 3):
    MODULES["topcpu%d" % i] = ("\uf201", "cpu #%d" % i, {"type": "command", "format": "{result}", "text":
        "g=$(ps -o pgid= -p $$ | tr -d ' '); ps -eo pgid,pid,pcpu,pmem,comm --sort=-pcpu --no-headers | awk -v g=$g -v k=${KITTY_PID:-0} '$1 != g && $2 != k { $1 = $2 = \"\"; sub(/^ +/, \"\"); print }' | sed -n %dp | "
        "awk '{c = $1; m = $2; $1 = $2 = \"\"; sub(/^ +/, \"\"); printf \"%%s%%%% cpu  %s%%s%%%% mem  %%s\", c, m, $0}'" % (i, DIMESC)})
    MODULES["topmem%d" % i] = ("\uefc5", "mem #%d" % i, {"type": "command", "format": "{result}", "text":
        "g=$(ps -o pgid= -p $$ | tr -d ' '); ps -eo pgid,pid,rss,comm --sort=-rss --no-headers | awk -v g=$g -v k=${KITTY_PID:-0} '$1 != g && $2 != k { $1 = $2 = \"\"; sub(/^ +/, \"\"); print }' | sed -n %dp | "
        "awk '{r = $1; $1 = \"\"; sub(/^ +/, \"\"); printf \"%%.1f GiB  %s%%s\", r / 1048576, $0}'" % (i, DIMESC)})

# more local one-liners for the full page (all a few ms; no network)
def cmd(icon, label, text):
    return (icon, label, {"type": "command", "format": "{result}", "text": text})

DIMC = "\\033[38;2;" + rgb(DIM) + "m"
TXTC = "\\033[38;2;" + rgb(TEXT) + "m"
MODULES.update({
    "kmods":    cmd("", "modules", "printf '%s ' $(wc -l < /proc/modules); printf '" + DIMC + "loaded'"),
    "zram":     cmd("", "zram",
                    "read o c _ < /sys/block/zram0/mm_stat 2>/dev/null && "
                    "a=$(sed 's/.*\\[\\(.*\\)\\].*/\\1/' /sys/block/zram0/comp_algorithm) && "
                    "awk -v o=$o -v c=$c -v a=$a 'BEGIN { printf \"%.1f GiB " + DIMC + "-> " + TXTC + "%.1f GiB " + DIMC + "x%.1f %s\", o/2^30, c/2^30, (c ? o/c : 0), a }'"),
    "upgraded": cmd("", "upgraded",
                    "d=$(tac /var/log/pacman.log 2>/dev/null | grep -m1 'starting full system upgrade' | cut -c2-11); "
                    "[ -n \"$d\" ] && printf '%s " + DIMC + "%s' \"$d\" \"$(n=$(( ($(date +%s) - $(date -d \"$d\" +%s)) / 86400 )); [ $n = 0 ] && echo today || echo $n days ago)\""),
    "niriup":   cmd("", "niri up", "ps -o etime= -p $(pgrep -o -x niri) | tr -d ' '"),
    "timer":    cmd("", "timer",
                    "systemctl list-timers -o json 2>/dev/null | jq -r --argjson now $(date +%s%6N) "
                    "'[.[] | select(.next > $now + 60000000)] | sort_by(.next) | .[0] | "
                    "\"\\(.unit | sub(\"[.]timer$\"; \"\")) \\((.next - $now) / 60000000 | floor)\"' | "
                    "{ read -r u m; printf '%s " + DIMC + "in %s min' \"$u\" \"$m\"; }"),
    "dotfiles": cmd("", "dotfiles",
                    "printf '%s changed  %s unpushed' $(git -C ~/.dotfiles status --porcelain 2>/dev/null | wc -l) "
                    "$(git -C ~/.dotfiles rev-list --count @{u}..HEAD 2>/dev/null || echo ?)"),
    "keymux":   cmd("", "keymux",
                    "if pgrep -x keymux >/dev/null; then printf 'running " + DIMC + "%s' \"$(keymux --version 2>/dev/null | cut -d' ' -f2)\"; "
                    "else printf 'not running'; fi"),
    "wall":     cmd("", "wall",
                    "printf '%s " + DIMC + "%s' \"$(basename \"$(jq -r .wallpaperPath ~/.local/state/DankMaterialShell/session.json)\")\" "
                    "\"$(jq -r .matugenScheme ~/.config/DankMaterialShell/settings.json)\""),
    "drives+":  ("", "drive",   {"type": "physicaldisk", "temp": True,
                                       "format": "{name} " + D + "{size}  {temperature}"}),
    "diskio+":  ("", "disk io", {"type": "diskio",
                                       "format": "{size-read} " + D + "read  " + C(TEXT) + "{size-written} " + D + "write  {dev-path}"}),
    "opengl+":  ("", "opengl",  {"type": "opengl", "format": "{version}"}),
})


def banner(text, font="slant"):
    """figlet text, coloured lilac -> pink across its width, baked in at
    generation time so the popup does not need figlet."""
    import subprocess
    try:
        lines = subprocess.run(["figlet", "-f", font, "-w", "300", text], capture_output=True,
                               text=True, check=True).stdout.rstrip("\n").split("\n")
    except (OSError, subprocess.CalledProcessError):
        return [text]
    width = max(len(l) for l in lines)
    a = [int(PRIMARY[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(SECONDARY[i:i + 2], 16) for i in (1, 3, 5)]
    out = []
    for l in lines:
        seg = ""
        for x, ch in enumerate(l.ljust(width)):
            t = x / max(width - 1, 1)
            col = "#%02x%02x%02x" % tuple(round(a[k] + (b[k] - a[k]) * t) for k in range(3))
            seg += ("{#1;38;2;" + rgb(col) + "}" + ch) if ch != " " else " "
        out.append(seg.rstrip())
    return out


SECTION_COLOR = {"packages": SECONDARY, "niri": PRIMARY, "audio": TERTIARY, "gpu": SECONDARY, "health": ERROR, "top": TERTIARY, "upkeep": PRIMARY, "setup": TERTIARY,
                 "system": PRIMARY, "desktop": TERTIARY, "hardware": SECONDARY,
                 "network": PRIMARY, "now": TERTIARY, "displays": TERTIARY,
                 "devices": SECONDARY, "storage": SECONDARY, "session": PRIMARY}

# Each preset: logo, sections (+ extra panes for the full-screen page).
# The popup never changes kitty's font size; windows are sized to fit.
PRESETS = {
    1: {"logo": "arch_small", "sections": [
        ("system", ["os", "kernel", "uptime", "pkgs", "memory"])]},
    2: {"logo": "arch", "sections": [
        ("system", ["os", "kernel", "pkgs", "uptime"]),
        ("desktop", ["wm", "shell", "term", "font"]),
        ("hardware", ["cpu", "gpu", "memory", "disk"])]},
    3: {"logo": "arch", "sections": [
        ("system", ["os", "host", "kernel", "pkgs", "uptime"]),
        ("desktop", ["wm", "shell", "term", "font", "theme", "cursor"]),
        ("hardware", ["cpu+", "gpu+", "memory", "swap", "disk"])]},
    4: {"logo": "arch", "sections": [
        ("system", ["os", "host", "kernel", "boot", "pkgs", "uptime", "procs", "load"]),
        ("desktop", ["wm", "shell", "term", "font", "editor", "theme", "icons", "cursor", "display"]),
        ("hardware", ["cpu+", "usage", "gpu+", "vulkan", "memory", "swap", "disks"]),
        ("network", ["ip"])]},
    # 5 = full-screen page: a header (small logo beside a figlet banner,
    # user@host and the palette dots) over three columns that the popup
    # stretches to start and end on the same line
    # (presets/5-0.jsonc header, 5.jsonc + 5-2/5-3.jsonc columns)
    5: {"logo": None, "swatch": False, "header": True, "sections": [
        ("system", ["os", "host", "bios", "kernel", "kmods", "init", "sched", "boot", "locale", "uptime", "booted"]),
        ("session", ["time", "users", "procs", "load", "niriup", "timer", "failed"]),
        ("upkeep", ["upgraded", "pkgs", "explicit", "foreign", "orphans", "pkgcache"]),
        ("setup", ["dotfiles", "keymux", "wall"])],
        "panes": [
            {"swatch": False, "sections": [
                ("desktop", ["wm", "lm", "shell", "term", "font", "editor", "theme", "icons", "cursor"]),
                ("niri", ["niriwin", "niriws"]),
                ("displays", ["monitor", "bright"]),
                ("devices", ["keyboard", "mouse", "camera"]),
                ("audio", ["sound", "media"])]},
            {"swatch": False, "sections": [
                ("hardware", ["cpu+", "usage", "ram", "memory", "swap", "zram"]),
                ("gpu", ["gpu+", "gpuuse", "vulkan", "opengl+", "opencl"]),
                ("storage", ["disks", "drives+", "diskio+"]),
                ("network", ["ip", "dns", "netio"]),
                ("top", ["topcpu1", "topcpu2", "topcpu3", "topmem1", "topmem2", "topmem3"])]}]},
}

LABEL_W = 8  # label column width (longest label + gap)


def section(name, items):
    col = SECTION_COLOR[name]
    head = {"type": "custom",
            "format": C(LINE) + "╭─" + B(col) + " " + name + " " + R + "─" * (29 - len(name))}
    out = [head]
    for item in items:
        icon, label, mod = MODULES[item]
        m = dict(mod)
        # every row gets "│" (multi-instance modules like disk/display print
        # one row per device, so the last row can't be known); a short "╰─"
        # closes the box instead
        m["key"] = C(LINE) + "│" + C(col) + " " + icon + "  " + label.ljust(LABEL_W)
        out.append(m)
    out.append({"type": "custom", "format": C(LINE) + "╰─"})
    return out


def config(p):
    """p: {"logo": name or None, "sections": [...], "swatch": bool (default True)}.
    A pane with a logo also gets the user@host title."""
    modules = []
    if p.get("logo"):
        modules += [{"type": "title",
                     "format": B(SECONDARY) + "{user-name}" + "{#0;38;2;" + rgb(MUTED) + "}@" + B(PRIMARY) + "{host-name}"},
                    "break"]
    for name, items in p["sections"]:
        modules += section(name, items)
    if p.get("swatch", True):
        swatch = "  ".join(C(h) + "●" for h in
                           (PRIMARY, "#b19ef9", TERTIARY, "#dda6fd", SECONDARY, "#ffc3ea", ERROR, DIM))
        modules += ["break", {"type": "custom", "format": swatch}]
    logo = ({"type": "builtin", "source": p["logo"], "color": {"1": PRIMARY, "2": SECONDARY},
             "padding": {"top": 1, "left": 2, "right": 4}} if p.get("logo") else {"type": "none"})
    if p.get("logo_top"):
        logo.update({"position": "top", "padding": {"top": 0, "left": 8, "right": 0}})
    return {
        "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
        "logo": logo,
        "display": {
            "separator": "  ",
            "color": {"keys": PRIMARY, "title": SECONDARY, "output": TEXT, "separator": LINE},
            "bar": {"char": {"elapsed": "━", "total": "━"}, "border": {"left": "", "right": ""},
                    "color": {"elapsed": SECONDARY, "total": LINE}, "width": 12},
            "percent": {"type": ["bar", "num"], "color": {"green": PRIMARY, "yellow": SECONDARY, "red": ERROR}},
            "temp": {"color": {"green": PRIMARY, "yellow": SECONDARY, "red": ERROR}},
        },
        "modules": modules,
    }


def header():
    """Full-page header: arch_small logo beside the banner, user@host and
    the palette dots under it."""
    swatch = "  ".join(C(h) + "●" for h in
                       (PRIMARY, "#b19ef9", TERTIARY, "#dda6fd", SECONDARY, "#ffc3ea", ERROR, DIM))
    mods = [{"type": "custom", "format": l} for l in banner("$ fastfetch")]
    mods += [{"type": "title", "format": B(SECONDARY) + "{user-name}" + "{#0;38;2;" + rgb(MUTED) + "}@"
              + B(PRIMARY) + "{host-name}" + "{#0}   " + swatch}]
    cfg = config({"logo": None, "swatch": False, "sections": []})
    cfg["logo"] = {"type": "builtin", "source": "arch_small", "color": {"1": PRIMARY, "2": SECONDARY},
                   "padding": {"top": 0, "left": 0, "right": 6}}
    cfg["modules"] = mods
    return cfg


def write(path, spec, head):
    with open(path, "w") as f:
        f.write(head + json.dumps(config(spec), indent=2, ensure_ascii=False) + "\n")


out = os.path.join(HERE, "presets")
os.makedirs(out, exist_ok=True)
for old in os.listdir(out):
    if old.endswith(".jsonc"):
        os.remove(os.path.join(out, old))
for n, p in PRESETS.items():
    head = "// GENERATED by gen-presets.py (preset %d) - edit that, then run it.\n" % n
    write(os.path.join(out, "%d.jsonc" % n), p, head)
    if p.get("header"):
        with open(os.path.join(out, "%d-0.jsonc" % n), "w") as f:
            f.write("// GENERATED by gen-presets.py (preset %d, header) - edit that, then run it.\n" % n
                    + json.dumps(header(), indent=2, ensure_ascii=False) + "\n")
    for i, pane in enumerate(p.get("panes", []), 2):
        write(os.path.join(out, "%d-%d.jsonc" % (n, i)), pane,
              "// GENERATED by gen-presets.py (preset %d, pane %d) - edit that, then run it.\n" % (n, i))
write(os.path.join(HERE, "config.jsonc"), PRESETS[2],
      "// GENERATED by gen-presets.py (= preset 2) - edit that, then run it.\n")
