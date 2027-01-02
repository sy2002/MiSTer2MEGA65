#!/usr/bin/env python3
"""Test of the places in which the Shell connects the keyboard shortcuts.

The other tests call shortcuts.asm and HANDLE_MOUNTING themselves. This one
looks at ../shell.asm and ../vdrives.asm: the Shell initializes the shortcuts
before its main loop starts, the main loop offers each key to the shortcuts and
then to the menu, and VD_INIT clears the variables of HANDLE_MOUNTING.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re

from testbed import HERE, TestbedError, compare, report, routine, run

F9, HELP = 0x0400, 0x0080

# Routines that the test program has
OWN = ["KEYB$GETKEY", "SC$MAIN", "HELP_MENU"]


def cut(file_name, pattern):
    with open(os.path.join(HERE, "..", file_name)) as f:
        found = re.findall(pattern, f.read(), re.M | re.S)
    if len(found) != 1:
        raise TestbedError("%s: the code is not where it was" % file_name)
    return found[0]


def calls(code):
    return re.findall(r"^\S*[ \t]+RSUB[ \t]+(\S+),", code, re.M)


def test():
    start = cut("shell.asm", r"^START_SHELL\s.*?(?=^MAIN_LOOP\s)")
    loop = cut("shell.asm", r"^MAIN_LOOP\s.*?RBRA +MAIN_LOOP, 1\n")
    # HM_KEYREAD can stand behind these variables and needs no value
    variables = cut("shell_vars.asm", r"^OPTM_DIRECT\s[^\n]*\n(?:(?!HM_KEYREAD)[^;\n][^\n]*\n)*")
    code = loop + routine("vdrives.asm", "VD_INIT")
    code += "".join("%-15s RET\n" % name for name in sorted(set(calls(loop)) - set(OWN)))
    got = run("main_loop_test", files={"main_loop_code.asm": code, "main_loop_vars.asm": variables})
    keys = ["%s %04X" % (who, key) for key in (F9, HELP) for who in ("SHORTCUTS", "MENU")] + ["SHORTCUTS 0000"]
    return [
        compare("the shortcuts are initialized once", ["SC$INIT"], [name for name in calls(start) if name == "SC$INIT"]),
        compare("VD_INIT clears its variables", ["NOT ZERO 0000"], got[:1]),
        compare("the main loop offers each key to both", keys, got[1:]),
    ]


if __name__ == "__main__":
    report(test)
