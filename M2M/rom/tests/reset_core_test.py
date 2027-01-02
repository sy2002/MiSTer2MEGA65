#!/usr/bin/env python3
"""Test of M2M$RESET_CORE (../tools.asm), the soft reset of the machine.

The complete firmware runs in the emulator (shell_emu.py) with a core that resets
the machine by a keyboard shortcut and by a menu line. The test measures the
time between the two changes of the reset bit, and looks at the other bits of
M2M$CSR and at the registers. While a drive has unsaved data, the core has to
wait, as the comment of the routine says. This includes a block that the drive
hands in when the Shell has already seen the key.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_action_test import ACTION, shortest_pulse
from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, SELECTED, START, Card, Core, Shell, User
from testbed import compare, report

RESET = 0x0001                                          # M2M$CSR_RESET
MENU = [
    (" Drive:%s", DRIVE | 1 | START),
    (" One", 2 | SELECTED),
    (" Reset", ACTION | 3),
    (" Close Menu", CLOSE),
]
CALLBACKS = {
    "SC_KEY": " RSUB TB_RESET, 1\n AND 0xFFFB, SR\n RET",
    "OSM_SEL_POST": """ CMP     3, R8
                RBRA    TB_POST_1, !Z
                RSUB    TB_RESET, 1
TB_POST_1       XOR     R8, R8
                XOR     R9, R9
                RET""",
}
# Print "CSR <before> <after>", "DIRTY", or "CHANGED" if a register is not as before
CODE = """
TB_RESET        SYSCALL(enter, 1)
                RSUB    HANDLE_IO, 1
                RSUB    VD_ANY_DIRTY, 1
                RBRA    TB_DIRTY, C
                MOVE    M2M$CSR, R0
                MOVE    @R0, R1
                MOVE    0x1111, R8
                MOVE    0x2222, R9
                MOVE    0x3333, R10
                RSUB    M2M$RESET_CORE, 1
                MOVE    @R0, R2
                CMP     0x1111, R8
                RBRA    TB_CHANGED, !Z
                CMP     0x2222, R9
                RBRA    TB_CHANGED, !Z
                CMP     0x3333, R10
                RBRA    TB_CHANGED, !Z
                MOVE    TB_CSR, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_RESET_END, 1
TB_DIRTY        MOVE    TB_WAIT, R8
                SYSCALL(puts, 1)
                RBRA    TB_RESET_END, 1
TB_CHANGED      MOVE    TB_LOST, R8
                SYSCALL(puts, 1)
TB_RESET_END    SYSCALL(leave, 1)
                RET

TB_CSR          .ASCII_W "CSR "
TB_WAIT         .ASCII_W "DIRTY\\n"
TB_LOST         .ASCII_W "CHANGED\\n"
"""


def pulses(trace):
    """The lengths of all resets behind the command stamp, in microseconds."""
    found, start = [], None
    for event, time in zip(trace.events, trace.events[1:]):
        if event in ("RESET", "RUN") and time.startswith("AT "):
            if event == "RESET":
                start = int(time.split()[1])
            else:
                found.append(int(time.split()[1]) - start)
    return found


def test():
    fat = Fat32()
    fat.add_file("/one.d64", b"1" * 1024)
    with Shell(Core(MENU, drives=1, callbacks=CALLBACKS, code=CODE)) as shell:
        # Without a drive: by a shortcut while the menu is closed, and by the line in the open menu
        trace = shell.run(User().do("stamp").press("F9", "HELP", "DOWN", "DOWN", "RETURN").screen())
        # A block comes when the Shell has seen the key, too late for its last HANDLE_IO: no reset before it is saved
        user = User().press("HELP", "RETURN", "RETURN", "HELP").do("late write 0 55").press("F9").wait(4000)
        user.press("HELP", "DOWN", "DOWN").do("late write 0 66").press("RETURN").wait(4000).press("RETURN")
        dirty = shell.run(user, card=Card(fat))
    shortest = shortest_pulse() / 50
    lengths = pulses(trace)
    states = [tuple(int(word, 16) for word in m) for m in re.findall(r"^CSR (\w{4})(\w{4})$", trace.console, re.M)]
    print("     resets with %s us" % ", ".join(map(str, lengths)))
    return [
        compare("a shortcut and a menu line reset the machine", 2, len(lengths)),
        compare("each reset is long enough for a slow clock", True, bool(lengths) and all(shortest <= t <= 3 * shortest for t in lengths)),
        compare("the other bits of M2M$CSR stay, and the machine runs", [True] * 2, [a == b and not b & RESET for a, b in states]),
        compare("no register changes", 0, trace.console.count("CHANGED")),
        compare("the menu stays open", "Reset", trace.screens[0] and trace.screens[0].selected),
        compare("no reset while a drive has unsaved data", 2, dirty.console.count("DIRTY")),
        compare("then the data is saved, and the next try works", ["SAVED DRIVE 0"] * 2 + ["RESET", "RUN"],
                dirty.of("SAVED", "LOST", "RESET", "RUN")[-4:]),
    ]


if __name__ == "__main__":
    report(test)
