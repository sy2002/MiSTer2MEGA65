#!/usr/bin/env python3
"""Do the tools of these tests notice what they are there for?

- report() of testbed.py: whatever goes wrong in a test, also an error in the
  test itself, the last line is RESULT: FAIL and the status is 1.
- shell_emu.py: a session fails when the firmware does something that the
  hardware does not forgive, although the emulator goes on. A small core makes
  these mistakes on purpose, one with each key.
- keyrepeat_test.py: a core may call KEYB$SCAN_ACC for its own lists, the Shell
  only at one place.

done by sy2002 in 2026 and licensed under GPL v3
"""

import contextlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile

import keyrepeat_test
from make_rom_test import ROOT
from shell_emu import CLOSE, START, Core, Shell, User
from testbed import HERE, TestbedError, compare, report

CALLBACKS = {
    "SC_KEY": """ MOVE    R9, @--SP
                CMP     0, R8                           ; F9: write into config.vhd
                RBRA    TB_KEY_BANKS, !Z
                MOVE    M2M$RAMROM_DEV, R8
                MOVE    @R8, R9
                MOVE    M2M$CONFIG, @R8
                MOVE    M2M$RAMROM_DATA, R8
                MOVE    0, @R8
                MOVE    M2M$RAMROM_DEV, R8
                MOVE    R9, @R8
                XOR     R8, R8
                RBRA    TB_KEY_RET, 1
TB_KEY_BANKS    CMP     2, R8                           ; F11: use 64 more banks
                RBRA    TB_KEY_STACK, !Z
                MOVE    64, R9
TB_KEY_UP       INCRB
                SUB     1, R9
                RBRA    TB_KEY_UP, !Z
                MOVE    64, R9
TB_KEY_DOWN     DECRB
                SUB     1, R9
                RBRA    TB_KEY_DOWN, !Z
                RBRA    TB_KEY_RET, 1
TB_KEY_STACK    SUB     2000, SP                        ; F13: more than the stack has
                ADD     2000, SP
TB_KEY_RET      MOVE    @SP++, R9
                AND     0xFFFB, SR
                RET""",
}


def reports():
    """The last line and the status of a test that ends in different ways."""
    results = []
    for what, test, last, status in (
            ("all is well", "[True, True]", "RESULT: PASS", 0),
            ("a difference", "[True, False, False]", "RESULT: FAIL 2 of 3 comparisons", 1),
            ("nothing was compared", "[]", "RESULT: FAIL nothing was compared", 1),
            ("an error of the tools", "fail('it does not assemble:\\nline 1')", "RESULT: FAIL it does not assemble", 1),
            ("an error in the test itself", "[None.lines]", "RESULT: FAIL AttributeError: 'NoneType' object has no attribute 'lines'", 1)):
        script = ("import testbed\ndef fail(text):\n    raise testbed.TestbedError(text)\ntestbed.report(lambda: %s)\n" % test)
        done = subprocess.run([sys.executable, "-c", script], cwd=HERE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        output = done.stdout.decode().rstrip("\n").split("\n")
        results.append(compare("report(): " + what, [last, status], [output[-1], done.returncode]))
    return results


def limits():
    """The core with the mistakes. Without one of its keys nothing is wrong."""
    results = []
    with Shell(Core([(" One", 1 | START), (" Close Menu", CLOSE)], callbacks=CALLBACKS)) as shell:
        for key, what, wanted in (("F1", "no mistake", "END"),
                                  ("F9", "a write into a read-only device", "the firmware writes into a read-only device or into itself: WRITE INTO DEVICE 0002"),
                                  ("F11", "too many register banks", "the firmware uses register bank N, but QNICE has only the banks 0 to 63"),
                                  ("F13", "a stack that is too deep", "the general stack ran N words into the heap")):
            try:
                got = shell.run(User().press(key)).end
            except TestbedError as e:
                got = re.sub(r"(bank|ran) \d+", r"\1 N", str(e))
            results.append(compare("shell_emu.py: " + what, wanted, got))
    return results


def callers():
    """KEYB$SCAN_ACC in the core, and at a second place of the Shell."""
    results = []
    before = keyrepeat_test.REPO, keyrepeat_test.FAILS
    call = "OWN_LIST        RSUB    KEYB$SCAN_ACC, 1\n"
    try:
        for what, file, code, good in (("a call in the core", "CORE/m2m-rom/own.asm", call, True),
                                       ("the address in the core", "CORE/m2m-rom/own.asm", "OWN_LIST        MOVE    KEYB$SCAN_ACC, R8\n", False),
                                       ("a second call in the Shell", "M2M/rom/own.asm", call, False)):
            with tempfile.TemporaryDirectory() as folder:
                os.makedirs(os.path.join(folder, "CORE", "m2m-rom"))
                shutil.copytree(os.path.join(ROOT, "M2M", "rom"), os.path.join(folder, "M2M", "rom"),
                                ignore=shutil.ignore_patterns("tests", "*.lis", "*.out", "*.rom"))
                with open(os.path.join(folder, file), "w") as f:
                    f.write(code)
                keyrepeat_test.REPO, keyrepeat_test.FAILS = folder, []
                with contextlib.redirect_stdout(io.StringIO()):
                    keyrepeat_test.check_callers()
                results.append(compare("keyrepeat_test.py: " + what, good, not keyrepeat_test.FAILS))
    finally:
        keyrepeat_test.REPO, keyrepeat_test.FAILS = before
    return results


if __name__ == "__main__":
    report(lambda: reports() + callers() + limits())
