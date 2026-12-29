#!/usr/bin/env python3
"""Test of the menu structure routines (../menu_struct.asm).

menu_struct_test.asm lets them check and build a lot of menus: the ones that
stand here, and random ones, with and without broken brackets. The expected
output comes from the model in menu_model.py.

done by sy2002 in 2026 and licensed under GPL v3
"""

import random

from menu_model import (CLOSE, CORNERS, HEADLINE, LARGE, OPEN, QUIT, SAMPLE, SINGLE, build, number_of_submenus,
                        source, summary, table, validate)
from testbed import compare, report, run

NO_START = 0xFFFF       # validate() does not look at the start line


def menus():
    """A list of (start line, group words)."""
    result = [
        (SAMPLE.start, SAMPLE.groups),
        (SAMPLE.find(" Scaling: %s"), SAMPLE.groups),   # start line in a submenu
        (CORNERS.start, CORNERS.groups),
        (LARGE.start, LARGE.groups),
        (1, [HEADLINE, 5, OPEN, 6, CLOSE, OPEN, 7, CLOSE, 8]),
        (3, [OPEN, 5, CLOSE, 7]),                       # begins with a submenu
        (0, [7, OPEN, 5, CLOSE]),                       # ends with one
        (0, [1] + [OPEN] * 10 + [2] + [CLOSE] * 10),    # ten levels
        (0, [OPEN, 5, CLOSE]),                          # starts on a label
        (1, [OPEN, 5, CLOSE]),                          # starts inside
        (2, [OPEN, 5, CLOSE]),                          # starts on "Back"
        (1, [OPEN, OPEN, 5, CLOSE, CLOSE]),             # starts on a nested label
        (0, [1, OPEN, 5]),                              # not closed
        (1, [OPEN, 5, OPEN, 6, CLOSE]),
        (0, [CLOSE, 1]),                                # not opened
        (1, [OPEN, 5, CLOSE, CLOSE, OPEN, 5, CLOSE]),
        (NO_START, [OPEN, 5]),
    ]
    dice = random.Random(65)
    for _ in range(60):
        words, depth = [], 0
        for _ in range(dice.randint(1, 14)):
            kind = dice.random()
            if kind < 0.25:
                words.append(OPEN)
                depth += 1
            elif kind < 0.5 and (depth or dice.random() < 0.1):
                words.append(CLOSE)
                depth -= 1
            else:
                words.append(dice.choice([0, HEADLINE, 1, 254, SINGLE | 3, QUIT]))
        if dice.random() < 0.8:
            words += [CLOSE] * depth
        result.append((dice.randrange(len(words)), words))
    return result


def summaries():
    """A list of (line that opens the submenu, group words, selected state)."""
    def sample(opener, **changes):
        selected = list(SAMPLE.selected)
        for text, state in changes.items():
            selected[SAMPLE.find(" " + text)] = state
        return SAMPLE.find(opener), SAMPLE.groups, selected

    result = [
        sample(" Display: %s"),
        # Nothing of its own is selected. The selection in the submenu inside
        # must not count.
        (SAMPLE.find(" Display: %s"), SAMPLE.groups,
         [state * (i > SAMPLE.find(" Filter: %s")) for i, state in enumerate(SAMPLE.selected)]),
        sample(" Filter: %s"),
        sample(" Volume: %s"),
        sample(" Volume: %s", **{"100%": 0, "50%": 1}),
        sample(" Advanced"),
        sample(" Scaling: %s", Small=0, Large=1),
        (2, [OPEN, 1, CLOSE], [0, 0, 0]),               # end of the menu
        (LARGE.find(" Page 9: %s"), LARGE.groups, LARGE.selected),
    ]
    dice = random.Random(66)
    for _, words in menus():
        openers = [i for i, word in enumerate(words) if word == OPEN]
        if openers:
            result.append((dice.choice(openers), words, [dice.randint(0, 1) for _ in words]))
    return result


def hexadecimal(name, *numbers):
    return name + "".join(" %04X" % n for n in numbers)


def expected():
    lines = []
    for start, groups in menus():
        verdict, a, b = validate(groups, start)
        lines.append(hexadecimal("V " + verdict, a, b))
        for level in range(number_of_submenus(groups) + 1 if verdict == "OK" else 1):
            result = build(groups, level)
            if isinstance(result, int):
                lines.append(hexadecimal("B", level) + hexadecimal(" BROKEN", result))
            else:
                lines.append(hexadecimal("B", level, result["visible"], result["parent"], result["opener"])
                             + hexadecimal(" :", len(groups), *result["words"]))
    for opener, groups, selected in summaries():
        verdict, number = summary(groups, selected, opener)
        lines.append(hexadecimal("S " + verdict, number))
    return lines


def test():
    generated = source(
        table("MENUS", [([start, len(groups)], groups) for start, groups in menus()])
        + table("SUMMARIES", [([opener, len(groups)], groups, selected)
                              for opener, groups, selected in summaries()]))
    return [compare("%d menus and %d summaries" % (len(menus()), len(summaries())), expected(),
                    run("menu_struct_test", files={"menu_struct_menus.asm": generated}))]


if __name__ == "__main__":
    report(test)
