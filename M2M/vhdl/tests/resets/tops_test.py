#!/usr/bin/env python3
"""Checks which resets reach the core in the four board tops.

The tops combine the resets in the port map of the core. For each combination of the reset button (long
and short press), the reset by the firmware and the reset of the core clock this script calculates
main_reset_m2m_i and main_reset_core_i and compares them with the rule:

    hard reset   long press, or the clock of the core is not ready
    soft reset   any press, or the firmware

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import itertools
import os
import re
import sys

VHDL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
INPUTS = ("main_reset_m2m", "main_reset_core", "main_qnice_reset", "main_rst")
RULES = {"main_reset_m2m_i": lambda m2m, core, qnice, rst: m2m or rst,
         "main_reset_core_i": lambda m2m, core, qnice, rst: core or qnice}


def main():
    errors = 0
    for board in ("r3", "r4", "r5", "r6"):
        name = "top_mega65-{0}.vhd".format(board)
        with open(os.path.join(VHDL, name), encoding="latin-1") as f:
            code = re.sub(r"--[^\n]*", "", f.read())
        for port, rule in RULES.items():
            terms = re.findall(r"\b" + port + r"\s*=>\s*([\w\s()]+?)\s*,", code)
            if len(terms) != 1 or not set(re.findall(r"\w+", terms[0])) <= set(INPUTS) | {"or", "and", "not"}:
                print("   {0}: cannot read the term of {1}: {2}".format(name, port, terms))
                errors += 1
                continue
            for values in itertools.product((False, True), repeat=len(INPUTS)):
                got = eval(terms[0], {"__builtins__": {}}, dict(zip(INPUTS, values)))
                if bool(got) != rule(*values):
                    active = [i for i, v in zip(INPUTS, values) if v] or ["no reset"]
                    print("   {0}: {1} is {2} with {3}".format(name, port, "active" if got else "not active",
                                                              " and ".join(active)))
                    errors += 1
                    break
    if errors:
        print("RESULT: FAIL {0} wrong reset terms in the board tops".format(errors))
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
