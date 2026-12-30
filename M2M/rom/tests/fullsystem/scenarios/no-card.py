"""Without an SD card the Shell says so, and after the user has inserted one, Return goes on."""

from cards import Card

SESSIONS = ["""
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
screen no_card
sd ext 1
press RETURN
screen browser
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/Test.img", b"x" * 1000)
    return sd


def check(run):
    run.expect("Cannot mount SD card" in run.screen("no_card") and "Press Return to retry" in run.screen("no_card"),
               "the error message tells the user what to do")
    run.expect("Test.img" in run.screen("browser"), "with a card in the slot at the back, Return opens the file browser")
