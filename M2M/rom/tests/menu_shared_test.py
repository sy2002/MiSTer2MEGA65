#!/usr/bin/env python3
"""Test of switches that share a menu group.

The complete firmware runs in the emulator (shell_emu.py) with four switches that
have the number 3, two of them always visible and two that depend on another
group. A user switches them, the settings are saved, and the core starts again.
Each switch has to keep its own mark, bit and byte. OSM_SEL_POST gets the same
number for all of them, so it reads the bits.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import dep
from mkfat32 import Fat32
from shell_emu import CLOSE, LINE, SELECTED, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

SHARED = SINGLE | 3
MENU = [
    (" PAL", 1 | SELECTED | START),
    (" NTSC", 1),
    ("", LINE),
    (" Left", SHARED),
    (" Right", SHARED | SELECTED),
    (" Other", SINGLE | 2),
    (" PAL only", SINGLE | 4 | dep(1, 0) << 17),        # these two share the number 4
    (" NTSC only", SINGLE | 4 | dep(1, 1) << 17),
    (" Close Menu", CLOSE),
]

CALLBACKS = {
    # Print "POST <group> <on or off> <bits 0 to 15 of the menu>"
    "OSM_SEL_POST": """ SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    TB_POST, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    M2M$CFM_ADDR, R1
                MOVE    0, @R1
                MOVE    M2M$CFM_DATA, R1
                MOVE    @R1, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    # F9 selects the number 3
    "SC_KEY": """ MOVE    R8, @--SP
                MOVE    3, R8
                RSUB    SC$PRESS, 1
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET""",
}
CODE = """
TB_POST         .ASCII_W "POST "
"""


def bits(*lines):
    return [int(i in lines) for i in range(len(MENU))]


def test():
    fat = Fat32()
    fat.add_file("/settings", b"\xff" * len(MENU))
    card = Card(fat)
    with Shell(Core(MENU, callbacks=CALLBACKS, code=CODE)) as shell:
        user = User().press("HELP").screen().settings()                             # 0
        user.press("DOWN", "DOWN", "RETURN").screen().settings()                    # 1: Left on
        user.press("DOWN", "RETURN").screen().settings()                            # 2: Right off
        user.press("DOWN", "DOWN", "RETURN").screen().settings()                    # 3: PAL only on
        user.press("HELP")
        first = shell.run(user, card=card)
        saved = list(card.read("/settings"))
        # NTSC hides "PAL only" and shows "NTSC only". Then a shortcut.
        user = User().settings().press("HELP").screen().press("DOWN", "RETURN").screen().settings()
        user.press("HELP", "F9").settings()
        second = shell.run(user, card=card)
    s, got = first.screens, [state[:len(MENU)] for state in first.settings]
    again = [state[:len(MENU)] for state in second.settings]
    posts = [line.split()[1] for line in first.console.split("\n") if line.startswith("POST ")]
    return [
        compare("the menu", ["*PAL", " NTSC", "=Right", "=PAL only"], [s[0].lines[i] for i in (0, 1, 4)] + [s[3].lines[6]]),
        compare("Left is switched on, Right stays on", [["=Left", "=Right"], bits(0, 3, 4)], [s[1].lines[3:5], got[1]]),
        compare("Right is switched off, Left stays on", [["=Left", " Right"], bits(0, 3)], [s[2].lines[3:5], got[2]]),
        compare("the callback gets the number and on or off, and finds the switch in the bits",
                ["000300010019", "000300000009", "000400010049"], posts),
        compare("each switch has its own byte in the settings file", bits(0, 3, 6), saved),
        compare("the next start: every switch is as before", [bits(0, 3, 6), ["=Left", " Right", " Other", "=PAL only"]],
                [again[0], second.screens[0].lines[3:7]]),
        compare("switches with one number can be visible at different times", [" NTSC only", bits(1, 3, 6)], [second.screens[1].lines[6], again[1]]),
        compare("a shortcut selects the first of them", bits(1, 6), again[2]),
    ]


if __name__ == "__main__":
    report(test)
