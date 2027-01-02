#!/usr/bin/env python3
"""Test of the remembered files (../remember.asm).

The complete firmware runs in the emulator (shell_emu.py) with a core that has
two drives and one ROM. Each of them has a switch in the menu. A user mounts and
loads files, the core starts again with the same SD card, and the test looks what
is mounted, in which order, what the menu shows, and what is in the settings
file. Then the files are missing, wrong, or their paths are too long. Drive B
has a warning window, which must not come at the start.

If config.vhd has the switch RESET_KEEP, the restore runs with both values: the
machine starts behind the welcome screen, or it has been running for a while.

    python3 remember_test.py            the start with three files, what the core
                                        remembers and forgets, and errors of the
                                        SD card
    python3 remember_test.py full       everything

done by sy2002 in 2026 and licensed under GPL v3
"""

import itertools
import os
import sys

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, KEYS, ROM, ROM_DEVICES, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

SIZE = 256                          # RMB_PATH_SIZE
MENU = [
    (" A:%s", DRIVE | START | 1),
    (" B:%s", DRIVE | 2),
    (" ROM:%s", ROM | 3),
    (" Keep A", SINGLE | 4, "KEEP_A"),
    (" Keep B", SINGLE | 5, "KEEP_B"),
    (" Keep ROM", SINGLE | 6, "KEEP_ROM"),
    (" Close Menu", CLOSE),
]
ON = [0, 0, 0, 1, 1, 1, 0, 0]       # the settings file with all switches on; the last byte is the flag

CALLBACKS = {
    # the first byte of a file is its image type. "X": the core refuses it. "R":
    # the machine is in reset from now on, so vdrives.vhd ignores the mount.
    # The core reads on into the second sector. If that does not work, it
    # refuses the file. "C": a careless core accepts it all the same.
    "PREP_LOAD_IMAGE": """ INCRB
                SYSCALL(f32_fread, 1)                   ; R9: byte, R10: error
                MOVE    R9, R1                          ; R1: first byte
                MOVE    600, R0
TB_PLI_READ     SYSCALL(f32_fread, 1)
                CMP     0, R10
                RBRA    TB_PLI_ERROR, !Z
                SUB     1, R0
                RBRA    TB_PLI_READ, !Z
                XOR     R9, R9                          ; back to the first byte
                XOR     R10, R10
                SYSCALL(f32_fseek, 1)
                CMP     'X', R1
                RBRA    TB_PLI_BAD, Z
                CMP     'R', R1
                RBRA    TB_PLI_OK, !Z
                MOVE    M2M$CSR, R8
                OR      M2M$CSR_RESET, @R8
TB_PLI_OK       XOR     R8, R8
                MOVE    R1, R9
                AND     0x0003, R9
                DECRB
                RET
TB_PLI_ERROR    CMP     'C', R1
                RBRA    TB_PLI_OK, Z
TB_PLI_BAD      MOVE    1, R8
                XOR     R9, R9
                DECRB
                RET""",
    "OSM_SEL_PRE": """ SYSCALL(enter, 1)
                CMP     2, R8                           ; drive B
                RBRA    TB_PRE_GO, !Z
                MOVE    TB_T_WARN, R8
                MOVE    OPTM_FLAG_WARN, R9
                XOR     R10, R10
                RSUB    WARN$CONFIRM, 1
                RBRA    TB_PRE_GO, !C
                SYSCALL(leave, 1)
                MOVE    OSM_SEL_CANCEL, R8
                XOR     R9, R9
                RET
TB_PRE_GO       SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    "UNLOAD_CRTROM": """ RSUB    CRTROM_M_UNLD, 1
                OR      0x0004, SR
                RET""",
    "OSM_SEL_POST": """ INCRB
                MOVE    R8, R0
                SUB     4, R8                   ; the groups 4 to 6 are the switches
                CMP     3, R8
                RBRA    TB_POST_RET, !N
                RSUB    RMB$SWITCH, 1
TB_POST_RET     XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    # F9: the browser of drive A, F11: the next disk of drive A
    "SC_KEY": """ SYSCALL(enter, 1)
                CMP     0, R8
                RBRA    TB_KEY_NEXT, !Z
                MOVE    1, R8
                RSUB    SC$PRESS, 1
                RBRA    TB_KEY_RET, 1
TB_KEY_NEXT     MOVE    VD_NEXT_DISK, R8
                XOR     R9, R9
                RSUB    SC$SESSION, 1
TB_KEY_RET      AND     0xFFFB, SR
                SYSCALL(leave, 1)
                RET""",
}
CODE = """
; mode, number, switch, step. The order at the start is B, ROM, A
TB_SLOTS        .DW     0, 0, OSM_KEEP_A, 3
                .DW     0, 1, OSM_KEEP_B, 1
                .DW     1, 0, OSM_KEEP_ROM, 2
RMB_SLOT        INCRB
                MOVE    TB_SLOTS, R0
                ADD     R8, R0
                ADD     R8, R0
                ADD     R8, R0
                ADD     R8, R0
                MOVE    @R0++, R8
                MOVE    @R0++, R9
                MOVE    @R0++, R10
                MOVE    1, R11
                MOVE    @R0, R12
                DECRB
                RET

TB_TEXTS        .DW     TB_T_A, TB_T_B, TB_T_ROM, TB_T_0, TB_T_1, TB_T_2
RMB_SLOT_TEXT   SYSCALL(enter, 1)
                CMP     0, R9
                RBRA    TB_TXT_OTHER, !Z
                MOVE    TB_TEXTS, R0
                ADD     R8, R0
                MOVE    TB_T_0, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    @R0, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    TB_TXT_RET, 1
TB_TXT_OTHER    MOVE    TB_TEXTS, R0
                ADD     3, R0
                ADD     R9, R0
                MOVE    @R0, R8
                RSUB    SCR$PRINTSTR, 1
TB_TXT_RET      SYSCALL(leave, 1)
                RET
TB_T_A          .ASCII_W "A"
TB_T_B          .ASCII_W "B"
TB_T_ROM        .ASCII_W "ROM"
TB_T_WARN       .ASCII_W "\\n Drive B is slow"
TB_T_0          .ASCII_W "\\n Trouble with "
TB_T_1          .ASCII_W "file and\\n opens"
TB_T_2          .ASCII_W " It is not valid."
"""

ONE, TWO, GAME = "/games/disks/one.d64", "/games/disks/two.d64", "/roms/game.crt"
NAME = "a very long name " * 14                         # 238 characters
LONGEST = "/deep/" + NAME + "zz12345.d64"               # 255 characters
TOO_LONG = "/deep/" + NAME + "zz123456.d64"             # 256 characters


def record(path=""):
    return list(path.encode()) + [0] * (SIZE - len(path))


def card_with(settings):
    fat = Fat32()
    for i, name in enumerate((ONE, TWO, GAME, "/games/disks/xbad.d64", "/root.d64", LONGEST, TOO_LONG, "/games/disks/zreset.d64")):
        fat.add_file(name, (b"X" if "xbad" in name else b"R" if "reset" in name else b"%d" % (i + 1)) * 1024)
    fat.add_file("/settings", bytes(settings))
    return Card(fat)


def window(slot, reason, path):
    """The text of the window, from line 1 on."""
    lines = ["", " Trouble with " + slot, "", " The core remembers this file and", " opens it when it starts, but this time",
             " it did not work:", "", " " + reason, ""]
    lines += [" " + path[i:i + 41] for i in range(0, len(path), 41)]
    lines += [""] * (18 - len(lines))
    return lines + [" Try again", " Select another file", " Not now (ask again at the next start)", " Forget this file", "",
                    " Cursor up/down and Return: choose", " Run/Stop: Not now"]


def background():
    """The machine switches a menu line on by itself while the window of a file that is gone is open. Then the
    user selects another file. In this moment the Shell already works with a copy of the menu that nobody sees."""
    menu = [(" A:%s", DRIVE | START | 1), (" Keep A", SINGLE | 4, "KEEP_A"), (" Turbo", SINGLE | 5, "TURBO"),
            (" Close Menu", CLOSE)]
    callbacks = {name: CALLBACKS[name] for name in ("PREP_LOAD_IMAGE", "OSM_SEL_POST")}
    # F13 plays the switch of the machine. The menu is closed, so M2M$SET_SETTING is enough (see M2M$FORCE_MENU)
    callbacks["HANDLE_CORE_IO"] = """ SYSCALL(enter, 1)
                MOVE    M2M$KEYBOARD, R0
                MOVE    @R0, R0
                AND     M2M$KEY_F13, R0                 ; 0: the key is down
                RBRA    TB_IO_RET, !Z
                MOVE    OPTM_STRUCT, R0
                CMP     0, @R0
                RBRA    TB_IO_RET, !Z
                MOVE    OSM_TURBO, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
TB_IO_RET       SYSCALL(leave, 1)
                RET"""
    code = CODE.replace("OSM_KEEP_B", "0").replace("OSM_KEEP_ROM", "0")
    results = []
    with Shell(Core(menu, drives=1, callbacks=callbacks, code=code, settings={"RMB_FILES": 1})) as shell:
        for what, path, keys in (("while no window is open", "", []),
                                 ("while the window of a missing file is open, and another file follows", "/none.d64",
                                  ["DOWN", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN"])):
            fat = Fat32()
            for name in (ONE, GAME, LONGEST, "/root.d64"):
                fat.add_file(name, b"1" * 1024)
            fat.add_file("/settings", bytes([0, 1, 0, 0] + record(path)))
            user = User().screen().press("F13").settings().press(*keys).settings().wait(1000).press("HELP").screen()
            trace = shell.run(user, card=Card(fat), size=(45, 36))
            window, menu_lines = trace.screens
            results.append(compare("the machine switches a line on " + what,
                                   ["END", bool(path), bool(path), 1, 1, "=Turbo"],
                                   [trace.end, window is not None, bool(trace.of("MOUNT")), trace.settings[0][2], trace.settings[1][2],
                                    menu_lines and menu_lines.lines[2]]))
    return results


class Test:
    def __init__(self, shell):
        self.shell, self.results = shell, []

    def check(self, what, *pairs):
        self.results.append(compare(what, [a for a, _ in pairs], [b for _, b in pairs]))

    def run(self, user, card, back=None):
        trace = self.shell.run(user, card=card, back=back, roms=[ROM_DEVICES], size=(45, 36))
        self.check("the end of the script", ("END", trace.end))
        return trace

    def saved(self, card):
        content = list(card.read("/settings"))
        return content[:len(ON)], [content[len(ON) + i * SIZE:][:SIZE] for i in range(3)]

    def life(self):
        """Mount and load, start again, change disks, take everything out."""
        card = card_with([0xFF] * (len(ON) + 3 * SIZE))
        user = User().press("HELP", "DOWN", "DOWN", "DOWN", "RETURN", "DOWN", "DOWN", "RETURN")       # Keep A, Keep ROM
        user.press("UP", "UP", "UP", "UP", "UP", "RETURN").screen()                         # the browser of drive A
        user.press("DOWN", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN")                    # games, disks, one.d64
        user.press("DOWN", "DOWN", "RETURN", "DOWN", "DOWN", "RETURN", "DOWN", "RETURN").screen()     # ROM: roms, game.crt
        user.press("HELP")
        trace = self.run(user, card)
        bits, records = self.saved(card)
        self.check("mount and load", (["MOUNT DRIVE 0 SIZE 1024 TYPE 1", "ROM 0120 LOADING", "ROM 0120 LOADED"], trace.of("MOUNT", "ROM")),
                   (["=A:one.d64", " B:<Mount Drive>", "=ROM:game.crt"], trace.screens[1].lines[:3]))
        self.check("the settings file has two paths", ([0, 0, 0, 1, 0, 1, 0, 0], bits), ([record(ONE), record(), record(GAME)], records))

        # The next start: first the ROM, then the drive. The next disk is remembered as well.
        trace = self.run(User().press("HELP").screen().press("HELP", "F11").wait(5000), card)
        self.check("the next start", (["ROM 0120 LOADING", "ROM 0120 LOADED", "MOUNT DRIVE 0 SIZE 1024 TYPE 1", "MOUNT DRIVE 0 SIZE 1024 TYPE 2"],
                                      trace.of("MOUNT", "UNMOUNT", "ROM")),
                   (["=A:one.d64", " B:<Mount Drive>", "=ROM:game.crt"], trace.screens[0].lines[:3]))
        self.check("the next disk is in the settings file", ([record(TWO), record(), record(GAME)], self.saved(card)[1]))

        # A switch that is off and on again keeps the path. Space takes a disk or a ROM out for ever.
        user = User().press("HELP", "DOWN", "DOWN", "DOWN", "RETURN", "HELP")
        self.run(user, card)
        self.check("the switch of a drive is off", ([record(), record(), record(GAME)], self.saved(card)[1]))
        trace = self.run(User().press("HELP").screen(), card)
        self.check("then only the ROM comes back", (["ROM 0120 LOADING", "ROM 0120 LOADED"], trace.of("MOUNT", "ROM")))
        trace = self.run(User().press("HELP", "DOWN", "DOWN", "SPACE").screen().press("HELP"), card)
        self.check("Space unloads and forgets it", ("ROM 0120 UNLOADED", trace.of("ROM")[-1]), ([record()] * 3, self.saved(card)[1]))
        trace = self.run(User().press("HELP"), card)
        self.check("nothing comes back", ([], trace.of("MOUNT", "ROM")))

    def order(self):
        """All three, and Run/Stop, which skips the restore."""
        card = card_with(ON + record(ONE) + record("/root.d64") + record(GAME))
        trace = self.run(User().press("HELP").screen().press("DOWN", "RETURN").screen(), card)
        self.check("the order at the start: B, ROM, A", (["MOUNT DRIVE 1", "ROM 0120", "ROM 0120", "MOUNT DRIVE 0"],
                                                         [" ".join(event.split()[:3 if event[0] == "M" else 2]) for event in trace.of("MOUNT", "ROM")]),
                   (["=A:one.d64", "=B:root.d64", "=ROM:game.crt"], trace.screens[0].lines[:3]))
        self.check("the user gets the warning of drive B, the start does not", (True, trace.screens[1] and " Drive B is slow" in trace.screens[1]))
        self.check("the machine runs before", (True, trace.events.index("RUN") < trace.events.index(trace.of("MOUNT")[0])))
        trace = self.run(User().hold("RUNSTOP", 6000).press("HELP").screen(), card)
        self.check("Run/Stop skips the restore", ([], trace.of("MOUNT", "ROM")), (True, "Run/Stop held" in trace.console))
        self.check("and forgets nothing", ([record(ONE), record("/root.d64"), record(GAME)], self.saved(card)[1]))

    def missing(self):
        """The file is gone: the window and its answers."""
        gone = "/games/disks/none.d64"
        start = ON + record(gone) + record() + record()
        expected = window("A", "The file was not found.", gone)

        card = card_with(start)
        user = User().screen().press("RETURN").screen().press("DOWN", "UP", "UP", "DOWN").screen().press("RUNSTOP").screen()
        trace = self.run(user.press("HELP").screen(), card)
        first, again, moved, closed, menu = trace.screens
        self.check("the window", (expected, first.lines[:len(expected)]), ("Try again", first.selected), (["#"], [c for c in first.colors if c == "#"]))
        self.check("Try again: the window comes back", (first.full, again.full))
        self.check("the cursor stops at the first answer", ("Select another file", moved.selected))
        self.check("Run/Stop: not now", (None, closed), (" A:<Mount Drive>", menu.lines[0]), (start, list(card.read("/settings"))))

        card = card_with(start)
        self.run(User().press("DOWN", "DOWN", "DOWN", "DOWN", "RETURN").press("HELP", "HELP").wait(5000), card)
        self.check("Forget this file", (record(), self.saved(card)[1][0]))

        card = card_with(start)
        user = User().press("DOWN", "RETURN").screen().press("RUNSTOP").screen()            # the browser, and back to the window
        user.press("DOWN", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN").screen().wait(5000)  # root.d64
        trace = self.run(user, card)
        self.check("Select another file: the browser", ("<deep>", trace.screens[0].selected), (first.full, trace.screens[1].full), (None, trace.screens[2]))
        self.check("the other file is remembered", (record("/root.d64"), self.saved(card)[1][0]), (1, len(trace.of("MOUNT"))))

        for what, slot, path, reason in (
                ("no such folder", "B", "/nowhere/one.d64", "The file was not found."),
                ("a file that the core refuses", "A", "/games/disks/xbad.d64", "It is not valid."),
                ("a drive that does not take the disk", "A", "/games/disks/zreset.d64", "The file was found but could not be used."),
                ("a ROM that is gone", "ROM", "/roms/none.crt", "The file was not found.")):
            records = {"A": (path, "", ""), "B": ("", path, ""), "ROM": ("", "", path)}[slot]
            trace = self.run(User().screen().press("RUNSTOP"), card_with(ON + sum(map(record, records), [])))
            expected = window(slot, reason, path)
            self.check(what, (expected, trace.screens[0].lines[:len(expected)] if trace.screens[0] else None))

        # The device has a ROM that its own parser refuses, so the menu line shows it, but it is not remembered
        card = card_with(ON + [0] * 3 * SIZE)
        user = User().do("refuse", 1).press("HELP", "DOWN", "DOWN", "RETURN", "DOWN", "DOWN", "RETURN", "DOWN", "RETURN").screen()
        trace = self.run(user.press("SPACE", "RUNSTOP").screen().press("HELP").wait(5000), card)
        self.check("a ROM that its device refuses", (True, trace.screens[0] and " 0042" in "".join(trace.screens[0].lines)),
                   ("=ROM:game.crt", trace.screens[1] and trace.screens[1].lines[2]), (record(), self.saved(card)[1][2]))

        # A key that is held since before the window opened is no answer
        for key in ("RETURN", "SPACE", "DOWN"):
            trace = self.run(User().hold(key, 6000).screen(), card_with(start))
            self.check("%s is held when the window opens" % key, (first.full, trace.screens[0] and trace.screens[0].full),
                       ("Try again", trace.screens[0] and trace.screens[0].selected))

        # Wrong records are no records
        records = record("games/one.d64") + record("/games/") + [ord("/")] * SIZE
        trace = self.run(User().press("HELP").screen(), card_with(ON + records))
        self.check("wrong records", (" A:<Mount Drive>", trace.screens[0].lines[0]), ([], trace.of("MOUNT", "ROM")))

    @staticmethod
    def broken_card(a, b, sectors=0, first=b"2"):
        """An SD card that can be read except for /bad.d64: only its first sectors are there."""
        fat = Fat32()
        fat.add_file("/good.d64", b"1" * 1024)
        fat.add_file("/bad.d64", first * 1024, high=True)                               # at the end of the card
        fat.add_file("/settings", bytes(ON + record(a) + record(b) + record()))
        card = Card(fat)
        with open(card.path, "r+b") as f:
            f.truncate(card.place("/bad.d64")[0] + sectors * 512)
        return card

    def sd_error(self):
        """The SD card fails while the core looks at a remembered file, or while it saves another drive."""
        labels, error = self.shell.labels, "The SD card cannot be read (error %s)."
        shown = lambda screen, code: (window("A", error % code, "/bad.d64")[:12], screen and screen.lines[:12])

        # PREP_LOAD_IMAGE cannot read the second sector. Then the card does not answer at all: a timeout.
        # A new setting is saved afterwards, and nothing has mounted the card in between but the error itself
        card = self.broken_card("/bad.d64", "", 1)
        user = User().screen().at(labels["PREP_LOAD_IMAGE"], "sd", 1, 1).press("RETURN").wait(4000).screen()
        user.press("DOWN", "DOWN", "DOWN", "RETURN").wait(5000)
        trace = self.run(user, card)
        self.check("PREP_LOAD_IMAGE cannot read the file", shown(trace.screens[0], "2704"))
        self.check("the card does not answer", shown(trace.screens[1], "EEFF"))
        self.check("Forget this file: the settings are saved", (record(), self.saved(card)[1][0]))
        trace = self.run(User().screen().press("RUNSTOP"), self.broken_card("/bad.d64", "", 1, b"C"))
        self.check("a core that does not notice the error", shown(trace.screens[0], "2704"), ([], trace.of("MOUNT")))

        # The other drive is being saved, some of its bytes are in the sector buffer, and the card does not take them
        # when the user tries the file again. The Shell mounts the card then. This works, or the card needs more time
        # than the mount waits (1.5 seconds): for the reset, or for the first sector, which comes into the buffer late.
        for how, reset, read in (("", 0, 0), (", a slow reset", 2000, 0), (", a slow read", 0, 2000)):
            card = self.broken_card("/bad.d64", "/good.d64")
            user = User().do("write", 1, 0x41).do("sd", 2, 0).do("slow", reset, read)
            trace = self.run(user.at(labels["_FC_CONT"], "key", KEYS["RETURN"], 0).wait(6000).screen().wait(4000), card)
            self.check("the data of another drive cannot be written%s: the window has the error" % how, shown(trace.screens[0], "4E01"))
            self.check("the drive starts again and saves everything" + how,
                       (["MOUNT DRIVE 1 SIZE 1024 TYPE 1", "SAVED DRIVE 1"], trace.of("MOUNT", "SAVED", "LOST")),
                       ([(0x41, 512), (ord("1"), 512)], [(byte, len(list(same))) for byte, same in itertools.groupby(card.read("/good.d64"))]))

    def reset_at_start(self, full):
        """The slot changes for a moment while the settings file is read at the start. Then each byte reads as the first one of its
        sector, which is 0: all switches are off, and no file is remembered. The next new setting must not save this."""
        def saved(card):
            bits, records = self.saved(card)
            return bits, [bytes(path).rstrip(b"\0").decode("latin-1") for path in records]
        before = lambda: card_with(ON + record(ONE) + record("/root.d64") + record(GAME))
        keep_b = lambda user: user.press("DOWN", "DOWN", "DOWN", "DOWN", "RETURN")
        menu = lambda trace: [screen and screen.lines[:6] for screen in trace.screens]

        for label, what in (("_HLP_CA_8", "the settings"), ("RMB$READ", "the remembered files"))[:2 if full else 1]:
            card = before()
            user = User().at(self.shell.labels[label], "bounce", 3).do("restart").wait(5000).press("HELP").screen()
            trace = self.run(keep_b(user).press("HELP").wait(5000), card)
            self.check("a reset of the controller while %s are read" % what, (["BOUNCE"], trace.of("BOUNCE")),
                       ([["=A:one.d64", "=B:root.d64", "=ROM:game.crt", "=Keep A", "=Keep B", "=Keep ROM"]], menu(trace)))
            self.check("only the new setting has changed", (([0, 0, 0, 1, 0, 1, 0, 0], [ONE, "", GAME]), saved(card)))
        if not full:
            return

        # After the reset the card needs so long that it cannot be mounted again. The core has its factory settings then, and they must
        # not be saved either
        card = before()
        user = User().at(self.shell.labels["_HLP_CA_8"], "bounce 3; slow 7D0 0").do("restart").wait(9000).press("HELP").screen()
        trace = self.run(keep_b(user).press("HELP").wait(5000), card)
        self.check("the card cannot be mounted again: the factory settings",
                   ([[" A:<Mount Drive>", " B:<Mount Drive>", " ROM:<Load>", " Keep A", " Keep B", " Keep ROM"]], menu(trace)))
        self.check("the settings file stays as it was", ((ON, [ONE, "/root.d64", GAME]), saved(card)))

    def picked_file(self):
        """The core cannot read a file that the user picks, or the next disk, while the other drive is being saved. Only this file is
        bad: the drives keep their disks, and nothing is lost."""
        lines = lambda trace, i, count: trace.screens[i].lines[:count] if len(trace.screens) > i and trace.screens[i] else None
        events = lambda trace: trace.of("MOUNT", "UNMOUNT", "SAVED", "DROPPED", "LOST", "MONITOR")
        saving, prepare = self.shell.labels["_FC_CONT"], self.shell.labels["PREP_LOAD_IMAGE"]
        new_disk = lambda card, name: [(byte, len(list(same))) for byte, same in itertools.groupby(card.read(name))]

        card = self.broken_card("", "/good.d64", 1)
        user = User().press("HELP", "RETURN").do("write", 1, 0x41).at(saving, "key", KEYS["RETURN"], 0).wait(4000).screen()
        trace = self.run(user.press("SPACE").wait(5000).screen().press("DOWN", "RETURN").wait(500).screen(), card)
        self.check("a file from the browser cannot be read: the message, the browser, the menu",
                   (True, " 0001" in "".join(lines(trace, 0, 9) or [])), (["bad.d64", "good.d64", "settings"], lines(trace, 1, 3)),
                   (["=A:good.d64", "=B:good.d64"], lines(trace, 2, 2)))
        self.check("the other drive saves everything, and another file can be mounted",
                   (["MOUNT DRIVE 1 SIZE 1024 TYPE 1", "SAVED DRIVE 1", "MOUNT DRIVE 0 SIZE 1024 TYPE 1"], events(trace)),
                   ([(0x41, 512), (ord("1"), 512)], new_disk(card, "/good.d64")))

        card = card_with(ON + record(ONE) + record("/root.d64") + record())
        user = User().do("write", 1, 0x41).at(saving, "key %X 0; at %X sd 1 0" % (KEYS["F11"], prepare)).wait(9000)
        trace = self.run(user.press("F11").wait(5000).press("HELP").screen(), card)
        self.check("the next disk cannot be read: the drive keeps its disk, and the second try works",
                   (["MOUNT DRIVE 1 SIZE 1024 TYPE 1", "MOUNT DRIVE 0 SIZE 1024 TYPE 1", "MOUNT DRIVE 0 SIZE 1024 TYPE 2", "SAVED DRIVE 1"], events(trace)),
                   (["=A:two.d64", "=B:root.d64"], lines(trace, 0, 2)),
                   ([(0x41, 512), (ord("5"), 512)], new_disk(card, "/root.d64")))

        # The core has seen the file already, and the card fails when it looks at it once more: now the file is open with the handle of the
        # drive. The drive keeps its old disk, so what the machine writes next belongs into the old file
        card = self.broken_card("", "", 2)                                              # here bad.d64 is complete
        user = User().press("HELP", "RETURN", "DOWN", "RETURN", "RETURN", "UP").at(self.shell.labels["_LI_FOPEN_OK"], "sd", 1, 0)
        user.press("RETURN").wait(3000).screen().press("SPACE").wait(500).press("RUNSTOP").screen().press("HELP")
        trace = self.run(user.do("write", 0, 0x41).wait(9000), card)
        self.check("the card fails when the file is open for the drive: the message, the menu",
                   (True, " 0001" in "".join(lines(trace, 0, 9) or [])), (["=A:good.d64"], lines(trace, 1, 1)))
        self.check("the drive saves into the old file, and the new one stays as it is",
                   (["MOUNT DRIVE 0 SIZE 1024 TYPE 1", "SAVED DRIVE 0"], events(trace)),
                   ([(0x41, 512), (ord("1"), 512)], new_disk(card, "/good.d64")), ([(ord("2"), 1024)], new_disk(card, "/bad.d64")))

        # A file that can be read, but the core does not want it: nobody mounts the card, and the browser stays in its folder
        user = User().press("HELP", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN", "SPACE").screen()
        trace = self.run(user, card_with([0] * (len(ON) + 3 * SIZE)))
        self.check("a file that the core refuses", ("xbad.d64", trace.screens[0] and trace.screens[0].selected), ([], events(trace)))

    def unreadable(self):
        """The first sector of a file cannot be read. After such an error the SD
        card controller ignores all commands until it gets a reset."""
        card = self.broken_card
        expected = window("B", "The SD card cannot be read (error 2704).", "/bad.d64")
        trace = self.run(User().screen().press("RETURN").screen().press("RUNSTOP", "HELP").screen(), card("/good.d64", "/bad.d64"))
        self.check("a file that cannot be read", (expected, trace.screens[0].lines[:len(expected)]), (trace.screens[0].full, trace.screens[1].full))
        self.check("the good file of the other drive is mounted", (["MOUNT DRIVE 0 SIZE 1024 TYPE 1"], trace.of("MOUNT")),
                   (["=A:good.d64", " B:<Mount Drive>"], trace.screens[2].lines[:2]))
        for sectors, who in ((0, "the Shell"), (1, "PREP_LOAD_IMAGE")):
            after = card("/bad.d64", "", sectors)
            self.run(User().press("DOWN", "DOWN", "DOWN", "RETURN").wait(5000), after)  # nothing else has mounted the card
            self.check("Forget this file as the first answer, %s has seen the error: the settings are saved" % who, (record(), self.saved(after)[1][0]))
        after = card("/bad.d64", "")
        user = User().press("DOWN", "RETURN").screen().press("RUNSTOP", "DOWN", "DOWN", "DOWN", "RETURN").screen().wait(5000)
        trace = self.run(user, after)
        self.check("Select another file: the browser reads the card", (["bad.d64", "good.d64", "settings"], trace.screens[0].lines[:3]))
        self.check("Forget this file: the settings are saved", (None, trace.screens[1]), (record(), self.saved(after)[1][0]))

        # The user tries again while the other drive saves its data. After the error the card needs some time, or it does not come back
        # at all: then only the 100 bytes are on it that were written before the error
        back = self.shell.labels["_FC_CONT"], "key", KEYS["RETURN"], 0
        for reset, read, events in ((1000, 0, ["SAVED DRIVE 1"]), (2000, 0, ["SAVED DRIVE 1"]), (2900, 0, ["SAVED DRIVE 1"]),
                                    (0, 2000, ["SAVED DRIVE 1"]), (0, 2900, ["SAVED DRIVE 1"]), (60000, 0, [])):
            busy = card("/bad.d64", "/good.d64")
            user = User().do("write", 1, 0x41).do("slow", reset, read).at(*back).wait(9000)
            if not events:
                user.press("RUNSTOP").wait(3000).screen().press("SPACE").wait(100)
            trace = self.run(user, busy)
            self.check("the card needs %d ms for the reset, %d ms for the first read" % (reset, read), (events, trace.of("SAVED")),
                       (b"A" * 512 if events else b"A" * 100 + b"1" * 412, busy.read("/good.d64")[:512]))
            if not events:
                self.check("the user hears that data is lost", (True, trace.screens[0] is not None and " Unsaved data is lost" in trace.screens[0]))

        # The card does not take the data of the other drive, and when the Shell mounts it again, there is another one, which is not
        # FAT32. The mount fails at once, so the drive has not lost its card yet. It must not go on with its data on this one
        content = lambda card: open(card.path, "rb").read()
        busy, fat = card("/bad.d64", "/good.d64"), Fat32(serial=0x87654321)
        fat.add_file("/holiday.jpg", b"h" * 8192)
        other = Card(fat)
        with open(other.path, "r+b") as f:
            f.seek(510)
            f.write(b"??")
        before = content(other)
        again = "key %X 0; at %X swap 0 %s" % (KEYS["RETURN"], self.shell.labels["SDG$AGAIN"], other.path)
        user = User().do("write", 1, 0x41).do("sd", 2, 0).at(self.shell.labels["_FC_CONT"], again).wait(6000)
        trace = self.run(user.press("RUNSTOP").wait(3000).screen().press("SPACE").wait(100), busy)
        self.check("another card after the error, which cannot be mounted", (True, content(other) == before), ([], trace.of("SAVED")),
                   (True, trace.screens[0] is not None and " Unsaved data is lost" in trace.screens[0]))

    def taken_out(self):
        """Space takes out a disk and a ROM: the core forgets both."""
        card = card_with(ON + record(ONE) + record("/root.d64") + record(GAME))
        trace = self.run(User().press("HELP", "SPACE", "DOWN", "DOWN", "SPACE").screen().press("HELP").wait(5000), card)
        self.check("Space takes out a disk and a ROM", (["UNMOUNT DRIVE 0 SIZE 0 TYPE 0"], trace.of("UNMOUNT")), ("ROM 0120 UNLOADED", trace.of("ROM")[-1]),
                   ([" A:<Mount Drive>", "=B:root.d64", " ROM:<Load>"], trace.screens[0].lines[:3]))
        self.check("the core forgets them and keeps the other disk", ([record(), record("/root.d64"), record()], self.saved(card)[1]))

    def other_folder(self):
        """The user loads a ROM from another folder and then takes the next disk."""
        card = card_with(ON + record(ONE) + record() + record())
        user = User().press("HELP", "DOWN", "DOWN", "RETURN", "DOWN", "DOWN", "RETURN", "DOWN", "RETURN").screen()      # roms, game.crt
        trace = self.run(user.press("HELP", "F11").wait(5000), card)
        self.check("a ROM from another folder, then the next disk", (["=A:one.d64", " B:<Mount Drive>", "=ROM:game.crt"], trace.screens[0].lines[:3]),
                   (["MOUNT DRIVE 0 SIZE 1024 TYPE 1", "MOUNT DRIVE 0 SIZE 1024 TYPE 2"], trace.of("MOUNT")))
        self.check("the core remembers each one with its own folder", ([record(TWO), record(), record(GAME)], self.saved(card)[1]))

    def busy(self):
        """A disk is mounted while the other drive still saves, and the menu closes at
        once. The settings cannot be saved at this moment, so it has to come later."""
        card = card_with(ON + record() + record("/root.d64") + record())
        user = User().press("HELP", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN", "DOWN").do("write", 1, 0x41).press("RETURN").screen()
        trace = self.run(user.press("HELP").wait(5000), card)
        self.check("a new file while another drive saves", (["=A:one.d64", "=B:<Saving>"], trace.screens[0].lines[:2]),
                   ([record(ONE), record("/root.d64"), record()], self.saved(card)[1]))

    def other_card(self):
        """The settings file is on the card of the start. With another card nothing is saved."""
        card, back = card_with(ON + [0] * 3 * SIZE), card_with(ON + [0] * 3 * SIZE)
        user = User().do("card", 1).press("HELP", "RETURN", "DOWN", "DOWN", "DOWN", "RETURN").screen().press("SPACE").screen()
        user.press("RETURN", "RETURN").screen().press("HELP").wait(5000)
        trace = self.run(user, card, back)
        self.check("another card: a window says that nothing is remembered",
                   (True, trace.screens[0] and " card was changed after the core started." in trace.screens[0]),
                   ("=A:root.d64", trace.screens[1] and trace.screens[1].lines[0]), (2, len(trace.of("MOUNT"))))
        self.check("the window comes only once", (("=A:root.d64", 32), (trace.screens[2].lines[0], trace.screens[2].width)))
        for each in (card, back):
            self.check("both settings files stay as they are", (ON + [0] * 3 * SIZE, list(each.read("/settings"))))

    def exchanged_card(self):
        """The user exchanges the card while the welcome screen is open. A remembered file on the new card cannot be read, and this
        card needs more time after the error than the mount gives it. The settings must not be saved: their file is on the old card."""
        def card(serial, name, size):
            fat = Fat32(serial=serial)
            fat.add_file(name, (bytes(ON + record("/bad.d64") + record() + record()) + b"z" * size)[:max(size, len(ON) + 3 * SIZE)])
            fat.add_file("/good.d64", b"1" * 1024)
            fat.add_file("/bad.d64", b"2" * 1024, high=True)
            sd = Card(fat)
            with open(sd.path, "r+b") as f:
                f.truncate(sd.place("/bad.d64")[0])
            return sd
        content = lambda sd: open(sd.path, "rb").read()
        for slow in 0, 2000:
            old, new = card(0x12345678, "/settings", 0), card(0x87654321, "/zz.txt", 65536)
            before, user = content(new), User()
            user.script += ["swap 0 " + new.path, "at %X slow %X 0" % (self.shell.labels["_RMBA_SD"], slow)]
            user.press("SPACE").wait(6000).press("DOWN", "RETURN").wait(1500).press("DOWN", "RETURN").wait(6000).press("HELP")
            trace = self.run(user, old)
            self.check("another card, %d ms after an error: no byte of it changes, and the settings are off" % slow,
                       (True, content(new) == before), (True, "Remember settings: OFF" in trace.console), (1, len(trace.of("MOUNT"))))

    def long_paths(self):
        """A path has at most 255 characters."""
        assert len(LONGEST) == SIZE - 1 and len(TOO_LONG) == SIZE
        card = card_with(ON + [0] * 3 * SIZE)
        user = User().press("F9", "RETURN", "DOWN", "RETURN").screen().wait(5000).screen()
        self.run(user, card)
        self.check("255 characters are remembered", (record(LONGEST), self.saved(card)[1][0]))
        trace = self.run(User().press("HELP").screen(), card)
        self.check("and mounted again", (1, len(trace.of("MOUNT"))), ("=A:a very long name", trace.screens[0].lines[0][:19]))
        user = User().press("F9", "RETURN", "DOWN", "DOWN", "RETURN").screen().press("SPACE").screen()
        trace = self.run(user.press("F9", "RUNSTOP").screen().wait(5000), card)
        self.check("256 characters: a window says so", (True, trace.screens[0] and " This file cannot be remembered: the core" in trace.screens[0]),
                   (None, trace.screens[1]), (2, len(trace.of("MOUNT"))), (record(), self.saved(card)[1][0]))
        self.check("it does not come again when the user leaves the browser", (None, trace.screens[2]))

    def deep_folders(self):
        """The path of a folder is too long, and the user goes back."""
        folder = "/a/" + "f" * 240                                                      # 243 characters
        fat = Fat32()
        fat.add_file(folder + "/inside.d64", b"1" * 1024)
        fat.add_file(folder + "/another folder/deeper/x.d64", b"2" * 1024)              # 258 up to "folder"
        fat.add_file("/settings", bytes(ON + [0] * 3 * SIZE))
        card = Card(fat)
        down = lambda: User().press("F9", "RETURN", *["DOWN", "RETURN"] * 3).screen()   # two folders too deep
        trace = self.run(down().press("DOWN", "RETURN").screen().press("SPACE").wait(5000), card)
        self.check("a file two folders too deep: a window says so", ("x.d64", trace.screens[0].lines[1].strip()),
                   (True, " This file cannot be remembered: the core" in trace.screens[1]), (record(), self.saved(card)[1][0]))
        user = down().press("RETURN").screen().press("UP", "RETURN").screen().press("DOWN", "RETURN").screen().wait(5000)
        trace = self.run(user, card)
        self.check("two folders up", ("<deeper>", trace.screens[1].selected), ("<another folder>", trace.screens[2].selected), (None, trace.screens[3]))
        self.check("the path is known again", (record(folder + "/inside.d64"), self.saved(card)[1][0]))
        trace = self.run(User(), card)
        self.check("and it is right", (["MOUNT DRIVE 0 SIZE 1024 TYPE 1"], trace.of("MOUNT")))


class LongReset(Shell):
    """A core that makes its reset longer than the Shell does. It waits half a second in front of the restore. Behind the restore
    it resets the machine again, because the machine looks for a disk only when it starts."""

    CODE = """
TB_BEFORE       MOVE    3, R0
TB_BEFORE_1     RSUB    WAIT333MS, 1
                SUB     1, R0
                RBRA    TB_BEFORE_1, !Z
                RET
TB_AFTER        MOVE    M2M$CSR, R0
                OR      M2M$CSR_RESET, @R0
                RSUB    WAIT333MS, 1
                AND     M2M$CSR_UN_RESET, @R0
                RET
"""

    def build_firmware(self):
        path = os.path.join(self.folder, "M2M", "rom", "shell.asm")
        with open(path) as f:
            text = f.read()
        restore = "                RSUB    RMB$RESTORE, 1\n"
        assert text.count(restore) == 1
        with open(path, "w") as f:
            f.write(text.replace(restore, "                RSUB    TB_BEFORE, 1\n" + restore + "                RSUB    TB_AFTER, 1\n"))
        super().build_firmware()


def long_reset(core):
    """Step 3 of doc/upgrading/feature-remember-files.md."""
    core.code += LongReset.CODE
    with LongReset(core) as shell:
        t = Test(shell)
        for what, length, kept, drives in (
                ("the core waits for its reset, and the drives keep their disks in the next one", 900, 3, ["=A:one.d64", "=B:two.d64"]),
                ("the drives are unmounted in the next reset", 900, 0, [" A:<Mount Drive>", " B:<Mount Drive>"])):
            card = card_with(ON + record(ONE) + record(TWO) + record())
            user = User().do("keep", kept).at(shell.labels["TB_BEFORE"], "reset", length).press("SPACE").press("HELP").screen()
            trace = t.run(user, card)
            t.check(what, (["MOUNT DRIVE 1 SIZE 1024 TYPE 2", "MOUNT DRIVE 0 SIZE 1024 TYPE 1"], trace.of("MOUNT")), (drives, trace.screens[0].lines[:2]))
        # The reset lasts longer than the core waits. Only a drive that keeps its disk in a reset also takes one in a reset
        user = lambda kept: User().do("keep", kept).at(shell.labels["TB_BEFORE"], "reset", 5000).press("SPACE")
        trace = t.run(user(3).press("HELP").screen(), card_with(ON + record(ONE) + record() + record()))
        t.check("a mount during the reset, the drive keeps its disk", ("=A:one.d64", trace.screens[0] and trace.screens[0].lines[0]))
        trace = t.run(user(0).screen(), card_with(ON + record(ONE) + record() + record()))
        t.check("a mount during the reset, the other drives", (True, trace.screens[0] and " The file was found but could not be used." in trace.screens[0]))
    return t.results


def test(full):
    settings = {"RMB_FILES": 3}
    core = lambda more: Core(MENU, flags=["WARN"], drives=2, roms=1, callbacks=CALLBACKS, code=CODE, settings=dict(settings, **more))
    with Shell(core({})) as shell:
        t = Test(shell)
        t.results += background()
        t.order()
        t.busy()
        t.taken_out()
        t.other_folder()
        t.sd_error()
        t.reset_at_start(full)
        t.picked_file()
        if not full:
            return t.results
        t.life()
        t.missing()
        t.unreadable()
        t.other_card()
        t.long_paths()
        t.deep_folders()
        results = t.results
        has_switch = "constant RESET_KEEP" in shell.read("config.vhd")
    for value in ("true", "false") if has_switch else ():
        with Shell(core({"RESET_KEEP": value, "WELCOME_ACTIVE": "true"})) as shell:
            t = Test(shell)
            card = card_with(ON + record(ONE) + record() + record(GAME))
            trace = t.run(User().wait(1000).press("SPACE").press("HELP").screen(), card)
            wanted = ["RUN", "KEY 0020"] if value == "false" else ["KEY 0020", "RUN"]
            t.check("RESET_KEEP is %s: the files come after the welcome screen and after the reset" % value,
                    (wanted + ["ROM 0120 LOADING", "ROM 0120 LOADED", "MOUNT DRIVE 0 SIZE 1024 TYPE 1"], trace.of("RUN", "KEY", "ROM", "MOUNT", "RESET", "LOST")[:5]),
                    (["=A:one.d64", " B:<Mount Drive>", "=ROM:game.crt"], trace.screens[0].lines[:3]))
            if value == "true":
                t.exchanged_card()
            results += t.results
    return results + long_reset(core({"WELCOME_ACTIVE": "true"}))


if __name__ == "__main__":
    report(lambda: test(sys.argv[1:] == ["full"]))
