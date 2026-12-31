"""Space unmounts a drive, a reset of the core unmounts all of them, and the menu follows while it is open."""

from cards import Card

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
goto Drive Y:
press RETURN
goto Second.img
press RETURN
goto UP Drive X:
screen mounted
press SPACE
screen space
reset_core
ready 100
screen after_reset
press HELP
"""]


def card():
    sd = Card()
    sd.add_file("/m2m/First.img", b"1" * 1000)
    sd.add_file("/m2m/Second.img", b"2" * 1000)
    return sd


def check(run):
    mounted, space, after = run.screen("mounted"), run.screen("space"), run.screen("after_reset")
    drives = [line for line in mounted.selected() if line.startswith("Drive ")]
    run.expect(drives == ["Drive X:First.img", "Drive Y:Second.img"], "two images are mounted")

    def unmounted(drive, start, end):
        """The core saw that this drive became empty between two screens."""
        return any(run.when(start) < when < run.when(end) for when in run.times("drives.log", "drive %d unmounted" % drive))
    run.expect(unmounted(0, "mounted", "space") and not unmounted(1, "mounted", "space"),
               "Space tells the core that drive X is empty, and only this one")
    run.expect("Drive X:<Mount Drive>" in space and "Drive Y:Second.img" in space.selected(), "the menu shows it at once")
    run.expect(unmounted(1, "space", "after_reset"), "the reset tells the core that drive Y is empty")
    empty = {"Drive X:<Mount Drive>", "Drive Y:<Mount Drive>"}
    run.expect(all(line in after for line in empty) and not empty & set(after.selected()),
               "after the reset of the core the open menu shows two empty drives")
