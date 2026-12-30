#!/usr/bin/env python3
"""Test of the menu lines of the virtual drives and ROMs (OPTM_CB_SHOW in
../options.asm).

The line of a drive shows <Mount Drive>, the name of the disk image, or
<Saving> while the drive has unsaved data. Then the name has to come back, also
when several drives save at the same time and when the menu was invisible while
the image was mounted. The Shell stores these texts in slots behind each other.
This script knows nothing about the slots, only what the user has to see.

done by sy2002 in 2026 and licensed under GPL v3
"""

import itertools
import re

from menu_model import source, words
from testbed import TestbedError, compare, report, routine, run

MOUNT, SAVING, ROM = "<Mount Drive>", "<Saving>", "<Load>"
LABELS = [" 8:%s", " Drive 9:%s", " Tape: %s", " ROM: %s"]      # three drives and a ROM
DRIVES, SUBMENUS, ROMS, WIDTH = 3, 2, 1, 20
UNMOUNTED, CLEAN, UNSAVED = 0, 1, 2

NAMES = ["A.D64", "SECOND.D64", "TAPE.T64", "GAME.CRT"]
LONG = ["A name that is much too long.D64", "This one is long as well.D64", "And number three, too.T64"]

# (drives, submenus, ROMs, width, size of the heap): the last two are one word
# too small and much too small
SIZES = [(3, 2, 1, 20, 0x0800), (2, 18, 2, 27, 648), (15, 0, 0, 40, 1200), (0, 1, 0, 25, 25), (0, 0, 0, 25, 0),
         (2, 18, 2, 27, 647), (3, 2, 1, 20, 0)]


class Menu:
    """Writes down the steps and what the user has to see."""

    def __init__(self):
        self.steps, self.names, self.lines, self.about = [], [], [], []
        self.state = [UNMOUNTED] * (DRIVES + ROMS)
        self.files = [""] * (DRIVES + ROMS)

    def mount(self, drive, name):
        # HANDLE_MOUNTING cuts the name, but leaves one character too many, so
        # that the menu can see that it is too long
        self.names.append(name[:WIDTH - 1])
        self.steps.append(["TB_MOUNT", drive, "NAME_%d" % (len(self.names) - 1)])
        self.files[drive], self.state[drive] = name, CLEAN

    def set(self, drive, state):
        self.steps.append(["TB_SET", drive, state])
        self.state[drive] = state

    def draw(self, about):
        self.steps.append(["TB_DRAW", 0, 0])
        self.about.append(about)
        for i, label in enumerate(LABELS):
            empty = MOUNT if i < DRIVES else ROM
            text = {UNMOUNTED: empty, CLEAN: self.files[i], UNSAVED: SAVING}[self.state[i]]
            room = WIDTH - 2 - len(label % "")
            self.lines.append(label % (text if len(text) <= room else text[:room - 3] + "..."))


def script():
    m = Menu()
    m.draw("nothing is mounted")
    for i, name in enumerate(NAMES):
        m.mount(i, name)
        m.draw("%s is mounted" % name)

    for names in (NAMES, LONG):
        for order in itertools.permutations(range(DRIVES)):
            for i in range(DRIVES):
                m.mount(i, names[i])
            m.draw("all drives are mounted")
            for i in range(DRIVES):
                m.set(i, UNSAVED)
                m.draw("drive %d saves as well" % i)
            m.draw("the menu is drawn again")
            for i in order:
                m.set(i, CLEAN)
                m.draw("drive %d is ready, order %s" % (i, order))
                m.draw("and again")

        # The menu is not drawn between the mount and the first change of the data
        for drives in ([0], [1, 2], [0, 1, 2]):
            for i in drives:
                m.mount(i, names[(i + 1) % DRIVES])
                m.set(i, UNSAVED)
            m.draw("drives %s were mounted by a shortcut and save" % drives)
            for i in reversed(drives):
                m.set(i, CLEAN)
                m.draw("drive %d is ready" % i)

    for i in range(DRIVES):
        m.set(i, UNMOUNTED)
        m.draw("drive %d is unmounted" % i)
    m.mount(1, NAMES[1])
    m.draw("and a drive is mounted again")
    return m


def code():
    """OPTM_CB_SHOW, M2M$RPL_S and the check of the memory in HELP_MENU."""
    text = routine("options.asm", "OPTM_CB_SHOW")
    text, found = re.subn(r"MOVE +M2M\$RAMROM_DATA, R8( *\n +RSUB +_OPTM_CBS_REPL)", r"RSUB    TB_TEXT, 1\1", text)
    if found != 3:
        raise TestbedError("options.asm: OPTM_CB_SHOW reads %d texts of config.vhd, not 3" % found)
    check = re.findall(r"^ +MOVE +OPTM_SCOUNT, R11 .*\n(?:(?: .*)?\n)*?(?=_HLP_HEAP2_OK )", routine("options.asm", "HELP_MENU"),
                       re.M)
    if len(check) != 1:
        raise TestbedError("options.asm: the check of OPTM_HEAP_SIZE is not where it was")
    text += "TB_HEAP_CHECK\n" + check[0] + "_HLP_HEAP2_OK   RET\n" + routine("tools.asm", "M2M$RPL_S")
    return text.replace("M2M$RAMROM_DEV", "TB_DEVICE").replace("M2M$RAMROM_4KWIN", "TB_WINDOW")


def test():
    m = script()
    constants = {"TB_DRIVES": DRIVES, "TB_SUBMENUS": SUBMENUS, "TB_ROMS": ROMS, "TB_WIDTH": WIDTH,
                 "TB_LINES": len(LABELS), "TB_PARK_SIZE": DRIVES * WIDTH}
    lines = ["%-15s .EQU    %d" % item for item in constants.items()]
    lines += words("SIZES", *SIZES, [0xFFFF]) + words("STEPS", *m.steps, [0])
    lines += words("TB_LABELS", ["LABEL_%d" % i for i in range(len(LABELS))], [0])
    for name, text in [("S_MOUNT", MOUNT), ("S_SAVING", SAVING), ("S_CRTROM", ROM)] + \
            [("LABEL_%d" % i, text) for i, text in enumerate(LABELS)] + \
            [("NAME_%d" % i, text) for i, text in enumerate(m.names)]:
        lines += [name, '                .ASCII_W "%s"' % text]
    got = run("drive_lines_test", files={"drive_lines_code.asm": code(), "drive_lines_steps.asm": source(lines)})

    memory = []
    for drives, submenus, roms, width, size in SIZES:
        need = (2 * drives + submenus + roms) * width
        fatal = "FATAL %04X " % (need - size) if need > size else ""
        memory.append("%04X %s%04X" % (need, fatal, 0x1000 + (drives + submenus + roms) * width))
    start = len(memory) + 1
    results = [compare("the memory for the lines", memory, got[:start - 1])]
    for i, about in enumerate(m.about):
        now = slice(i * len(LABELS), (i + 1) * len(LABELS))
        if m.lines[now] != got[start:][now]:
            results.append(compare(about, m.lines[now], got[start:][now]))
    results.append(compare("%d times the lines of the menu" % len(m.about), m.lines, got[start:]))
    return results


if __name__ == "__main__":
    report(test)
