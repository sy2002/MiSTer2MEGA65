#!/usr/bin/env python3
"""Test of _OPTM_GK_MNT and _OPTM_GK_CRTROM (../options.asm).

They update the menu when a drive was unmounted or a ROM was loaded without the
menu. The data of the menu always follows, but the menu is only drawn if it is
visible.

done by sy2002 in 2026 and licensed under GPL v3
"""

import re

from menu_model import source, words
from testbed import TestbedError, compare, report, routine, run

DRIVE_LINES = [0x0005, 0x001F, 0x0030]
ROM_LINES = [0x0041, 0x0050]
END = 0xFFFF
CURSOR, SELECTED = 0x0123, 0x0001

# Is the menu invisible? Then the mounted drives, or the changes of ROMs
CALLS = [("drives", invisible, status) for invisible in (0, 1) for status in (0b000, 0b010, 0b101, 0b111)]
CALLS += [("ROMs", invisible, changes) for invisible in (0, 1)
          for changes in ([(0, 1)], [(1, 0)], [(0, 1), (1, 1)], [(1, 1), (0, 0), (1, 0)])]


def expected(kind, invisible, what):
    lines = []
    if kind == "drives":
        for drive, line in enumerate(DRIVE_LINES):
            mounted = what >> drive & 1
            bit = 1 << line % 16
            lines.append("SET %04X %04X" % (line, mounted))
            lines.append("BITS %04X %04X" % (line // 16, 0x5555 | bit if mounted else 0x5555 & ~bit))
    else:
        for rom, loaded in what:
            lines += ["SET %04X %04X" % (ROM_LINES[rom], loaded), "SETTING %04X %04X" % (ROM_LINES[rom], loaded)]
    if not invisible:
        lines += ["SHOW", "SELECT %04X %04X" % (CURSOR, SELECTED)]
    return lines + ["END"]


def code():
    """The two routines behind OPT_MENU_GETKEY. After each drive the program
    looks at the bits of the menu."""
    text = routine("options.asm", "OPT_MENU_GETKEY")
    text = text[text.index("_OPTM_GK_MNT    SYSCALL"):]
    text, found = re.subn(r"^_OPTM_GK_MNT_5 ", "_OPTM_GK_MNT_5  RSUB TB_BITS, 1\n                ", text, flags=re.M)
    if found != 1:
        raise TestbedError("options.asm: the label _OPTM_GK_MNT_5 is missing")
    return re.sub(r"M2M\$(CFM_\w+)", r"TB_\1", text)


def test():
    lines = words("DRIVE_LINES", DRIVE_LINES) + words("ROM_LINES", ROM_LINES)
    lines += ["TB_DRIVES       .EQU    %d" % len(DRIVE_LINES)]
    lines += words("CALLS", ["CALL_%d" % i for i in range(len(CALLS))], [0])
    for i, (kind, invisible, what) in enumerate(CALLS):
        name, data = ("_OPTM_GK_MNT", [what, 0]) if kind == "drives" else ("_OPTM_GK_CRTROM", sum(what, ()))
        lines += words("CALL_%d" % i, [name, invisible, *data, END])
    got = run("menu_update_test", files={"menu_update.asm": code() + source(lines)})

    blocks, block = [], []
    for line in got:
        block.append(line)
        if line == "END":
            blocks.append(block)
            block = []
    blocks += [[]] * (len(CALLS) - len(blocks))
    results = [compare("%s %s, %s" % (kind, what, "invisible" if invisible else "visible"),
                       expected(kind, invisible, what), block)
               for (kind, invisible, what), block in zip(CALLS, blocks)]
    return results + [compare("nothing else is printed", [], block + sum(blocks[len(CALLS):], []))]


if __name__ == "__main__":
    report(test)
