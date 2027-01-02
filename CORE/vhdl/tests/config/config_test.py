#!/usr/bin/env python3
"""Test of the menu tables and of the switch RESET_KEEP that config.vhd offers to
the firmware.

The script reads OPTM_GROUPS and RESET_KEEP out of config.vhd, calculates which
words the firmware has to see, and compares them with the ones of a simulation.
It does this three times: with config.vhd as it is, with a copy in which some
lines have a dependency and RESET_KEEP has the other value, and with a copy that
has 512 lines, which is the maximum. And no copy may come to life in which a line
depends on the fifth item of another group.

done by sy2002 in 2026 and licensed under GPL v3
"""

import difflib
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CONFIG = os.path.join(HERE, "..", "..", "config.vhd")
GHDL = os.environ.get("GHDL", "ghdl")

# The tables of one flag per line, and the bit of the flag in OPTM_GROUPS
FLAGS = {0x0302: 8, 0x0303: 9, 0x0304: 10, 0x0306: 11, 0x0307: 15, 0x0310: 13, 0x0311: 16}

RESET_KEEP = re.compile(r"(constant\s+RESET_KEEP\s*:\s*boolean\s*:=\s*)(true|false)")


def OPTM_DEP(mother, *items):
    return 1 << 29 | sum(1 << item for item in set(items)) << 25 | mother << 17


def find_groups(source):
    """Return the start and the end of the aggregate behind OPTM_GROUPS and its
    expressions, without comments."""
    begin = re.search(r"constant\s+OPTM_GROUPS\s*:\s*\w+\s*:=\s*\(", source).end()
    end = source.index(";", re.compile(r"(--.*\n|[^;-]|-(?!-))*").match(source, begin).end())
    inside = re.sub(r"--.*", "", source[begin:end]).strip()
    assert inside.endswith(")")
    return begin, end, [" ".join(entry.split()) for entry in re.split(r",(?![^()]*\))", inside[:-1])]


def expected(source):
    names = {name: int(number.replace("16#", "0x").strip("#"), 0) for name, number in
             re.findall(r"constant\s+(OPTM_\w+)\s*:\s*\w+\s*:=\s*(16#\w+#|\d+)", source)}
    names.update(OPTM_DEP=OPTM_DEP, OPTM_DEP2=OPTM_DEP)
    lines = [eval(entry, names) for entry in find_groups(source)[2]]
    tables = {0x0301: [line & 0xD0FF | (line >> 30 & 1) << 11 for line in lines],
              0x0313: [line >> 17 & 0x1FFF for line in lines]}
    for selector, bit in FLAGS.items():
        tables[selector] = [line >> bit & 1 for line in lines]
    rows = [(selector, tables[selector]) for selector in sorted(tables)]
    rows += [(0x0305, [len(lines)]), (0x0313, [0x2DEF])]
    # The firmware sees 0 for true, like in a config.vhd that has no RESET_KEEP
    rows.append((0x0110, [int(RESET_KEEP.search(source).group(2) == "false")]))
    return len(lines), ["%04X :" % selector + "".join(" %04X" % word for word in table) for selector, table in rows]


def simulate(source, count):
    with tempfile.TemporaryDirectory() as folder:
        with open(os.path.join(folder, "config.vhd"), "w") as f:
            f.write(source)
        for command in (["-a", "--std=08", "config.vhd", os.path.join(HERE, "config_tb.vhd")],
                        ["-e", "--std=08", "config_tb"],
                        ["-r", "--std=08", "config_tb", "-gG_LINES=%d" % count]):
            done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if done.returncode != 0:
                break
        return done.stdout.decode().rstrip("\n").split("\n")


def changed(source):
    """Add a dependency to every third line, with the smallest and the largest
    number of a group, all items, and the same item twice. Make two lines start
    an action, one of them with a dependency: this is the entry with the most
    bits. Give RESET_KEEP the other value."""
    source = RESET_KEEP.sub(lambda m: m.group(1) + ("false" if m.group(2) == "true" else "true"), source)
    begin, end, entries = find_groups(source)
    for i, added in enumerate(["OPTM_DEP(1, 0)", "OPTM_DEP(254, 3)", "OPTM_DEP2(85, 1, 2)", "OPTM_DEP2(170, 0, 3)",
                              "OPTM_DEP2(5, 1, 1)"]):
        entries[3 * i + 2] += " + " + added
    for i in (3, 5):
        entries[i] = "254 + OPTM_G_SINGLESEL + OPTM_G_ACTION" + (" + OPTM_DEP(254, 3)" if i == 5 else "")
    return source[:begin] + ",\n".join(entries) + ")" + source[end:]


def with_dependency(source, added):
    """The third line depends on another one."""
    begin, end, entries = find_groups(source)
    entries[2] += " + " + added
    return source[:begin] + ",\n".join(entries) + ")" + source[end:]


def with_512_lines(source):
    """Repeat the first line until there are 512. The text of the menu does not matter here."""
    begin, end, entries = find_groups(source)
    source = source[:begin] + ",\n".join([entries[0]] * (512 - len(entries)) + entries) + ")" + source[end:]
    source, found = re.subn(r"(constant\s+OPTM_SIZE\s*:\s*natural\s*:=\s*)\d+", r"\g<1>512", source)
    assert found == 1
    return source


def main():
    with open(CONFIG) as f:
        source = f.read()
    failed = []
    for name, text in (("config.vhd", source), ("config.vhd with dependencies", changed(source)),
                       ("config.vhd with a large menu", with_512_lines(source))):
        count, wanted = expected(text)
        got = simulate(text, count)
        print("%-4s %s: %d lines" % ("ok" if got == wanted else "FAIL", name, count))
        if got != wanted:
            failed.append(name)
            print("\n".join(difflib.unified_diff(wanted, got, "expected", "got", lineterm="", n=0)))
    # There are four bits for the items. The fifth item would be the bit of OPTM_G_ACTION: the line would be always
    # visible and start an action.
    for added in ("OPTM_DEP(1, 4)", "OPTM_DEP2(1, 0, 4)", "OPTM_DEP2(1, 4, 0)"):
        got = simulate(with_dependency(source, added), 3)
        rejected = any("bound check failure" in line for line in got)
        print("%-4s config.vhd with %s" % ("ok" if rejected else "FAIL", added))
        if not rejected:
            failed.append(added)
            print("the simulation accepts it. The first three lines of the menu: %s" % got[0])
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
