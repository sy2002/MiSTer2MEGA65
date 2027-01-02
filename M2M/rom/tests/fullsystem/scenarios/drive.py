"""An image is mounted, the core reads and writes blocks of it, and the data arrives on the card."""

from cards import Card, pattern

IMAGE = pattern(7, 10 * 512)

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
screen browser
goto Test.img
press RETURN
screen mounted
drive_read 0 3 1
# two blocks across the border of a 4k window
drive_write 0 7 2 100
ready 500
screen unsaved
press HELP
wait_saved 200
drive_read 0 7 2
screen saved
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/Another.img", pattern(50, 1024))
    sd.add_file("/m2m/Test.img", IMAGE)
    return sd


def check(run):
    run.expect("Test.img" in run.screen("browser"), "the file browser shows the image")
    run.expect("Drive X:Test.img" in run.screen("mounted").selected(), "the menu shows the name of the mounted image")

    events = [(event, values) for drive, event, values in run.drives() if drive == 0 and event != "unmounted"]
    run.expect(events[0] == ("mounted", {"size": len(IMAGE), "type": 0, "readonly": 0}),
               "the core sees a mount with the size of the file")
    reads = [values["data"] for event, values in events if event == "read"]
    run.expect(reads[0] == IMAGE[3 * 512:4 * 512], "the core reads block 3 as it is in the file")
    run.expect("Drive X:<Saving>" in run.screen("unsaved"), "the menu says that the drive has unsaved data")

    sd = card()
    after = run.blocks_after()
    changed = IMAGE[:7 * 512] + pattern(100, 1024) + IMAGE[9 * 512:]
    run.expect(sd.read_file(after, "/m2m/Test.img") == changed,
               "the file on the card has the two new blocks and is unchanged otherwise")
    before = run.blocks_before()
    differ = {number for number in after if after[number] != before.get(number, bytes(512))}
    run.expect(differ == set(sd.numbers("/m2m/Test.img")[7:9]), "no other block of the card has changed")
    run.expect(reads[1] == pattern(100, 1024), "the core reads back what it wrote")
