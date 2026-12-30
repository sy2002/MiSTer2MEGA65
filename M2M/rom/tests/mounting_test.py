#!/usr/bin/env python3
"""Test of HANDLE_MOUNTING (../shell.asm): mount a disk image or load a ROM.

A session is what happens after the user has selected such a line in the menu.
The sessions stand here, together with what the user, the SD card and the core
do in them. mounting_test.asm plays them with the real code, and the class
Shell says what has to happen.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import KEY_SELALT, KEY_SELECT, source, words
from testbed import compare, report, routine, run

DRIVE, ROM = 0, 1                   # the two modes of HANDLE_MOUNTING
CONTEXT = {DRIVE: 0x0100, ROM: 0x0200}  # CTX_MOUNT_DISKIMG and CTX_LOAD_ROM
DRIVES, SUBMENUS = 3, 1
WIDTH = 12                          # of the menu including the frame
SIZES = [(0xAB00, 2), (0x5000, 0), (0x0000, 0xC)]      # of the images of the drives

# The answers: the SD card can be mounted or not, the user picks a file, leaves
# the file browser with Run/Stop, there is no file, the SD card is changed, the
# file is loaded with an image type, or the core refuses it with an error code.
# Space on a ROM: the core unloads it, it does not know what Space means, or it
# handles Space and keeps the ROM, for example because a drive is still saving.
CARD, NO_CARD = ("card", 0), ("card", 0xEE10)
CANCEL, NOTHING, CHANGED = ("browser", 2), ("browser", 3), ("browser", 1)
UNLOADED, NOT_HANDLED, KEPT = ("unload", 1), ("unload", 0), ("unload", 2)


def pick(name):
    return "browser", 0, name


def loaded(image_type=0):
    return "load", 0, image_type


def refused(code, message=0):
    """The core refuses the file. The message is the address of a string: below
    0x7000 it is in the string ROM or in the firmware, or it is a label in the RAM."""
    return "load", code, message


def refused_by_device(code):
    """The parser of a ROM device finds an error, but only after it got the file."""
    return "load", code, 0x7100     # CRTROM_CSR_ERR_STRT, the message of the device


class Shell:
    def __init__(self):
        self.trace, self.sessions, self.texts, self.names = [], [], [], []
        self.mounted = [False] * DRIVES
        self.rom_loaded = [False] * 2
        self.lines = {(mode, number): ("?", 1) for mode in (DRIVE, ROM) for number in range(DRIVES)}
        self.card = False           # is the SD card mounted?
        self.last = None            # who used the file browser last?
        self.cards = 0              # how often the SD card was mounted
        self.visits = 0             # how often the file browser was open

    def out(self, name, *numbers):
        self.trace.append(" ".join([name] + ["%04X" % n for n in numbers]))

    def session(self, name, mode, number, *answers, key=KEY_SELECT, direct=False, changed=False, unsaved=False,
                preselected=None):
        self.out("SESSION", len(self.sessions) + 1)
        self.names.append((len(self.trace), name))
        self.mode, self.number, self.answers = mode, number, list(answers)
        self.direct, self.changed, self.key_read = direct, changed, False
        self.preselected = preselected
        self.asked = False                      # Space on a ROM, and the core handled it
        file_name = self.select(key, unsaved)
        assert not self.answers, name
        if direct:
            if not self.asked:                  # no window was open
                self.out("HIDE")
        else:
            self.out("DRAW MENU")
            self.out("SHOW MENU")
        if not self.asked:                      # the core may have unmounted
            self.out("REMEMBER DRIVES")         # drives, OPT_MENU_GETKEY looks
        self.out("END", self.key_read, self.changed, 0x5555, 0)
        if file_name and mode == DRIVE:
            # VD_NEXT_DISK needs to know the folder of the image and the SD
            # card, and how deep the folder is
            self.out("FOLDER", self.cards, self.visits << 8, self.visits, 0x10000 - self.visits)
        if file_name:
            # A name that is too long gets one character more than there is
            # room for, so that the menu notices it
            self.lines[mode, number] = (file_name[:WIDTH - 1], 0)
        # Without a new file, the menu line still shows the old one
        self.out("NAME %s %04X" % self.lines[mode, number])

        numbers = [number, key, mode, int(direct), int(changed), int(unsaved), int(bool(file_name)), 0]
        if preselected:
            self.texts.append(preselected)
            numbers[-1] = "FILE_%d" % (len(self.texts) - 1)
        for kind, *values in answers:           # the program wants R9 first, then R8
            if kind == "browser":
                self.texts.append(values[1] if values[1:] else "")
                values[1:] = ["FILE_%d" % (len(self.texts) - 1)]
            numbers += reversed(values) if kind == "load" else values
        self.sessions.append(numbers)

    def answer(self, kind):
        assert self.answers[0][0] == kind, self.answers
        return self.answers.pop(0)[1:]

    def set(self, value):
        self.out("SET", self.number + (0x20 if self.mode == DRIVE else 0x30), value)

    def strobe(self, size, image_type=0):
        self.out("STROBE", self.number, *size, 0, image_type)

    def select(self, key, unsaved):
        """Return the name of the file if there is a new one."""
        if self.mode == DRIVE and self.mounted[self.number]:
            if unsaved:
                self.set(1)                     # stays as it is
                return None
            if key == KEY_SELALT:
                self.strobe((0, 0))             # unmount
                self.mounted[self.number] = False
                return None
            self.set(1)
        if self.mode == ROM and self.rom_loaded[self.number] and key == KEY_SELALT:
            self.out("UNLOAD", self.number)
            answer = "unload", *self.answer("unload")
            if answer != NOT_HANDLED:
                self.rom_loaded[self.number], self.asked = answer == KEPT, True
                self.set(int(answer == KEPT))
                return None
        self.out("HIDE")
        self.out("SHOW WINDOW")
        if self.card and self.changed:
            self.new_card()
        elif not self.card:
            self.mount_card()
        while True:
            name = self.browse()
            if name is None:
                self.out("HIDE")
                self.set(int((self.mounted if self.mode == DRIVE else self.rom_loaded)[self.number]))
                return None
            self.trace.append("LOG FILE " + name)
            self.trace.append("LOAD %04X %04X %s" % (self.number, self.mode, name))
            code, image_type = self.answer("load")
            if not code:
                break
            if image_type == 0x7100:            # the device has the new file
                self.rom_loaded[self.number] = True
                self.lines[self.mode, self.number] = (name[:WIDTH - 1], 0)
                self.trace.append("!DEVICE")    # its message is on the screen
            self.key_read = True
            self.out("SPACE")
        self.out("HIDE")
        if self.mode == DRIVE:
            self.mounted[self.number] = True
            self.strobe(SIZES[self.number], image_type)
            self.out("LOG MOUNTED", self.number)
        else:
            self.rom_loaded[self.number] = True
            self.set(1)
            self.out("UPDATE DRIVES")           # some ROMs unmount drives
        return name

    def new_card(self):
        self.out("LOG CARD CHANGED")
        self.out("FORGET FOLDER")
        self.changed = False
        self.mount_card()

    def mount_card(self):
        while True:
            code, = self.answer("card")
            self.cards += 1
            self.out("MOUNT CARD", code)
            if not code:
                self.card = True
                return
            self.key_read = True                # waits for Return, tries again
            self.out("SHOW WINDOW")

    def browse(self):
        while True:
            caller = self.number << 8 | self.mode
            if self.last not in (None, caller):
                self.out("FORGET FOLDER")       # it may contain other files
            self.last = caller
            if self.preselected:                # only once, then ask the user
                name, self.preselected = self.preselected, None
                return name
            self.key_read = True
            self.visits += 1
            self.out("BROWSE", CONTEXT[self.mode], caller)
            status, *name = self.answer("browser")
            if status == 0:
                return name[0]
            if status == 1:
                self.new_card()
                continue
            if status == 3:
                self.out("FORGET FOLDER")
            return None


def sessions():
    s = Shell()
    # Behind the first browser in here, R0 has never been set. END has a guard
    # word that notices when somebody writes to the address in it.
    s.session("the SD card changes in the very first file browser", DRIVE, 0, CARD, CHANGED, CARD, CANCEL)
    s.session("the first image", DRIVE, 0, pick("GAME.D64"), loaded(2))
    s.session("a name that just fits", DRIVE, 1, pick("0123456789"), loaded(1))
    s.session("a name that is too long", DRIVE, 2, pick("A long name of a disk.D64"), loaded())
    s.session("another image for a mounted drive", DRIVE, 2, pick("Other.D64"), loaded())
    s.session("the user changes his mind", DRIVE, 2, CANCEL)
    s.session("unsaved data: nothing happens", DRIVE, 0, unsaved=True)
    s.session("unsaved data: no unmount", DRIVE, 0, key=KEY_SELALT, unsaved=True)
    s.session("unmount", DRIVE, 0, key=KEY_SELALT)
    s.session("an empty folder", DRIVE, 0, NOTHING)
    s.session("load a ROM", ROM, 1, pick("GAME.CRT"), loaded())
    s.session("Space on a ROM that the core cannot unload", ROM, 1, NOT_HANDLED, pick("GAME2.CRT"), loaded(),
              key=KEY_SELALT)
    s.session("Space on a ROM that the core keeps now", ROM, 1, KEPT, key=KEY_SELALT)
    s.session("unload a ROM", ROM, 1, UNLOADED, key=KEY_SELALT)
    s.session("Space on a ROM that is not loaded", ROM, 1, pick("GAME3.CRT"), loaded(), key=KEY_SELALT)
    s.session("a ROM that is refused", ROM, 0, pick("BAD.CRT"), refused(0x17), CANCEL)
    s.session("a ROM that is refused while another one is loaded", ROM, 1, pick("BAD.CRT"), refused(0x17), CANCEL)
    s.session("the core refuses a ROM with a message in the ROM", ROM, 1, pick("BAD.CRT"), refused(0x17, 0x0123), CANCEL)
    s.session("the core refuses a ROM with a message in the RAM", ROM, 1, pick("BAD.CRT"), refused(0x17, "STR_LOAD"), CANCEL)
    s.session("the device refuses a ROM, the user takes another one", ROM, 0, pick("BROKEN.CRT"),
              refused_by_device(0x42), pick("GOOD.CRT"), loaded())
    s.session("the device refuses a ROM while another one is loaded", ROM, 0, pick("BROKEN2.CRT"),
              refused_by_device(0x42), CANCEL)
    s.session("Space on a ROM that the device has refused", ROM, 0, UNLOADED, key=KEY_SELALT)
    s.session("the device refuses the first ROM", ROM, 0, pick("BROKEN3.CRT"), refused_by_device(0x42), CANCEL)
    s.session("an image that is refused", DRIVE, 0, pick("BAD.D64"), refused(1), pick("BAD2.D64"), refused(2),
              pick("GOOD.D64"), loaded(3))
    s.session("an image that is refused for a mounted drive", DRIVE, 0, pick("BAD.D64"), refused(1), CANCEL)
    s.session("new SD card before", DRIVE, 1, CARD, pick("NEW.D64"), loaded(), changed=True)
    s.session("new SD card meanwhile", DRIVE, 1, CHANGED, CARD, pick("NEW2.D64"), loaded())
    s.session("new SD card that does not work", DRIVE, 1, NO_CARD, NO_CARD, CARD, CANCEL, changed=True)

    # The same for a keyboard shortcut: the menu stays invisible
    s.session("shortcut: mount", DRIVE, 1, pick("NEXT.D64"), loaded(), direct=True)
    s.session("shortcut: change of mind", DRIVE, 1, CANCEL, direct=True)
    s.session("shortcut: unsaved data", DRIVE, 1, direct=True, unsaved=True)
    s.session("shortcut: refused for a mounted drive", DRIVE, 1, pick("BAD.D64"), refused(1), CANCEL, direct=True)
    s.session("shortcut: unmount", DRIVE, 1, key=KEY_SELALT, direct=True)
    s.session("shortcut: refused", DRIVE, 1, pick("BAD.D64"), refused(1), CANCEL, direct=True)
    s.session("shortcut: load a ROM", ROM, 0, pick("GAME.CRT"), loaded(), direct=True)
    s.session("shortcut: unload a ROM", ROM, 0, UNLOADED, key=KEY_SELALT, direct=True)
    s.session("shortcut: new SD card", ROM, 0, NO_CARD, CARD, CANCEL, direct=True, changed=True)

    # VD_NEXT_DISK has already chosen the file
    s.session("next disk", DRIVE, 2, loaded(1), direct=True, preselected="SIDE B.D64")
    s.session("next disk: refused", DRIVE, 2, refused(1), pick("OTHER.D64"), loaded(), direct=True,
              preselected="BAD.D64")
    s.session("next disk: new SD card", DRIVE, 2, NO_CARD, CARD, loaded(), direct=True, changed=True,
              preselected="SIDE C.D64")
    return s


def code():
    text = routine("shell.asm", "HANDLE_MOUNTING")
    return re.sub(r"M2M\$CSR(?!\w)", "TB_CSR", text).replace("M2M$KEYBOARD", "TB_KEYBOARD")


def test():
    s = sessions()
    lines = words("SESSIONS", ["SESSION_%d" % i for i in range(len(s.sessions))], [0])
    for i, numbers in enumerate(s.sessions):
        lines += words("SESSION_%d" % i, numbers)
    for i, text in enumerate(s.texts):
        lines += ["FILE_%d" % i, '                .ASCII_W "%s"' % text]
    for i, size in enumerate(SIZES):
        lines += words("TB_HANDLE_%d" % i, [0] * 5 + list(size) + [0] * 5)
    got = run("mounting_test", files={"mounting_code.asm": code(), "mounting_sessions.asm": source(lines)})

    # One comparison per session
    blocks = []
    for line in got:
        if line.startswith("SESSION") or not blocks:
            blocks.append([])
        blocks[-1].append(line)
    blocks += [[]] * (len(s.sessions) - len(blocks))
    results = [compare("nothing else is printed", [], sum(blocks[len(s.sessions):], []))]
    ends = [start - 1 for start, _ in s.names[1:]] + [len(s.trace)]
    for (start, name), end, block in zip(s.names, ends, blocks):
        results.append(compare(name, s.trace[start - 1:end], block))
    return results


if __name__ == "__main__":
    report(test)
