#!/usr/bin/env python3
"""The selector of the HDMI pixel clock loads the right table into the MMCM.

    test_tables.py [-v]

Runs tb_video_out_clock_tables.vhd and compares what the state machine of
video_out_clock.vhd writes into the MMCM with the tables of that file:

1. Every selector from 0000 to 1111 loads its own table, all 23 registers in the right
   order. A selector without a table loads the one of 0010.
2. When the selector changes while a table is loaded, the last selector wins.
3. When the bits of the selector do not arrive at the same time, no table is loaded that
   nobody asked for. On the way from 0001 to 0010 this could be 0011: 148.5 MHz, twice as
   fast as the logic behind it can run.

The second run is with a copy of the file that looks at the selector itself and not at
the synchronized one. It has to fail in part 3: this proves that the bench sees it.

M2M/tools/mmcm_tables.py checks what is in the tables. -v prints every load. Prints
"RESULT: PASS" or "RESULT: FAIL ..." as its last line. Needs nvc (the environment
variable NVC, otherwise the program on the path).

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "M2M", "tools"))
import mmcm_tables  # noqa: E402

SOURCE = os.path.join(ROOT, "M2M", "vhdl", "controllers", "HDMI", "video_out_clock.vhd")
ROWS = 23


class Failure(Exception):
    pass


def simulate(source, folder):
    os.makedirs(folder)
    nvc = [os.environ.get("NVC") or "nvc", "--std=2008"]
    bench = "tb_video_out_clock_tables"
    text = ""
    for arguments in (
            ["--work=unisim", "-a", os.path.join(HERE, "unisim_models.vhd")],
            ["-L", ".", "-a", os.path.join(ROOT, "M2M", "vhdl", "cdc_stable.vhd"), source,
             os.path.join(HERE, bench + ".vhd")],
            ["-L", ".", "-e", bench],
            ["-L", ".", "-r", "--exit-severity=failure", bench]):
        done = subprocess.run(nvc + arguments, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              universal_newlines=True)
        text = done.stdout
        if done.returncode != 0:
            raise Failure("nvc %s\n%s" % (" ".join(arguments), text[-2000:]))
    if "\nDONE" not in text:
        raise Failure("the simulation did not finish:\n" + text[-2000:])
    return text


def file_tables():
    """Return {selector: [(address, data, mask)]} for all 16 selectors."""
    tables = {}
    for table in mmcm_tables.parse_vhdl(SOURCE):
        first = {"cfg_tbl": 0, "cfg_tbl_raw": 8}[table["function"]]
        tables[first + (table["base"] >> 5)] = [(row[1] & 0x7F, row[2], row[3]) for row in table["rows"]]
    return {selector: tables.get(selector, tables[2]) for selector in range(16)}


def fits(load, table):
    """The written registers are those of the table. The mask names the bits that the MMCM keeps."""
    return len(load) == len(table) and all(
        address == wanted and (data ^ value) & ~mask & 0xFFFF == 0
        for (address, data), (wanted, value, mask) in zip(load, table))


def check(log, tables, verbose):
    errors, loads, steps = [], 0, 0
    asked, writes = [], []
    before = None                       # the selector before the step
    for line in log.splitlines():
        word = line.split()
        if line.startswith("REQ "):
            asked.append(int(word[1], 2))
        elif line.startswith("WR "):
            writes.append((int(word[1], 16), int(word[2], 16)))
        elif line == "END":
            steps += 1
            name = "step %d, %s" % (steps, " then ".join("{:04b}".format(code) for code in asked))
            step = [writes[i:i + ROWS] for i in range(0, len(writes), ROWS)]
            found = [[code for code in tables if fits(load, tables[code])] for load in step]
            loads += len(step)
            if verbose:
                print("%s: %s" % (name, ", ".join("/".join("{:04b}".format(c) for c in codes) or "?" for codes in found)))
            if not step and tables[asked[-1]] != tables.get(before):
                errors.append("%s: no table was loaded" % name)
            elif step and asked[-1] not in found[-1]:
                errors.append("%s: the last table is not the one of the last selector" % name)
            for codes in found:
                if not codes:
                    errors.append("%s: the written registers are no table of the file" % name)
                elif not set(codes) & set(asked + [before]):
                    errors.append("%s: loads the table of %s, which nobody asked for" % (
                        name, "{:04b}".format(codes[0])))
            before = asked[-1]
            asked, writes = [], []
    return errors, steps, loads


def main():
    verbose = "-v" in sys.argv[1:]
    errors = []
    build = tempfile.mkdtemp(prefix="m2m-pixel-clock.")
    try:
        tables = file_tables()
        if len({tuple(table) for table in tables.values()}) < 9:
            raise Failure("the tables are not different from each other")
        found, steps, loads = check(simulate(SOURCE, os.path.join(build, "design")), tables, verbose)
        print("video_out_clock.vhd: %d steps, %d tables loaded, %d errors" % (steps, loads, len(found)))
        errors += found

        # The copy with the defect
        text = open(SOURCE, encoding="utf-8").read()
        body = text.index("case cfg_state is")
        changed, count = re.subn(r"\bsel_s\b", "sel", text[body:text.index("SYNC1 :", body)])
        if count != 3:
            raise Failure("video_out_clock.vhd does not look as expected: sel_s %d times" % count)
        copy = os.path.join(build, "defect.vhd")
        with open(copy, "w", encoding="utf-8") as output:
            output.write(text[:body] + changed + text[text.index("SYNC1 :", body):])
        found, steps, loads = check(simulate(copy, os.path.join(build, "defect")), tables, verbose)
        print("the copy without the synchronizer: %d steps, %d tables loaded, %d errors, the first one:" % (
            steps, loads, len(found)))
        print("   " + (found[0] if found else "none"))
        if not found or any("nobody asked for" not in error for error in found):
            errors.append("the bench does not see that the synchronizer is missing: %s" % found[:1])
    except Failure as failure:
        errors.append(str(failure))
    finally:
        shutil.rmtree(build)
    for error in errors[:10]:
        print("ERROR " + error)
    print("RESULT: FAIL %d errors" % len(errors) if errors else "RESULT: PASS")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
