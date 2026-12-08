#!/usr/bin/env python3
"""Neon ring around the pointer, shown after niri-master.py makes it warp.

Reads one line per flash on stdin and exits at EOF. Nothing is mapped between
flashes. For a flash, a transparent overlay goes up on the active output just
long enough to be told where the pointer is, then turns click-through, draws
the ring there and fades away. Colours follow the focused-window border.
"""
import math
import os
import re
import sys

# gtk4-layer-shell must load before libwayland-client: preload it and re-exec.
_LIB = "/usr/lib/libgtk4-layer-shell.so"
if _LIB not in os.environ.get("LD_PRELOAD", "") and os.path.exists(_LIB):
    os.environ["LD_PRELOAD"] = (_LIB + ":" + os.environ.get("LD_PRELOAD", "")).rstrip(":")
    os.execv(sys.executable, [sys.executable] + sys.argv)

# Software rendering maps a new surface fastest and uses the least memory.
os.environ.setdefault("GSK_RENDERER", "cairo")

import cairo
import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
from gi.repository import Gdk, GLib, Gtk, Gtk4LayerShell  # noqa: E402

BORDER = os.path.expanduser("~/.config/niri/neon-border.kdl")
RADIUS, WIDTH = 26, 7       # ring size and thickness, px
HOLD, FADE = 0.15, 0.25     # seconds at full strength, then fading
GIVE_UP_MS = 600            # no pointer position by then: drop the flash
DEBUG = "NIRI_FLASH_DEBUG" in os.environ


def colors():
    try:
        with open(BORDER) as f:
            found = re.search(r'active-gradient from="#(\w{6})" to="#(\w{6})"', f.read())
        pair = found.groups()
    except (OSError, AttributeError):
        pair = ("ef6c8c", "f7b6db")
    return [tuple(int(c[i:i + 2], 16) / 255 for i in (0, 2, 4)) for c in pair]


class Flash:
    def __init__(self):
        self.pos = None
        self.start = None
        self.alpha = 1.0
        self.asked = GLib.get_monotonic_time()
        self.colors = colors()

        win = self.win = Gtk.Window()
        win.add_css_class("niri-flash")
        Gtk4LayerShell.init_for_window(win)
        Gtk4LayerShell.set_namespace(win, "niri-flash")
        Gtk4LayerShell.set_layer(win, Gtk4LayerShell.Layer.OVERLAY)
        Gtk4LayerShell.set_keyboard_mode(win, Gtk4LayerShell.KeyboardMode.NONE)
        Gtk4LayerShell.set_exclusive_zone(win, -1)
        for edge in (Gtk4LayerShell.Edge.TOP, Gtk4LayerShell.Edge.BOTTOM,
                     Gtk4LayerShell.Edge.LEFT, Gtk4LayerShell.Edge.RIGHT):
            Gtk4LayerShell.set_anchor(win, edge, True)

        self.area = Gtk.DrawingArea()
        self.area.set_draw_func(self.draw)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self.found)
        motion.connect("motion", self.found)
        if DEBUG:
            motion.connect("leave", lambda _c: print("pointer left: click-through", file=sys.stderr, flush=True))
        self.area.add_controller(motion)
        win.set_child(self.area)
        win.present()
        self.timeout = GLib.timeout_add(GIVE_UP_MS, self.close)

    def found(self, _controller, x, y):
        if self.pos:
            return
        self.pos = (x, y)
        if DEBUG:
            ms = (GLib.get_monotonic_time() - self.asked) / 1000
            print(f"flash at {x:.0f},{y:.0f} after {ms:.0f} ms", file=sys.stderr, flush=True)
        self.win.get_surface().set_input_region(cairo.Region())  # click-through
        self.area.queue_draw()
        self.area.add_tick_callback(self.tick)

    def tick(self, _widget, clock):
        now = clock.get_frame_time() / 1e6
        self.start = self.start or now
        self.alpha = min(1.0, 1 - (now - self.start - HOLD) / FADE)
        if self.alpha <= 0:
            self.close()
            return False
        self.area.queue_draw()
        return True

    def draw(self, _area, cr, _w, _h):
        if not self.pos:
            return
        x, y = self.pos
        gradient = cairo.LinearGradient(x - RADIUS, y - RADIUS, x + RADIUS, y + RADIUS)
        glow = cairo.LinearGradient(x - RADIUS, y - RADIUS, x + RADIUS, y + RADIUS)
        for stop, (r, g, b) in enumerate(self.colors):
            gradient.add_color_stop_rgba(stop, r, g, b, self.alpha)
            glow.add_color_stop_rgba(stop, r, g, b, self.alpha * 0.35)
        for source, width in ((glow, WIDTH * 2.5), (gradient, WIDTH)):
            cr.set_source(source)
            cr.set_line_width(width)
            cr.arc(x, y, RADIUS, 0, 2 * math.pi)
            cr.stroke()

    def close(self):
        if self.timeout:
            GLib.source_remove(self.timeout)
            self.timeout = 0
        self.win.destroy()
        return False


def main():
    Gtk.init()
    # Without this GTK paints the theme's opaque window background over the screen.
    css = Gtk.CssProvider()
    css.load_from_string("window.niri-flash { background: transparent; }")
    Gtk.StyleContext.add_provider_for_display(
        Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
    loop = GLib.MainLoop()
    current = [None]

    def request(fd, _condition):
        if not os.read(fd, 4096):
            loop.quit()
            return False
        old = current[0]
        if old and old.win.get_mapped():
            old.close()
        current[0] = Flash()
        return True

    GLib.io_add_watch(sys.stdin.fileno(), GLib.IO_IN | GLib.IO_HUP, request)
    loop.run()


if __name__ == "__main__":
    main()
