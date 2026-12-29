#!/usr/bin/env python3
"""Finds 32-bit additions in QNICE assembly whose carry gets destroyed.

    python3 M2M/tools/check_firmware.py               the firmware of the core
    python3 M2M/tools/check_firmware.py <file.asm>    other files

QNICE has 16-bit registers. A 32-bit addition needs two instructions, and the
carry connects them:

    ADD     R0, @R1                 ; low words
    ADDC    0, @R2                  ; high words

A MOVE between the two is fine, because it leaves the carry alone. But when the
address of the high word is calculated there, the ADD of this calculation
overwrites the carry. The high word is then never incremented, and nobody
notices until a file is larger than 64 KB:

    ADD     R0, @R1
    MOVE    HIGH_WORDS, R2
    ADD     R3, R2                  ; destroys the carry
    ADDC    0, @R2

ADD, ADDC, SUB, SUBC and SHL write the carry. CMP, MOVE and SHR do not
(M2M/QNICE/vhdl/qnice_cpu.vhd, var_C).

For every ADDC and SUBC the script looks for the last instruction before it
that wrote the carry. Both have to write to the same kind of place, memory or
register, because an address is calculated in a register and the numbers are
mostly in memory. If there is a branch, a call or a label in between, or a label
at the ADDC itself, the carry can come from anywhere, and that is an error, too.
A write to SR sets the carry on purpose and is fine.

It does not see an instruction in between that destroys the carry and writes to
the same kind of place as the two halves:

    ADD     R0, @R1
    ADD     1, @R5                  ; another number in memory
    ADDC    0, @R2                  ; no error is reported

The same goes for two halves in registers and an address that is calculated in a
third register between them.

done by sy2002 in 2026 and licensed under GPL v3
"""

import glob
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
FIRMWARE = ("M2M/rom/*.asm", "M2M/rom/monitor/*.asm", "CORE/m2m-rom/*.asm")

CARRY_WRITERS = {"ADD", "ADDC", "SUB", "SUBC", "SHL"}
CARRY_READERS = {"ADDC", "SUBC"}
JUMPS = ("RBRA", "RSUB", "ABRA", "ASUB", "RET", "SYSCALL")


class Instruction:
    def __init__(self, line, label, opcode, operands):
        self.line = line                # line number in the file
        self.label = label
        self.opcode = opcode
        self.text = (opcode + " " + operands).strip()
        self.target = operands.split(",", 1)[1].strip() if "," in operands else ""

    def writes_to(self):
        """"memory", "register", or None if the target is something else."""
        if self.target.startswith("@"):
            return "memory"
        if re.fullmatch(r"R\d+|SP|SR|PC", self.target, re.IGNORECASE):
            return "register"
        return None


def parse(path):
    """Return the instructions of a source file. A label on a line of its own
    is an instruction without an opcode."""
    result = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for number, line in enumerate(f, 1):
            code = line.split(";", 1)[0].rstrip()
            if not code or code.startswith("#"):
                continue
            words = code.split(None, 1) + [""]
            label = ""
            if not code[0].isspace():
                label = words[0]
                words = words[1].split(None, 1) + [""]
            opcode, operands = (words + [""])[:2]
            result.append(Instruction(number, label, opcode.upper(), operands.strip()))
    return result


def carry_source(program, index):
    """Return the instruction that made the carry which program[index] uses, or
    None if that is not certain."""
    if program[index].label:            # the program can also start here
        return None
    for instruction in reversed(program[:index]):
        if instruction.opcode.startswith(JUMPS):
            return None
        if instruction.opcode in CARRY_WRITERS or instruction.target.upper() == "SR":
            return instruction
        if instruction.label:
            return None
    return None


def check(path):
    """Return the number of places that were checked and the errors."""
    name = os.path.relpath(path, ROOT) if path.startswith(ROOT) else path
    program = parse(path)
    places = 0
    errors = []
    for index, reader in enumerate(program):
        if reader.opcode not in CARRY_READERS:
            continue
        places += 1
        source = carry_source(program, index)
        if source is None:
            errors.append("%s:%d: %s\n    It is not certain where the carry comes from."
                          % (name, reader.line, reader.text))
        elif source.target.upper() == "SR" or None in (source.writes_to(), reader.writes_to()):
            continue
        elif source.writes_to() != reader.writes_to():
            errors.append("%s:%d: %s\n    The carry comes from line %d: %s"
                          % (name, reader.line, reader.text, source.line, source.text))
    return places, errors


def main():
    files = sys.argv[1:]
    if not files:
        for pattern in FIRMWARE:
            files += sorted(glob.glob(os.path.join(ROOT, pattern)))
    if not files:
        print("RESULT: FAIL there is no firmware below %s" % ROOT)
        return 1

    places = 0
    errors = []
    for path in files:
        count, found = check(path)
        places += count
        errors += found
    for error in errors:
        print(error)
    print("%d files, %d instructions that use the carry" % (len(files), places))
    if errors:
        print("RESULT: FAIL %d of them do not get the right carry" % len(errors))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
