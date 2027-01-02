#!/usr/bin/env python3
"""The core refuses a selection in the menu: OSM_SEL_PRE returns OSM_SEL_CANCEL.

The complete firmware runs in the emulator (shell_emu.py) with a core that
refuses "Three", "Locked", the submenu line "Deep" and the drive. The menu has to
look as before, the settings must not change, OSM_SEL_POST must not run, and the
file browser must not open. One of the refused lines is the mother of a dependent
line, which has to stay hidden.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import dep
from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, SELECTED, SINGLE, START, SUBMENU, Card, Core, Shell, User
from testbed import compare, report

MENU = [
    (" One", 1 | SELECTED | START),
    (" Two", 1),
    (" Three", 1),
    (" Locked", SINGLE | 2),
    (" Shy", SINGLE | 3 | dep(2, 1) << 17),            # visible while "Locked" is on
    (" Sub: %s", SUBMENU),
    (" Flat", 4 | SELECTED),
    (" Deep", 4),
    (" Back", SUBMENU | CLOSE),
    (" Free", SINGLE | 5),
    (" Drive:%s", DRIVE | 6),
    (" Close Menu", CLOSE),
]

CALLBACKS = {
    # R8: group, R9: item of the group
    "OSM_SEL_PRE": """ INCRB
                MOVE    R8, R0
                SHL     8, R0
                OR      R9, R0
                MOVE    TB_REFUSED, R1
TB_PRE_1        MOVE    @R1++, R2
                RBRA    TB_PRE_GO, Z
                CMP     R0, R2
                RBRA    TB_PRE_1, !Z
                MOVE    OSM_SEL_CANCEL, R8
                XOR     R9, R9
                DECRB
                RET
TB_PRE_GO       XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    "OSM_SEL_POST": """ MOVE    TB_POST, R8
                SYSCALL(puts, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    "SC_KEY": """ SYSCALL(enter, 1)                       ; F9: Locked, F11: Free
                MOVE    2, R9
                CMP     0, R8
                RBRA    TB_KEY_1, Z
                MOVE    5, R9
TB_KEY_1        MOVE    R9, R8
                RSUB    SC$PRESS, 1
                MOVE    R8, R0                          ; 1: selected, 0: refused
                MOVE    TB_PRESS, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                AND     0xFFFB, SR
                SYSCALL(leave, 1)
                RET""",
}
CODE = """
TB_REFUSED      .DW     0x0102, 0x0201, 0x0401, 0x0601, 0
TB_POST         .ASCII_W "POST\\n"
TB_PRESS        .ASCII_W "SC$PRESS returns "
"""


def test():
    with Shell(Core(MENU, drives=1, callbacks=CALLBACKS, code=CODE)) as shell:
        user = User().press("HELP").screen().settings()                     # 0
        user.press("DOWN", "DOWN", "RETURN").screen().settings()            # 1: Three
        user.press("DOWN", "RETURN").screen().settings()                    # 2: Locked
        user.press("DOWN", "RETURN", "DOWN", "RETURN").screen().settings()  # 3: Deep
        user.press("RUNSTOP").screen()                                      # 4: back in the main menu
        user.press("UP", "UP", "UP", "RETURN").screen().settings()          # 5: Two
        user.press("UP", "UP", "UP", "RETURN").screen().settings()          # 6: the drive
        user.press("HELP", "F9").screen().settings()                        # 7: Locked, without the menu
        user.press("F11").settings()                                        # 8: Free, without the menu
        trace = shell.run(user, card=Card(Fat32()))
    s, bits = trace.screens, trace.settings
    first = s[0].lines[:8]
    return [
        compare("the menu", ["*One", " Two", " Three", " Locked", " Sub: Flat", " Free", " Drive:<Mount Drive>", " Close Menu"], first),
        compare("Three is refused", [first, "Three", bits[0]], [s[1].lines[:8], s[1].selected, bits[1]]),
        compare("Locked is refused, Shy stays hidden", [first, "Locked", bits[0]], [s[2].lines[:8], s[2].selected, bits[2]]),
        compare("Deep is refused in the submenu", [["*Flat", " Deep", " Back"], "Deep", bits[0]], [s[3].lines[:3], s[3].selected, bits[3]]),
        compare("the main menu is the same", first, s[4].lines[:8]),
        compare("Two is accepted", [[" One", "*Two", " Three"], [0, 1]], [s[5].lines[:3], bits[4][:2]]),
        compare("the drive is refused, no file browser", [s[5].lines, "Drive:<Mount Drive>", bits[4]], [s[6].lines, s[6].selected, bits[5]]),
        compare("a shortcut is refused, the menu stays closed", [None, bits[4]], [s[7], bits[6]]),
        compare("the menu opened once, not for the shortcuts", 1, len(trace.of("OPEN"))),
        compare("SC$PRESS returns 0 for the refused line and 1 for the accepted one", ["0000", "0001"],
                re.findall(r"^SC\$PRESS returns (\w+)", trace.console, re.M)),
        compare("a shortcut is accepted", [9], [i for i in range(len(MENU)) if bits[6][i] != bits[7][i]]),
        compare("OSM_SEL_POST ran for the accepted lines only", 2, trace.console.count("POST")),
        compare("the end of the script", "END", trace.end),
    ]


if __name__ == "__main__":
    report(test)
