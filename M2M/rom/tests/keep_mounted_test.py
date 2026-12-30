#!/usr/bin/env python3
"""A drive that keeps its disk image during a reset of the core.

The complete firmware runs in the emulator (shell_emu.py) with two drives. A is
a drive whose "Unmount on reset" is off (unmount_on_reset_i of vdrives.vhd), B is
an ordinary one. The core resets itself, for example because the user has selected
"Reset" in its menu. Afterwards the menu still has to show the disk of A, and what
the machine has written to it has to arrive in the right file.

shell_emu.c plays vdrives.vhd here. The bench of the real one is
../../vhdl/tests/vdrives_keep_test.vhd.

done by sy2002 in 2026 and licensed under GPL v3
"""

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, START, Card, Core, Shell, User
from testbed import compare, report

SIZE = 40960                        # large enough to interrupt a write-back
MENU = [
    (" A:%s", DRIVE | START | 1),
    (" B:%s", DRIVE | 2),
    (" Close Menu", CLOSE),
]
A, B = b"a" * SIZE, b"b" * SIZE
MOUNTS = ["MOUNT DRIVE 0 SIZE %d TYPE 0" % SIZE, "MOUNT DRIVE 1 SIZE %d TYPE 0" % SIZE]


def written(content, byte):
    """The file after the machine has written its first block."""
    return bytes([byte]) * 512 + content[512:]


def card():
    fat = Fat32()
    fat.add_file("/a.d64", A)
    fat.add_file("/b.d64", B)
    return Card(fat)


def mounted():
    """The user has mounted both images, and the menu is open."""
    return User().do("keep", 1).press("HELP", "RETURN", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN")


def test():
    results = []
    with Shell(Core(MENU, drives=2)) as shell:
        def run(what, user, expected_events, files, lines):
            sd = card()
            trace = shell.run(user, sd)
            got = trace.of("MOUNT", "UNMOUNT", "SAVED", "LOST")
            results.append(compare(what, ["END", MOUNTS + expected_events, True, True, lines],
                                   [trace.end, got, sd.read("/a.d64") == files[0], sd.read("/b.d64") == files[1],
                                    trace.screens[-1].lines[:2]]))
            return trace

        kept, none = "=A:a.d64", " B:<Mount Drive>"
        run("a reset without unsaved data", mounted().do("reset", 50).wait(200).screen(), [], (A, B), [kept, none])
        run("a reset while the menu is closed", mounted().press("HELP").do("reset", 50).wait(200).press("HELP").screen(),
            [], (A, B), [kept, none])

        # Both drives have unsaved data. The one that is unmounted loses it.
        dirty = lambda: mounted().do("write", 0, 0x33).do("write", 1, 0x44)
        run("a reset before the write-back", dirty().wait(500).do("reset", 50).wait(9000).screen(),
            ["LOST DRIVE 1", "SAVED DRIVE 0"], (written(A, 0x33), B), [kept, none])

        # In the middle of the write-back of A, one time after the other: closing the menu takes a third of a second
        for ms in (1700, 1800, 1900, 2050):
            run("a reset %d ms after the write" % ms, dirty().press("HELP").wait(ms).do("reset", 50).wait(9000).press("HELP").screen(),
                ["LOST DRIVE 1", "SAVED DRIVE 0"], (written(A, 0x33), B), [kept, none])

        # The machine writes again after the reset
        run("a write after the reset", dirty().wait(2200).do("reset", 50).wait(100).do("write", 0, 0x55).wait(9000).screen(),
            ["LOST DRIVE 1", "SAVED DRIVE 0"], (written(A, 0x55), B), [kept, none])

        # While the menu shows that the drive is saving
        trace = run("the text while saving", dirty().wait(100).do("reset", 50).wait(100).screen().wait(9000).screen(),
                    ["LOST DRIVE 1", "SAVED DRIVE 0"], (written(A, 0x33), B), [kept, none])
        results.append(compare("the menu during the reset", ["=A:<Saving>", none], trace.screens[0].lines[:2]))

        # A mount during the reset
        sd = card()
        user = mounted().press("UP").do("reset", 3000).press("RETURN", "DOWN", "RETURN").wait(5000).screen()
        trace = shell.run(user, sd)
        results.append(compare("another image during the reset", [MOUNTS + [MOUNTS[0]], ["=A:b.d64", none]],
                               [trace.of("MOUNT", "UNMOUNT", "SAVED", "LOST"), trace.screens[0].lines[:2]]))
    return results


if __name__ == "__main__":
    report(test)
