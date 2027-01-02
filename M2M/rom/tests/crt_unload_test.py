#!/usr/bin/env python3
"""Test of CRTROM_M_UNLD and CRTROM_G_ID (../crts-and-roms.asm): unload a
cartridge or ROM, and find the one that belongs to a menu group.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import source, words
from testbed import compare, report, routine, run

DEVICES = [0x0105, 0x0106, 0x0107, 0x0108]  # one per ROM
PLAIN = 3                                   # the ROM without a control register
MENU_GROUPS = [0x8021, 0x8007, 0x80FE, 0x8011]  # with the flags of the menu
STATUS, IDLE = 0x7000, 0x0000               # CRTROM_CSR_STATUS and _ST_IDLE

# ROM, and how often its parser is busy; 0xFFFF: a device without a parser
UNLOADS = [(0, 0), (1, 1), (2, 1000), (1, 0xFFFF), (PLAIN, 0xFFFF)]
GROUPS = [0x21, 0x07, 0xFE, 0x22, 0x00, 0x11]


def test():
    lines = ["TB_ROMS         .EQU    %d" % len(DEVICES), "TB_PLAIN        .EQU    %d" % PLAIN] + words("CRTROM_MAN_DEV", DEVICES)
    lines += words("ROM_GROUPS", MENU_GROUPS) + words("UNLOADS", sum(UNLOADS, ()), [0xFFFF])
    lines += words("GROUPS", GROUPS, [0xFFFF])
    code = "".join(routine("crts-and-roms.asm", name) for name in ("CRTROM_CHK_NO", "CRTROM_M_UNLD", "CRTROM_G_ID"))
    code += "\n".join(["_CRMN_C0        AND     0xFFFB, SR", "                RBRA    _CRMN_RET, 1",
                       "_CRMN_C1        OR      0x0004, SR", "_CRMN_RET       DECRB", "                RET", ""])

    expected = []
    for rom, busy in UNLOADS:
        if rom != PLAIN:
            expected.append("WRITE %04X %04X %04X" % (DEVICES[rom], STATUS, IDLE))
        expected += ["UNLOADED %04X%s" % (rom, " LATE" if busy == 0xFFFF and rom != PLAIN else ""),
                     "LOADED %04X %04X %04X %04X" % tuple(int(i != rom) for i in range(4))]
    for group in GROUPS:
        found = [i for i, word in enumerate(MENU_GROUPS) if word & 0xFF == group]
        expected.append("GROUP %04X %04X %04X" % ((group, 4, found[0]) if found else (group, 0, group)))
    return [compare("unload and find", expected, run("crt_unload_test", files={"crt_unload_code.asm": code + source(lines)}))]


if __name__ == "__main__":
    report(test)
