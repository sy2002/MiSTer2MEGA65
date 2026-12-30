"""A folder and an image whose names have 255 characters: the names go through the stacks, and nothing is overwritten.

The file system of QNICE puts the name of a file or folder that it opens onto the stack twice. So these are the deepest
points of the main stack and of the stack of the file browser."""

from cards import Card

FOLDER = ("Folder " + "0123456789" * 25)[:255]
IMAGE = ("Image " + "0123456789" * 25)[:251] + ".img"

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
goto Folder
press RETURN
goto Image
press RETURN
screen mounted
press HELP
screen closed
press HELP
screen again
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/%s/%s" % (FOLDER, IMAGE), b"x" * 600)
    return sd


def check(run):
    stopped = run.fatal() and "fatal error of the Shell: " + run.fatal()
    run.expect((0, "mounted") in [(drive, event) for drive, event, _ in run.drives()], "the image is mounted")
    run.expect("Drive X:Image 0123" in run.screen("mounted"), "the menu shows the beginning of its name", stopped)
    run.expect(not run.screen("closed").shown and "Drive X:Image 0123" in run.screen("again"),
               "the menu closes and opens again", stopped)
