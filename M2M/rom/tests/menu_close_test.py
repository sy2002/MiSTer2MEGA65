#!/usr/bin/env python3
"""The drives of the machine work while the menu closes.

When the user closes the menu, the Shell waits a third of a second before it
connects the keyboard to the core again, so that the core does not see the key.
The complete firmware runs in the emulator (shell_emu.py) with a mounted disk
image. The core asks for a block at the moment of the key, and for a second one
when the Shell is already waiting. It has to get each block at once and not
after the waiting time, and the waiting time has to stay.

The menu key of this machine is F9 at the same time (osm_key_a_o in mega65.vhd).
Its shortcut must not run when the menu closes. The suite menu-key has all cases.

done by sy2002 in 2026 and licensed under GPL v3
"""

from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, SELECTED, SINGLE, START, Card, Core, Shell, User
from testbed import compare, report

MENU = [
    (" Drive:%s", DRIVE | 1 | START),
    (" One", 2 | SELECTED),
    (" Switch", SINGLE | 3),
    (" Close Menu", CLOSE),
]
# Print "ACTION" for a keyboard shortcut
SHORTCUT = """ MOVE    R8, @--SP
                MOVE    TB_ACTION, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET"""
CODE = """
TB_ACTION       .ASCII_W "ACTION\\n"
"""
EVENTS = ["KEY", "READ", "SERVED", "READ", "SERVED", "CONNECTED"]
WAIT = 335                                              # 1000 / 3 and a little more: what the Shell has always waited


def times(trace):
    """[(event, milliseconds), ...]"""
    events = trace.events
    return [(event, int(events[i + 1].split()[1]) / 1000) for i, event in enumerate(events[:-1]) if events[i + 1].startswith("AT ")]


def test():
    fat = Fat32()
    fat.add_file("/one.d64", b"1" * 1024)
    ways = [("Help", ["HELP"], ["HELP+F9"]), ("Run/Stop", ["HELP"], ["RUNSTOP"]), ("Close Menu", ["HELP", "UP"], ["RETURN"])]
    results = []
    with Shell(Core(MENU, drives=1, callbacks={"SC_KEY": SHORTCUT}, code=CODE)) as shell:
        waiting = shell.labels["_W333IO_L"] + 2         # behind the first HANDLE_IO of WAIT333MS_IO
        for name, before, key in ways:
            user = User().press("HELP", "RETURN", "RETURN", "HELP").press(*before).do("stamp")
            trace = shell.run(user.do("late read 0").at(waiting, "read", 0).press(*key).wait(1000), card=Card(fat))
            events = times(trace)
            names = [event.split()[0] for event, _ in events]
            results.append(compare("%s: the core gets two blocks, and then the keyboard" % name, EVENTS, names))
            results.append(compare("%s: no keyboard shortcut runs" % name, 0, trace.console.count("ACTION")))
            if names != EVENTS:
                continue
            _, read, served, read_2, served_2, connected = [time for _, time in events]
            print("     the blocks come after %.1f and %.1f ms, the keyboard after %.1f ms" % (served - read, served_2 - read_2, connected - read))
            results.append(compare("%s: the drive does not wait for the menu" % name, True, max(served - read, served_2 - read_2) < 30))
            results.append(compare("%s: the core does not see the key" % name, True, WAIT <= connected - read < WAIT + 50))
    return results


if __name__ == "__main__":
    report(test)
