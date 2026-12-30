"""A virtual drive saves its data VD_ANTI_THRASHING_DELAY milliseconds after the last write, as config.vhd says."""

import sim
from cards import Card

# In milliseconds. The time is compressed and the work of the firmware is not: what it does between the last write and the
# first block on the card counts as about 700 ms here, so the check expects the block 400 to 1000 ms after the delay. The
# delay is far away from the 2000 ms that vdrives.vhd starts with, and longer than this work, to tell it from no delay.
DELAY = 4000

PATCHES = {"CORE/vhdl/config.vhd": [(r"(constant VD_ANTI_THRASHING_DELAY\s*:\s*natural\s*:=\s*)\d+;", r"\g<1>%d;" % DELAY)]}

SESSIONS = ["""
sd int 1
reset
ready 100
press SPACE
press HELP
goto Drive X:
press RETURN
goto Test.img
press RETURN
press HELP
drive_write 0 0 1 1
wait_saved 100
"""]

KNOWN_DEFECT = """
The Shell writes the delay into its register of vdrives.vhd at the start (VD_INIT in vdrives.asm), while the core is
still in reset. This reset holds the register at 2000, so the setting of config.vhd has no effect."""
FAILS = {"the drive starts to save after the time in config.vhd": r"began after about 2[4-9]\d\d ms$"}


def card():
    sd = Card()
    sd.add_file("/m2m/Test.img", b"x" * 512)
    return sd


def check(run):
    # the delay begins when the Shell has taken the block; "unsaved data" begins earlier, when the drive hands it in
    written = run.times("drives.log", "drive 0 wrote")[0]
    saved = [when for when in run.times("sd.log", "write") if when > written][0]
    waited = (saved - written) / 1000 * sim.SPEEDUP
    run.expect(DELAY + 400 <= waited < DELAY + 1000, "the drive starts to save after the time in config.vhd",
               "%d ms, and the save began after about %d ms" % (DELAY, waited))
