"""List every Firefox window and tab (title + URL) from the live session file. Read-only; prints no form data or cookies."""
import glob, json, os, struct, sys

def lz4_block(src, size):
    out = bytearray(); i = 0; n = len(src)
    while i < n:
        t = src[i]; i += 1
        lit = t >> 4
        if lit == 15:
            while True:
                b = src[i]; i += 1; lit += b
                if b != 255: break
        out += src[i:i+lit]; i += lit
        if i >= n: break
        off = src[i] | (src[i+1] << 8); i += 2
        ml = t & 15
        if ml == 15:
            while True:
                b = src[i]; i += 1; ml += b
                if b != 255: break
        ml += 4
        for _ in range(ml): out.append(out[-off])
    return bytes(out[:size])

home = os.path.expanduser("~")
files = glob.glob(f"{home}/.mozilla/firefox/*/sessionstore-backups/recovery.jsonlz4") + \
        glob.glob(f"{home}/.config/mozilla/firefox/*/sessionstore-backups/recovery.jsonlz4")
if not files: sys.exit("no session file found")
f = max(files, key=os.path.getmtime)
raw = open(f, "rb").read()
assert raw[:8] == b"mozLz40\0", "unexpected format"
data = json.loads(lz4_block(raw[12:], struct.unpack("<I", raw[8:12])[0]))
as_json = "--json" in sys.argv
res = []
for wi, w in enumerate(data.get("windows", []), 1):
    tabs = []
    for ti, t in enumerate(w.get("tabs", []), 1):
        e = t["entries"][t.get("index", len(t["entries"])) - 1] if t.get("entries") else {}
        tabs.append({"n": ti, "active": ti == w.get("selected"), "pinned": bool(t.get("pinned")),
                     "title": e.get("title", ""), "url": e.get("url", "")})
    res.append({"window": wi, "tabs": tabs})
if as_json: print(json.dumps(res, indent=1))
else:
    for w in res:
        print(f'window {w["window"]} ({len(w["tabs"])} tabs)')
        for t in w["tabs"]:
            print(f'  {t["n"]:>2}{"*" if t["active"] else " "}{"P" if t["pinned"] else " "} {t["title"][:70]}  <{t["url"][:110]}>')
print(f"(session file age: {int(__import__('time').time()-os.path.getmtime(f))}s)", file=sys.stderr)
