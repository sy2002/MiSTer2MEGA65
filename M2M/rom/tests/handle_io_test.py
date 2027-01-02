#!/usr/bin/env python3
"""Test of HANDLE_IO (../shell.asm), the heartbeat of the Shell.

HANDLE_IO notices that the SD card was changed, gives the core a time slice
and serves the virtual drives. handle_io_test.asm calls it again and again with
the states of the drives that stand here: three drives, none at all (the core
still gets its time slice) and fifteen, the largest number.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import source, words
from testbed import compare, report, routine, run

IDLE = (0, 0, 0, 0, 0)
READ = (1, 0, 0, 0, 0)      # the core wants to read a block
WRITE = (0, 1, 0, 0, 0)     # the core has written a block
DIRTY = (0, 0, 1, 0, 0)     # there is data to save, but the core may still be writing
READY = (0, 0, 1, 0, 1)     # there is data to save, and the waiting time is over
SAVING = (0, 0, 1, 1, 1)    # the Shell has already saved a part of it

EXTERNAL_CARD = 0x0010

# Per call: what happens, the SD card, three drives, and what HANDLE_IO does
THREE = [
    ("nothing to do", 0, [IDLE, IDLE, IDLE], "CORE 0000 SD 0000"),
    ("one drive reads", 0, [IDLE, READ, IDLE], "CORE 0000 READ 0001 SD 0000"),
    ("all of them work", 0, [READ, WRITE, READ], "CORE 0000 READ 0000 READ 0002 WRITE 0001 SD 0000"),
    ("one drive has to wait", 0, [IDLE, DIRTY, IDLE], "CORE 0000 SD 0000"),
    ("one drive saves", 0, [IDLE, IDLE, READY], "CORE 0000 FLUSH 0002 SD 0000"),
    ("three drives want to save: one starts", 0, [READY, READY, READY], "CORE 0000 FLUSH 0000 SD 0000"),
    ("the first one has to wait", 0, [DIRTY, READY, READY], "CORE 0000 FLUSH 0001 SD 0000"),
    ("the last one goes on until it is done", 0, [READY, DIRTY, SAVING], "CORE 0000 FLUSH 0002 SD 0000"),
    ("the SD card changes", EXTERNAL_CARD, [READ, IDLE, IDLE], "CORE 0001 READ 0000 SD 0001"),
    ("the flag stays", 0, [IDLE, IDLE, IDLE], "CORE 0001 SD 0001"),
]

NONE = [
    ("no drives: the core gets its time slice", 0, [], "CORE 0000 SD 0000"),
    ("no drives: the SD card changes", EXTERNAL_CARD, [], "CORE 0001 SD 0001"),
]

FIFTEEN = [
    ("15 drives: nothing to do", 0, [IDLE] * 15, "CORE 0000 SD 0000"),
    ("15 drives: the first and the last one work", 0, [READ] + [IDLE] * 13 + [WRITE],
     "CORE 0000 READ 0000 WRITE 000E SD 0000"),
    ("15 drives: all want to save, one starts", 0, [READY] * 15, "CORE 0000 FLUSH 0000 SD 0000"),
    ("15 drives: the last one goes on", 0, [READY] * 14 + [SAVING], "CORE 0000 FLUSH 000E SD 0000"),
]


def play(calls):
    drives = len(calls[0][2])
    table = [[card] + [word for drive in states for word in drive] for _, card, states, _ in calls]
    got = run("handle_io_test", files={
        "handle_io.asm": routine("shell.asm", "HANDLE_IO"),
        "handle_io_calls.asm": source(
            ["TB_ENTRY_SIZE .EQU %d" % (drives * len(IDLE))] + words("VDRIVES_NUM", [drives])
            + words("CALLS", *table) + ["CALLS_END"]),
    })
    got += [""] * (len(calls) - len(got))
    return ([compare(call[0], [call[3]], [line]) for call, line in zip(calls, got)]
            + [compare("nothing else is printed", [], got[len(calls):])])


def test():
    return play(THREE) + play(NONE) + play(FIFTEEN)


if __name__ == "__main__":
    report(test)
