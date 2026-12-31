"""After the user has inserted another SD card, the settings are not written to it, and the file browser reads it."""

from cards import Card, settings_path
from results import menu_line

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
screen first_card
press RUNSTOP
sd ext 1
goto White ball
press RETURN
press HELP
screen closed
press HELP
goto Drive X:
press RETURN
screen other_card
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/First card.img", b"x" * 100)
    sd.add_settings()
    return sd


def back_card():
    sd = Card()
    sd.add_file("/m2m/Other card.img", b"y" * 100)
    sd.add_settings()
    return sd


def check(run):
    run.expect(settings_path() in run.serial, "the Shell finds the file with the settings at the start")
    run.expect("First card.img" in run.screen("first_card"), "the file browser shows the files of the first card")
    run.expect(menu_line("White ball") in run.menu_bits("closed") and not run.screen("closed").shown,
               "a setting has changed when the menu closes")
    run.expect("Remember settings: OFF  Reason: SD card changed." in run.serial, "the Shell stops to remember the settings")
    run.expect(not run.writes() and not run.writes(back=True), "nothing is written to either card")
    run.expect("SD card has been changed" in run.serial, "the Shell notices the other card before the browser opens again")
    other = run.screen("other_card")
    run.expect("Other card.img" in other and "First card.img" not in other, "the file browser shows the files of the other card")
