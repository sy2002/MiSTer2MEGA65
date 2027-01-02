#!/usr/bin/env python3
"""Test of M2M/video_filters/convert.py, of the tables that it has made, and of
M2M/tools/make_filter_rom.sh, which collects them for a block RAM.

done by sy2002 in 2026 and licensed under GPL v3
"""

import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

TOOLS = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCE = os.path.join(TOOLS, "..", "video_filters")

failures = []


def check(name, ok, output=""):
    print("%-4s %s" % ("ok" if ok else "FAIL", name))
    if not ok:
        failures.append(name)
        for line in output.splitlines()[-5:]:
            print("     | " + line)


def convert(folder, old="", new=""):
    """Run a copy of convert.py in the folder, with one line of it changed."""
    with open(os.path.join(SOURCE, "convert.py")) as f:
        script = f.read()
    if script.count(old) != 1 and old:
        sys.exit("RESULT: FAIL convert.py does not contain this once: " + old)
    done = subprocess.run([sys.executable, "-c", script.replace(old, new) if old else script], cwd=folder,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return done.returncode, done.stdout.decode()


def words(path):
    with open(path) as f:
        return re.findall(r"0x([0-9A-F]{4})", re.sub(r"^;.*", "", f.read(), flags=re.M))


def make_rom_test(folder):
    """make_filter_rom.sh writes 8 slots, or nothing if a table is wrong."""
    rom = os.path.join(folder, "filters.rom")

    def make(*tables):
        with open(rom, "w") as f:
            f.write("old\n")
        done = subprocess.run(["bash", os.path.join(TOOLS, "make_filter_rom.sh"), rom] + list(tables), cwd=folder,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return done.returncode, done.stdout.decode()

    def table(name, text):
        with open(os.path.join(folder, name), "w") as f:
            f.write(text)
        return name

    def refuse(name, message, *tables):
        status, output = make(*tables)
        check(name + " is an error", status == 1 and message in output and "ERROR: " in output and
              not [left for left in os.listdir(folder) if left.startswith("filters.rom")], output)

    names = ["lanczos2_12", "Scan_Br_110_80", "GS_Sharpness_050", "CRT_Sim_SVideo_H", "CRT_Sim_Composite_H"]
    core = ["Scanlines_80", "SharpBilinear_080"]
    status, output = make(*(name + ".asm" for name in core))
    with open(rom) as f:
        got = [f"{int(line, 2):04X}" for line in f if len(line) == 16 + 1]
    expected = sum((words(os.path.join(SOURCE, name + ".asm")) for name in names + core), [])
    check("a file with the tables of the firmware, two of the core and an empty slot",
          status == 0 and got == expected + ["0000"] * 256, output)

    good = ".DW 0x0000, 0x0001, 0x0002, 0x0003\n" * 64
    status, output = make(table("crlf.asm", good.replace("\n", " ; text, 0x0004\r\n")))
    check("a table with comments and the line ends of Windows", status == 0, output)
    refuse("a ninth table", "only room for 8", *["Scanlines_80.asm"] * 4)
    refuse("a missing table", "not found", "no-such-table.asm")
    refuse("a table that is too short", "252 coefficients", table("short.asm", good[good.index("\n") + 1:]))
    refuse("a table that is too long", "260 coefficients", table("long.asm", good + good[:good.index("\n") + 1]))
    refuse("a wrong table in front of a good one", "252 coefficients", "short.asm", "Scanlines_80.asm")
    refuse("an empty file", "empty file", table("empty.asm", ""), "Scanlines_80.asm")
    refuse("a coefficient with more than ten bits", "0x0400", table("wide.asm", good.replace("0x0003", "0x0400", 1)))
    refuse("a name instead of a coefficient", "NAME", table("name.asm", good.replace("0x0003", "NAME", 1)))


with tempfile.TemporaryDirectory() as folder:
    for path in glob.glob(os.path.join(SOURCE, "*.txt")):
        shutil.copy(path, folder)
    status, output = convert(folder)
    check("convert.py runs", status == 0, output)

    tables = sorted(os.path.basename(path) for path in glob.glob(os.path.join(SOURCE, "*.asm")))
    made = sorted(os.path.basename(path) for path in glob.glob(os.path.join(folder, "*.asm")))
    check("it makes every table of the folder and no other", made and made == tables)
    for name in tables:
        with open(os.path.join(SOURCE, name)) as f, open(os.path.join(folder, name)) as g:
            check(name, f.read() == g.read(), "the table is not the one that convert.py makes")
        # The Monitor needs the same words, each behind its address
        pairs = words(os.path.join(folder, name[:-4] + ".out"))
        start = int(pairs[0], 16)
        check(name[:-4] + ".out", start in (0x7000, 0x7100) and pairs[1::2] == words(os.path.join(SOURCE, name)) and
              [int(a, 16) for a in pairs[0::2]] == list(range(start, start + 256)))

    # What convert.py has to refuse
    line = "convert_file(MODE_ASM, 'GS_Sharpness_050.txt',   'GS_Sharpness_050.asm'  , 0x7000, 10, "
    for name, right, wrong, message in (
            ("a picture that is twice as bright", "11, 1, 0, 1)", "11, 1, 0, 2)", "unity window"),
            ("a picture that is half as bright", "11, 1, 0, 1)", "11, 1, 0, 0)", "unity window"),
            ("a coefficient with more than ten bits", "11, 1, 0, 1)", "11, 1, 0, 4)", "signed-10-bit"),
            ("a table that is too short", "11, 1, 0, 1)", "11, 2, 0, 1)", "expected 64 coefficient rows")):
        os.remove(os.path.join(folder, "GS_Sharpness_050.asm"))
        status, output = convert(folder, line + right, line + wrong)
        check(name + " is an error", status != 0 and message in output and
              not os.path.exists(os.path.join(folder, "GS_Sharpness_050.asm")), output)
        convert(folder)

    make_rom_test(folder)

print("RESULT: FAIL %d checks" % len(failures) if failures else "RESULT: PASS")
sys.exit(1 if failures else 0)
