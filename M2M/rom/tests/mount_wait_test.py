#!/usr/bin/env python3
"""Another disk image is mounted only when the drive has saved the old one.

The complete firmware runs in the emulator (shell_emu.py) with two drives. The
machine goes on while the user looks for the next disk image, and it may write to
the disk that is still mounted. This data is in the buffer that the new image
overwrites, so HANDLE_MOUNTING (../shell.asm) waits, with a window that the user
can leave. The same for "Next disk", and for the remembered files at the start.

It may also write while the Shell copies the new image. Then the block arrives in
the old file, because it belongs to the old disk (SAVE_OLD_DISK).

And the core may look at the new image before it is mounted. When the SD card spoils
what it sees, a good file is not refused, and after an error the drive keeps its old
disk with everything that belongs to it (asked).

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
# A core that knows its disk images: the bytes 1 and 1100 are "D". The second one is in the second cluster, so its place is read from the FAT
HEADER = """ SYSCALL(enter, 1)
                SYSCALL(f32_fread, 1)
                SYSCALL(f32_fread, 1)
                CMP     'D', R9
                RBRA    TB_HEAD_BAD, !Z
                MOVE    1100, R9
                XOR     R10, R10
                SYSCALL(f32_fseek, 1)
                CMP     0, R9
                RBRA    TB_HEAD_BAD, !Z
                SYSCALL(f32_fread, 1)
                CMP     0, R10
                RBRA    TB_HEAD_BAD, !Z
                CMP     'D', R9
                RBRA    TB_HEAD_BAD, !Z
                XOR     R9, R9                  ; back to the first byte
                XOR     R10, R10
                SYSCALL(f32_fseek, 1)
                SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET
TB_HEAD_BAD     SYSCALL(leave, 1)
                MOVE    1, R8
                XOR     R9, R9
                RET"""
FILES = {"/a.d64": b"a" * SIZE, "/b.d64": b"b" * SIZE, "/c.d64": b"c" * SIZE}
WAITING = window("WRN_WAIT_MOUNT", ask=False)
MOUNT_A, MOUNT_B = ("MOUNT DRIVE %d SIZE %d TYPE 0" % (drive, SIZE) for drive in (0, 1))


def card(filler=0):
    """filler: KB in front of the disk images."""
    fat = Fat32()
    if filler:
        fat.add_file("/filler", b"f" * filler * 1024)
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


EVENTS = "SAVED", "DROPPED", "LOST", "MOUNT", "UNMOUNT"


def test():
    results = []
    with Shell(Core(MENU, drives=2, callbacks=CALLBACKS)) as shell:
        def run(what, user, *wanted, size=(45, 36), filler=0):
            """wanted: events, content of the card, and what else the caller compares."""
            sd = card(filler)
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
    return results + asked() + restore()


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

    # The slot changes for a moment while the block goes to its place in the old file, and the way there is read from the FAT. With the
    # filler, each entry of this sector of the FAT reads as "end of the file" then: the block must not count as one behind the end
    for label, command in ("_F32_RFDH_INCC3", "hit 3"), ("_F32_RFDH_INCC4", "bounce 3"):
        user = at(change(), "_LI_FREAD_S", "write 0 31 4F; at %X at %X %s" % (shell.labels["_SOD_WRITE"], shell.labels[label], command))
        run("a reset when the block is on its way to the old file, %s at %s" % (command, label), user.press("RETURN").wait(9000), [MOUNT_A, saved, MOUNT_A],
            expected(a={79: "1"}), filler=126)

    # A disk that the machine fills: 300 blocks without a break, more than SOD_ROUNDS. All of them arrive, and the other drive keeps its disk
    user = mounted().press("DOWN", "RETURN", "DOWN", "RETURN", "UP", "RETURN", "DOWN", "DOWN")      # A has a.d64, B has b.d64
    user = at(user.do("write", 1, ord("2")), "_LI_FREAD_S", "row 0 30 50 12C").press("RETURN").wait(9000).screen()
    trace = run("300 blocks without a break", user, [MOUNT_A, MOUNT_B] + [saved] * 300 + [MOUNT_A, "SAVED DRIVE 1"],
                expected(a={i: "3" if i < 60 else "2" for i in range(80)}, b="2"))
    results.append(compare("the menu", ["=A:c.d64", "=B:b.d64"], trace.screens[0].lines[:2]))

    # A drive that does not take back its request: this comes to an end, and the block does not go into the new image. The same for a
    # drive that was empty: there the window can only name the new disk
    for what, user, drive, content, line in (("", change(), 0, expected(a={3: "1"}), " A:a.d64"),
                                             (" and was empty", mounted().press("DOWN", "RETURN", "DOWN"), 1, expected(), " B:b.d64")):
        user = at(user, "_LI_FREAD_S", "stuck %X; write %X 31 3" % (1 << drive, drive)).press("RETURN").wait(9000).press("HELP").wait(500).screen()
        sd = card()
        trace = shell.run(user.press("SPACE").wait(3000), sd, size=(45, 36))
        window = trace.screens[0].lines if trace.screens[0] else []
        results.append(compare("a drive that keeps its request" + what, ["END", content, True, True],
                               [trace.end, files(sd), " Unsaved data is lost" in window, line in window]))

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

    # The card is exchanged when the next disk is found: the drive has lost its card, and nothing is mounted
    fat, sd = Fat32(), card()
    fat.add_file("/other.txt", b"o" * 4 * SIZE)
    user = at(mounted().press("HELP"), "_VDNX_LOAD", "card", 1).press("F9").wait(3000)
    trace = shell.run(user, sd, Card(fat), size=(45, 36))
    results.append(compare("another card before the next disk is copied", ["END", [MOUNT_A, "UNMOUNT DRIVE 0 SIZE 0 TYPE 0"], expected(), True],
                           [trace.end, trace.of(*EVENTS), files(sd), "0004" in trace.console]))

    # Drive B is empty: its block belongs to no disk, so it is not on the new one either
    user = at(mounted().press("DOWN", "RETURN", "DOWN"), "_LI_FREAD_S", "write", 1, one, 3).press("RETURN").wait(9000).screen()
    trace = run("a write to an empty drive", user, [MOUNT_A, "DROPPED DRIVE 1", MOUNT_B], expected())
    results.append(compare("the menu", ["=A:a.d64", "=B:b.d64"], trace.screens[0].lines[:2]))

    # Another card at the same moment: the block cannot be saved any more, and the user hears of it
    fat, sd = Fat32(), card()
    fat.add_file("/other.txt", b"o" * 4 * SIZE)
    back = Card(fat)
    before = open(back.path, "rb").read()
    user = at(change(), "_HM_SDMOUNTED6N", "write 0 31 3; card 1").press("RETURN").wait(4000).press("HELP").wait(500).screen()
    trace = shell.run(user.press("SPACE").press("HELP").screen(), sd, back, size=(45, 36))
    window = trace.screens[0].lines if trace.screens[0] else []
    told = " Unsaved data is lost" in window and [name for name in ("a.d64", "b.d64") if " A:" + name in window]    # the old one is not complete
    results.append(compare("a write during the copy, then another card",
                           ["END", [MOUNT_A, MOUNT_A, "UNMOUNT DRIVE 0 SIZE 0 TYPE 0", "DROPPED DRIVE 0"], expected(), True, ["a.d64"], " A:<Mount Drive>"],
                           [trace.end, trace.of(*EVENTS), files(sd), open(back.path, "rb").read() == before, told,
                            trace.screens[1].lines[0]]))


def asked():
    """The core looks at the header of a disk image and refuses a file that has none. The slot changes for a moment while it looks, so
    it gets wrong bytes, or the SD card has an error. LOAD_IMAGE asks the core twice: the second time the file is open with the handle
    of the drive. If only this answer is a no, the drive must not save its old disk through this handle."""
    results = []
    disk = lambda sign: sign + b"D" + sign * 1098 + b"D" + sign * (SIZE - 1101)
    old = {name: disk(content[:1]) for name, content in FILES.items()}
    with Shell(Core(MENU, drives=2, callbacks=dict(CALLBACKS, PREP_LOAD_IMAGE=HEADER))) as shell:
        def run(what, user, end, *wanted, back=None):
            """wanted: events, and the numbers of the blocks that have changed in each file."""
            fat = Fat32()
            for name, content in old.items():
                fat.add_file(name, content)
            sd = Card(fat)
            trace = shell.run(user, sd, back, size=(45, 36))
            blocks = [[i // 512 for i in range(0, SIZE, 512) if sd.read(name)[i:i + 512] != content[i:i + 512]] for name, content in old.items()]
            results.append(compare(what, [end] + list(wanted), [trace.end, trace.of(*EVENTS)] + blocks))
            return trace

        mounted = lambda: User().press("HELP", "RETURN", "RETURN")              # A has a.d64
        change = lambda: mounted().press("RETURN", "DOWN")                      # the cursor is on b.d64
        write = lambda user: user.press("HELP").do("write", 0, ord("1")).wait(9000).press("HELP").screen()
        saved = "SAVED DRIVE 0"

        user = change().at(shell.labels["_LI_ASK_OK"], "bounce", 3).press("RETURN").wait(3000).screen()
        trace = run("a reset while the core looks at the file", write(user), "END", [MOUNT_A, MOUNT_A, saved], [], [0], [])
        results.append(compare("no message", ["=A:b.d64"] * 2, [screen and screen.lines[0] for screen in trace.screens]))

        user = mounted().press("HELP").at(shell.labels["PREP_LOAD_IMAGE"], "bounce", 3).press("F9").wait(3000).press("HELP").screen()
        trace = run("a reset while the core looks at the next disk", write(user), "END", [MOUNT_A, MOUNT_A, saved], [], [0], [])
        results.append(compare("this one is not skipped", ["=A:b.d64"] * 2, [screen and screen.lines[0] for screen in trace.screens]))

        # The other slot stays, so the core cannot look once more. The user sees a message, and the drive has lost its card
        fat = Fat32(serial=0x87654321)
        fat.add_file("/other.txt", b"o" * SIZE)
        user = change().at(shell.labels["_LI_ASK_OK"], "card 1; bounce 3").press("RETURN").wait(3000).screen().press("SPACE").wait(1500)
        trace = run("another slot while the core looks at the file", user.press("RUNSTOP").screen(), "END",
                    [MOUNT_A, "UNMOUNT DRIVE 0 SIZE 0 TYPE 0"], [], [], [], back=Card(fat))
        results.append(compare("the message, then the menu", ["Error code: 0001", " A:<Mount Drive>"],
                               [screen and screen.lines[0] for screen in trace.screens]))

        # The second question
        user = change().at(shell.labels["_LI_FOPEN_OK"], "bounce", 3).press("RETURN").wait(3000).screen()
        trace = run("a reset while the core looks a second time", write(user), "END", [MOUNT_A, MOUNT_A, saved], [], [0], [])
        results.append(compare("no message", ["=A:b.d64"] * 2, [screen and screen.lines[0] for screen in trace.screens]))

        # An error of the card, or a reset right between the read of the FAT and its use: the place of the next cluster is wrong then, and
        # the card does not have it. The user sees a message, and the old disk stays
        wrong_entry = "at %X bounce 3" % shell.labels["_F32_RFDH_INCC4"]
        for what, label, command in (("an error of the card while the core looks a second time", "_LI_FOPEN_OK", "sd 1 0"),
                                     ("a wrong entry of the FAT while the core looks a second time", "_LI_FOPEN_OK", wrong_entry),
                                     ("a wrong entry of the FAT while the core looks for the first time", "_LI_ASK_OK", wrong_entry)):
            user = change().at(shell.labels[label], command).press("RETURN").wait(3000).screen().press("SPACE").wait(500).press("RUNSTOP").wait(500)
            trace = run(what, write(user), "END", [MOUNT_A, saved], [0], [], [])
            results.append(compare("the message, then the old disk", ["Error code: 0001", "=A:a.d64"],
                                   [screen and screen.lines[0] for screen in trace.screens]))
        user = mounted().press("HELP").at(shell.labels["PREP_LOAD_IMAGE"], wrong_entry).press("F9").wait(3000)
        trace = run("a wrong entry of the FAT while the core looks at the next disk", write(user), "END", [MOUNT_A, saved], [0], [], [])
        results.append(compare("its answer: an error of the card", True, "0004" in trace.console))

        # The reset comes while the image is copied, so the Shell opens the file again, and now the card fails. The buffer has the new
        # image already. It must not go into the old file: the core stops, as after any other error in the middle of the copy
        again = "bounce 3; at %X sd 1 0" % shell.labels["_LI_FOPEN_OK"]
        user = change().at(shell.labels["_LI_FREAD_CONT2"], again).press("RETURN").wait(6000).press("SPACE").wait(500).press("RUNSTOP").wait(500)
        trace = run("a reset during the copy, then an error of the card", write(user), "MONITOR", [MOUNT_A], [], [], [])
        results.append(compare("the fatal error", True, "error while loading disk image" in trace.console))
    return results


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
