#!/usr/bin/env python3
"""Test of menu lines that start an action (OPTM_G_ACTION in config.vhd).

The complete firmware runs in the emulator (shell_emu.py) with a small menu. The
test selects actions with Return, with Space, with a keyboard shortcut, in a
submenu, and with a warning window in front of them, and it looks at the bit of
the line, at its mark and at what OSM_SEL_POST gets. The settings file on the
card has to keep a 0 for them, and a 1 in the file or in the default settings
must not start anything.

The hardware of a core sees only the pulse of the bit. menu_action_tb.vhd sends
the shortest pulse that the Shell can make through the clock domain crossings of
M2M into a slow clock.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import tempfile

from make_rom_test import ROOT
from menu_model import dep
from mkfat32 import Fat32
from shell_emu import CLOSE, HELP, SELECTED, SINGLE, START, SUBMENU, Card, Core, Shell, User
from testbed import HERE, TestbedError, compare, report

GHDL = os.environ.get("GHDL", "ghdl")
ACTION = SINGLE | 1 << 30
RETURN, SPACE = 3, 5                                    # OPTM_KEY_SELECT, OPTM_KEY_SELALT
SAVED = "successfully stored"                           # message of ROSM_SAVE on the serial console

MENU = [
    (" One", 1 | SELECTED | START),
    (" Two", 1),
    (" Format", ACTION | 2, "FORMAT"),
    (" Switch", SINGLE | 3, "SWITCH"),
    (" Erase", ACTION | 4, "ERASE"),                    # a warning window comes first
    (" Reload", ACTION | 5 | dep(3, 1) << 17, "RELOAD"),        # only while Switch is on
    (" Default", ACTION | SELECTED | 6, "DEFAULT"),     # a mistake: an action is no default
    (" Sub: %s", SUBMENU),
    (" Flat", 7 | SELECTED),
    (" Deep", ACTION | 8, "DEEP"),
    (" Back", SUBMENU | CLOSE),
    (" Close Menu", CLOSE),
]
ACTIONS = [i for i, line in enumerate(MENU) if line[1] & 1 << 30]
TOP = ["*One", " Two", " Format", " Switch", " Erase", " Default", " Sub: Flat", " Close Menu"]

CALLBACKS = {
    "OSM_SEL_PRE": """ SYSCALL(enter, 1)
                CMP     4, R8
                RBRA    TB_PRE_GO, !Z
                MOVE    TB_TEXT, R8
                MOVE    OPTM_FLAG_ERASE, R9
                XOR     R10, R10
                RSUB    WARN$CONFIRM, 1
                RBRA    TB_PRE_CANCEL, C
TB_PRE_GO       SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET
TB_PRE_CANCEL   SYSCALL(leave, 1)
                MOVE    OSM_SEL_CANCEL, R8
                XOR     R9, R9
                RET""",
    # Print "POST <group> <item> <bits 0 to 15 of the menu>"
    "OSM_SEL_POST": """ SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    TB_POST, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    M2M$CFM_ADDR, R1
                MOVE    0, @R1
                MOVE    M2M$CFM_DATA, R1
                MOVE    @R1, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                XOR     R8, R8
                XOR     R9, R9
                RET""",
    # F9 selects Format, F11 sets its bit like a setting, F13 switches Switch and saves
    "SC_KEY": """ SYSCALL(enter, 1)
                CMP     2, R8
                RBRA    TB_F11, Z
                CMP     4, R8
                RBRA    TB_F13, Z
                MOVE    2, R8
                RSUB    SC$PRESS, 1
                RBRA    TB_KEY_END, 1
TB_F11          MOVE    OSM_FORMAT, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                RBRA    TB_KEY_END, 1
TB_F13          MOVE    OSM_SWITCH, R8
                RSUB    M2M$GET_SETTING, 1
                XOR     1, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    SC$SAVE_LATER, 1
TB_KEY_END      SYSCALL(leave, 1)
                AND     0xFFFB, SR
                RET""",
}
CODE = """
;STRROM_BEGIN
TB_TEXT         .ASCII_W "\\n Erase\\n\\n Are you sure?\\n"
;STRROM_END
TB_POST         .ASCII_W "POST "
"""


def card_with(data):
    fat = Fat32()
    fat.add_file("/settings", bytes(data))
    return Card(fat)


def shortest_pulse():
    """The clocks of QNICE that the Shell holds a bit at least: the first tick of
    the counter can come at once."""
    with open(os.path.join(HERE, "..", "tools.asm"), encoding="latin-1") as f:
        ticks = re.search(r"^WAIT_PULSE_T\s+\.EQU\s+(\d+)", f.read(), re.M)
    if not ticks or int(ticks.group(1)) < 1:
        raise TestbedError("tools.asm: cannot read WAIT_PULSE_T")
    return (int(ticks.group(1)) - 1) * 65536


def crossing(clocks):
    """The pulse in a slow clock. Returns the last lines of the simulation."""
    stubs = os.path.join(ROOT, "M2M", "vhdl", "tests", "stubs", "xpm_vcomponents.vhd")
    files = [os.path.join(ROOT, "M2M", "vhdl", "cdc_stable.vhd"), os.path.join(HERE, "menu_action_tb.vhd")]
    with tempfile.TemporaryDirectory() as folder:
        for command in (["-a", "--std=08", "--work=xpm", stubs], ["-a", "--std=08", "-P."] + files,
                        ["-e", "--std=08", "-P.", "menu_action_tb"],
                        ["-r", "--std=08", "-P.", "menu_action_tb", "-gG_PULSE=%d" % clocks]):
            done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if done.returncode != 0:
                break
        return re.findall(r"(?:note|error|failure)\)?: (.*)", done.stdout.decode("latin-1"))[-3:]


def test():
    results = []
    clocks = shortest_pulse()
    with Shell(Core(MENU, flags=("ERASE",), callbacks=CALLBACKS, code=CODE)) as shell:
        size = len(MENU) + 1
        line = shell.line

        def run(user, card=None):
            """Add the history of all actions to the trace: {line: [(from, to), ...]} in microseconds."""
            for i in ACTIONS:
                user.do("history", i)
            trace = shell.run(user, card=card)
            edges = {i: [] for i in ACTIONS}
            for event in trace.of("BIT"):
                bit, value, time = map(int, event.split()[1:4])
                edges[bit].append((value, time))
            trace.pulses = {i: [(a[1], b[1]) for a, b in zip(e[::2], e[1::2])] for i, e in edges.items() if e}
            trace.odd = [i for i, e in edges.items() if len(e) % 2]                     # the bit is still 1
            trace.lengths = [b - a for pulses in trace.pulses.values() for a, b in pulses]
            trace.posts = [tuple(int(word, 16) for word in post)
                           for post in re.findall(r"POST (\w{4})(\w{4})(\w{4})", trace.console)]
            return trace

        count = lambda trace: {i: len(pulses) for i, pulses in trace.pulses.items()}
        bit = lambda name: 1 << line(name)

        # The default settings: the action with OPTM_G_STDSEL does not start
        user = User().settings().press("HELP").screen()
        user.press("DOWN", "DOWN", "RETURN").screen().settings()                        # 1: Format with Return
        user.press("SPACE").screen()                                                    # 2: again, with Space
        user.press("UP", "RETURN").settings().press("HELP", "F9").settings()            # Two, then a shortcut
        user.press("HELP").screen()                                                     # 3
        trace = run(user)
        s, bits = trace.screens, trace.settings
        two = [" One", "*Two"] + TOP[2:]
        results += [
            compare("the menu, no action is marked", TOP, s[0].lines[:len(TOP)]),
            compare("no action is on at the start", [1] + [0] * 7 + [1] + [0] * 4, bits[0][:size]),
            compare("Return: afterwards the line has no mark", [TOP, "Format", bits[0]], [s[1].lines[:len(TOP)], s[1].selected, bits[1]]),
            compare("Space: the same", [s[1].lines, s[1].selected], [s[2].lines, s[2].selected]),
            compare("a shortcut leaves nothing behind", [bits[2], two], [bits[3], s[3].lines[:len(TOP)]]),
            compare("three pulses of Format, none of the others", {line("FORMAT"): 3}, count(trace)),
            compare("OSM_SEL_POST gets the group and on, the bit is 1",
                    [(2, 1, 0x101 | bit("FORMAT"))] * 2 + [(1, 1, 0x102), (2, 1, 0x102 | bit("FORMAT"))], trace.posts),
        ]
        lengths = trace.lengths

        # A warning window: leave it, then confirm. A dependent action, and one in a submenu.
        user = User().press("HELP", "DOWN", "DOWN", "DOWN", "DOWN", "RETURN", "RUNSTOP").screen().settings()    # 0: left
        user.press("RETURN", "LEFT", "RIGHT", "UP", "DOWN").wait(500).screen().settings()                       # 1: confirmed
        user.press("UP", "RETURN", "DOWN", "DOWN", "RETURN").screen()                                           # 2: Reload
        user.press("DOWN", "DOWN", "RETURN", "DOWN", "RETURN").screen().settings()                              # 3: Deep
        trace = run(user)
        s, bits = trace.screens, trace.settings
        on = TOP[:3] + ["=Switch", " Erase", " Reload"] + TOP[5:]
        results += [
            compare("the user leaves the warning window", [TOP, "Erase", 0], [s[0].lines[:len(TOP)], s[0].selected, bits[0][line("ERASE")]]),
            compare("the user confirms the warning", [TOP, "Erase", bits[0]], [s[1].lines[:len(TOP)], s[1].selected, bits[1]]),
            compare("a dependent action", [on, "Reload"], [s[2].lines[:len(on)], s[2].selected]),
            compare("an action in a submenu", ["*Flat", " Deep", " Back"], s[3].lines[:3]),
            compare("one pulse each", {line(name): 1 for name in ("ERASE", "RELOAD", "DEEP")}, count(trace)),
            compare("OSM_SEL_POST does not run for the window that the user has left",
                    [(4, 1), (3, 1), (5, 1), (8, 1)], [post[:2] for post in trace.posts]),
        ]
        lengths += trace.lengths

        # The settings file: an action alone changes nothing, and with a setting the action is saved as 0
        old = [1 if i in ACTIONS or i in (1, 8) else 0 for i in range(size)]            # an old file with 1 for each action
        card = card_with(old)
        trace = run(User().settings().press("HELP", "DOWN", "DOWN", "RETURN", "HELP").wait(4000), card)
        results += [
            compare("a file with 1 for each action starts none of them", [0] * len(ACTIONS), [trace.settings[0][i] for i in ACTIONS]),
            compare("the settings of the file are there", [0, 1], trace.settings[0][:2]),
            compare("one pulse, for the action that the user has selected", {line("FORMAT"): 1}, count(trace)),
            compare("an action is no reason to save", [0, old], [trace.console.count(SAVED), list(card.read("/settings"))]),
        ]
        trace = run(User().press("HELP", "DOWN", "DOWN", "RETURN", "DOWN", "RETURN", "HELP").settings().wait(4000), card)
        wanted = [0 if i in ACTIONS else value for i, value in enumerate(old)]
        wanted[line("SWITCH")] = 1
        results.append(compare("the file has 0 for each action after the next saving", wanted, list(card.read("/settings"))))
        trace = run(User().settings().press("HELP").screen(), card)
        results.append(compare("the next start: no pulse", [wanted, {}], [trace.settings[0][:size], count(trace)]))

        # The core sets the bit like a setting. It is not saved, and selecting the line still means "on".
        user = User().press("F11", "F13").wait(4000).settings().press("HELP").screen().press("DOWN", "DOWN", "RETURN").screen().settings()
        trace = run(user, card)
        wanted[line("SWITCH")] = 0
        results += [
            compare("the core has set the bit: the file has 0", [1, wanted], [trace.settings[0][line("FORMAT")], list(card.read("/settings"))]),
            compare("then the line has a mark", "=Format", trace.screens[0].lines[2]),
            compare("the user selects it: on, then the mark and the bit are gone",
                    [[(2, 1)], " Format", 0], [[post[:2] for post in trace.posts], trace.screens[1].lines[2], trace.settings[1][line("FORMAT")]]),
        ]

    microseconds = clocks / 50
    print("     %d pulses with %d to %d us, the shortest possible one has %d us" % (len(lengths), min(lengths), max(lengths), microseconds))
    results.append(compare("each pulse is long enough, and the menu does not wait much longer",
                           [True, True], [min(lengths) >= microseconds, max(lengths) < 3 * microseconds + 1000]))
    results.append(compare("the shortest pulse arrives in a clock of 10 kHz", ["menu_action_tb: done"], crossing(clocks)[-1:]))
    results.append(compare("a pulse of 200 clocks does not", True, any("lost" in text for text in crossing(200))))
    return results


if __name__ == "__main__":
    report(test)
