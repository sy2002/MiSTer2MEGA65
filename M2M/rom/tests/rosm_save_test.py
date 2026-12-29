#!/usr/bin/env python3
"""Test of the check in ROSM_SAVE (../options.asm) for unsaved data in drives.

The check asks each virtual drive. It has to come to an end for every number of
drives, and it has to find the one drive that has unsaved data.

done by sy2002 in 2026 and licensed under GPL v3
"""

from testbed import compare, report, routine, run

NONE = 0xFFFF


def test():
    code = routine("options.asm", "ROSM_SAVE") + routine("vdrives.asm", "VD_ACTIVE")
    expected = []
    for drives in range(16):
        for dirty in [NONE] + list(range(drives)):
            expected.append("%04X %04X %s" % (drives, dirty, "SAVE" if dirty == NONE else "WAIT"))
    return [compare("0 to 15 drives", expected, run("rosm_save_test", files={"rosm_save_code.asm": code}))]


if __name__ == "__main__":
    report(test)
