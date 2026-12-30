"""The keys F9 to F11 of the demo core work while the menu is closed: file browser, next disk, a switch with a message.

What the keys do is in CORE/m2m-rom/shortcut_keys.asm. A core with other keys needs another scenario."""

from cards import Card, pattern, settings_path
from results import menu_line

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press F11
screen message
# the message goes after one second, and the switch is saved after three (time runs 128 times faster)
wait_osm 0 200
wait_ms 40
screen saved
press F9
screen browser
goto Disk 1.img
press RETURN
screen mounted
press SHIFT+F9
screen next
wait_osm 0 200
press HELP
screen menu
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/Disk 1.img", pattern(1, 2048))
    sd.add_file("/m2m/Disk 2.img", pattern(2, 3072))
    sd.add_settings()
    return sd


def check(run):
    zoom = menu_line("HDMI: Zoom-in")
    run.expect("HDMI zoom-in: on" in run.screen("message"), "F11 shows the new state of the switch")
    run.expect(zoom in run.menu_bits("message") and run.csr("message")["keyboard"] == 1,
               "the bit of the switch is on, and the keyboard still belongs to the core")
    run.expect(not run.screen("saved").shown, "the message disappears")
    settings = card().read_file(run.blocks_after(), settings_path())
    run.expect(settings[zoom] == 1, "the switch is saved to the SD card without opening the menu")

    run.expect("Disk 1.img" in run.screen("browser"), "F9 opens the file browser of drive X")
    run.expect(not run.screen("mounted").shown, "the menu stays closed after the mount")
    mounts = [(drive, values["size"]) for drive, event, values in run.drives() if event == "mounted"]
    run.expect(mounts == [(0, 2048), (0, 3072)], "F9 mounts the selected image, and F10 the next one of the folder")
    run.expect("Drive X: Disk 2.img" in run.screen("next"), "F10 shows the name of the next image")
    run.expect("Drive X:Disk 2.img" in run.screen("menu").selected(), "the menu shows it, too")
