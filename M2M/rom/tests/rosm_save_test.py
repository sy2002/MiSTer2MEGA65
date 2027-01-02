#!/usr/bin/env python3
"""Test of the checks at the beginning of ROSM_SAVE (../options.asm).

ROSM_SAVE asks each virtual drive for unsaved data. This has to come to an end
for every number of drives, and it has to find the one drive that has some.
Without unsaved data it looks for changes of the settings. A keyboard shortcut
can force it to save without this look (ROSM_FORCE is 1), and it has to notice
when that was not possible (ROSM_FORCE is 2).

done by sy2002 in 2026 and licensed under GPL v3
"""

from testbed import compare, report, routine, run

NONE = 0xFFFF


def test():
    code = routine("options.asm", "ROSM_SAVE").replace("SYSCALL(f32_fseek, 1)", "RSUB TB_SEEK, 1")
    code += routine("vdrives.asm", "VD_ACTIVE")
    expected = []
    for drives in range(16):
        for dirty in [NONE] + list(range(drives)):
            expected.append("%04X %04X %s 0000" % (drives, dirty, "SAVE" if dirty == NONE else "WAIT"))
            expected.append("%04X %04X %s" % (drives, dirty, "FORCED 0001" if dirty == NONE else "WAIT 0002"))
    return [compare("0 to 15 drives", expected, run("rosm_save_test", files={"rosm_save_code.asm": code}))]


if __name__ == "__main__":
    report(test)
