#!/usr/bin/env python3
"""Test of the start of the core: START_SHELL (../shell.asm) and RP_SYSTEM_START
(../gencfg.asm).

RESET_KEEP in config.vhd decides when the core leaves the reset. If it leaves it
early, then the three switches *_AT_RESET decide which input devices it sees
before the main loop begins. A core that is kept in reset is never disconnected
from a device. The test tries all combinations and also a config.vhd that does
not know RESET_KEEP. The firmware must not write to any other address.

done by sy2002 in 2026 and licensed under GPL v3
"""

import itertools
import os
import re

from menu_model import source
from testbed import HERE, compare, report, routine, run, sysdef, variables

ROOT = os.path.join(HERE, "..", "..", "..")
TRAP = 0x1234

# The answer of config.vhd for RESET_KEEP
KEEP = 0                # true, and the answer of a config.vhd without this switch
RELEASE = 1             # false
UNKNOWN = 0xEEEE        # the answer of a device that does not know the address


def read(*path):
    with open(os.path.join(ROOT, *path)) as f:
        return f.read()


def expected(settings, bits, default):
    welcome, _, keep, *devices = settings
    inputs = [bits["CSR_KBD"], bits["CSR_JOY1"], bits["CSR_JOY2"]]
    # The scaler setting is 0 here: the firmware sets the mode, no automatic
    register = default & ~bits["CSR_ASCAL_AUTO"]
    end = register & ~bits["CSR_RESET"]
    if keep == RELEASE:
        register = end & ~sum(inputs) | sum(bit for bit, on in zip(inputs, devices) if on)
    return (["WELCOME %04X %04X" % (register, TRAP)] if welcome else []) + [
        "PREP_START %04X %04X" % (register, TRAP), "MAIN_LOOP %04X %04X" % (end, TRAP)]


def test():
    constants = sysdef()
    bits = {name: int(value, 0) for name, value in re.findall(r"^M2M\$(CSR_\w+)\s+\.EQU\s+(0x\w+)", constants, re.M)}
    default = int(re.search(r'constant CSR_DEFAULT\s.*x"(\w{4})"', read("M2M", "vhdl", "QNICE", "qnice.vhd")).group(1), 16)
    constants += "CSR_DEFAULT .EQU 0x%04X\n" % default

    shell = read("M2M", "rom", "shell.asm")
    code = [shell[shell.index("\nSTART_SHELL ") + 1:shell.index("\nMAIN_LOOP ")], "\n                RBRA    MAIN_LOOP, 1\n",
            routine("selectfile.asm", "FB_INIT"), routine("screen.asm", "SCR$INIT"), routine("keyboard.asm", "KEYB$INIT")]

    runs = list(itertools.product((0, 1), (0, 100), (KEEP, RELEASE, UNKNOWN), (0, 1), (0, 1), (0, 1)))
    table = ["SETTINGS"] + ["                .DW     " + ", ".join("0x%04X" % word for word in words)
                            for words in runs + [(0xFFFF,)]]
    got = run("system_start_test", files={
        "system_start_constants.asm": constants, "system_start_vars.asm": variables(),
        "system_start_code.asm": "".join(code) + source(table)})
    return [
        compare("the register starts with reset, keyboard and joysticks on", ["%04X" % (default | 0x39)],
                ["%04X" % default]),
        compare("%d settings" % len(runs), sum((expected(words, bits, default) for words in runs), []), got),
    ]


if __name__ == "__main__":
    report(test)
