#!/usr/bin/env python3
"""Another disk image is mounted only when the drive has saved the old one.

The complete firmware runs in the emulator (shell_emu.py) with two drives. The
machine goes on while the user looks for the next disk image, and it may write to
the disk that is still mounted. This data is in the buffer that the new image
overwrites, so HANDLE_MOUNTING (../shell.asm) waits, with a window that the user
can leave. The same for "Next disk", and for the remembered files at the start.

It may also write while the Shell copies the new image. Then the block arrives in
the old file, because it belongs to the old disk (SAVE_OLD_DISK).

done by sy2002 in 2026 and licensed under GPL v3
"""

from mkfat32 import Fat32
from remember_test import CALLBACKS as REMEMBER, CODE
from shell_emu import CLOSE, DRIVE, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report
from warnings_test import window

SIZE = 40960                        # large enough to be in the middle of a write-back
MENU = [
    (" A:%s", DRIVE | START | 1),
    (" B:%s", DRIVE | 2),
    (" Close Menu", CLOSE),
]
# F9: the next disk of drive A
CALLBACKS = {
    "SC_KEY": """ SYSCALL(enter, 1)
                MOVE    VD_NEXT_DISK, R8
                XOR     R9, R9
                RSUB    SC$SESSION, 1           ; R8: result
                SYSCALL(puthex, 1)
                SYSCALL(leave, 1)
                AND     0xFFFB, SR
                RET""",
}
FILES = {"/a.d64": b"a" * SIZE, "/b.d64": b"b" * SIZE, "/c.d64": b"c" * SIZE}
WAITING = window("WRN_WAIT_MOUNT", ask=False)
MOUNT_A, MOUNT_B = ("MOUNT DRIVE %d SIZE %d TYPE 0" % (drive, SIZE) for drive in (0, 1))


def card():
    fat = Fat32()
    for name, content in FILES.items():
        fat.add_file(name, content)
    return Card(fat)


def files(sd):
    """The first byte of each block of the three files, for example {"a.d64": "3aaa..."}"""
    found = {}
    for name, content in FILES.items():
        data, blocks = sd.read(name), []
        for i in range(0, SIZE, 512):
            block = data[i:i + 512]
            blocks.append(chr(block[0]) if block == block[:1] * 512 else "?")
        found[name[1:]] = "".join(blocks)
    return found


def expected(**written):
    """All files as they were, but one has new blocks: a="1" is the first one, a={7: "1"} is block 7."""
    found = {}
    for name in FILES:
        blocks = [name[1]] * (SIZE // 512)
        new = written.get(name[1], {})
        for number, sign in (new if isinstance(new, dict) else {0: new}).items():
            blocks[number] = sign
        found[name[1:]] = "".join(blocks)
    return found


EVENTS = "SAVED", "LOST", "MOUNT", "UNMOUNT"


def test():
    results = []
    with Shell(Core(MENU, drives=2, callbacks=CALLBACKS)) as shell:
        def run(what, user, *wanted, size=(45, 36)):
            """wanted: events, content of the card, and what else the caller compares."""
            sd = card()
            trace = shell.run(user, sd, size=size)
            events, content = wanted[0], wanted[1]
            results.append(compare(what, ["END", events, content], [trace.end, trace.of(*EVENTS), files(sd)]))
            return trace

        one = ord("1")
        mounted = lambda: User().press("HELP", "RETURN", "RETURN")              # A has a.d64
        browsing = lambda: mounted().press("RETURN", "DOWN")                    # the cursor is on b.d64

        # The machine writes while the browser is open, and the user picks at once
        user = browsing().do("write", 0, one).press("RETURN").screen().wait(9000).screen()
        trace = run("a write before the user picks a file", user, [MOUNT_A, "SAVED DRIVE 0", MOUNT_A], expected(a="1"))
        results.append(compare("the window, then the menu", [WAITING, "=A:b.d64"], [trace.screens[0].full, trace.screens[1].lines[0]]))

        # The write-back is running when the user picks a file
        for ms in (2100, 2400, 2800):
            user = browsing().do("write", 0, one).wait(ms).press("RETURN").screen().wait(9000).screen()
            trace = run("%d ms after the write" % ms, user, [MOUNT_A, "SAVED DRIVE 0", MOUNT_A], expected(a="1"))
            results.append(compare("the menu", "=A:b.d64", trace.screens[1].lines[0]))

        # In the last moment: too late for the HANDLE_IO of the file browser
        user = browsing().do("late write", 0, one).press("RETURN").screen().wait(9000)
        trace = run("a write in the last moment", user, [MOUNT_A, "SAVED DRIVE 0", MOUNT_A], expected(a="1"))
        results.append(compare("the window", WAITING, trace.screens[0].full))

        # The Shell has served the drives for the last time, and now it asks: a block that still waits is unsaved data, too
        user = browsing().at(shell.labels["VD_DIRTY"], "write", 0, one).press("RETURN").screen().wait(9000)
        trace = run("a write right before the question", user, [MOUNT_A, "SAVED DRIVE 0", MOUNT_A], expected(a="1"))
        results.append(compare("the window", WAITING, trace.screens[0].full))

        # The user does not want to wait: the old disk stays, and it is saved
        for key in ("SPACE", "RUNSTOP", "RETURN"):
            user = browsing().do("write", 0, one).press("RETURN", key).screen().wait(9000).screen()
            trace = run(key + " leaves the window", user, [MOUNT_A, "SAVED DRIVE 0"], expected(a="1"))
            results.append(compare("the menu", ["=A:<Saving>", "=A:a.d64"], [screen.lines[0] for screen in trace.screens]))

        # The other drive is no reason to wait
        user = mounted().press("DOWN", "RETURN", "DOWN", "RETURN")              # B has b.d64
        user.press("UP", "RETURN").do("write", 1, one).press("DOWN", "DOWN", "RETURN").screen().wait(9000).screen()
        trace = run("unsaved data of the other drive", user, [MOUNT_A, MOUNT_B, MOUNT_A, "SAVED DRIVE 1"], expected(b="1"))
        results.append(compare("the menu", [["=A:c.d64", "=B:<Saving>"], ["=A:c.d64", "=B:b.d64"]],
                               [screen.lines[:2] for screen in trace.screens]))

        # "Next disk" does not wait: it says that the drive is saving
        for name, command in (("", "write"), (" in the last moment", "late write")):
            user = mounted().press("HELP").do(command, 0, one).press("F9").wait(9000).press("F9").wait(1000)
            trace = run("next disk after a write" + name, user, [MOUNT_A, "SAVED DRIVE 0", MOUNT_A], expected(a="1"))
            results.append(compare("its answers: saving, mounted", True, "0003" in trace.console and "0000" in trace.console))

        while_copying(shell, run, results)
    results += restore()
    return results


def while_copying(shell, run, results):
    """The machine writes while the Shell copies the new image."""
    one, saved = ord("1"), "SAVED DRIVE 0"
    mounted = lambda: User().press("HELP", "RETURN", "RETURN")                  # A has a.d64
    change = lambda: mounted().press("RETURN", "DOWN")                          # the cursor is on b.d64
    at = lambda user, label, command, *numbers: user.at(shell.labels[label], command, *numbers)

    # Before the file is opened, at the first and at the last byte, and right before the drive hears of the new image
    for label, when in (("LOAD_IMAGE", "before the copy"), ("_LI_FREAD_S", "at its beginning"), ("_LI_FREAD_EOF", "at its end"),
                        ("VD_STROBE_IM", "right before the mount")):
        user = at(change(), label, "write", 0, one, 3).press("RETURN").wait(9000).screen()
        order = [MOUNT_A, MOUNT_A, saved] if label == "VD_STROBE_IM" else [MOUNT_A, saved, MOUNT_A]
        trace = run("a write during the copy, " + when, user, order, expected(a={3: "1"}))
        results.append(compare("the menu", "=A:b.d64", trace.screens[0].lines[0]))

    # Several blocks, one after the other: the first and the last one of the disk, and three that are not on it
    commands = "write 0 31 0; next 0 32 4F; next 0 33 50; next 0 34 FFFF; next 0 35 1FFFF; next 0 36 11"
    run("many blocks", at(change(), "_LI_FREAD_S", commands).press("RETURN").wait(9000), [MOUNT_A] + [saved] * 6 + [MOUNT_A],
        expected(a={0: "1", 79: "2", 17: "6"}))

    # The machine goes on with the new disk
    user = at(change(), "_LI_FREAD_S", "write", 0, one, 3).press("RETURN").wait(9000).do("write", 0, ord("2"), 5).wait(9000)
    run("then a write to the new disk", user, [MOUNT_A, saved, MOUNT_A, saved], expected(a={3: "1"}, b={5: "2"}))

    # A drive that keeps its disk in a reset: the machine is reset right when the Shell asks for the place of the block. The block is
    # lost with the machine, but it must not go to the beginning of the disk
    user = at(change().do("keep", 1), "_LI_FREAD_S", "write 0 31 3; at %X reset 32" % shell.labels["_SOD_WRITE"])
    run("a reset when the block is on its way", user.press("RETURN").wait(9000), [MOUNT_A, "LOST DRIVE 0", MOUNT_A], expected())

    # The user picks the file again that is mounted: the block is in the drive, and it stays there when the machine writes again
    user = at(mounted().press("RETURN"), "_LI_FREAD_S", "write", 0, one, 3).press("RETURN").wait(9000).do("write", 0, ord("2"), 5).wait(9000)
    run("the same file once more", user, [MOUNT_A, MOUNT_A, saved, saved], expected(a={3: "1", 5: "2"}))

    # The same with "Next disk"
    user = at(mounted().press("HELP"), "_LI_FREAD_S", "write", 0, one, 3).press("F9").wait(9000)
    run("a write while the next disk is copied", user, [MOUNT_A, saved, MOUNT_A], expected(a={3: "1"}))


def restore():
    """Two remembered disks. The one of drive A is mounted, the one of B is gone,
    and while the window about it is open, the machine writes to A."""
    results = []
    menu = MENU[:2] + [(" Keep A", SINGLE | 4, "KEEP_A"), (" Keep B", SINGLE | 5, "KEEP_B"), (" Keep ROM", SINGLE | 6, "KEEP_ROM")] + MENU[2:]
    code = CODE.replace("OSM_KEEP_A, 3", "OSM_KEEP_A, 1").replace("OSM_KEEP_B, 1", "OSM_KEEP_B, 3")
    callbacks = {name: REMEMBER[name] for name in ("OSM_SEL_POST",)}
    with Shell(Core(menu, drives=2, callbacks=callbacks, code=code, settings={"RMB_FILES": 2})) as shell:
        fat = Fat32()
        for name, content in FILES.items():
            fat.add_file(name, content)
        record = lambda path: path.encode() + bytes(256 - len(path))
        fat.add_file("/settings", bytes([0, 0, 1, 1, 0, 0]) + record("/a.d64") + record("/gone.d64"))
        sd = Card(fat)
        user = User().screen().do("write", 0, ord("1")).press("DOWN", "RETURN").press("DOWN", "RETURN").wait(9000)
        trace = shell.run(user.press("HELP").screen(), sd, size=(45, 36))
        results.append(compare("a write during the restore",
                               ["END", [MOUNT_A, MOUNT_B, "SAVED DRIVE 0"], expected(a="1"), True, ["=A:a.d64", "=B:b.d64"]],
                               [trace.end, trace.of(*EVENTS), files(sd), " The file was not found." in trace.screens[0],
                                trace.screens[1].lines[:2]]))
    return results


if __name__ == "__main__":
    report(test)
