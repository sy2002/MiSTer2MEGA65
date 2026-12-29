#!/usr/bin/env python3
"""Test of the messages of the Shell.

FATAL and FATAL_IDX (../shell.asm) have to print the message, the shared last
line and the error code. The Shell adds these shared lines itself, so no message
may contain them a second time. This is checked for the messages of the Shell
and for the ones of the core.

done by sy2002 in 2026 and licensed under GPL v3
"""

import glob
import os
import re

from testbed import HERE, compare, report, routine, run

FIRMWARE = [os.path.join(HERE, ".."), os.path.join(HERE, "..", "..", "..", "CORE", "m2m-rom")]
INDEX = "Item index = error code."


def fatal(routine_name, code):
    """What the Shell writes to the serial line."""
    call = "                MOVE    0x%04X, R9\n                RBRA    %s, 1\n" % (code, routine_name)
    return run("fatal_test", files={
        "fatal_call.asm": call,
        "fatal_code.asm": routine("shell.asm", "FATAL_IDX") + routine("tools.asm", "WORD2HEXSTR"),
    })


def messages():
    """Yield the file, the label and the text of all strings in the firmware."""
    for folder in FIRMWARE:
        for path in sorted(glob.glob(os.path.join(folder, "*.asm"))):
            with open(path, encoding="latin-1") as f:
                source = f.read()
            for label, block in re.findall(r'^(\S+)((?:\s+\.ASCII_[PW]\s+"(?:[^"\\]|\\.)*"[^\n]*\n)+)', source, re.M):
                yield os.path.basename(path), label, "".join(re.findall(r'\.ASCII_[PW]\s+"((?:[^"\\]|\\.)*)"', block))


def test():
    def output(*lines):
        return ["", "FATAL ERROR:", "", "A message."] + list(lines) + ["", "Core stopped. Please reset the machine."]

    texts = list(messages())
    prompts = ["%s: %s" % (name, label) for name, label, text in texts
               if re.search(r"press space to continue", text, re.I)]
    sentences = ["%s: %s" % (name, label) for name, label, text in texts if name == "strings.asm" and INDEX in text]
    return [
        compare("FATAL with an error code", output("Error code: 0017"), fatal("FATAL", 0x17)),
        compare("FATAL without an error code", output(""), fatal("FATAL", 0)),
        compare("FATAL_IDX", output(INDEX, "Error code: 0017"), fatal("FATAL_IDX", 0x17)),
        compare("FATAL_IDX for the first menu item", output(INDEX, "Error code: 0000"), fatal("FATAL_IDX", 0)),
        compare("%d strings, one of them is the prompt" % len(texts), ["strings.asm: STR_SPACE"], prompts),
        compare("one of them is the line of FATAL_IDX", ["strings.asm: ERR_ITEMIDX"], sentences),
    ]


if __name__ == "__main__":
    report(test)
