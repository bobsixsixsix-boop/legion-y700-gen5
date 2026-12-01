#!/usr/bin/env python3
# ts-app.py NAME COLOR [CLASS] [--fullscreen|--small] [--refuse-close|--tray] [--delay MS] [--min-height H] [--frames FILE] [--slow-resize MS] [--clicks FILE]: a plain window for the headless task-switcher test bed
# (linux/gesture/tests/ts-bed.sh): a flat colour with its name in big letters, maximized unless asked
# otherwise, so screenshots show which card is which. CLASS sets the Wayland app id (e.g. steam_app_1 to
# get a guarded "game" card). --refuse-close ignores the close request, like an app asking "save changes?".
# --tray hides the window on close and keeps running, like Steam or Claude going to the tray, and shows it again
# on SIGUSR1, like a tap on its dock icon (10-31, ts-scenarios/appquit.sh). --delay MS maps the window MS ms after start (a slow app appearing while a gesture is under way).
import signal
import sys
import time

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk  # noqa: E402

name, color = sys.argv[1], sys.argv[2]
cls = sys.argv[3] if len(sys.argv) > 3 and not sys.argv[3].startswith("--") else "ts-" + name.lower()
GLib.set_prgname(cls)
w = Gtk.Window(title=name)
w.set_default_size(800, 500)
css = Gtk.CssProvider()
css.load_from_data(f"window {{ background: {color}; }} label {{ color: white; font-size: 96px; font-weight: 600; }}".encode())
Gtk.StyleContext.add_provider_for_screen(w.get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
w.add(Gtk.Label(label=name))
if "--fullscreen" in sys.argv:
    w.fullscreen()
elif "--small" not in sys.argv:
    w.maximize()
if "--min-height" in sys.argv:   # an app that will not go shorter (Telegram: 689, sb-bed stagestrip.sh 11-09)
    w.set_size_request(-1, int(sys.argv[sys.argv.index("--min-height") + 1]))
if "--frames" in sys.argv:
    # an app that animates (Chrome, a video): it draws a frame on every tick of GTK's frame clock, which on Wayland
    # waits for the compositor's frame callback after each commit. A minimized window gets none unless something
    # keeps it rendering offscreen (a live KWin thumbnail: at the output's refresh rate; ts-scenarios/stage.sh
    # "still", linux/stage README 踩坑 24). The total goes into FILE once a second.
    frames_file = sys.argv[sys.argv.index("--frames") + 1]
    frames = [0]
    label = w.get_child()

    def tick(widget, clock):
        frames[0] += 1
        label.set_text(f"{name} {frames[0] % 10}")   # a change every frame: every tick is drawn and committed
        return True

    def dump():
        with open(frames_file, "w") as f:
            f.write(f"{frames[0]}\n")
        return True

    w.add_tick_callback(tick)
    GLib.timeout_add(1000, dump)
if "--slow-resize" in sys.argv:
    # an app that needs MS ms to draw at a new size (a browser laying its page out again): it sleeps before every
    # size but its first, so the buffer of the new size is committed MS late (sb-bed rotate.sh, 11-13: the screen's
    # turn waits for it)
    slow = int(sys.argv[sys.argv.index("--slow-resize") + 1]) / 1000
    seen = [None]

    def allocated(widget, alloc):
        size = (alloc.width, alloc.height)
        if seen[0] is not None and size != seen[0]:
            time.sleep(slow)
        seen[0] = size

    w.connect("size-allocate", allocated)
if "--clicks" in sys.argv:
    # what the app gets from the seat, one line each into FILE: "NAME button B X Y" (pointer buttons, X Y in the
    # window) and "NAME touch-cancel" (wl_touch.cancel), for linux/gesture/longpress (ts-scenarios/longpress.sh, 11-14)
    from gi.repository import Gdk  # noqa: E402
    clicks_file = sys.argv[sys.argv.index("--clicks") + 1]

    def note(text):
        with open(clicks_file, "a") as f:
            f.write(f"{name} {text}\n")

    last = [None]

    def pressed(widget, event):
        if event.get_source_device().get_source() == Gdk.InputSource.TOUCHSCREEN:
            return False
        # GTK 3 hands the window each press twice here, same button and time, where WAYLAND_DEBUG shows one
        # wl_pointer.button (ts-bed 11-14: KWin takes the seat's pointer away and gives it back, the app gets a new
        # wl_pointer each time): one line per button and time
        if last[0] != (event.button, event.time):
            last[0] = (event.button, event.time)
            note(f"button {event.button} {round(event.x)} {round(event.y)}")
        return False

    def touched(widget, event):
        if event.type == Gdk.EventType.TOUCH_CANCEL:
            note("touch-cancel")
        return False

    w.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.TOUCH_MASK)
    w.connect("button-press-event", pressed)
    w.connect("touch-event", touched)
if "--refuse-close" in sys.argv:
    w.connect("delete-event", lambda *a: True)
elif "--tray" in sys.argv:
    w.connect("delete-event", lambda *a: w.hide() or True)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, lambda: w.show_all() or True)
w.connect("destroy", Gtk.main_quit)
if "--delay" in sys.argv:
    GLib.timeout_add(int(sys.argv[sys.argv.index("--delay") + 1]), lambda: w.show_all() or False)
else:
    w.show_all()
Gtk.main()
