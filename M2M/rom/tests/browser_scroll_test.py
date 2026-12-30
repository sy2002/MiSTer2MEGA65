#!/usr/bin/env python3
"""Test of the list of the file browser (../selectfile.asm with ../screen.asm).

browser_scroll_test.asm opens the browser with a list, presses the keys of a
script and prints the screen each time the browser waits for a key. The class
Browser knows how the list has to look: whatever the keys are, the screen is
the same as if the browser had drawn it completely.

When the list scrolls by one line, the browser must not clear its window. It
moves the lines and prints the one that appears. So a held cursor key does not
flicker. The program also prints how often the window was cleared.

done by sy2002 in 2026 and licensed under GPL v3
"""

import random

from menu_model import source, words
from testbed import compare, report, routine, run, screen, sysdef

UP, DOWN, LEFT, RIGHT, SPACE = 0x0001, 0x0002, 0x0004, 0x0008, 0x0020    # ../sysdef.asm
RETURN, RUNSTOP = 0x0010, 0x0040


def entries(n):
    """Names of all lengths, also longer than a line. A fourth are folders."""
    names = ["%d%s" % (i, " and a name that is too long for the window of the browser"[:i * 7 % 60]) for i in range(n)]
    return ["<%s>" % name if i % 4 == 1 else name for i, name in enumerate(names)]


class Browser:
    def __init__(self, width, height, names, start=0):
        self.width, self.rows, self.names, self.start = width - 2, height - 2, names, start
        self.top, self.row = 0, start                       # first visible entry, highlighted line
        if start >= self.rows:                              # the page that contains the entry,
            self.top = min(start // self.rows * self.rows, len(names) - self.rows)  # but never a page with a gap
            self.row = start - self.top
        self.keys, self.trace, self.lines, self.cleared = [], [], 0, 3
        self.show()

    def show(self):
        shown = self.names[self.top:self.top + self.rows]
        self.trace.append("= 0001 %04X %04X" % (1 + len(shown), self.cleared))
        frame = "|+%s+| " % ("-" * self.width)
        self.trace.append(frame)
        for i in range(self.rows):
            name = shown[i] if i < len(shown) else ""
            if len(name) > self.width:
                name = name[:self.width - 3] + "..."
            self.trace.append("|#%s#|%s" % (name.ljust(self.width), ">" if i == self.row else " "))
        self.trace.append(frame)

    def press(self, *keys):
        for key in keys:
            last = len(self.names) - 1
            below = max(0, len(self.names) - self.top - self.rows)      # entries that are not visible yet
            by = 0
            if key == UP:
                if self.row > 0:
                    self.row -= 1
                elif self.top > 0:
                    by = -1
            elif key == DOWN and self.top + self.row < last:
                if self.row < self.rows - 1:
                    self.row += 1
                else:
                    by = 1
            elif key == LEFT:
                by = -min(self.rows, self.top)
                if not by:
                    self.row = 0
            elif key == RIGHT:
                by = min(self.rows, below)
                if not by:
                    self.row = min(self.rows - 1, last)
            self.top += by
            self.lines += abs(by) == 1
            self.cleared = int(abs(by) > 1)
            self.keys.append(key)
            self.show()

    def leave(self):
        """Take the highlighted file, or leave with Run/Stop if it is a folder."""
        name = self.names[self.top + self.row]
        folder = name.startswith("<")
        self.keys.append(RUNSTOP if folder else RETURN)
        self.trace.append("= END 0002 " if folder else "= END 0000 " + name)


def browsers():
    out = []
    for n in (1, 5, 6, 7, 13, 30):                  # a window with 6 lines
        browser = Browser(30, 8, entries(n))
        browser.press(DOWN, UP, UP, *[DOWN] * (n + 1))
        browser.press(LEFT, RIGHT, SPACE, LEFT, LEFT, LEFT, RIGHT, RIGHT, UP, *[UP] * (n + 1))
        out.append(("%d entries, 6 lines" % n, browser))
    rnd = random.Random(1)
    for height, n in ((8, 25), (3, 9), (4, 9), (5, 9)):
        browser = Browser(30, height, entries(n), n * 2 // 3)
        for _ in range(60):
            browser.press(*[rnd.choice((UP, UP, UP, DOWN, DOWN, DOWN, DOWN, LEFT, RIGHT))] * rnd.choice((1, 1, 2, 5)))
        out.append(("%d entries, %d lines, random keys" % (n, height - 2), browser))
    browser = Browser(45, 36, entries(70), 33)      # the window of the demo core
    browser.press(UP, *[DOWN] * 5, RIGHT, DOWN, DOWN, LEFT, UP, UP)
    out.append(("70 entries, 34 lines", browser))
    return out


def lists(sizes):
    """The linked lists of dirbrowse.asm, one per number of entries."""
    out = []
    for n in sizes:
        for i, name in enumerate(entries(n)):
            near = ["E%d_%d" % (n, j) if 0 <= j < n else 0 for j in (i + 1, i - 1)]     # next, previous
            out += words("E%d_%d" % (n, i), near + [len(name) + 4])
            out += ['                .ASCII_W "%s"' % name, "                .DW     %d, 0, 0" % name.startswith("<")]
    return out


def test():
    sessions = browsers()
    for _, browser in sessions:
        browser.leave()
    data = words("SESSIONS", ["SESSION_%d" % i for i in range(len(sessions))], [0])
    for i, (_, browser) in enumerate(sessions):
        data += words("SESSION_%d" % i, [browser.width + 2, browser.rows + 2, "E%d_0" % len(browser.names), browser.start],
                      browser.keys)
    data += lists(sorted({len(browser.names) for _, browser in sessions}))

    browser_code = "".join(routine("selectfile.asm", name) for name in ("SELECT_FILE", "SHOW_DIR", "SELECT_LINE"))
    code = (browser_code.replace("M2M$RAMROM_DATA, R8", "TB_COLORS, R8") + screen().replace("\nSCR$CLRINNER ", "\nTB_CLRINNER ")
            + routine("shell.asm", "FRAME_FULLSCR") + routine("tools.asm", "SAVE_DEVSEL"))
    got = run("browser_scroll_test", files={
        "browser_scroll_code.asm": code, "browser_scroll_data.asm": source(data), "browser_scroll_sysdef.asm": sysdef()})
    got = [line for line in got if line[:1] in "=|" and line]           # without the log

    results = []
    for name, browser in sessions:
        what = "%s: %d keys, %d times by one line" % (name, len(browser.keys), browser.lines)
        results.append(compare(what, browser.trace, got[:len(browser.trace)]))
        got = got[len(browser.trace):]
    return results + [compare("nothing behind the last session", [], got)]


if __name__ == "__main__":
    report(test)
