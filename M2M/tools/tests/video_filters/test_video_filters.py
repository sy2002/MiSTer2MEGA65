#!/usr/bin/env python3
"""Test of M2M/video_filters/convert.py and of the tables that it has made.

done by sy2002 in 2026 and licensed under GPL v3
"""

import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

SOURCE = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", "video_filters"))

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

print("RESULT: FAIL %d checks" % len(failures) if failures else "RESULT: PASS")
sys.exit(1 if failures else 0)
