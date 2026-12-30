#!/usr/bin/env python3
"""Test of SCR$PRINTSTR (../screen.asm).

printstr_test.asm prints each text on an empty screen and shows the screen. The
end of a text is its zero, whatever stands in front of it: a backslash can be
the beginning of a line break, and so can a carriage return, but neither of them
may take the zero for the second half. Behind each text stands another one that
must not appear on the screen. NEXT is printed after each text and has to stand
right behind it.

done by sy2002 in 2026 and licensed under GPL v3
"""

from menu_model import source, words
from testbed import compare, report, routine, run, screen, sysdef

WIDTH, LINES, LEFT = 40, 3, 2           # TB_DX, TB_DY and TB_LEFT in printstr_test.asm

# what it is, the text, the lines on the screen
CASES = [
    ("a text", "Drive X", ["Drive X"]),
    ("an empty text", "", [""]),
    ("a line break as backslash and n", "one\\ntwo", ["one", "two"]),
    ("a line break as CR and LF", "one\r\ntwo", ["one", "two"]),
    ("a line break at the end", "one\\n", ["one", ""]),
    ("a backslash in the text", "games\\disks", ["games\\disks"]),
    ("two backslashes", "a\\\\b", ["a\\\\b"]),
    ("a backslash at the end", "games\\", ["games\\"]),
    ("two backslashes at the end", "games\\\\", ["games\\\\"]),
    ("three backslashes at the end", "games\\\\\\", ["games\\\\\\"]),
    ("only a backslash", "\\", ["\\"]),
    ("a carriage return at the end", "one\r", ["one\r"]),
    ("a text behind the last backslash", "two", ["two"]),
]
BEHIND = "ERROR"
NEXT = "+more"


def screen_with(lines):
    return ["|%s|" % (" " * LEFT + text).ljust(WIDTH) for text in (lines + [""] * LINES)[:LINES]]


def test():
    data = words("TB_CASES", ["TEXT_%d" % i for i in range(len(CASES))], [0])
    data += words("TB_NEXT", [ord(c) for c in NEXT + "\0"])
    for i, (_, text, _) in enumerate(CASES):
        data += words("TEXT_%d" % i, [ord(c) for c in text + "\0" + BEHIND + "\0"])
    got = run("printstr_test", files={
        "printstr_sysdef.asm": sysdef(), "printstr_data.asm": source(data),
        "printstr_code.asm": screen() + routine("tools.asm", "SAVE_DEVSEL")})

    results = []
    for i, (what, _, lines) in enumerate(CASES):
        # testbed.run removes each CR, also the one that the screen shows
        expected = [line.replace("\r", "") for line in screen_with(lines[:-1] + [lines[-1] + NEXT])]
        results.append(compare(what, expected, got[i * LINES:(i + 1) * LINES]))
    return results + [compare("nothing behind the last text", [], got[len(CASES) * LINES:])]


if __name__ == "__main__":
    report(test)
