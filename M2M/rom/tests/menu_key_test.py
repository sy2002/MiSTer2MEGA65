#!/usr/bin/env python3
"""A function key that opens and closes the menu does nothing else.

A core can let the user open the menu with F9, F11 or F13 (osm_key_a_o in
mega65.vhd). Then one press of the key arrives twice: as the key of the menu and
as the function key, which may also have a keyboard shortcut. The complete
firmware runs in the emulator (shell_emu.py). The shortcut must run neither when
the menu opens nor when it closes, but it still works on its own.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from mkfat32 import Fat32
from shell_emu import CLOSE, SELECTED, START, Card, Core, Shell, User
from testbed import compare, report

MENU = [
    (" One", 1 | SELECTED | START),
    (" Two", 1),
    (" Close Menu", CLOSE),
]
CALLBACKS = {
    # Print "ACTION <0 to 5>" for F9 to F14
    "SC_KEY": """ MOVE    R8, @--SP
                MOVE    TB_ACTION, R8
                SYSCALL(puts, 1)
                MOVE    @SP, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET""",
}
CODE = """
TB_ACTION       .ASCII_W "ACTION "
"""


def test():
    results = []
    with Shell(Core(MENU, callbacks=CALLBACKS, code=CODE)) as shell:
        def actions(*keys):
            user = User()
            for key in keys:
                user.press(key)
            trace = shell.run(user.wait(1000).screen(), card=Card(Fat32()))
            return [int(number, 16) for number in re.findall(r"^ACTION (\w{4})$", trace.console, re.M)], len(trace.of("OPEN"))

        for number, key in enumerate(("F9", "F11", "F13")):
            menu = "HELP+" + key
            results += [
                compare(key + " opens the menu", ([], 1), actions(menu)),
                compare(key + " opens and closes the menu", ([], 1), actions(menu, menu)),
                compare(key + " with Shift", ([], 1), actions("SHIFT+" + menu, "SHIFT+" + menu)),
                compare(key + " closes the menu, then it is pressed again", ([], 2), actions(menu, menu, menu)),
            ]
        results += [
            compare("a function key that is not the menu key has its action", ([1 * 2, 0], 0), actions("F11", "F9")),
            compare("also after the menu", ([4], 1), actions("HELP+F9", "HELP+F9", "F13")),
            compare("a function key in the open menu does nothing", ([], 1), actions("HELP", "F11", "HELP")),
        ]
    return results


if __name__ == "__main__":
    report(test)
