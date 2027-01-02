#!/usr/bin/env python3
"""Test of HANDLE_DRV_RD and HANDLE_DRV_WR (../shell.asm).

A block travels from the disk image to the drive. The drive changes it, and it
travels back. No byte may get lost on the way, and the drive has to keep what
it has written. The acknowledge of a write has the value 3, which tells
vdrives.vhd that the drive may have given up meanwhile (VD_ACK_WR). If a reset
ends the request before the address was read, the block goes nowhere.

done by sy2002 in 2026 and licensed under GPL v3
"""

from testbed import compare, report, routine, run


def test():
    code = routine("shell.asm", "HANDLE_DRV_RD") + routine("shell.asm", "HANDLE_DRV_WR")
    got = run("drive_block_test", files={"drive_block_code.asm": code})
    return [
        compare("read a block", ["READ: WRONG IN DRIVE 0000 WRITE ENABLE 0000 ACK 0001 0000"], got[:1]),
        compare("write a block", ["WRITE: WRONG IN IMAGE 0000 WRONG IN DRIVE 0000 ACK 0003 0000"], got[1:2]),
        compare("a reset during the questions", ["RESET: WRONG IN IMAGE 0000 ACK 0000 0000"], got[2:]),
    ]


if __name__ == "__main__":
    report(test)
