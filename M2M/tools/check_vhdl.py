#!/usr/bin/env python3
"""Analyze the VHDL files of a core within seconds, without Vivado.

    check_vhdl.py <list> [--tool nvc|ghdl]

The list names the files in the order of their dependencies, one per line, with paths that
start at the root of the repository. "#" starts a comment. A line "elaborate <unit>
[<generic>=<value> ...]" elaborates a unit after the analysis, and with nvc it also evaluates
the assertions. The list of the template is CORE/vhdl/tests/static/files.txt.

The check finds wrong names, types and widths, inputs that are not connected, and a table
OPTM_GROUPS in config.vhd that does not have OPTM_SIZE entries. It also finds an assertion with
"severity failure" that stops the build, for example because the frame buffer of the scaler is too
big for the memory map: in the unit itself and in everything that it instantiates. It does not
count the lines of OPTM_ITEMS, because that is one long string. The check fails as well if a VHDL
file below CORE/vhdl is missing in the list. The Xilinx libraries are the stubs in
M2M/vhdl/tests/stubs.

Uses nvc ($NVC or nvc on the path), and GHDL ($GHDL or ghdl) if there is no nvc. With GHDL the
check is weaker: it finds neither a wrong width in an assignment nor an assertion. GHDL looks at
both only when the simulation starts, and the demo core stops there: democore_video.vhd calculates
the position inside of the "lives" display for every pixel, and next to the display the value
leaves its range. That is harmless in hardware. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
STUBS = "M2M/vhdl/tests/stubs"


def fail(text):
    print("RESULT: FAIL " + text)
    sys.exit(1)


def read_list(path):
    """Return the files and the (unit, generics) to elaborate."""
    files, units = [], []
    with open(path) as f:
        for number, line in enumerate(f, 1):
            words = line.split("#")[0].split()
            if not words:
                continue
            where = "{0}:{1}".format(os.path.basename(path), number)
            if words[0] == "elaborate":
                if len(words) < 2 or "=" in words[1]:
                    fail(where + ": elaborate needs the name of a unit")
                units.append((words[1], words[2:]))
            elif len(words) > 1:
                fail(where + ": one file per line, without blanks in the path")
            elif words[0] in files:
                fail("{0}: {1} is in the list twice".format(where, words[0]))
            else:
                files.append(words[0])
    if not units:
        fail("{0}: no line \"elaborate <unit>\", for example \"elaborate config\"".format(os.path.basename(path)))
    return files, units


def check_list(files):
    """Every file of the list exists, and every file of the core is in the list."""
    problems = ["{0} does not exist".format(name) for name in files if not os.path.isfile(os.path.join(ROOT, name))]
    for folder, folders, names in os.walk(os.path.join(ROOT, "CORE", "vhdl")):
        folders[:] = sorted(d for d in folders if d not in ("test", "tests"))
        for name in sorted(names):
            path = os.path.relpath(os.path.join(folder, name), ROOT).replace(os.sep, "/")
            if name.lower().endswith((".vhd", ".vhdl")) and path not in files:
                problems.append("{0} is not in the list".format(path))
    return problems


def main():
    parser = argparse.ArgumentParser(description="Analyze the VHDL files of a core")
    parser.add_argument("list", help="file with the names of the VHDL files")
    parser.add_argument("--tool", choices=("nvc", "ghdl"), help="simulator to use (default: nvc, or else ghdl)")
    arguments = parser.parse_args()

    programs = [(tool, os.environ.get(tool.upper(), tool)) for tool in ("nvc", "ghdl")
                if arguments.tool in (None, tool)]
    programs = [(tool, program) for tool, program in programs if shutil.which(program)]
    if not programs:
        fail("neither nvc nor GHDL found")
    tool, program = programs[0]

    files, units = read_list(arguments.list)
    problems = check_list(files)
    if problems:
        for problem in problems:
            print("   " + problem)
        fail(problems[0])

    work = tempfile.mkdtemp(prefix="m2m-check-vhdl.")

    def run(what, *options):
        result = subprocess.run([program] + list(options), cwd=work, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, universal_newlines=True)
        if result.returncode != 0:
            lines = result.stdout.replace(ROOT + "/", "").splitlines()
            for line in lines[:40]:
                print("   " + line)
            first = next((line for line in lines if "error" in line.lower()), "no message")
            fail("{0}, {1}: {2}".format(tool, what, first.replace("** Error: ", "")))

    def check_assertions(unit, *options):
        """Only the start of the simulation evaluates the assertions. A value that is out of range before
        the first clock is normal, so nothing else in the output counts."""
        output = subprocess.run([program] + list(options), cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                universal_newlines=True, errors="replace").stdout.replace(ROOT + "/", "")
        failed = re.findall(r"^\*\* Failure: \S+ (.*)\n(?:\s+Process \S+ at (\S+))?", output, re.M)
        for text, place in failed:
            print("   {0}: {1}".format(place, text))
        if failed:
            fail("{0}, assertion in {1}: {2}: {3}".format(tool, unit, failed[0][1], failed[0][0]))

    if tool == "nvc":
        standard, libraries, analyze = ["--std=2008"], ["-L", "."], ["-a"]
    else:
        standard, libraries, analyze = ["-a", "--std=08"], ["-P."], ["-frelaxed"]
    try:
        for library in ("unisim", "xpm"):
            stub = os.path.join(ROOT, STUBS, library + "_vcomponents.vhd")
            run("stub of " + library, *(standard + ["--work=" + library] + analyze + [stub]))
        run("analysis", *(standard + libraries + analyze + [os.path.join(ROOT, name) for name in files]))
        print("{0}: {1} files analyzed".format(tool, len(files)))
        for unit, generics in units:
            what = "elaboration of " + unit
            options = ["-g" + generic for generic in generics]
            if tool == "nvc":
                run(what, *(standard + libraries + ["-e", "--no-save"] + options + [unit]))
                check_assertions(unit, *(standard + ["--ieee-warnings=off"] + libraries + ["-e", "--no-save"]
                                         + options + [unit, "-r", "--stop-time=0ns"]))
            else:
                run(what, "-e", "--std=08", "-frelaxed", "-P.", unit)
                run(what, *(["-r", "--std=08", "-frelaxed", "-P.", unit, "--no-run"] + options))
            print("{0}: {1} elaborated".format(tool, unit))
        if tool == "ghdl":
            print("ghdl: the widths of assignments and the assertions are not checked, nvc does that")
    finally:
        shutil.rmtree(work)
    print("RESULT: PASS")


if __name__ == "__main__":
    main()
