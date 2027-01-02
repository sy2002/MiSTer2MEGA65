#!/usr/bin/env python3
"""What the callbacks OSM_SEL_PRE and OSM_SEL_POST get in R8, R9 and R10.

The complete firmware runs in the emulator (shell_emu.py). A user selects a line
of each kind, with Return, with Space and by a keyboard shortcut, and the two
callbacks print their registers. The comment above OSM_SEL_POST in
CORE/m2m-rom/m2m-rom.asm promises what the test expects.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, HELP, ROM, ROM_DEVICES, SELECTED, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

RETURN, SPACE = 3, 5                                    # OPTM_KEY_SELECT, OPTM_KEY_SELALT
MENU = [
    (" One", 1 | SELECTED | START),
    (" Two", 1),
    (" Switch", SINGLE | 2),
    (" Drive:%s", DRIVE | 3, "DRIVE"),
    (" ROM:%s", ROM | 4, "ROM"),
    (" Keys", HELP | 5),
    (" Close Menu", CLOSE),
]

# Print the registers and change them all: the Shell must not rely on what a callback leaves behind
PRINT = """ MOVE    R8, @--SP
                MOVE    R8, R11
                MOVE    %s, R8
                SYSCALL(puts, 1)
                MOVE    R11, R8
                SYSCALL(puthex, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                MOVE    OSM_DRIVE, R8           ; the state of the two lines with files
                RSUB    M2M$GET_SETTING, 1
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    OSM_ROM, R8
                RSUB    M2M$GET_SETTING, 1
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                ADD     1, SP
                XOR     R8, R8
                XOR     R9, R9
                MOVE    0x7777, R10
                MOVE    0x7777, R11
                MOVE    0x7777, R12
                RET"""
CALLBACKS = {
    "OSM_SEL_PRE": PRINT % "TB_PRE",
    "OSM_SEL_POST": PRINT % "TB_POST",
    "SC_KEY": """ MOVE    R8, @--SP                       ; F9: Switch, F11: Drive
                CMP     2, R8
                RBRA    TB_F11, Z
                MOVE    2, R8
                RBRA    TB_KEY, 1
TB_F11          MOVE    3, R8
TB_KEY          RSUB    SC$PRESS, 1
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET""",
}
CODE = """
TB_PRE          .ASCII_W "PRE "
TB_POST         .ASCII_W "POST "
"""


def test():
    fat = Fat32()
    for name in ("one.d64", "two.d64"):
        fat.add_file("/" + name, b"1" * 1024)
    pages = [["welcome"], ["help"]]
    down = ["DOWN"]
    steps = [                                           # keys, group, item, key, state of Drive and ROM behind the selection
        ("the second item of a choice, Return", ["HELP"] + down + ["RETURN"], 1, 1, RETURN, 0, 0),
        ("the first item of a choice, Space", ["UP", "SPACE"], 1, 0, SPACE, 0, 0),
        ("a switch on, Space", down * 2 + ["SPACE"], 2, 1, SPACE, 0, 0),
        ("a switch off, Return", ["RETURN"], 2, 0, RETURN, 0, 0),
        ("a drive, Return, and a file", down + ["RETURN", "RETURN"], 3, 1, RETURN, 1, 0),
        ("a drive that has a file, Return, and another one", ["RETURN"] + down + ["RETURN"], 3, 0, RETURN, 1, 0),
        ("a drive that has a file, Space unmounts it", ["SPACE"], 3, 0, SPACE, 0, 0),
        ("a drive, Return, and the user leaves the file browser", ["RETURN", "RUNSTOP"], 3, 1, RETURN, 0, 0),
        ("a ROM, Return, and a file", down + ["RETURN", "RETURN"], 4, 1, RETURN, 0, 1),
        ("a ROM that is loaded, Space, and another file", ["SPACE"] + down + ["RETURN"], 4, 0, SPACE, 0, 1),
        ("a help line, Space", down + ["SPACE", "SPACE"], 5, 1, SPACE, 0, 1),
        ("a help line, Return", ["RETURN", "SPACE"], 5, 1, RETURN, 0, 1),
        ("Close Menu, Return", down + ["RETURN"], 0xFF, 0, RETURN, 0, 1),
        ("a shortcut for a switch", ["F9"], 2, 1, RETURN, 0, 1),
        ("a shortcut for a drive, and a file", ["F11", "RETURN"], 3, 1, RETURN, 1, 1),
    ]
    with Shell(Core(MENU, drives=1, roms=1, callbacks=CALLBACKS, code=CODE, pages=pages)) as shell:
        user = User()
        for step in steps:
            user.press(*step[1])
        trace = shell.run(user, card=Card(fat), roms=[ROM_DEVICES])
    calls = [(m.group(1),) + tuple(int(m.group(2)[i:i + 4], 16) for i in range(0, 20, 4))
             for m in re.finditer(r"^(PRE|POST) (\w{20})$", trace.console, re.M)]
    results = []
    for number, (what, _, group, item, key, drive, rom) in enumerate(steps):
        before, after = (calls[2 * number:2 * number + 2] + [None, None])[:2]
        results.append(compare(what + ": OSM_SEL_PRE", ("PRE", group, item, key), before and before[:4]))
        results.append(compare(what + ": OSM_SEL_POST", ("POST", group, item, key, drive, rom), after))
    return results + [compare("no other call", 2 * len(steps), len(calls)), compare("the end of the script", "END", trace.end)]


if __name__ == "__main__":
    report(test)
