#!/usr/bin/env python3
"""Test of the sorted linked list of the file browser (../llist.asm).

llist_test.asm inserts 500 strings into a sorted list. It prints them in the
order in which it inserts them, then along the NEXT pointers and then along
the PREV pointers. This script takes the strings out of the source and sorts
them with Python.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import re

from testbed import HERE, compare, report, run


def test():
    with open(os.path.join(HERE, "llist_test.asm")) as f:
        source = f.read()
    data = source[source.index("\nTEST_DATA_START"):]
    strings = re.findall(r'\.ASCII_W "([0-9A-Za-z]+)"', data)
    count = re.search(r"TEST_STR_COUNT\s+\.EQU\s+(\d+)", source).group(1)
    ascending = sorted(strings, key=str.upper)

    # The lists are separated by headlines between two lines of "="
    lists = []
    lines = iter(run("llist_test"))
    for line in lines:
        if line.startswith("===="):
            next(lines)
            next(lines)
            lists.append([])
        elif line and lists:
            lists[-1].append(line)
    unsorted, forward, backward = (lists + [[], [], []])[:3]

    return [
        compare("the source has %s different strings" % count, [count], [str(len(set(map(str.upper, strings))))]),
        compare("the test program inserts them all", strings, unsorted),
        compare("the list is sorted along the NEXT pointers", ascending, forward),
        compare("the list is sorted along the PREV pointers", ascending[::-1], backward),
    ]


if __name__ == "__main__":
    report(test)
