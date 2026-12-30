"""With "Remember Drive X" the image of drive X comes back at the next start, and the core can read it."""

from cards import Card, pattern, settings_path
from results import menu_line

PATH = "/m2m/Games/First.img"
IMAGE = pattern(3, 1536)

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Remember Drive X
press RETURN
goto UP Drive X:
press RETURN
goto Games
press RETURN
goto First.img
press RETURN
screen mounted
press HELP
screen closed
""", """
sd int 1
reset
ready 100
screen welcome
press SPACE
ready 200
drive_read 0 1 1
press HELP
screen again
"""]


def card():
    sd = Card()
    sd.add_file(PATH, IMAGE)
    sd.add_settings()
    return sd


def check(run):
    first, second = run.sessions
    settings = card().read_file(first.blocks_after(), settings_path())
    run.expect("Drive X:First.img" in first.screen("mounted").selected(), "the user mounts the image")
    run.expect(settings[menu_line("Remember Drive X")] == 1 and PATH.encode() + b"\0" in settings,
               "the file with the settings has the switch and the path of the image")

    mounts = [(drive, values["size"]) for drive, event, values in second.drives() if event == "mounted"]
    run.expect(mounts == [(0, len(IMAGE))], "the next start mounts it", str(mounts))
    run.expect(all(when > second.when("welcome") for when in second.times("drives.log", "drive 0 mounted")),
               "it comes after the welcome screen, when the core has left its reset")
    reads = [values["data"] for _, event, values in second.drives() if event == "read"]
    run.expect(reads == [IMAGE[512:1024]], "the core reads a block of it")
    run.expect("Drive X:First.img" in second.screen("again").selected(), "the menu shows its name")
    run.expect(not second.writes(), "the start writes nothing to the card")
