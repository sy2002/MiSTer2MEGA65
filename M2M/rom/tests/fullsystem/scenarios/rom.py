"""A ROM is loaded from the SD card, the menu shows its name, and Space unloads it.

The device of the ROM is a memory here that finds every file good. The real one, demo_rom.vhd, and what it says
to a wrong file is tested in CORE/vhdl/tests/demo_rom."""

from cards import Card, pattern
from results import menu_line

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
screen opened
goto ROM:
press RETURN
screen browser
goto ball.rom
press RETURN
screen loaded
press SPACE
screen unloaded
press RETURN
goto other.rom
press RETURN
screen again
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/ball.rom", pattern(3, 204))
    sd.add_file("/m2m/other.rom", pattern(9, 204))
    return sd


def check(run):
    rom = menu_line("ROM: %s")
    run.expect("ROM: <Load>" in run.screen("opened"), "nothing is loaded at the start")
    run.expect("ball.rom" in run.screen("browser"), "the file browser shows the file")
    run.expect("ROM: ball.rom" in run.screen("loaded").selected(), "the menu shows the name of the ROM and its mark")
    run.expect(run.menu_bits("loaded") - run.menu_bits("opened") == {rom}, "the core gets the bit of the line")
    run.expect("ROM: <Load>" in run.screen("unloaded") and run.menu_bits("unloaded") == run.menu_bits("opened"),
               "Space takes the ROM out")
    run.expect("ROM: other.rom" in run.screen("again").selected(), "another file can be loaded")
