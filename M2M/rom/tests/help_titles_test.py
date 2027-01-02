#!/usr/bin/env python3
"""Test of the help pages: their text, and the color of the title line.

The title is the first line that contains "==". _WHS_TITLE (../whs.asm) has to
find it by the same rules by which SCR$PRINTSTR (../screen.asm) starts a new line.
The complete firmware runs in the emulator (shell_emu.py) and shows pages with
and without a title, and with everything that looks like one.

done by sy2002 in 2026 and licensed under GPL v3
"""

from shell_emu import CLOSE, HELP, START, Core, Shell, User
from testbed import compare, report

WIDTH, HEIGHT = 45, 36                      # with the frame

MENU = [(" Help", HELP | START | 1), (" Close Menu", CLOSE)]

# name: (text as in config.vhd, line of the title, 0 = none)
PAGES = [
    ("a title in line 2", "\\n Keys ======= 1/2\\n\\n Text\\n", 2),
    ("a title in line 1", "Welcome ==\\nText == with two signs\\n", 1),
    ("no title", "\\n Plain text\\n\\n a = b, c =\\n= d\\n", 0),
    ("two lines with signs: only the first one counts", "One\\nTwo\\n\\n\\nThree\\n==\\n==", 6),
    ("a backslash that starts no new line", "One \\x two\\n\\Three == four\\n", 2),
    ("the last line of the page", "\\n" * (HEIGHT - 3) + "End ==", HEIGHT - 2),
    ("the title fills the line", "\\n" + "=" * (WIDTH - 2) + "\\nText", 2),
    ("a page without any text", "", 0),
]


def rows(text):
    """The lines inside of the frame."""
    lines = [line.rstrip() for line in text.split("\\n")]
    return lines + [""] * (HEIGHT - 2 - len(lines))


def test():
    welcome = "\\n Welcome =====\\n\\n Press Space"
    core = Core(MENU, pages=[[welcome], [text for _, text, _ in PAGES]], settings={"WELCOME_ACTIVE": "true"})
    with Shell(core) as shell:
        user = User().screen().press("SPACE", "HELP", "RETURN").screen()
        for _ in PAGES[1:]:
            user.press("RIGHT").screen()
        user.press("LEFT").screen().press("SPACE").screen()
        trace = shell.run(user, size=(WIDTH, HEIGHT))

    title = "1-%d" % (WIDTH - 2)            # the whole line, but not the frame
    pages = [("the welcome screen", welcome, 2)] + PAGES + [("cursor left", PAGES[-2][1], PAGES[-2][2])]
    results = []
    for (name, text, line), screen in zip(pages, trace.screens):
        colored = [(y + 1, "".join(parts)) for y, parts in enumerate(screen.parts) if parts]
        results.append(compare(name, [rows(text), [(line, title)] if line else []], [screen.lines, colored]))
        frame = ["+" + "-" * (WIDTH - 2) + "+"] + ["#" + row[1:-1] + "#" for row in screen.full[1:-1]]
        results.append(compare(name + ": the frame", frame + frame[:1], screen.full))
    results.append(compare("back in the menu", ["Help", "END"], [trace.screens[-1].selected, trace.end]))
    return results


if __name__ == "__main__":
    report(test)
