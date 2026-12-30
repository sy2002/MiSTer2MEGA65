"""The file browser shows folders and long names in order, scrolls, changes folders, and Run/Stop leaves it."""

from cards import Card

LONG = "A game with a name that is far too long for one line of the file browser on this screen"
LONG_FOLDER = "Folder with a very long name that does not fit on the screen either"
MANY = ["Disk %02d.img" % number for number in range(1, 46)]

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
screen start
goto Folder with
press RETURN
screen long_folder
goto <..>
press RETURN
goto Many
press RETURN
screen many
press DOWN 2
press RIGHT
screen next_page
press RIGHT
press RIGHT
screen last_page
press LEFT
press LEFT
press LEFT
screen first_page
press RUNSTOP
screen left
goto Drive X:
press RETURN
screen again
press RUNSTOP
press HELP
"""]


def card():
    sd = Card()
    sd.add_file("/not in the start folder.img", b"x")
    for name in ("zebra.img", LONG + ".img", "Middle.img"):
        sd.add_file("/m2m/" + name, b"x")
    sd.add_file("/m2m/%s/inside.img" % LONG_FOLDER, b"x")
    for name in reversed(MANY):             # the card has them in the wrong order
        sd.add_file("/m2m/Many/" + name, b"x")
    return sd


def entries(screen):
    return [row.strip() for row in screen.rows if row.strip()]


def check(run):
    start = entries(run.screen("start"))
    run.expect(run.screen("start").cursor == "<..>", "the browser starts in DIR_START, the cursor on the way up")
    run.expect(len(start) == 6 and start[1].startswith("<" + LONG_FOLDER[:20]) and start[2] == "<Many>",
               "the folders come first, each with < and >")
    run.expect(start[3].startswith(LONG[:20]) and start[4:] == ["Middle.img", "zebra.img"],
               "then the files in alphabetical order")
    run.expect(entries(run.screen("long_folder")) == ["<..>", "inside.img"], "Return opens the folder with the long name")

    lines = len(run.screen("many").rows)
    everything = ["<..>"] + MANY
    run.expect(entries(run.screen("many")) == everything[:lines], "a folder with 45 files shows its first page in order")
    run.expect(entries(run.screen("next_page")) == everything[-lines:], "cursor right shows the next page")
    run.expect(run.screen("last_page").cursor == MANY[-1], "cursor right on the last page goes to the last file")
    run.expect(entries(run.screen("first_page")) == everything[:lines] and run.screen("first_page").cursor == "<..>",
               "cursor left goes back to the start")
    left = run.screen("left")
    run.expect("Drive X:<Mount Drive>" in left and "Drive X:<Mount Drive>" not in left.selected(),
               "Run/Stop leads back to the menu, and no drive is mounted")
    run.expect(entries(run.screen("again")) == everything[:lines], "the browser opens again where the user left it")
    run.expect("mounted" not in [event for _, event, _ in run.drives()] and not run.writes(),
               "the core saw no mount, and nothing was written")
