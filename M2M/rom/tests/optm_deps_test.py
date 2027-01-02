#!/usr/bin/env python3
"""Test of the menu lines that depend on other lines (../optm_deps.asm).

optm_deps_test.asm checks the dependencies of the menus that stand here and of
random ones. Then it shows what is visible for some selections. The expected
output comes from the model in menu_model.py.

done by sy2002 in 2026 and licensed under GPL v3
"""

import random

from menu_model import (CLOSE, DEPENDENT, DRIVES, HEADLINE, LARGE, OPEN, QUIT, SAMPLE, SINGLE, always_hidden, build, dep,
                        members, not_hidden, number_of_submenus, source, summary, table, validate_dependencies)
from testbed import compare, report, run

NOTHING = 0xFFFF        # there is no submenu to summarize

# A radio group (22) and a switch (14) as mothers, and all kinds of lines that
# depend on them
GROUPS = [HEADLINE, OPEN, 22, 22, CLOSE, SINGLE | 14, OPEN, 13, 25, 13, 25, 15, 16, SINGLE | 17, 0, CLOSE, QUIT]
DEPENDS = {7: dep(22, 0), 9: dep(22, 0), 8: dep(22, 1), 10: dep(22, 1), 11: dep(14, 1), 12: dep(22, 0, 1),
           13: dep(22, 0), 14: dep(22, 1)}

# A mother with five items: only the first four of them can make a line visible
MANY = [40, 40, 40, 40, 40, SINGLE | 41, 0, 0, 0, 0, 0, QUIT]
MANY_DEPENDS = {6: dep(40, 2, 3), 7: dep(40, 2, 3), 8: dep(40, 0, 1), 9: dep(41, 1), 10: dep(41, 1)}

# One mother swaps the items of another group, as in DRIVES
SWAP = [50, 50, 50, 51, 51, 0, 0, 0, 0, 0, 0, QUIT]
SWAP_DEPENDS = {3: dep(50, 0, 1), 4: dep(50, 2), 5: dep(50, 0, 2), 6: dep(50, 1, 2), 7: dep(50, 1, 2),
                8: dep(51, 0, 1), 9: dep(51, 0)}


def words(groups, depends):
    return [depends.get(i, 0) for i in range(len(groups))]


def menus():
    """A list of (group words, dependencies, special lines)."""
    def broken(**changes):
        return words(GROUPS, {**DEPENDS, **{int(line[1:]): word for line, word in changes.items()}})

    good = [(GROUPS, words(GROUPS, DEPENDS)), (MANY, words(MANY, MANY_DEPENDS)), (SWAP, words(SWAP, SWAP_DEPENDS)),
            (DRIVES.groups, DRIVES.depends), (SAMPLE.groups, SAMPLE.depends), (LARGE.groups, LARGE.depends),
            (GROUPS, broken(_0=dep(22, 1), _11=dep(14, 0))),
            (GROUPS, broken(_7=dep(22, 1))),                        # a group with two different items
            (GROUPS, broken(_2=dep(14, 1), _3=dep(14, 1)))]         # the mother has a mother
    bad = [
        (GROUPS, broken(_7=dep(99, 0), _9=dep(99, 0))),             # no such mother
        (GROUPS, broken(_7=dep(0, 0))), (GROUPS, broken(_7=dep(255, 0))),
        (GROUPS, broken(_7=dep(22, 2), _9=dep(22, 2))),             # no such item
        (GROUPS, broken(_7=dep(22, 0, 2))), (GROUPS, broken(_7=dep(22))),
        (GROUPS, broken(_11=dep(14, 2))), (GROUPS, broken(_11=dep(14, 3))),
        (SWAP, words(SWAP, {**SWAP_DEPENDS, 5: dep(50, 3)})),
        (GROUPS, broken(_9=dep(14, 0))), (GROUPS, broken(_9=0)), (GROUPS, broken(_2=dep(14, 0))),  # two mothers
        (GROUPS, broken(_11=dep(15, 0))),                           # its own mother
        (GROUPS, broken(_6=dep(22, 0))), (GROUPS, broken(_15=dep(22, 0))), (GROUPS, broken(_16=dep(22, 0))),
    ]
    result = [(groups, depends, [0] * len(groups)) for groups, depends in good + bad]
    result.append((GROUPS, words(GROUPS, DEPENDS), [int(i == 13) for i in range(len(GROUPS))]))    # a help line

    dice = random.Random(67)
    for _ in range(80):
        groups = [dice.choice([0, HEADLINE, 1, 1, 2, 2, 2, 3, 3, SINGLE | 4, SINGLE | 5, QUIT])
                  for _ in range(dice.randint(2, 16))]
        mothers = [group for group in range(1, 6) if members(groups, group)] or [1]
        # The lines of a group get the same mother, but sometimes there is a mistake
        mother = {group: dice.choice([m for m in mothers if m != group] + [0]) for group in range(6)}
        depends = []
        for word in groups:
            m = mother.get(word & 0xFF, 0) if dice.random() < 0.97 else dice.randint(1, 6)
            count = 2 if m > 3 else min(len(members(groups, m)), 4)
            items = [k for k in range(count) if dice.random() < 0.6] or [0]
            depends.append(dep(m, *items) if m else 0)
        result.append((groups, depends, [0] * len(groups)))
    return result


def states():
    """A list of (level, line that opens a submenu, group words, dependencies,
    selected state)."""
    result, dice = [], random.Random(68)
    for groups, depends, special in menus():
        if validate_dependencies(groups, depends, special) != ("OK",):
            continue
        openers = [i for i, word in enumerate(groups) if word == OPEN]
        for _ in range(3 if openers else 1):
            selected = [0] * len(groups)
            for group in {word & 0xFF for word in groups if word & 0xFF and word < OPEN}:
                lines = members(groups, group)
                if groups[lines[0]] & SINGLE:
                    selected[lines[0]] = dice.randint(0, 1)
                elif dice.random() < 0.95:              # otherwise nothing is selected
                    selected[dice.choice(lines)] = 1
            result.append((dice.randint(0, len(openers)), dice.choice(openers) if openers else NOTHING,
                           groups, depends, selected))
    return result


def hexadecimal(name, *numbers):
    return name + "".join(" %04X" % n for n in numbers)


def expected():
    lines = []
    for groups, depends, special in menus():
        verdict = validate_dependencies(groups, depends, special)
        if verdict[0] == "ERR":
            lines.append(hexadecimal("V ERR", *verdict[1:]))
        else:
            resolved = [0x8000 | (word & 0x0F00) << 1 | members(groups, word & 0xFF)[0] if word & DEPENDENT else 0
                        for word in depends]
            lines.append(hexadecimal("V OK", always_hidden(groups, depends)) + hexadecimal(" :", *resolved))
    for level, opener, groups, depends, selected in states():
        shown = not_hidden(groups, selected, depends)
        result = build(groups, level, shown)
        lines.append(hexadecimal("B", result["visible"]) + hexadecimal(" :", *result["words"]))
        if opener != NOTHING:
            verdict, number = summary(groups, selected, opener, shown)
            lines.append(hexadecimal("S " + verdict, number))
    return lines


def test():
    assert all(number_of_submenus(groups) >= level for level, _, groups, _, _ in states())
    generated = source(
        table("MENUS", [([len(groups)], groups, depends, special) for groups, depends, special in menus()])
        + table("STATES", [([level, opener, len(groups)], groups, depends, selected)
                           for level, opener, groups, depends, selected in states()]))
    return [compare("%d menus and %d selections" % (len(menus()), len(states())), expected(),
                    run("optm_deps_test", files={"optm_deps_menus.asm": generated}))]


if __name__ == "__main__":
    report(test)
