#!/usr/bin/env python3
"""Test of the warning windows (../warnings.asm).

The complete firmware runs in the emulator (shell_emu.py) with a small core that
warns the user before "Danger" and "Reset" are switched on. The test compares
the whole window with the strings, presses right and wrong keys, and ticks the
box "Do not show this warning again". Before "Reset", which resets the machine,
the user also has to wait until a drive has saved its data. The drives also hand
in a block at the worst moments: right before the Shell looks at them, while it
writes the last bytes of a drive to the SD card, when the window closes, and
while the menu is drawn again. shell_emu.c reports a lost block as LOST.

The first checks are for the core in CORE/: do its texts fit into the window,
and does the window fit onto its screen?

done by sy2002 in 2026 and licensed under GPL v3
"""

import glob
import os
import re

from make_rom_test import ROOT
from mkfat32 import Fat32
from shell_emu import CLOSE, DRIVE, SELECTED, SINGLE, START, KEYS as MASKS, Card, Core, Shell, User
from testbed import compare, report

GO = "LEFT", "RIGHT", "UP", "DOWN"
SHOWN = 500                                             # the window closes 0.3 seconds after the last key
KEY_COLUMNS = ["5-10", "14-20", "24-27", "31-36"]       # WARN_KEYS
LINE, ASK, KEYS, BOX, HINT = 19, 21, 24, 29, 30          # WARN_Y_...

# "Danger" shows a window. "Reset" does so as well, and it resets the machine.
MENU = [
    (" One", 1 | START | SELECTED),
    (" Danger", 1, "DANGER"),
    (" Reset", SINGLE | 2, "RESET"),
    (" Drive:%s", DRIVE | 3),
    (" Other:%s", DRIVE | 4),
    (" Close Menu", CLOSE),
]
FLAGS = "DANGER", "RESET"
CALLBACKS = {
    "OSM_SEL_PRE": """ SYSCALL(enter, 1)
                XOR     R10, R10
                CMP     1, R9                   ; item 1: Danger, or Reset is switched on
                RBRA    TB_PRE_GO, !Z
                MOVE    R8, R0
                MOVE    TB_TEXT, R8
                MOVE    OPTM_FLAG_DANGER, R9
                CMP     1, R0
                RBRA    TB_PRE_ASK, Z
                CMP     2, R0
                RBRA    TB_PRE_GO, !Z
                MOVE    OPTM_FLAG_RESET, R9
                MOVE    1, R10
TB_PRE_ASK      RSUB    WARN$CONFIRM, 1
                RBRA    TB_PRE_CANCEL, C
TB_PRE_GO       SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET
TB_PRE_CANCEL   SYSCALL(leave, 1)
                MOVE    OSM_SEL_CANCEL, R8
                XOR     R9, R9
                RET""",
    # "Reset" is switched on: reset the machine
    "OSM_SEL_POST": """ INCRB
                MOVE    R8, R0
                MOVE    TB_POST, R8
                SYSCALL(puts, 1)
                CMP     2, R0
                RBRA    TB_POST_RET, !Z
                CMP     1, R9
                RBRA    TB_POST_RET, !Z
                MOVE    M2M$CSR, R0
                OR      M2M$CSR_RESET, @R0
                MOVE    64, R1
TB_POST_1       SUB     1, R1
                RBRA    TB_POST_1, !Z
                AND     M2M$CSR_UN_RESET, @R0
TB_POST_RET     XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET""",
    "SC_KEY": """ MOVE    R8, @--SP                       ; every key selects Reset
                MOVE    2, R8
                RSUB    SC$PRESS, 1
                MOVE    @SP++, R8
                AND     0xFFFB, SR
                RET""",
}
CODE = """
;STRROM_BEGIN
TB_TEXT         .ASCII_P "\\n A dangerous setting\\n\\n"
                .ASCII_P " The first line of the text is the fourth\\n"
                .ASCII_P " line of the window. 42 characters fit in.\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n"
                .ASCII_W " And this is the last one.\\n"
;STRROM_END
TB_POST         .ASCII_W "POST\\n"
"""


def strings(source):
    """All strings of a piece of source."""
    found, label = {}, None
    for line in source.split("\n"):
        m = re.match(r'^(\w+)?\s+\.ASCII_[PW]\s+"(.*)"', line)
        if m:
            label = m.group(1) or label
            found[label] = found.get(label, "") + m.group(2).replace("\\n", "\n")
    return found


def read(*path):
    with open(os.path.join(ROOT, *path)) as f:
        return f.read()


MACHINERY = read("M2M", "rom", "warnings.asm")
TEXT = strings(MACHINERY + CODE)


def write(rows, x, y, text):
    for i, line in enumerate(text.split("\n")):
        x = x if i == 0 else 1
        rows[y + i][x:x + len(line)] = line


def window(text, width=45, height=36, ask=True, ticked=False, armed=False):
    """The picture of a window, line by line, with its frame."""
    rows = [list("#" + " " * (width - 2) + "#") for _ in range(height)]
    rows[0] = rows[-1] = list("+" + "-" * (width - 2) + "+")
    write(rows, 1, 1, TEXT[text])
    if ask:
        rows[LINE] = list(rows[0])
        write(rows, 1, ASK, TEXT["WRN_ASK"])
        write(rows, 3, BOX, "x" if ticked else " ")
        write(rows, 1, HINT, TEXT["WRN_HINT_ENTER" if armed else "WRN_HINT_F13"])
    return ["".join(row) for row in rows]


def this_core():
    """Is the screen of the core in CORE/ large enough, and do its texts fit?"""
    need = [int(re.search(r"^WARN_%s\s+\.EQU\s+(\d+)" % name, MACHINERY, re.M).group(1)) for name in ("DX", "DY")]
    core = read("CORE", "vhdl", "globals.vhd")
    number = lambda name: int(re.search(r"^constant\s+%s\s*:\s*natural\s*:=\s*(\d+)" % name, core, re.M | re.I).group(1))
    screen = [number("VGA_DX") // number("FONT_DX"), number("VGA_DY") // number("FONT_DY")]
    source = "".join(read(name) for name in sorted(glob.glob(os.path.join(ROOT, "CORE", "m2m-rom", "*.asm"))))
    shows = number("C_VDNUM") and number("C_CRTROMS_MAN_NUM") or re.search(r"^[^;\n]*WARN\$", source, re.M)
    what = "the screen of this core has %d x %d characters, a window needs %d x %d" % tuple(screen + need)
    if not shows:
        what += ", but this core never shows one"
    results = [compare(what, True, not shows or (screen[0] >= need[0] and screen[1] >= need[1]))]

    # The strings of warning_windows.asm that are texts of a window
    if os.path.exists(os.path.join(ROOT, "CORE", "m2m-rom", "warning_windows.asm")):
        for name, text in strings(read("CORE", "m2m-rom", "warning_windows.asm")).items():
            rows = text.rstrip("\n").split("\n")
            if rows[0]:
                continue
            wrong = [row for row in rows if len(row) > need[0] - 3 or row[:1] not in ("", " ")]
            results.append(compare("%s: %d lines" % (name, len(rows)), [[], True, True],
                                   [wrong, len(rows) <= LINE - 2, len(rows) > 3 and rows[1] != "" and rows[2] == ""]))
    return results


def window_test(shell):
    """The picture of a window, its keys and its box."""
    user = User().press("HELP").screen()
    user.press("DOWN", "RETURN").screen().settings()                    # 1: the window
    user.press("SPACE").screen().settings()                             # 2: back in the menu
    user.press("RETURN", "RUNSTOP").screen().settings()                 # 3
    user.press("RETURN", "RETURN").screen().settings()                  # 4
    # Wrong keys: the last key once more is ignored, another cursor key starts again
    user.press("RETURN", "UP", "F1", "LEFT").screen()                   # 5: Left
    user.press("LEFT", "F3", "RIGHT").screen()                          # 6: Left, Right
    user.press("DOWN").screen()                                         # 7: nothing
    user.press("LEFT", "RIGHT", "LEFT").screen()                        # 8: Left
    # The box: F13 and then Enter. A tick does not count if the user leaves
    user.press("F13").screen().press("RETURN").screen()                 # 9: armed, 10: ticked
    user.press("SHIFT+F13", "SHIFT", "RETURN").screen()                 # 11: not ticked
    user.press("F13", "RETURN", "F13", "SPACE").screen().settings()     # 12: menu, nothing changed
    user.press("RETURN", "F13", "RIGHT").screen()                       # 13: not armed any more
    user.press("LEFT", "RIGHT", "UP").press("DOWN", hold=1500).screen().settings()      # 14: menu, Danger
    # The window comes again, until the box is ticked
    user.press("UP", "RETURN", "DOWN", "RETURN").screen()               # 15: window
    user.press("F13", "RETURN", *GO).wait(SHOWN).screen().settings()                # 16: menu
    user.press("UP", "RETURN", "DOWN", "RETURN").screen().settings()    # 17: menu
    trace = shell.run(user, size=(45, 36))

    screens, settings = trace.screens, [bits[:len(MENU) + len(FLAGS)] for bits in trace.settings]
    menu, first, plain = screens[0].full, settings[0], window("TB_TEXT")
    results = [
        compare("the end of the script", "END", trace.end),
        compare("the window", plain, screens[1].full),
        compare("the title has a color of its own", [2], [y + 1 for y, color in enumerate(screens[1].colors) if color == "#"]),
    ]
    for n in (2, 3, 4, 12):
        results.append(compare("the menu is back as it was (%d)" % n, [menu, "Danger"], [screens[n].full, screens[n].selected]))
    results.append(compare("nothing has changed", [first] * 5, settings[:5]))
    for n, pressed in ((5, 1), (6, 2), (7, 0), (8, 1)):
        results.append(compare("%d of the four keys are highlighted" % pressed, [KEY_COLUMNS[:pressed], plain],
                               [screens[n].parts[KEYS - 1], screens[n].full]))
    for n, box in ((9, dict(armed=True)), (10, dict(ticked=True)), (11, {}), (13, {})):
        results.append(compare("the box: %s" % (box or "empty"), window("TB_TEXT", **box), screens[n].full))
    flag = len(MENU)                                                    # the first one behind the menu

    # A key that goes down together with Return, and one that is held when the window closes
    user = User().press("HELP", "DOWN", "RETURN+SPACE").screen().press(*GO).press("HELP", hold=1500).screen()
    trace = shell.run(user, size=(45, 36))
    results.append(compare("Space together with Return does not leave the window", plain, trace.screens[0] and trace.screens[0].full))
    results.append(compare("Help is held when the window closes: the menu stays open", "*Danger", trace.screens[1] and trace.screens[1].selected))
    selected = lambda bits: [bits[0], bits[1], bits[flag]]
    return results + [
        compare("One is selected, the box is empty", [1, 0, 0], selected(first)),
        compare("a key that is still held does not move the cursor", "*Danger", screens[14].selected),
        compare("Danger is selected, the box is empty", [0, 1, 0], selected(settings[5])),
        compare("the window comes again", plain, screens[15].full),
        compare("Danger is selected, the box is ticked", [0, 1, 1], selected(settings[6])),
        compare("no window any more", ["*Danger", [0, 1, 1]], [screens[17].selected, selected(settings[7])]),
    ]


def reset_test(shell):
    """A setting that resets the machine has to wait for the drives."""
    fat = Fat32()
    fat.add_file("/one.d64", b"1" * 2048)
    fat.add_file("/two.d64", b"2" * 2048)
    reset, flag = shell.line("RESET"), len(MENU) + 1
    waiting = window("WRN_WAIT", ask=False)
    posts = lambda trace: trace.console.count("POST")

    def session(byte):
        """Mount an image and let the core write to it. The first POST comes from the mount."""
        return User().press("HELP", "DOWN", "DOWN", "DOWN", "RETURN", "RETURN", "HELP").do("write", 0, byte)

    def run(user, card):
        trace = shell.run(user, card=card, size=(45, 36))
        return trace, trace.screens, [[bits[reset], bits[flag]] for bits in trace.settings], card.read("/one.d64")[:512]

    # With a shortcut, while the menu is closed
    user = session(0x55).press("F9").screen().press(*GO).wait(SHOWN).screen().settings().wait(4000).screen().settings()
    trace, screens, settings, saved = run(user, Card(fat))
    results = [
        compare("a shortcut shows the window", window("TB_TEXT"), screens[0].full),
        compare("then it waits for the drive", [waiting, [0, 0]], [screens[1].full, settings[0]]),
        compare("the setting changes when the data is saved", [None, [1, 0], 2, True],
                [screens[2], settings[1], posts(trace), saved == b"\x55" * 512]),
        compare("the windows were the last ones to open, not the menu", ["OPEN 45x36"] * 2, trace.of("OPEN")[-2:]),
        compare("the console and the drive", ["MOUNT", "SAVED"], [event.split()[0] for event in trace.of("MOUNT", "SAVED", "LOST")]),
    ]

    # Leave the waiting window: nothing changes, and the data is saved all the same
    user = session(0x66).press("F9", *GO).wait(SHOWN).screen().press("SPACE").screen().settings().wait(4000)
    trace, screens, settings, saved = run(user, Card(fat))
    results.append(compare("the user does not want to wait", [waiting, None, [0, 0], 1, True],
                           [screens[0].full, screens[1], settings[0], posts(trace), saved == b"\x66" * 512]))
    results.append(compare("the core gets the keyboard 333 ms after the last key of the user", True, int(trace.of("CONNECTED")[-1].split()[2]) >= 333))

    # From the menu, with the box ticked: only the waiting window
    user = User().press("HELP", "DOWN", "DOWN", "RETURN", "F13", "RETURN", *GO).wait(SHOWN).settings().press("RETURN").settings()
    user.press("DOWN", "RETURN", "RETURN").do("write", 0, 0x77).press("UP", "RETURN").screen().settings()
    user.wait(4000).screen().settings()
    trace, screens, settings, saved = run(user, Card(fat))
    results.append(compare("on after the window, off without one, on after the waiting window",
                           [[1, 1], [0, 1], [0, 1], [1, 1]], settings))
    results.append(compare("the menu is there again", [waiting, "=Reset"], [screens[0].full, screens[1].selected]))

    # The drive hands in a block right before the question, and nothing else opens a window: the box is ticked
    safe = lambda count: ["MOUNT"] + ["SAVED"] * count + ["RESET", "RUN"]
    events = lambda trace: [event.split()[0] for event in trace.of("MOUNT", "SAVED", "LOST", "RESET", "RUN")][1:]
    ticked = User().press("HELP", "DOWN", "DOWN", "RETURN", "F13", "RETURN", *GO).wait(SHOWN).press("RETURN")
    user = ticked.press("DOWN", "RETURN", "RETURN").at(shell.labels["WARN$CONFIRM"], "write", 0, 0x88)
    trace, screens, settings, saved = run(user.press("UP", "RETURN").screen().wait(4000).settings(), Card(fat))
    results.append(compare("a block right before the question", [waiting, ["RESET", "RUN"] + safe(1), [1, 1], True],
                           [screens[0] and screens[0].full, events(trace), settings[0], saved == b"\x88" * 512]))

    # The user selects Reset while the write-back of a drive begins, and with its last bytes a drive hands in a
    # block: the other drive or the same one. The complete write-back is one step here (VD_ITERATION_SIZE)
    for saving, writes in ((1, 0), (0, 0)):
        card = Card(fat)
        user = User().press("HELP", "DOWN", "DOWN", "RETURN", "F13", "RETURN", *GO).wait(SHOWN).press("RETURN")
        user.press("DOWN", "RETURN", "RETURN", "DOWN", "RETURN", "DOWN", "RETURN", "UP", "UP").do("write", saving, 0xCC)
        user.do("late at %X write" % shell.labels["_FC_DONE"], writes, 0xDD).at(shell.labels["_FC_START"], "key", MASKS["RETURN"], 0)
        trace, _, settings, _ = run(user.wait(4000).wait(8000).settings(), card)       # the key ends the first wait
        blocks = [sorted(set(card.read(name)[:512])) for name in ("/one.d64", "/two.d64")]      # the bytes in there
        expected = [[ord("1")], [ord("2")]]
        expected[saving], expected[writes] = [0xCC], [0xDD]
        results.append(compare("drive %d hands in a block with the last bytes of drive %d" % (writes, saving),
                               ["RESET", "RUN", "MOUNT"] + safe(2), events(trace)))
        results.append(compare("both blocks are on the card", [[1, 1], expected], [settings[0], blocks]))

    # A shortcut has no menu to draw, but closing the window takes a moment as well
    user = session(0xEE).press("F9", *GO).wait(SHOWN).at(shell.labels["_WARNW_DONE"], "write", 0, 0xFF).wait(8000).settings()
    trace, screens, settings, saved = run(user, Card(fat))
    results.append(compare("a shortcut, and a block while the window closes", [safe(2), [1, 0], True],
                           [events(trace), settings[0], saved == b"\xFF" * 512]))

    # Space on the line of the second drive while a block of it waits. The first drive is empty
    card = Card(fat)
    user = User().press("HELP", "DOWN", "DOWN", "DOWN", "DOWN", "RETURN", "RETURN").do("late write", 1, 0x44)
    trace, screens, _, saved = run(user.press("SPACE").screen().wait(4000).press("SPACE").screen(), card)
    results.append(compare("Space does not take the disk out of the second drive while a block waits",
                           [["=Other:<Saving>", " Other:<Mount Drive>"], ["MOUNT", "SAVED", "UNMOUNT"], True],
                           [[screen.lines[4] for screen in screens], [event.split()[0] for event in trace.of("MOUNT", "UNMOUNT", "SAVED", "LOST")],
                            saved == b"\x44" * 512]))

    # The next block comes when everything is saved and the menu is drawn: the window opens once more
    def second(byte):
        user = User().press("HELP", "DOWN", "DOWN", "DOWN", "RETURN", "RETURN", "UP").do("write", 0, 0x99)
        user.press("RETURN", "F13", "RETURN", *GO).wait(SHOWN).at(shell.labels["OPTM_SHOW"], "write", 0, byte)
        return user.wait(2800).screen()
    trace, screens, settings, saved = run(second(0xAA).wait(4000).settings(), Card(fat))
    results.append(compare("a block while the menu is drawn", [waiting, safe(2), [1, 1], True],
                           [screens[0] and screens[0].full, events(trace), settings[0], saved == b"\xAA" * 512]))
    trace, screens, settings, saved = run(second(0xBB).press("SPACE").screen().settings().wait(4000), Card(fat))
    results.append(compare("the user leaves this window: no reset, the box stays empty", [waiting, "Reset", safe(2)[:-2], [0, 0], True],
                           [screens[0] and screens[0].full, screens[1] and screens[1].selected, events(trace), settings[0], saved == b"\xBB" * 512]))
    return results


def size_test(shell):
    """The smallest screen, and screens that are too small."""
    results = []
    user = User().press("HELP", "DOWN", "RETURN").screen()
    trace = shell.run(user, size=(45, 33))
    results.append(compare("45 x 33 characters", window("TB_TEXT", height=33), trace.screens[0].full))
    for size in ((44, 33), (45, 32), (32, 28)):
        trace = shell.run(user, size=size)
        results.append(compare("%d x %d characters are not enough" % size, [True, "MONITOR"],
                               ["The screen is too small" in trace.console, trace.end]))
    return results


def test():
    results = this_core()
    settings = {"VD_ITERATION_SIZE": 2048}                              # an image is written in one step
    with Shell(Core(MENU, flags=FLAGS, drives=2, callbacks=CALLBACKS, code=CODE, settings=settings)) as shell:
        results += window_test(shell) + reset_test(shell) + size_test(shell)
    return results


if __name__ == "__main__":
    report(test)
