#!/usr/bin/env python3
"""Loading a cartridge or ROM waits until the drives have saved their data.

The complete firmware runs in the emulator (shell_emu.py) with a core that resets
its machine when it gets a file (PREP_LOAD_IMAGE). The reset takes away the data that a drive has not
saved yet: shell_emu.c reports this as LOST. HANDLE_MOUNTING (../shell.asm) has to
wait before that, with a window that the user can leave. The drive also hands in a
block right before the Shell looks at it, and when the window closes.

Space takes the disk out of a drive. Then the core switches the drive off, so
this has to wait for a block as well.

At the end come a few sessions of sd_guard_test.py, for the same core.

done by sy2002 in 2026 and licensed under GPL v3
"""

import sd_guard_test
from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, ROM, ROM_DEVICES, START, Card, Core, Shell, User
from testbed import compare, report
from warnings_test import window

MENU = [
    (" Drive:%s", DRIVE | START | 1),
    (" ROM:%s", ROM | 2),
    (" Close Menu", CLOSE),
]
CALLBACKS = {
    # reset the machine when it gets a ROM
    "PREP_LOAD_IMAGE": """ INCRB
                CMP     CTX_LOAD_ROM, R9
                RBRA    TB_PLI_RET, !Z
                MOVE    M2M$CSR, R0
                OR      M2M$CSR_RESET, @R0
                MOVE    64, R1
TB_PLI_1        SUB     1, R1
                RBRA    TB_PLI_1, !Z
                AND     M2M$CSR_UN_RESET, @R0
TB_PLI_RET      XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    "SC_KEY": """ MOVE    R8, @--SP                       ; every key selects the ROM
                MOVE    2, R8
                RSUB    SC$PRESS, 1
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET""",
}
WAITING = window("WRN_WAIT_LOAD", ask=False)
RESETS = "SAVED", "LOST", "ROM", "RESET", "MOUNT"


def card(first="disk.d64"):
    fat = Fat32()
    fat.add_file("/" + first, b"1" * 2048)
    fat.add_file("/game.rom", b"2" * 1024)
    return Card(fat)


def mounted():
    """The user has mounted disk.d64, and the cursor is on the line of the ROM."""
    return User().press("HELP", "RETURN", "RETURN", "DOWN")


def browse(user):
    """Open the browser for the ROM and select game.rom."""
    return user.press("RETURN", "DOWN", "RETURN")


def test():
    results = []
    with Shell(Core(MENU, drives=1, roms=1, callbacks=CALLBACKS)) as shell:
        run = lambda user, *cards: shell.run(user, *cards, roms=[ROM_DEVICES], size=(45, 36))
        loaded = ["RESET", "ROM 0120 LOADING", "ROM 0120 LOADED"]
        mount = ["MOUNT DRIVE 0 SIZE 2048 TYPE 0"]

        # Nothing to save: the load starts at once
        trace = run(browse(mounted()).screen(), card())
        results.append(compare("without unsaved data", [mount + loaded, [" Drive:<Mount Drive>", "=ROM:game.rom"]],
                               [trace.of(*RESETS), trace.screens[0].lines[:2]]))

        # Unsaved data: the window, then the file, then the load and the reset
        disk = card()
        trace = run(browse(mounted().do("write", 0, 0x33)).screen().wait(1000).screen().wait(4000).screen(), disk)
        results += [
            compare("the window", [WAITING, WAITING], [screen.full for screen in trace.screens[:2]]),
            compare("first save, then reset and load", mount + ["SAVED DRIVE 0"] + loaded, trace.of(*RESETS)),
            compare("the menu afterwards", [" Drive:<Mount Drive>", "=ROM:game.rom"], trace.screens[2].lines[:2]),
            compare("the data is on the card", b"\x33" * 512 + b"1" * 1536, disk.read("/disk.d64")),
        ]

        # The user does not want to wait: no load, and the drive saves all the same
        for key in ("SPACE", "RUNSTOP", "RETURN"):
            disk = card()
            trace = run(browse(mounted().do("write", 0, 0x44)).press(key).screen().wait(4000).screen(), disk)
            results.append(compare("%s leaves the window" % key,
                                   [mount + ["SAVED DRIVE 0"], ["=Drive:<Saving>", " ROM:<Load>"], "ROM:<Load>", True],
                                   [trace.of("SAVED", "LOST", "ROM", "MOUNT"), trace.screens[0].lines[:2], trace.screens[0].selected,
                                    disk.read("/disk.d64")[:512] == b"\x44" * 512]))

        # The drive hands in a block after the file browser has looked the last time
        disk = card()
        user = mounted().press("RETURN", "DOWN").do("late write", 0, 0x55).press("RETURN").screen().wait(4000)
        trace = run(user, disk)
        results.append(compare("a write in the last moment", [WAITING, mount + ["SAVED DRIVE 0"] + loaded],
                               [trace.screens[0].full, trace.of(*RESETS)]))

        # Nothing is left to save, and right then the drive hands in a block. HANDLE_IO has just been called
        disk = card()
        user = mounted().press("RETURN", "DOWN").at(shell.labels["VD_ANY_DIRTY"], "write", 0, 0x77).press("RETURN").screen()
        trace = run(user.wait(4000), disk)
        results.append(compare("a block right before the question", [WAITING, mount + ["SAVED DRIVE 0"] + loaded, True],
                               [trace.screens[0].full, trace.of(*RESETS), disk.read("/disk.d64")[:512] == b"\x77" * 512]))

        # A block when the window closes: the next window is drawn before the load begins
        disk = card()
        user = browse(mounted().do("write", 0, 0x33)).at(shell.labels["_WARNW_DONE"], "write", 0, 0x88).wait(8000)
        trace = run(user.screen(), disk)
        results.append(compare("a block while the window closes",
                               [mount + ["SAVED DRIVE 0"] * 2 + loaded, "=ROM:game.rom", True],
                               [trace.of(*RESETS), trace.screens[0].lines[1], disk.read("/disk.d64")[:512] == b"\x88" * 512]))

        # Space on the line of the drive, after the menu has served it the last time
        disk = card()
        user = User().press("HELP", "RETURN", "RETURN").do("late write", 0, 0x99).press("SPACE").screen().wait(4000)
        trace = run(user.press("SPACE").screen(), disk)
        results.append(compare("Space does not take out a disk while a block waits",
                               [["=Drive:<Saving>", " Drive:<Mount Drive>"], mount + ["SAVED DRIVE 0", "UNMOUNT DRIVE 0 SIZE 0 TYPE 0"], True],
                               [[screen.lines[0] for screen in trace.screens], trace.of("UNMOUNT", *RESETS),
                                disk.read("/disk.d64")[:512] == b"\x99" * 512]))

        # A new SD card in the last moment: the selected file belongs to the old one
        user = mounted().press("RETURN", "DOWN").do("late card", 1).press("RETURN").screen().press("DOWN", "RETURN").screen()
        trace = run(user, card(), card("another.d64"))
        results.append(compare("a new SD card in the last moment", [["another.d64", "game.rom"], mount + loaded, "=ROM:game.rom"],
                               [trace.screens[0].lines[:2], trace.of(*RESETS), trace.screens[1].lines[1]]))

        # A keyboard shortcut: the menu stays closed
        disk = card()
        user = browse_with_key(User().press("HELP", "RETURN", "RETURN", "HELP").do("write", 0, 0x66)).screen()
        trace = run(user.press("SPACE").screen(), disk)
        results.append(compare("a shortcut", [WAITING, None, []], [trace.screens[0].full, trace.screens[1], trace.of("ROM", "LOST")]))

        guard = sd_guard_test.Test(shell)
        sd_guard_test.quick(guard, " Drive:a.d64")
    return results + guard.results


def browse_with_key(user):
    return user.press("F9", "DOWN", "RETURN")


if __name__ == "__main__":
    report(test)
