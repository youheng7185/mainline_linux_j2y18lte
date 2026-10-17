#!/usr/bin/python3
import gi
from pathlib import Path
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk
window = Gtk.Window(title='Touch keyboard verification')
window.set_default_size(700, 160)
window.move(200, 330)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
box.set_border_width(16)
box.pack_start(Gtk.Label(label='Type using Onboard above (pointer clicks only)'), False, False, 0)
entry = Gtk.Entry()
entry.set_placeholder_text('Onboard typing appears here')
entry.connect('changed', lambda item: Path('/home/user/keyboard-test-result.txt').write_text(item.get_text()))
box.pack_start(entry, True, True, 0)
window.add(box)
window.connect('destroy', Gtk.main_quit)
window.show_all()
entry.grab_focus()
Gtk.main()
