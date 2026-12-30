"""Closing the menu saves the settings to the SD card, and the next start finds them.

One of the settings has a warning window: nothing changes before the user has pressed its four keys."""

from cards import Card, settings_path
from results import menu_line

CHOICE = ["Item A.4", "720p 60 Hz 16:9", "Audio improvements"]

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
screen defaults
goto Item A.4
press RETURN
screen warning
press LEFT
press RIGHT
press UP
press DOWN
# the window stays for 0.3 seconds after the last key
wait_ms 5
ready 100
screen confirmed
goto HDMI:
press RETURN
goto 720p 60 Hz 16:9
press RETURN
press RUNSTOP
goto Audio improvements
press RETURN
screen chosen
press HELP
screen closed
""", """
sd int 1
reset
ready 100
screen start
press SPACE
press HELP
screen again
"""]


def card():
    sd = Card()
    sd.add_settings()
    return sd


def check(run):
    first, second = run.sessions
    sd = card()
    numbers = sd.numbers(settings_path())
    warning = first.screen("warning")
    run.expect("Do not show this warning again" in warning and first.menu_bits("warning") == first.menu_bits("defaults"),
               "a window warns before Item A.4 is selected, and nothing has changed")
    run.expect("Item A.4" in first.screen("confirmed").selected(), "after the four keys the menu shows Item A.4")
    run.expect(first.writes() and all(number in numbers for number, _ in first.writes()),
               "the firmware writes the file with the settings, and nothing else on the card")
    data = sd.read_file(first.blocks_after(), settings_path())
    chosen = first.menu_bits("chosen")
    run.expect(all(menu_line(text) in chosen for text in CHOICE), "the three settings are selected")
    run.expect({line for line, byte in enumerate(data[:512]) if byte == 1} >= {menu_line(text) for text in CHOICE},
               "the file has a 1 at the numbers of the three menu lines")
    run.expect(second.menu_bits("start") == chosen,
               "after the next start the core gets the same menu bits before the menu opens")
    again = second.screen("again")
    run.expect(set(again.selected()) >= {"Item A.4", "Audio improvements"} and "HDMI: 720p 60 Hz 16:9" in again,
               "the menu shows the saved settings")
    run.expect(not second.writes(), "nothing is written when nothing has changed")
