#!/usr/bin/env python3
"""The Shell only writes to the SD card that a file came from (../sdguard.asm).

The complete firmware runs in the emulator (shell_emu.py). A user mounts disk
images, the machine writes to them, and then the user exchanges the SD card: the
slot changes, or there is another card in the same slot, before the Shell saves
the data or in the middle of it. The other card has to stay as it is, byte for
byte. The same for the settings file. And data that is not lost has to arrive: after
pauses, on a slow core, with files that the core writes itself, and when the slot
changes only for a moment, which spoils what the Shell has just read.

    python3 sd_guard_test.py            everything, this takes some minutes
    python3 sd_guard_test.py pauses     one part, the name of its function

load_wait_test.py, which is in the group "gate", runs quick() from here.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import sys

import remember_test
from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, KEYS, ROM, ROM_DEVICES, SELECTED, SINGLE, START, Card, Core, Shell, User
from testbed import TestbedError, compare, report
from warnings_test import window

SIZE = 40960                        # large enough to be in the middle of a write-back
MENU = [
    (" A:%s", DRIVE | START | 1),
    (" B:%s", DRIVE | 2),
    (" ROM:%s", ROM | 3),
    (" Turbo", SINGLE | 4, "TURBO"),
    (" TAPE:%s", ROM | 7),
    (" Close Menu", CLOSE),
]
# F9: the next disk of drive A. The other keys belong to a core that writes a file of its own, as the Amiga core does with its
# floppy disks. OPEN: open b.d64 and go to its beginning. WRITE: write a sector. ASK: the same, but ask SDG$CHECK before.
# LEAVE: as WRITE, but leave the sector in the buffer. COPY: as OPEN, but with a copy of HANDLE_DEV.
OPEN, WRITE, ASK, LEAVE, COPY = "SHIFT+F9", "F11", "SHIFT+F11", "F13", "SHIFT+F13"
CALLBACKS = {
    "SC_KEY": """ SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: key
                RBRA    TB_KEY_CORE, !Z
                MOVE    VD_NEXT_DISK, R8
                XOR     R9, R9
                RSUB    SC$SESSION, 1           ; R8: result
                RBRA    TB_KEY_RET, 1

TB_KEY_CORE     MOVE    HANDLE_DEV, R8
                CMP     1, R7
                RBRA    TB_KEY_OPEN, Z
                CMP     5, R7
                RBRA    TB_KEY_WRITE, !Z
                MOVE    TB_DEV, R9
                MOVE    FAT32$DEV_STRUCT_SIZE, R10
                SYSCALL(memcpy, 1)
                MOVE    TB_DEV, R8
TB_KEY_OPEN     MOVE    TB_FDH, R9
                MOVE    TB_NAME, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    TB_FDH, R8
                XOR     R9, R9
                XOR     R10, R10
                SYSCALL(f32_fseek, 1)
                MOVE    R9, R8
                RBRA    TB_KEY_RET, 1

TB_KEY_WRITE    CMP     3, R7
                RSUB    SDG$CHECK, Z
                MOVE    512, R0
                MOVE    TB_FDH, R8
TB_KEY_BYTE     MOVE    0x0057, R9
                SYSCALL(f32_fwrite, 1)
                CMP     0, R9
                RBRA    TB_KEY_ERROR, !Z
                SUB     1, R0
                RBRA    TB_KEY_BYTE, !Z
                CMP     4, R7
                RBRA    TB_KEY_ERROR, Z
                SYSCALL(f32_fflush, 1)
TB_KEY_ERROR    MOVE    R9, R8
TB_KEY_RET      SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                AND     0xFFFB, SR
                RET
TB_NAME         .ASCII_W "b.d64" """,
    # For the ROM line the file browser shows only names that begin with G, and for the TAPE line nothing at all
    "FILTER_FILES": """ INCRB
                MOVE    SF_CONTEXT, R0
                CMP     CTX_LOAD_ROM, @R0
                RBRA    TB_FILTER_SHOW, !Z
                MOVE    SF_CONTEXT_DATA, R0
                CMP     7, @R0
                RBRA    TB_FILTER_HIDE, Z
                CMP     0x0047, @R8
                RBRA    TB_FILTER_SHOW, Z
TB_FILTER_HIDE  MOVE    1, R8
                DECRB
                RET
TB_FILTER_SHOW  XOR     R8, R8
                DECRB
                RET""",
}
VARIABLES = """TB_FDH          .BLOCK FAT32$FDH_STRUCT_SIZE
TB_DEV          .BLOCK FAT32$DEV_STRUCT_SIZE
"""
# Another core reads its file b.d64 through CONFIG_DEVH, the device handle of the settings file. No core should do this, the comment
# of PREP_START in CORE/m2m-rom/m2m-rom.asm says why, but there are cores that do. This one opens the file and reads a byte
# in PREP_START, when the user has selected drive A, and with F9 (REOPEN). SHIFT+F9 (AGAIN) goes back to the beginning of the open
# file and reads a byte, F11 (ON) reads the next 512 bytes. It prints the error code, or the last byte. SHIFT+F11 (STORE) writes a
# byte at the beginning of the open file.
REOPEN, AGAIN, ON, STORE = "F9", "SHIFT+F9", "F11", "SHIFT+F11"
READER = {
    "PREP_START": """ RSUB    TB_OPEN, 1
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    "OSM_SEL_POST": """ CMP     1, R8
                RSUB    TB_OPEN, Z
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    "SC_KEY": """ SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: key
                MOVE    1, R0                   ; R0: bytes to read
                XOR     R10, R10
                CMP     2, R7
                RBRA    TB_KEY_ON, Z
                CMP     0, R7
                RBRA    TB_KEY_AGAIN, !Z
                RSUB    TB_OPEN, 1
                RBRA    TB_KEY_RET, 1
TB_KEY_AGAIN    MOVE    TB_FDH, R8
                XOR     R9, R9
                SYSCALL(f32_fseek, 1)
                MOVE    R9, R10
                CMP     3, R7
                RBRA    TB_KEY_READ, !Z
TB_KEY_STORE    MOVE    0x0057, R9
                SYSCALL(f32_fwrite, 1)
                SYSCALL(f32_fflush, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_KEY_RET, 1
TB_KEY_ON       MOVE    512, R0
TB_KEY_READ     RSUB    TB_READ, 1
TB_KEY_RET      SYSCALL(leave, 1)
                AND     0xFFFB, SR
                RET

TB_OPEN         SYSCALL(enter, 1)
                MOVE    CONFIG_DEVH, R8
                MOVE    TB_FDH, R9
                MOVE    TB_NAME, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    1, R0
                RSUB    TB_READ, 1
                SYSCALL(leave, 1)
                RET
TB_NAME         .ASCII_W "/b.d64"

; Print the error code R10, or read R0 bytes and print an error or the last one
TB_READ         CMP     0, R10
                RBRA    TB_READ_PRINT, !Z
                MOVE    TB_FDH, R8
                SYSCALL(f32_fread, 1)
                SUB     1, R0
                RBRA    TB_READ, !Z
                CMP     0, R10
                RBRA    TB_READ_PRINT, !Z
                MOVE    R9, R10
TB_READ_PRINT   MOVE    R10, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RET""",
}
LATE, MOVED, OTHER_CARD = "EE41", "EE18", "EE40"        # SDG_ERR_LATE, FAT32$ERR_CORRUPT_DH, SDG_ERR_CARD
ONE, TWO = ord("1"), ord("2")
A, B = (["MOUNT DRIVE %d SIZE %d TYPE 0" % (drive, SIZE)] for drive in (0, 1))
SAVED, DROPPED, GONE = ["SAVED DRIVE 0"], ["DROPPED DRIVE 0"], ["UNMOUNT DRIVE 0 SIZE 0 TYPE 0"]
EVENTS = "SAVED", "DROPPED", "LOST", "MOUNT", "UNMOUNT"
EMPTY = " A:<Mount Drive>"
SETTINGS = [0, 0, 0, 0, 0, 0]


def card(*names, first=0, rom="game.rom", size=SIZE, **fat32):
    """An SD card with disk images. "first" moves all files to another place."""
    fat = Fat32(**fat32)
    fat.add_file("/settings", bytes(SETTINGS))
    if first:
        fat.add_file("/zz.txt", b"z" * first)
    for name in names or ("a.d64", "b.d64"):
        fat.add_file("/" + name, name[:1].encode() * size)
    if rom:
        fat.add_file("/" + rom, b"r" * 1024)
    return Card(fat)


def other():
    return card("e.d64", "f.d64", rom="grand.rom", serial=0x87654321)


def image(sd):
    with open(sd.path, "rb") as f:
        return f.read()


def blocks(sd, name="a.d64"):
    """The first byte of each block of a file, and how often it comes: "1x1 a x79"."""
    data, runs = sd.read("/" + name), []
    for i in range(0, len(data), 512):
        block = data[i:i + 512]
        sign = chr(block[0]) if block == block[:1] * 512 else "?"
        if runs and runs[-1][0] == sign:
            runs[-1][1] += 1
        else:
            runs.append([sign, 1])
    return " ".join("%s*%d" % tuple(run) for run in runs)


OLD, NEW = "a*80", "1*1 a*79"       # the disk image a.d64 before and after the write
FILLED = "1*80"                     # the machine has written every block


def swap(user, slot, sd=None):
    user.script.append("swap %X %s" % (slot, sd.path if sd else ""))
    return user


class Test:
    def __init__(self, shell, no_wait=None):
        self.shell, self.no_wait, self.results = shell, no_wait, []

    def check(self, what, expected, got):
        self.results.append(compare(what, expected, got))

    def run(self, what, user, cards, events, content=None, untouched=(), shell=None):
        """cards: tray and back. content: of a.d64 on the first card in the tray."""
        before = [image(sd) for sd in untouched]
        trace = (shell or self.shell).run(user, *cards, roms=[ROM_DEVICES, ROM_DEVICES + 1], size=(45, 36))
        got = blocks(cards[0]) if content else None
        self.check(what, ["END", events, content, True], [trace.end, trace.of(*EVENTS), got, before == [image(sd) for sd in untouched]])
        return trace


def told(screen, line=" A:a.d64"):
    """Is this the window that says that unsaved data is lost?"""
    return screen is not None and " Unsaved data is lost" in screen.lines and line in screen.lines


def slot_changes(t):
    """Somebody puts a card into the slot at the back, and the Shell uses it."""
    mounted = lambda: User().press("HELP", "RETURN", "RETURN")
    dirty = lambda: mounted().press("HELP").do("write", 0, ONE)

    # Before the write-back and in the middle of it, the menu is closed
    for ms, content in ((500, OLD), (2150, None), (2300, None)):
        tray, back = card(), other()
        user = dirty().wait(ms).do("card", 1).wait(500).screen().wait(4000).press("SPACE").screen().press("HELP").screen()
        trace = t.run("new card at the back %d ms after a write" % ms, user, (tray, back), A + GONE + DROPPED, content, [back])
        t.check("a window, then nothing, then an empty drive", [True, None, EMPTY],
                [told(trace.screens[0]), trace.screens[1], trace.screens[2].lines[0]])

    # The machine goes on writing to the drive that is empty now
    tray, back = card(), other()
    user = dirty().do("card", 1).wait(500).press("SPACE").do("write", 0, TWO).wait(4000).press("HELP").screen()
    trace = t.run("a write to the drive without a card", user, (tray, back), A + GONE + DROPPED + DROPPED, OLD, [back])
    t.check("the menu", EMPTY, trace.screens[0].lines[0])

    # The drive has nothing to save, but it hands in a block right before the Shell takes its disk away
    tray, back = card(), other()
    user = mounted().press("HELP").at(t.shell.labels["VD_DIRTY"], "write", 0, ONE).do("card", 1)
    trace = t.run("a write right before the drive is emptied", user.wait(500).screen().press("SPACE"), (tray, back), A + GONE + DROPPED, OLD, [back])
    t.check("the window", True, told(trace.screens[0]))

    # The card comes back at once: the slot is the same again, but the user could have done anything with the card
    tray, back = card(), other()
    user = dirty().wait(500).do("card", 1).wait(200).do("card", 0).wait(4000).screen().press("SPACE")
    trace = t.run("the slot changes twice", user, (tray, back), A + GONE + DROPPED, OLD, [back])
    t.check("the window", True, told(trace.screens[0]))

    # In the third of a second in which the menu closes, the drives work as in the main loop
    closing = lambda user: user.at(t.shell.labels["_HLP_RET"], "card", 1).press("HELP").wait(1000).screen()
    tray, back = card(), other()
    trace = t.run("new card while the menu closes", closing(mounted()).press("HELP").screen(), (tray, back), A + GONE, OLD, [tray, back])
    t.check("nothing, then an empty drive", [None, EMPTY], [trace.screens[0], trace.screens[1].lines[0]])
    tray, back = card(), other()
    user = closing(mounted().do("write", 0, ONE)).press("SPACE").press("HELP").screen()
    trace = t.run("the same with unsaved data", user, (tray, back), A + GONE + DROPPED, OLD, [back])
    t.check("a window, then an empty drive", [True, EMPTY], [told(trace.screens[0]), trace.screens[1].lines[0]])

    # Without unsaved data nobody has to know: the drive is empty
    tray, back = card(), other()
    trace = t.run("new card, nothing to save", mounted().do("card", 1).wait(100).screen(), (tray, back), A + GONE, OLD, [tray, back])
    t.check("the open menu", EMPTY, trace.screens[0].lines[0])


def same_slot(t):
    """There is another card in the same slot. Nothing tells the Shell."""
    mounted = lambda: User().press("HELP", "RETURN", "RETURN")
    dirty = lambda: mounted().press("HELP").do("write", 0, ONE)
    for ms, content in ((1000, OLD), (2150, None), (2300, None)):
        # The two cards may have the same files: only the serial number or only the free space is another one
        for name, new in (("another card", other()), ("a card with another number", card(serial=0x12345679)),
                          ("a card with less free space", card(free=1000)), ("no card", None)):
            if ms != 1000 and new and name != "another card":
                continue
            tray = card()
            user = swap(dirty().wait(ms), 0).wait(700)
            if new:
                swap(user, 0, new)
            user.wait(4000).screen().press("SPACE").screen().press("HELP").screen()
            trace = t.run("%s in the same slot %d ms after a write" % (name, ms), user, (tray, None), A + GONE + DROPPED, content, [new] if new else [])
            t.check("a window, then nothing, then an empty drive", [True, None, EMPTY],
                    [told(trace.screens[0]), trace.screens[1], trace.screens[2].lines[0]])

    # The same card again: it was only taken out for a moment
    tray = card()
    user = swap(swap(dirty().wait(1000), 0).wait(700), 0, tray).wait(9000).press("HELP").screen()
    trace = t.run("the same card again", user, (tray, None), A + SAVED, NEW)
    t.check("the menu", "=A:a.d64", trace.screens[0].lines[0])

    # The same card, but a computer has changed it: other files at the start of the root folder
    tray, changed = card(), card(first=4096)
    user = swap(swap(dirty().wait(1000), 0).wait(700), 0, changed).wait(4000).screen().press("SPACE")
    t.run("the card was changed by a computer", user, (tray, None), A + GONE + DROPPED, OLD, [changed])

    # Nothing to save. The user opens the file browser and sees the files of the new card
    tray, new = card(), other()
    user = swap(mounted(), 0, new).wait(1000).screen().press("RETURN").screen().press("DOWN", "RETURN").screen()
    trace = t.run("another card, then the file browser", user, (tray, None), A + GONE + A, OLD, [tray, new])
    t.check("menu, browser, menu", ["=A:a.d64", ["e.d64", "f.d64", "grand.rom"], "=A:f.d64"],
            [trace.screens[0].lines[0], trace.screens[1].lines[:3], trace.screens[2].lines[0]])

    # While the browser is open: the file that the user picks is on the old card
    tray, new = card(), other()
    user = swap(User().press("HELP", "RETURN"), 0, new).wait(1000).press("RETURN").screen().press("RETURN").screen()
    trace = t.run("another card while the browser is open", user, (tray, None), A, OLD, [tray, new])
    t.check("browser, menu", [["e.d64", "f.d64"], "=A:e.d64"], [trace.screens[0].lines[:2], trace.screens[1].lines[0]])

    # "Next disk" does not look for files on another card
    tray, new = card(), other()
    user = swap(mounted().press("HELP"), 0, new).wait(1000).press("F9").wait(500).press("HELP").screen()
    trace = t.run("another card, then the next disk", user, (tray, None), A + GONE, OLD, [tray, new])
    t.check("the answer and the menu", [True, EMPTY], ["0004" in trace.console, trace.screens[0].lines[0]])


def nothing_to_browse(t):
    """The file browser finds no file. Then it does not take the card away from a drive."""
    # The user has chosen the tray with F1 and mounted a disk. There is no ROM on this card.
    start = lambda: User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN")
    look = lambda user: user.press("DOWN", "DOWN", "RETURN").screen().press("SPACE", hold=50).wait(600).screen()
    for name, write, events, content in (("nothing to save", False, A, OLD), ("unsaved data", True, A + SAVED, NEW)):
        tray, back = card(rom=None), other()
        user = start()
        if write:
            user.do("write", 0, ONE)
        trace = t.run("the browser finds nothing, " + name, look(user).wait(9000).screen(), (tray, back), events, content, [back])
        t.check("browser, menu, menu", [True, ["=A:<Saving>" if write else "=A:a.d64", " ROM:<Load>"], "=A:a.d64"],
                ["Nothing to browse." in trace.screens[0], trace.screens[1].lines[0:3:2], trace.screens[2].lines[0]])

    # Without a disk in a drive, the browser goes back to the card that the hardware chooses
    tray, back = card(rom=None), other()
    user = User().do("card", 1).press("HELP", "DOWN", "DOWN", "RETURN", "F1").wait(1500)
    trace = t.run("no disk", user.press("SPACE", hold=50).wait(600).press("RETURN").screen(), (tray, back), [], OLD, [tray, back])
    t.check("the files of the other card", "grand.rom", trace.screens[0].lines[0])

    # A core that writes a file of its own while a ROM from the menu is loaded, as the Amiga core does with its floppy disks
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "DOWN", "DOWN", "RETURN", "F1").wait(1500).press("RETURN").wait(500).press("HELP").wait(500)
    user.press(OPEN).wait(20).press(WRITE).wait(500).press("HELP", "DOWN", "DOWN", "RETURN").screen().press("SPACE", hold=50).wait(600)
    trace = t.run("no disk, but a ROM is loaded", user.press("HELP").wait(500).press(ASK).wait(500), (tray, back), [], untouched=[back])
    t.check("the browser, and the core goes on writing", [True, ["0000"] * 3, "W*2 b*78"],
            ["Nothing to browse." in trace.screens[0], answers(trace), blocks(tray, "b.d64")])


def right_before_a_write(t):
    """The slot changes between the last look of the guard and the command to the controller."""
    dirty = lambda user: user.press("HELP", "RETURN", "RETURN", "HELP").do("write", 0, ONE)
    write_block = t.shell.labels["SD$WRITE_BLOCK"]
    tray, back = card(), other()
    user = dirty(User()).at(write_block, "card", 1).wait(4000).screen().press("SPACE")
    trace = t.run("a card at the back, right before a write", user, (tray, back), A + GONE + DROPPED, NEW, [back])
    t.check("the window", True, told(trace.screens[0]))
    tray, back = other(), card()
    user = dirty(User().do("card", 1)).at(write_block, "card", 0).wait(4000).screen().press("SPACE")
    trace = t.run("no card at the back, right before a write", user, (tray, back), A + GONE + DROPPED, None, [tray, back])
    t.check("the window", True, told(trace.screens[0]))


def space(t):
    """Space on a drive that has lost its card: this empties the drive, and nothing else happens."""
    tray, back = card(), other()
    user = User().press("HELP", "RETURN", "RETURN").do("write", 0, ONE).do("card", 1).wait(500).screen().press("SPACE").screen()
    trace = t.run("Space on a drive without its card", user.press("SPACE").wait(1500).screen(), (tray, back), A + GONE + DROPPED, OLD, [back])
    t.check("menu, window, menu", ["=A:<Saving>", True, [EMPTY, " B:<Mount Drive>"]],
            [trace.screens[0].lines[0], told(trace.screens[1]), trace.screens[2].lines[:2]])


def browser_keys(t):
    """F1 and F3 in the file browser switch the slot."""
    # The user chooses the card in the tray with F1 and mounts two disks. A has
    # something to save, so the browser waits. Then both drives are without a card
    waiting = window("WRN_WAIT_CARD", ask=False)
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN", "DOWN", "RETURN", "DOWN", "RETURN")
    user.do("write", 0, ONE).press("RETURN", "F3").screen().wait(9000).screen().press("RETURN").screen()
    trace = t.run("F3 with unsaved data", user, (tray, back), A + B + SAVED + GONE + ["UNMOUNT DRIVE 1 SIZE 0 TYPE 0"] + B, NEW, [back])
    t.check("the window, the browser, the menu", [waiting, ["e.d64", "f.d64"], [EMPTY, "=B:e.d64"]],
            [trace.screens[0].full, trace.screens[1].lines[:2], trace.screens[2].lines[:2]])

    # The user leaves the window: no switch, everything as before
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN")
    user.do("write", 0, ONE).press("DOWN", "RETURN", "F3", "SPACE").screen().press("RUNSTOP").wait(9000).screen()
    trace = t.run("F3, but the user does not want to wait", user, (tray, back), A + SAVED, NEW, [back])
    t.check("the browser, the menu", [["a.d64", "b.d64"], ["=A:a.d64", " B:<Mount Drive>"]],
            [trace.screens[0].lines[:2], trace.screens[1].lines[:2]])

    # A second block arrives while the window closes. It is saved as well before the slot changes
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN").do("write", 0, ONE).press("DOWN", "RETURN")
    user.at(t.shell.labels["_WARNW_DONE"], "write", 0, TWO, 9).press("F3").wait(9000).screen()
    trace = t.run("F3, and a block while the window closes", user, (tray, back), A + SAVED + SAVED + GONE, "1*1 a*8 2*1 a*70", [back])
    t.check("the browser", ["e.d64", "f.d64"], trace.screens[0].lines[:2])

    # Two drives from two cards: the first one is empty when the second one gets its disk. The machine writes to both.
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN", "DOWN", "RETURN", "F3").wait(1500)
    user.press("RETURN").do("write", 0, ONE).do("write", 1, TWO).wait(9000).screen()
    before = image(tray)
    trace = t.run("two drives from two cards", user, (tray, back), A + GONE + B + DROPPED + ["SAVED DRIVE 1"], OLD)
    t.check("the menu and the files", [[EMPTY, "=B:e.d64"], True, "2*1 e*79", "f*80"],
            [trace.screens[0].lines[:2], image(tray) == before, blocks(back, "e.d64"), blocks(back, "f.d64")])


def visit(user, address, count, command, *numbers):
    """Do something when the firmware comes to this address for the count-th time."""
    return user.at(address, ("at %X " % address) * (count - 1) + command, *numbers)


def f3_while_saving(t):
    """F3 at each moment of a write-back: before it begins, in the middle, and in its last sector. The disk image has 4 sectors, and
    the Shell writes 100 bytes in each call. The user gets the other card, and not one byte on it changes."""
    for shell, name, contents in (t.shell, "the browser waits", ("1*4", "1*4", "1*4")), (t.no_wait, "nobody waits", ("a*4", "1*1 a*3", "1*3 a*1")):
        for (moment, calls), content in zip((("before it begins", 0), ("in the middle", 8), ("in its last sector", 18)), contents):
            tray, back = card(size=2048), other()
            user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN", "DOWN", "RETURN").do("fill", 0, ONE, 4)
            if calls:
                visit(user, shell.labels["_FC_CONT"], calls, "key", KEYS["F3"], 0)
            else:
                user.press("F3")
            events = ["MOUNT DRIVE 0 SIZE 2048 TYPE 0"] + (SAVED + GONE if shell is t.shell else [])
            trace = t.run("F3 and a write-back, %s, %s" % (moment, name), user.wait(9000).screen(), (tray, back), events, content, [back], shell)
            t.check("the browser", ["e.d64", "f.d64"], trace.screens[0].lines[:2])


def f3_and_a_block(t, line=" A:a.d64"):
    """The machine writes while the browser changes to the other card, which takes more than a second: the question to the drives is
    over, and the drive has not lost its disk yet."""
    tray, back = card(), other()
    user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN", "RETURN")
    user.at(t.shell.labels["_HM_SDMOUNTED2"], "write", 0, ONE).press("F3").wait(4000).press("RUNSTOP", "HELP").wait(500).screen()
    trace = t.run("F3, and a block while the other card is mounted", user, (tray, back), A, OLD, [back])
    t.check("the window", True, told(trace.screens[0], line))


def waits(t):
    """Windows that wait for a drive close when the drive cannot save any more."""
    for name, change in (("new slot", lambda user, sd: user.do("card", 1)), ("same slot", lambda user, sd: swap(user, 0, sd))):
        tray, new = card(), other()
        user = User().press("HELP", "RETURN", "RETURN", "DOWN", "DOWN").do("write", 0, ONE).press("RETURN", "DOWN", "DOWN", "RETURN")
        change(user.screen(), new).wait(4000).screen().press("SPACE").wait(1500).screen().press("DOWN", "DOWN", "RETURN").screen()
        trace = t.run("a load waits, " + name, user, (tray, new), A + GONE + DROPPED, OLD, [new])
        t.check("two windows, the browser with the new card, the menu", [True, True, "grand.rom", [EMPTY, "=ROM:grand.rom"]],
                [trace.screens[0].full == window("WRN_WAIT_LOAD", ask=False), told(trace.screens[1]), trace.screens[2].lines[0],
                 trace.screens[3].lines[0:3:2]])


def pauses(t):
    """The Shell is busy with something else in the middle of a write-back."""
    tray = card()
    user = User().press("HELP", "RETURN", "RETURN", "HELP").do("write", 0, ONE).wait(2300)
    for _ in range(4):
        user.do("pause", 333).wait(200)
    trace = t.run("a write-back with pauses", user.wait(9000), (tray, None), A + SAVED, NEW)

    # All blocks are new, so a sector that gets lost can be seen. The first pause comes early, in the middle, and late
    for ms in (2050, 2150, 2250):
        tray = card()
        user = User().press("HELP", "RETURN", "RETURN", "HELP").do("fill", 0, ONE, 80).wait(ms)
        for _ in range(3):
            user.do("pause", 333).wait(100)
        t.run("a full write-back, the first pause %d ms after the write" % ms, user.wait(9000), (tray, None), A + SAVED, FILLED)

    # The pause is behind the last byte
    tray = card()
    user = User().press("HELP", "RETURN", "RETURN", "HELP").do("fill", 0, ONE, 80).wait(2000)
    user.at(t.shell.labels["_FC_LAST"], "pause", 300).wait(9000)
    t.run("a pause before the last sector is written", user, (tray, None), A + SAVED, FILLED)

    # The slot changes for a moment, and nobody sees it. The controller starts the card again, and the bytes of this time are lost.
    # It is ready again before the sector is written, or later
    for ms in (3, 200):
        tray = card()
        user = User().press("HELP", "RETURN", "RETURN", "HELP").do("fill", 0, ONE, 80).wait(2100).at(t.shell.labels["_FC_CONT"], "bounce", ms)
        t.run("the slot changes and comes back at once, ready after %d ms" % ms, user.wait(9000), (tray, None), A + SAVED, FILLED)

    # The file browser opens in the middle of the write-back, and it needs the sector buffer to check the card
    tray = card()
    user = User().press("HELP", "RETURN", "RETURN", "DOWN").do("fill", 0, ONE, 80).wait(2100)
    user.at(t.shell.labels["_HM_SDMOUNTED1"], "pause", 300).press("RETURN").wait(500).press("RUNSTOP").wait(9000)
    t.run("the browser opens in the middle of the write-back", user, (tray, None), A + SAVED, FILLED)

    # The machine writes again, so the write-back begins again a while later
    tray = card()
    user = User().press("HELP", "RETURN", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN", "HELP").do("write", 0, TWO).wait(2300)
    user.do("write", 0, ONE).do("write", 1, TWO).wait(14000)
    trace = t.run("two drives, one of them writes again", user, (tray, None), A + B + ["SAVED DRIVE 0", "SAVED DRIVE 1"], NEW)
    t.check("the other file", "2*1 b*79", blocks(tray, "b.d64"))


def resets(t, only_one=False):
    """The slot changes for a moment while the Shell reads. This resets the controller: a read has no effect, or the bytes of the
    buffer read as the first one, and there is no error. The machine writes one block afterwards, so the drive saves the whole image."""
    pattern = bytes((i * 7 + i // 512 * 13 + 1) & 0xFF for i in range(SIZE))
    # In the middle of a mount: the last two numbers of the volume id are still in the buffer (13 words behind the label)
    address = dict(t.shell.labels, VOLUME_ID=t.shell.labels["_F32_MNT_RVID"] + 13)

    def session(what, user, pattern=pattern):
        fat = Fat32()
        fat.add_file("/settings", bytes(SETTINGS))
        fat.add_file("/filler", b"f" * 125 * 1024)      # up to cluster 128, and with its end begins the next sector of the FAT. So
        fat.add_file("/a.d64", pattern)                 # after a reset each entry of this sector reads as "end of the file"
        fat.add_file("/b.d64", b"b" * SIZE)
        sd = Card(fat)
        trace = t.run(what, user, (sd, None), A + SAVED)
        disk = sd.read("/a.d64")
        t.check("one reset; the disk images: wrong bytes in the first one, block 0 is new, the second one is as it was", [["BOUNCE"], 0, True, True],
                [trace.of("BOUNCE"), sum(x != y for x, y in zip(disk[512:], pattern[512:])), disk[:512] == b"1" * 512, sd.read("/b.d64") == b"b" * SIZE])
        return trace, sd

    at = lambda label, command, *more: ("at %X " % address[label]) + (at(command, *more) if more else command)
    script = lambda user, *steps: user.script.append(at(*steps)) or user
    write = lambda user: user.wait(4000).press("HELP").do("write", 0, ONE).wait(6000)

    # While a disk image is copied: between two bytes, in the middle of a read, and when the folder entry of the file is read
    for what, steps in (("between two bytes, ready after 3 ms", ("_LI_FREAD_S", "SCR$PRINTSTR", "bounce 3")),
                        ("between two bytes, ready after 200 ms", ("_LI_FREAD_S", "SCR$PRINTSTR", "bounce C8")),
                        ("in the middle of a read", ("_LI_FREAD_S", "hit 3")),
                        ("in the middle of a read of the FAT", ("_LI_FREAD_S", "_F32_RFDH_INCC3", "hit 3")),
                        ("between the read of the FAT and its use", ("_LI_FREAD_S", "_F32_RFDH_INCC4", "bounce 3")),
                        ("between the last byte and the mount", ("_LI_FREAD_EOF", "bounce 3"))):
        session("a reset while a disk is copied, " + what, write(script(User().press("HELP", "RETURN"), *steps).press("RETURN")))
        if only_one:
            return

    # While the drive saves, and the FAT says where the next sector is. If the read has no effect, then a sector of the disk image is
    # still in the buffer. This image is full of the number of a cluster of b.d64, so the rest of the image would go there
    link = (175).to_bytes(4, "little") * (SIZE // 4)
    for what, steps, disk in (("in the middle of a read of the FAT", ("_FC_CONT", "_F32_RFDH_INCC3", "hit 3"), link),
                              ("between the read of the FAT and its use", ("_FC_CONT", "_F32_RFDH_INCC4", "bounce 3"), pattern)):
        user = User().press("HELP", "RETURN", "RETURN", "HELP").do("write", 0, ONE).wait(2010)
        session("a reset while a disk is saved, " + what, script(user, *steps).wait(6000), disk)

    # While the browser compares the card, and while it mounts it: this is still the same card
    user = User().press("HELP", "RETURN", "RETURN").wait(1000)
    user = script(user, "_SDGS_BYTE", "bounce 3").press("RETURN").wait(500).press("RUNSTOP")
    session("a reset while the card is compared", write(user))
    session("a reset while the card is mounted", write(script(User(), "VOLUME_ID", "bounce 3").press("HELP", "RETURN", "RETURN")))

    # While the settings file is opened: a save must not go to another place
    for label in "VOLUME_ID", "_F32_DLST_VITAL":
        user = script(User(), label, "bounce 3").do("restart").wait(3000).press("HELP", "RETURN", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN")
        trace, sd = session("a reset while the settings file is opened (%s)" % label, write(user))
        t.check("the settings are saved", [0, 0, 0, 1, 0, 0], list(sd.read("/settings")))


def settings(t):
    """The settings file: nothing is written to another card, and nothing stops the core."""
    turbo = lambda user: user.press("DOWN", "DOWN", "DOWN", "RETURN", "HELP").wait(500)
    tray = card()
    trace = t.run("the settings are saved", turbo(User().press("HELP")), (tray, None), [])
    t.check("the settings file", [0, 0, 0, 1, 0, 0], list(tray.read("/settings")))
    for name, change in (("in the same slot", lambda user, sd: swap(user, 0, sd)), ("in the other slot", lambda user, sd: user.do("card", 1))):
        tray, new = card(), other()
        user = change(User().press("HELP"), new).wait(1000)
        trace = t.run("another card %s, then a new setting" % name, turbo(user).press("HELP").screen().press("HELP"), (tray, new), [], OLD, [tray, new])
        t.check("the menu works, and the settings are off", ["=Turbo", True], [trace.screens[0].lines[3], "Remember settings: OFF" in trace.console])

    # The file browser mounts the new card first
    tray, new = card(), other()
    user = swap(User().press("HELP"), 0, new).wait(1000).press("RETURN", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN", "HELP").wait(500)
    t.run("another card, a new disk, then a new setting", user, (tray, None), A, OLD, [tray, new])

    # With three remembered files the settings file has two sectors. So ROSM_SAVE reads the second one in the middle of the save,
    # and when the card is gone, this must not stop the core either
    r = remember_test
    core = Core(r.MENU, flags=["WARN"], drives=2, roms=1, callbacks=r.CALLBACKS, code=r.CODE, settings={"RMB_FILES": 3})
    with Shell(core) as shell:
        for gone in False, True:
            tray, new = r.card_with(r.ON + r.record() * 3), other()
            user = User().wait(500)
            if gone:
                swap(user, 0, new)
            trace = t.run("a settings file of two sectors, %s card, then a new setting" % ("another" if gone else "the same"),
                          turbo(user.wait(500).press("HELP")).press("HELP").screen(), (tray, None), [], None, [tray, new] if gone else [new], shell)
            t.check("the settings are %s, and the menu works" % ("off" if gone else "saved"), [gone, [0, 0, 0, int(gone), 1, 1, 0, 0], " Keep A"],
                    ["Remember settings: OFF" in trace.console, list(tray.read("/settings"))[:8], trace.screens[0] and trace.screens[0].lines[3]])


def errors(t):
    # The core writes to a drive that is empty
    trace = t.shell.run(User().do("write", 0, ONE).wait(4000), card(), size=(45, 36))
    t.check("unsaved data of an empty drive", ["MONITOR", True], [trace.end, "Write disk: File handle is zero." in trace.console])


def answers(trace):
    """What the keys of the core have printed."""
    return re.findall(r"^[0-9A-F]{4}$", trace.console, re.M)


def files_of_the_core(t):
    """The core writes a file of its own."""
    start = lambda: User().press("HELP", "RETURN", "RETURN", "HELP").wait(500)
    old, new = "b*80", "W*1 b*79"

    def run(what, user, expected, content, events=A, sd=None, others=()):
        sd = sd or card()
        trace = t.run(what, user, (sd, None), events, untouched=others)
        t.check("its answers and its file", [expected, content], [answers(trace), blocks(sd, "b.d64")])
        return trace

    run("open and write", start().press(OPEN).wait(20).press(WRITE).wait(500), ["0000", "0000"], new)

    # Too late: the sector is not written, and the core hears of it. Writing on does not help, only the way from the beginning
    user = start().press(OPEN).wait(400).press(WRITE, WRITE).wait(500)
    run("open, and write much later", user, ["0000", LATE, MOVED], old)
    run("the core does it again", user.press(OPEN, WRITE).wait(500), ["0000", LATE, MOVED, "0000", "0000"], new)
    run("the core asks before it writes", start().press(OPEN).wait(400).press(ASK).wait(500), ["0000", "0000"], new)

    # The slot changes for a moment between the two: the place that the core has found can be wrong, so it has to go there again
    user = start().press(OPEN).wait(20).do("bounce", 3).wait(10).press(WRITE).wait(20).press(OPEN, WRITE).wait(500)
    run("a reset between open and write", user, ["0000", LATE, "0000", "0000"], new)

    # The core forgets f32_fflush. The Shell writes the sector, and if it is too late for that, the core hears of it
    run("a sector left in the buffer", start().press(OPEN).wait(20).press(LEAVE).wait(500), ["0000", "0000"], new)
    user = start().press(OPEN).wait(400).press(LEAVE).wait(500).press(WRITE).wait(500)
    run("a sector left in the buffer, too late", user, ["0000", "0000", MOVED], old)

    # At the same time a drive saves its data: this must not end with a fatal error
    user = start().do("fill", 0, ONE, 80).press(OPEN).wait(1000).press(LEAVE).wait(9000)
    sd = card()
    run("and a drive has to save its data", user, ["0000", "0000"], old, A + SAVED, sd)
    t.check("the disk image", FILLED, blocks(sd))

    # The slot changes right before the core writes, and the new card cannot be mounted, for example because it is not FAT32. While
    # the message waits for Return, the sector of the core is still in the buffer. It must not go to this card
    tray, broken = card(), card(serial=0x87654321)
    with open(broken.path, "r+b") as f:
        f.seek(510)
        f.write(b"??")
    before = image(broken)
    trace = t.shell.run(start().press(OPEN).do("card", 1).press(WRITE).press("HELP", "RETURN").wait(3000).screen(), tray, broken,
                        roms=[ROM_DEVICES], size=(45, 36))
    t.check("a card that cannot be mounted", ["END", ["0000", OTHER_CARD], old, True, True],
            [trace.end, answers(trace), blocks(tray, "b.d64"), image(broken) == before,
             trace.screens[0] is not None and "Cannot mount SD card" in trace.screens[0]])

    # A copy of HANDLE_DEV is older than the card in the slot. The core has not looked at VD_SDGEN
    tray, new_card = card(), card(serial=0x87654321)
    user = swap(User().press("HELP", "RETURN", "RETURN", "HELP").press(COPY), 0, new_card).wait(1000)
    user.press("HELP", "RETURN", "RETURN", "HELP").wait(500).press(ASK).wait(500).press("HELP").screen()
    trace = run("a copy of the device handle from the card before", user, ["0000", OTHER_CARD], old, A + GONE + A, tray, [tray, new_card])
    t.check("the drive keeps the new disk", "=A:a.d64", trace.screens[0].lines[0])


def reads_of_the_core(t):
    """The core reads a file of its own through the device handle of the settings file, and the card with the settings is gone: the core
    gets an error, and it goes on."""
    right = "%04X" % ord("b")
    core = Core(MENU, drives=2, roms=2, callbacks=READER, variables=VARIABLES, settings={"WELCOME_ACTIVE": "true"})
    with Shell(core) as shell:
        def run(what, user, cards, answer, events, content=None, untouched=()):
            trace = t.run(what, user, cards, events, content, untouched, shell)
            t.check("what the core reads", answer, answers(trace))
            return trace

        # The user exchanges the card while the welcome screen is open. Then he switches a setting on
        started = lambda change: change(User().wait(1000)).wait(1000).press("SPACE").wait(1000)
        turbo = lambda user: user.press("HELP", "DOWN", "DOWN", "DOWN", "RETURN", "HELP").wait(500)
        for name, change, answer in (("the same card", lambda user: user, right),
                                     ("the card was out", lambda user: swap(swap(user, 0).wait(500), 0, tray), right),
                                     ("another card", lambda user: swap(user, 0, new), OTHER_CARD),
                                     ("no card", lambda user: swap(user, 0), OTHER_CARD),
                                     ("a card at the back", lambda user: user.do("card", 1), OTHER_CARD)):
            tray, new = card(), other()
            gone = answer == OTHER_CARD
            trace = run("PREP_START, %s" % name, turbo(started(change)), (tray, new), [answer], [], None, [tray, new] if gone else [new])
            t.check("the settings", [gone, [0, 0, 0, int(not gone), 0, 0]],
                    ["Remember settings: OFF" in trace.console, list(tray.read("/settings"))])

        # The core opens the file or goes on in the open file, after the settings were saved. A drive has unsaved data, and the card in
        # the same slot is another one. The user has to hear of the lost data
        mount = lambda: User().press("SPACE").wait(1000).press("HELP", "RETURN", "RETURN")
        playing = lambda: mount().press("DOWN", "DOWN", "DOWN", "RETURN", "HELP").wait(500).press(AGAIN)
        for key in REOPEN, AGAIN, ON:
            tray, new = card(), other()
            user = swap(playing().do("write", 0, ONE), 0, new).wait(500).press(key).wait(3000).screen().press("SPACE").wait(500)
            trace = run("another card, then %s" % key, user, (tray, None), [right] * 3 + [OTHER_CARD], A + GONE + DROPPED, OLD, [new])
            t.check("the window", True, told(trace.screens[0]))

        # A core must not write through this handle. If it does, the byte does not reach the other card, but there is no error
        tray, new = card(), card(serial=0x87654321)
        user = playing().at(shell.labels["TB_KEY_STORE"], "swap 0 %s; pause 12C" % new.path).press(STORE, AGAIN).wait(500)
        run("another card while the core writes", user, (tray, None), [right] * 3 + ["0000", OTHER_CARD], A, OLD, [new])
        t.check("the file of the core", "b*80", blocks(tray, "b.d64"))

        # The same card is back. If the slot has changed in the meantime, the settings and their device are off until the next start
        tray = card()
        user = swap(swap(playing(), 0).wait(500), 0, tray).wait(500).press(REOPEN).wait(500)
        run("the same card again", user, (tray, None), [right] * 4, A, OLD)
        tray, back = card(), other()
        user = User().press("SPACE").wait(1000).do("card", 1).wait(500).do("card", 0).wait(500).press(REOPEN).wait(500)
        run("the slot changes twice", user, (tray, back), [right, OTHER_CARD], [], None, [tray, back])

        # The user mounts a disk from another card, and the core opens its file right afterwards. The other card has a file with this
        # name, and it can be at the same place
        for spc in 2, 1:
            tray, new = card(), card(serial=0x87654321, spc=spc, first=30000)
            new.replace("/b.d64", b"x" * SIZE)
            user = swap(User().press("SPACE").wait(1000).press("HELP"), 0, new).wait(1000).press("RETURN", "RETURN").wait(500).screen()
            trace = run("a disk from another card, clusters of %d bytes" % (spc * 512), user, (tray, None), [right, OTHER_CARD], A, OLD, [tray, new])
            t.check("the disk", "=A:a.d64", trace.screens[0].lines[0])


def slow_core(t):
    """HANDLE_CORE_IO takes long. Then a write-back lasts long, but it comes to its end."""
    for ms, wait in (50, 14000), (300, 40000):
        tray = card()
        user = User().press("HELP", "RETURN", "RETURN", "HELP").do("delay", t.shell.labels["HANDLE_CORE_IO"], ms).do("fill", 0, ONE, 80)
        t.run("%d ms per call of HANDLE_IO" % ms, user.wait(wait), (tray, None), A + SAVED, FILLED)


class InRam(Shell):
    """The parts of the Shell for a firmware in the RAM, which has no windows. The emulator starts only a firmware in the ROM, so
    these parts go into the one in the ROM: the loops that wait for the drives, and SDG$TELL."""

    def build_firmware(self):
        for name, label in (("shell.asm", "_HM_SDMOUNTED3S, !C"), ("selectfile.asm", "_IL_SD_SWITCH, !C"), ("sdguard.asm", "_SDGT_NO, !C")):
            path = os.path.join(self.folder, "M2M", "rom", name)
            with open(path) as f:
                text = f.read()
            place = text.index("#ifdef RELEASE", text.index(label))
            with open(path, "w") as f:
                f.write(text[:place] + "#ifdef TB_NEVER" + text[place + len("#ifdef RELEASE"):])
        super().build_firmware()


class NoWait(Shell):
    """A firmware in which nobody waits for the drives before F1 and F3, and no window empties a drive that has lost its card. Then only
    the question at the beginning of FLUSH_CACHE keeps a write-back away from the other card."""

    def build_firmware(self):
        for name, old, new in (("selectfile.asm", "RBRA    _IL_SD_SWITCH, !C", "RBRA    _IL_SD_SWITCH, 1"),
                               ("shell.asm", "RBRA    _HM_SDUNMOUNTED, !C     ; re-mount", "RBRA    _HM_SDUNMOUNTED, 1      ; re-mount"),
                               ("shell.asm", "RSUB    SDG$TELL, 1             ; unsaved data of a drive?", "")):
            path = os.path.join(self.folder, "M2M", "rom", name)
            with open(path) as f:
                text = f.read()
            if text.count(old) != 1:
                raise TestbedError("%s has changed: %r is there %d times" % (name, old, text.count(old)))
            with open(path, "w") as f:
                f.write(text.replace(old, new))
        super().build_firmware()


def firmware_in_ram(t):
    """The loops ask for no key, so the card is exchanged when the firmware comes to them."""
    for name, loop, keys in (("a load", "_HM_SDMOUNTED3W", ("DOWN", "DOWN", "RETURN", "RETURN")), ("F3", "_IL_SD_ASK", ("DOWN", "RETURN", "F3"))):
        for gone in (False, True):
            tray, back, new = card(), other(), other()
            user = User().do("card", 1).press("HELP", "RETURN", "F1").wait(1500).press("RETURN").do("write", 0, ONE)
            if gone:
                user.script.append("at %X swap 0 %s" % (t.shell.labels[loop], new.path))
            user.press(*keys)
            events = A + (GONE + DROPPED if gone else SAVED + ([] if name == "a load" else GONE))
            t.run("%s waits%s" % (name, ", another card" if gone else ""), user.wait(9000), (tray, back), events, OLD if gone else NEW, [back])


def quick(t, line):
    """The most important ways in which data gets lost or lands on the wrong card, for a core whose first menu line mounts a drive.
    line is this line when a.d64 is mounted."""
    mounted = lambda: User().press("HELP", "RETURN", "RETURN")
    filled = lambda: mounted().press("HELP").do("fill", 0, ONE, 80)

    # The Shell is busy for a moment in the middle of the write-back, and in this time there is another card with the same files
    tray, new = card(), card(serial=0x87654321)
    user = filled().wait(2150).at(t.shell.labels["_FC_CONT"], "swap 0 %s; pause 12C" % new.path).wait(700).screen()
    trace = t.run("another card in the middle of a write-back", user, (tray, None), A, None, [new])
    t.check("the window", True, told(trace.screens[0], line))

    # Again the Shell is busy: the last sector is not written at first, so the write-back has to start again
    tray = card()
    t.run("a pause before the last sector is written", filled().wait(2000).at(t.shell.labels["_FC_LAST"], "pause", 300).wait(1500),
          (tray, None), A + SAVED, FILLED)

    f3_and_a_block(t, line)
    resets(t, only_one=True)

    # A write while the next image is copied (mount_wait_test.py)
    tray = card()
    user = mounted().press("RETURN", "DOWN").at(t.shell.labels["_LI_FREAD_S"], "write", 0, ONE, 3).press("RETURN").wait(100)
    t.run("a write while the next disk is copied", user, (tray, None), A + SAVED + A, "a*3 1*1 a*76")
    t.check("the new disk", "b*80", blocks(tray, "b.d64"))


PARTS = (slot_changes, same_slot, right_before_a_write, nothing_to_browse, space, browser_keys, f3_and_a_block, waits, pauses, resets,
         settings, errors, files_of_the_core, reads_of_the_core, slow_core)


def test(*names):
    """All parts, or only the ones with these names."""
    results = []
    core = lambda: Core(MENU, drives=2, roms=2, callbacks=CALLBACKS, variables=VARIABLES)
    for build, parts in (Shell, PARTS), (InRam, (firmware_in_ram,)), (NoWait, (f3_while_saving,)):
        parts = [part for part in parts if not names or part.__name__ in names]
        if parts:
            with build(core()) as shell:
                if build is NoWait:
                    with Shell(core()) as complete:
                        t = Test(complete, shell)
                        f3_while_saving(t)
                else:
                    t = Test(shell)
                    for part in parts:
                        part(t)
                results += t.results
    return results


if __name__ == "__main__":
    report(lambda: test(*sys.argv[1:]))
