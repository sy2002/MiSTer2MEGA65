#!/usr/bin/env python3
"""Runs the test suites of the repository, one after the other.

    python3 run_tests.py gate               the suites that every change should pass
    python3 run_tests.py long vdrives       groups and names can be mixed
    python3 run_tests.py all                everything
    python3 run_tests.py --no-skip gate     a suite without its tool is a failure
    python3 run_tests.py --list             show what there is

A suite is described by a file suite.json in its folder, somewhere below M2M/ or
CORE/. A new suite needs no change here. Several suites in one folder: the file
holds a list of such objects.

    {
      "name":    "vdrives",
      "about":   "Mount toggle and block count of vdrives.vhd",
      "groups":  ["gate"],
      "needs":   ["ghdl"],
      "run":     "./run.sh",
      "timeout": 120
    }

name     letters, digits, "-", "_" and "."
groups   "gate" for up to about a minute, "long" for the rest
needs    tools: ghdl, nvc, iverilog, cc, tclsh, and qnice for the assembler and
         the emulator of QNICE, see M2M/rom/tests/README.md. A suite is skipped
         if one of them is missing. With --no-skip it fails: for a machine that
         has to run everything, like the one of .github/workflows/gate.yml.
run      a shell command, started in the folder of the file
timeout  in seconds

A suite passes if the last line of its output is exactly "RESULT: PASS" and its
status is 0. Otherwise the last line is "RESULT: FAIL <reason>". Programs that a
suite has started and left behind are stopped when it ends.

A suite that finds out by itself that it cannot do its work here, for example
because the version of a tool is too old, ends with "RESULT: SKIP <reason>" and
the status 2. It counts like a suite whose tool is missing. With --no-skip both
are failures: for a machine that has to run everything.

GHDL and NVC in the environment name the programs to use. Without them ghdl and
nvc are searched in the path. The suites find the result in the same variables.

The status is 0 if no suite failed, 1 if one failed and 2 if nothing ran, for
example because a suite.json is wrong or because the tools are missing.

done by sy2002 in 2026 and licensed under GPL v3
"""

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.abspath(__file__))
FOLDERS = ("M2M", "CORE")
VIVADO_FOLDERS = (".cache", ".gen", ".hw", ".ip_user_files", ".runs", ".sim", ".srcs")
QNICE_FILES = ("assembler/qasm", "assembler/qasm2rom", "emulator/qnice", "monitor/monitor.out",
               "dist_kit/sysdef.asm", "dist_kit/monitor.def")
GROUPS = ("gate", "long")
NEEDS = ("ghdl", "nvc", "iverilog", "cc", "tclsh", "qnice")
HELP = {"qnice": "qnice (run CORE/make_qasm.sh, then make.bash in M2M/QNICE/emulator)"}
TAIL = 25               # lines of output that are shown of a failed suite


class ManifestError(Exception):
    pass


class Skipped(str):
    """The reason of a suite that could not run here."""


def read_manifest(path):
    """Return the suites of one suite.json. An unclear file is an error: a suite
    that silently does not run is worse than no suite."""
    def wrong(text):
        raise ManifestError("%s: %s" % (os.path.relpath(path, ROOT), text))

    try:
        with open(path, encoding="utf-8") as f:
            content = json.load(f)
    except (OSError, ValueError) as e:
        wrong(e)

    suites = content if isinstance(content, list) else [content]
    kinds = {"name": str, "about": str, "groups": list, "needs": list, "run": str, "timeout": int}
    for suite in suites:
        if not isinstance(suite, dict):
            wrong("a suite has to be an object")
        for key, kind in kinds.items():
            if key not in suite:
                wrong('"%s" is missing' % key)
            if not isinstance(suite[key], kind) or isinstance(suite[key], bool) or not suite[key] and key != "needs":
                wrong('the value of "%s" is wrong' % key)
        for key in suite:
            if key not in kinds:
                wrong('"%s" is unknown' % key)
        if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", suite["name"]):
            wrong('the value of "name" is wrong: %s' % suite["name"])
        if suite["timeout"] < 0:
            wrong('the value of "timeout" is wrong')
        for key, possible in (("groups", GROUPS), ("needs", NEEDS)):
            for value in suite[key]:
                if value not in possible:
                    wrong('%s in "%s" is unknown; possible: %s' % (json.dumps(value), key, ", ".join(possible)))
        suite["folder"] = os.path.dirname(path)
    return suites


def find_suites():
    suites = []
    for top in FOLDERS:
        for folder, subfolders, files in os.walk(os.path.join(ROOT, top)):
            # Submodules have tests of their own, and Vivado's folders are large
            subfolders[:] = sorted(name for name in subfolders
                                   if not name.startswith(".") and not name.endswith(VIVADO_FOLDERS)
                                   and not os.path.exists(os.path.join(folder, name, ".git")))
            if "suite.json" in files:
                suites += read_manifest(os.path.join(folder, "suite.json"))

    names = set()
    for suite in suites:
        where = os.path.relpath(suite["folder"], ROOT)
        if suite["name"] in names:
            raise ManifestError('%s: there is more than one suite "%s"' % (where, suite["name"]))
        if suite["name"] in GROUPS + ("all",):
            raise ManifestError('%s: "%s" is the name of a suite and of a group' % (where, suite["name"]))
        names.add(suite["name"])
    return suites


def find_tools(env):
    """Return the tools that are there, and tell the suites about ghdl and nvc."""
    there = set()
    for tool in ("ghdl", "nvc"):
        program = shutil.which(env.get(tool.upper()) or tool)
        if program:
            env[tool.upper()] = program
            there.add(tool)
    if shutil.which("tclsh"):
        there.add("tclsh")
    if shutil.which("iverilog") and shutil.which("vvp"):
        there.add("iverilog")
    if shutil.which("cc") or shutil.which("gcc"):
        there.add("cc")
    if all(os.path.exists(os.path.join(ROOT, "M2M", "QNICE", name)) for name in QNICE_FILES):
        there.add("qnice")
    return there


def add_clipboard(env, folder):
    """The assembler wrapper of QNICE copies its result to the clipboard. The
    tests must not touch the clipboard of the user, and a machine without a
    desktop has none."""
    os.mkdir(folder)
    for tool in ("pbcopy", "xclip"):
        path = os.path.join(folder, tool)
        with open(path, "w") as f:
            f.write("#!/bin/sh\ncat > /dev/null\n")
        os.chmod(path, 0o755)
    env["PATH"] = folder + os.pathsep + env.get("PATH", os.defpath)


def missing_tools(suite, there):
    return ", ".join(HELP.get(need, need) for need in suite["needs"] if need not in there)


def stop(process):
    """End a suite together with everything that it started."""
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass                            # nothing is left, macOS says it in both ways
    process.wait()


def run_suite(suite, env, log_path):
    """Return None if the suite passed, otherwise the reason, which is a Skipped if it could not run."""
    with open(log_path, "wb") as log:
        process = subprocess.Popen(suite["run"], shell=True, cwd=suite["folder"], env=env,
                                   stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        try:
            status = process.wait(timeout=suite["timeout"])
        except subprocess.TimeoutExpired:
            return "no result after %d s" % suite["timeout"]
        finally:                        # also after Ctrl-C
            stop(process)

    last = "".join(tail(log_path, 1))
    if last.startswith("RESULT: FAIL"):
        return last[len("RESULT: FAIL"):].strip() or "no reason given"
    if last.startswith("RESULT: SKIP "):
        return Skipped(last[len("RESULT: SKIP "):]) if status == 2 else "RESULT: SKIP, but the status is %d" % status
    if last != "RESULT: PASS":
        return "status %d, and the last line is not a RESULT line" % status
    if status != 0:
        return "RESULT: PASS, but the status is %d" % status
    return None


def tail(path, count):
    with open(path, encoding="utf-8", errors="replace") as f:
        return [line.rstrip() for line in f if line.strip()][-count:]


def show_list(suites, there):
    for suite in suites:
        missing = missing_tools(suite, there)
        print("%-20s %-8s %s" % (suite["name"], ",".join(suite["groups"]), suite["about"]))
        print("%-29s %s" % ("", os.path.relpath(suite["folder"], ROOT)))
        if missing:
            print("%-29s missing: %s" % ("", missing))


def main():
    # An umlaut in the output of a suite is no reason to stop
    sys.stdout.reconfigure(errors="backslashreplace")
    # End like after Ctrl-C, so that no suite stays behind
    signal.signal(signal.SIGTERM, lambda number, frame: sys.exit(128 + number))

    parser = argparse.ArgumentParser(description="Runs the test suites of the repository.",
                                     epilog="The head of this file explains suite.json.")
    parser.add_argument("what", nargs="*", metavar="name", help='a suite or a group, for example "gate"')
    parser.add_argument("--list", action="store_true", help="show all suites and stop")
    parser.add_argument("--no-skip", action="store_true",
                        help="a suite fails if one of its tools is missing, instead of being skipped")
    arguments = parser.parse_args()

    try:
        suites = find_suites()
    except ManifestError as e:
        print("ERROR: %s" % e)
        return 2

    env = dict(os.environ)
    there = find_tools(env)
    if arguments.list:
        show_list(suites, there)
        return 0

    selected = []
    for what in arguments.what:
        found = [s for s in suites if what in ("all", s["name"]) or what in s["groups"]]
        if not found:
            print('ERROR: there is no suite and no group "%s". Try --list.' % what)
            return 2
        selected += [s for s in found if s not in selected]
    if not selected:
        parser.print_usage()
        print("Groups: all, %s" % ", ".join(GROUPS))
        return 2

    passed = failed = skipped = 0
    logs = tempfile.mkdtemp(prefix="m2m-tests-")
    try:
        add_clipboard(env, os.path.join(logs, "bin"))
        width = max(len(suite["name"]) for suite in selected)
        for suite in selected:
            print("%-*s " % (width, suite["name"]), end="", flush=True)
            missing = missing_tools(suite, there)
            if missing and arguments.no_skip:
                failed += 1
                print("FAIL         missing: %s" % missing, flush=True)
                continue
            if missing:
                skipped += 1
                print("SKIP         missing: %s" % missing, flush=True)
                continue
            log = os.path.join(logs, suite["name"] + ".log")
            start = time.monotonic()
            reason = run_suite(suite, env, log)
            seconds = "%6.1f s" % (time.monotonic() - start)
            if reason is None:
                passed += 1
                print("PASS %s" % seconds, flush=True)
            elif isinstance(reason, Skipped) and not arguments.no_skip:
                skipped += 1
                print("SKIP %s  %s" % (seconds, reason), flush=True)
            else:
                failed += 1
                print("FAIL %s  %s" % (seconds, reason))
                for line in tail(log, TAIL):
                    print("    | " + line)
                print("    full output: %s" % log, flush=True)
    except KeyboardInterrupt:
        print("\nstopped")
        return 130
    finally:
        if not failed:
            shutil.rmtree(logs, ignore_errors=True)

    print("%d passed, %d failed, %d skipped" % (passed, failed, skipped))
    if failed:
        return 1
    return 0 if passed else 2


if __name__ == "__main__":
    sys.exit(main())
