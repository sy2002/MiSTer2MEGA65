#!/usr/bin/env python3
"""Test of the checks of the menu that run when the Shell starts.

HELP_MENU_INIT (../options.asm) checks the number of lines, the submenus, the
dependent lines and the height of the menu, and it stops the core with a message
if something is wrong. This script lets it check the menus of the other tests, good ones and
bad ones, and some windows that are too small.

done by sy2002 in 2026 and licensed under GPL v3
"""

import itertools
import re

import menu_struct_test
import optm_deps_test
from menu_model import (DRIVES, SAMPLE, SINGLE, always_hidden, build, members, not_hidden, source, table, validate,
                        validate_dependencies, words)
from testbed import TestbedError, compare, report, routine, run

FORMAT = 0x2DEF         # config.vhd knows dependent lines
OLD = 0xEEEE            # it does not
ROOMY = 100
FRAME = 2

SUBMENUS = {0: "ERR_F_MENUSUB", 1: "ERR_F_MENUSUB", 2: "ERR_F_MENUSTRT2"}
FLAGS = 3               # settings that have no line share the 512 bits with the menu
SIZES = [0, 1, 2, 254, 255, 256, 257, 508, 509, 510, 512, 513, 1000]
DEPENDENCIES = ["ERR_F_DEPMOTHER", "ERR_F_DEPIDX", "ERR_F_DEPMIX", "ERR_F_DEPSELF", "ERR_F_DEPSPECIAL"]


def height(groups, depends):
    """The height of the largest view that the start-up check assumes."""
    return validate(groups, 0xFFFF)[2] - always_hidden(groups, depends)


def real_height(groups, depends):
    """The largest number of lines that a user can see at the same time: try all
    selections of the groups that are mothers."""
    submenus = validate(groups, 0xFFFF)[1]
    mothers = sorted({word & 0xFF for word in depends if word})
    choices = []
    for mother in mothers:
        lines = members(groups, mother)
        choices.append([[], lines[:1]] if groups[lines[0]] & SINGLE else [[line] for line in lines])
    return max(build(groups, level, not_hidden(groups, [int(i in sum(choice, [])) for i in range(len(groups))],
                                               depends))["visible"]
               for choice in itertools.product(*choices) for level in range(submenus + 1))


def menus():
    """A list of (format, window height, start line, groups, dependencies, help lines)."""
    result = [(FORMAT, ROOMY, start, groups, [0] * len(groups), [0] * len(groups))
              for start, groups in menu_struct_test.menus() if start != menu_struct_test.NO_START]
    for groups, depends, special in optm_deps_test.menus():
        result.append((FORMAT, ROOMY, 0, groups, depends, special))
    for menu in (SAMPLE, DRIVES):
        none = [0] * len(menu.groups)
        fits = height(menu.groups, menu.depends)
        all_lines = height(menu.groups, none)
        for window in (fits, fits - 1, 1):
            result.append((FORMAT, window + FRAME, menu.start, menu.groups, menu.depends, none))
        # Without dependencies all lines are visible all the time
        for window in (all_lines, all_lines - 1):
            result.append((OLD, window + FRAME, menu.start, menu.groups, menu.depends, none))
    return result


def expected():
    lines = ["OK %04X" % size if 1 <= size <= 512 - FLAGS else "ERR_F_MENUSIZE %04X" % size for size in SIZES]
    for kind, window, start, groups, depends, special in menus():
        verdict, a, b = validate(groups, start)
        if verdict == "ERR":
            lines.append("INDEX %s %04X" % (SUBMENUS[a], b))
            continue
        used = depends if kind == FORMAT else [0] * len(groups)
        wrong = validate_dependencies(groups, used, special)
        if wrong != ("OK",):
            lines.append("INDEX %s %04X" % (DEPENDENCIES[wrong[1]], wrong[2]))
        elif height(groups, used) > window - FRAME:
            lines.append("ERR_F_MENUHGT %04X" % height(groups, used))
        else:
            lines.append("OK %04X" % a)
    return lines


def size_check():
    """The part of HELP_MENU_INIT that checks the number of lines in R7."""
    found = re.findall(r"^ +MOVE +1, R9 *\n(?: .*\n)*? +RBRA +FATAL, 1 *\n", routine("options.asm", "HELP_MENU_INIT"),
                       re.M)
    if not found or "ERR_F_MENUSIZE" not in found[0]:
        raise TestbedError("options.asm: the check of the number of lines is not where it was")
    return "TB_SIZE\n" + found[0]


def test():
    code = size_check() + re.sub(r"(MOVE\s+M2M\$CFG_\w+, @R0.*\n)", r"\1                RSUB    TB_WINDOW, 1\n",
                  routine("options.asm", "_HLP_S3") + routine("options.asm", "OPTM_DEPS_PROBE"))
    names = sorted(set(re.findall(r"ERR_F_\w+", code)))
    generated = "OPTM_FLAGS .EQU %d\n" % FLAGS + source(
        words("SIZES", SIZES, [0xFFFF])
        + words("NAMES", *([name, "NAME_" + name] for name in names), [0])
        + ['NAME_%s .ASCII_W "%s"' % (name, name) for name in names]
        + table("MENUS", [([kind, window, start, len(groups)], groups, depends, special)
                          for kind, window, start, groups, depends, special in menus()]))
    got = run("menu_start_test", files={"menu_start_code.asm": code, "menu_start_menus.asm": generated})
    got = [line for line in got if not line.startswith("Configuration: ")]     # the log
    # Nobody wants to be stopped by a menu that is not too high
    too_strict = [groups for groups, depends, special in optm_deps_test.menus() + [(DRIVES.groups, DRIVES.depends, [0] * 99)]
                  if validate_dependencies(groups, depends, special) == ("OK",) and validate(groups, 0)[0] == "OK"
                  and height(groups, depends) > real_height(groups, depends)]
    return [
        compare("%d numbers of lines and %d menus" % (len(SIZES), len(menus())), expected(), got),
        compare("the height is never too large", [], too_strict),
    ]


if __name__ == "__main__":
    report(test)
