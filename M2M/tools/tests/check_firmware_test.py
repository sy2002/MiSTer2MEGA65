#!/usr/bin/env python3
"""Test of ../check_firmware.py with short pieces of assembly."""

import os
import subprocess
import sys
import tempfile

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "check_firmware.py")

# name, line with the error or None, code
CASES = (
    ("an addition in memory", None, """
                ADD     512, @R0
                ADDC    0, @R1
"""), ("an addition in registers", None, """
                ADD     R2, R8
                ADDC    R3, R9
"""), ("a MOVE and a CMP in between", None, """
                SUB     R2, @R0                 ; ADD R1, R2
                MOVE    HIGH, R1
                CMP     R1, R2
                SUBC    0, @R1
"""), ("a label at the first half", None, """
LOOP            ADD     1, @R0
                ADDC    0, @R1
"""), ("a carry that is set by hand", None, """
                AND     0xFFFB, SR
                ADDC    0, @R1
"""), ("a chain over 48 bits", None, """
                ADD     1, @R0
                ADDC    0, @R1
                ADDC    0, @R2
"""), ("a directive of the preprocessor in between", None, """
                ADD     1, @R0
#ifdef RELEASE
                MOVE    HIGH, R1
#endif
                ADDC    0, @R1
"""), ("the address of the high word is calculated in between", 5, """
                ADD     512, @R0
                MOVE    TABLE, R1
                ADD     R7, R1
                ADDC    0, @R1
"""), ("the same with a shift", 4, """
                ADD     512, @R0
                SHL     1, R1
                ADDC    0, @R1
"""), ("a calculation in memory between two registers", 4, """
                ADD     R2, R8
                ADD     1, @R0
                ADDC    R3, R9
"""), ("a call in between", 4, """
                ADD     512, @R0
                RSUB    GET_HIGH, 1
                ADDC    0, @R1
"""), ("a system call in between", 4, """
                ADD     512, @R0
                SYSCALL(puts, 1)
                ADDC    0, @R1
"""), ("a label in between", 4, """
                ADD     512, @R0
AGAIN           MOVE    HIGH, R1
                ADDC    0, @R1
"""), ("a label at the second half", 3, """
                ADD     512, @R0
SKIP_LOW        ADDC    0, @R1
"""), ("a label on a line of its own", 4, """
                ADD     512, @R0
SKIP_LOW
                ADDC    0, @R1
"""))


def main():
    failed = []
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "case.asm")
        for name, line, code in CASES:
            with open(path, "w") as f:
                f.write(code)
            done = subprocess.run([sys.executable, TOOL, path], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            out = done.stdout.decode()
            if line is None:
                ok = done.returncode == 0 and out.endswith("RESULT: PASS\n")
            else:
                ok = done.returncode == 1 and "case.asm:%d:" % line in out and "RESULT: FAIL 1 " in out
            print("%-4s %s" % ("ok" if ok else "FAIL", name))
            if not ok:
                failed.append(name)
                print(out)
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
