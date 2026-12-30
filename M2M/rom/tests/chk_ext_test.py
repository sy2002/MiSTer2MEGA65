#!/usr/bin/env python3
"""Test of M2M$CHK_EXT (../tools.asm): does a file name end with an extension?

The answer has to be right as well when the extension is there a second time, in
the middle of the name, and when the name is shorter than the extension. The
characters that such a name lacks stand in front of it in the memory: a routine
that does not compare the lengths finds the extension there.

done by sy2002 in 2026 and licensed under GPL v3
"""

import random

from testbed import compare, report, routine, run

CASES = [("GAME.D64", ".D64"), ("GAME.D64", ".CRT"), ("GAME.D64 COPY.D64", ".D64"), ("X.CRT.CRT", ".CRT"),
         (".D64.D64.D64", ".D64"), ("GAME.D64.CRT", ".D64"), ("GAME.D64.CRT", ".CRT"), ("GAME.D64X", ".D64"),
         ("GAME.D6", ".D64"), (".D64", ".D64"), ("D64", ".D64"), ("64", ".D64"), ("", ".D64"), ("GAME", ".D64"),
         ("AAAB", "AB"), ("AABAAB", "AAB"), ("ABABAC", "ABAC"), ("X" * 251 + ".D64", ".D64"), ("GAME.d64", ".D64"),
         ("DISK 1.D64 (SIDE A).G64", ".D64"), ("DISK 1.D64 (SIDE A).G64", ".G64")]


def cases():
    """The names above, and short random names of two letters, in which an extension is often there twice."""
    chance = random.Random(64)
    word = lambda least, most: "".join(chance.choice("AB") for _ in range(chance.randint(least, most)))
    return CASES + [(word(0, 9), word(1, 4)) for _ in range(300)]


def test():
    pairs = cases()
    lines = ["TB_CASES"] + [" .DW TB_N%d, TB_E%d" % (i, i) for i in range(len(pairs))] + [" .DW 0"]
    # the assembler does not accept a string with 250 characters
    words = lambda text: [' .ASCII_P "%s"' % text[at:at + 50] for at in range(0, len(text), 50)]
    for i, (name, extension) in enumerate(pairs):
        missing = extension[:max(0, len(extension) - len(name))]
        lines += words(missing) + ["TB_N%d" % i] + words(name) + [" .DW 0", "TB_E%d" % i] + words(extension) + [" .DW 0"]
    code = routine("tools.asm", "M2M$CHK_EXT") + "\n".join(lines) + "\n"
    got = run("chk_ext_test", files={"chk_ext_code.asm": code})
    results = [compare("%s in %s" % (extension, name if len(name) < 40 else "a name with %d characters" % len(name)),
                       "YES" if name.endswith(extension) else "NO", answer)
               for (name, extension), answer in list(zip(pairs, got))[:len(CASES)]]
    expected = ["YES" if name.endswith(extension) else "NO" for name, extension in pairs]
    return results + [compare("%d random names" % (len(pairs) - len(CASES)), expected[len(CASES):], got[len(CASES):])]


if __name__ == "__main__":
    report(test)
