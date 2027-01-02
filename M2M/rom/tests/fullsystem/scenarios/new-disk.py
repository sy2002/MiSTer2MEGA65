"""The core writes to a disk while the Shell copies another image: the block arrives in the old file, not in the new one."""

from cards import Card, pattern

FIRST, SECOND = pattern(7, 10 * 512), pattern(90, 10 * 512)

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
goto First.img
press RETURN
press RETURN
goto Second.img
# the copy takes about 50 ms, and the drive hands in its block in the middle of it
keys RETURN
wait_uart 100 Second.img
keys NONE
wait_ms 15
drive_write 0 3 2 100
ready 500
screen mounted
press HELP
drive_read 0 3 1
drive_write 0 5 1 200
wait_saved 200
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/First.img", FIRST)
    sd.add_file("/m2m/Second.img", SECOND)
    return sd


def check(run):
    run.expect("Drive X:Second.img" in run.screen("mounted").selected(), "the menu shows the name of the second image")
    names = [event for drive, event, _ in run.drives() if drive == 0 and event in ("mounted", "wrote", "read")]
    run.expect(names == ["mounted", "wrote", "mounted", "read", "wrote"], "the core gets its answer before the second mount", str(names))
    reads = [values["data"] for drive, event, values in run.drives() if drive == 0 and event == "read"]
    run.expect(reads and reads[0] == SECOND[3 * 512:4 * 512], "the core reads block 3 of the second image")

    sd = card()
    after, before = run.blocks_after(), run.blocks_before()
    run.expect(sd.read_file(after, "/m2m/First.img") == FIRST[:3 * 512] + pattern(100, 1024) + FIRST[5 * 512:],
               "the two blocks are in the first file")
    run.expect(sd.read_file(after, "/m2m/Second.img") == SECOND[:5 * 512] + pattern(200, 512) + SECOND[6 * 512:],
               "the second file has only the block that the core wrote later")
    differ = {number for number in after if after[number] != before.get(number, bytes(512))}
    run.expect(differ == set(sd.numbers("/m2m/First.img")[3:5] + sd.numbers("/m2m/Second.img")[5:6]), "no other block of the card has changed")
