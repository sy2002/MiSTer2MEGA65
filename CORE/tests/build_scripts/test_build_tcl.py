#!/usr/bin/env python3
"""Test of the Vivado scripts in CORE without Vivado.

The scripts run in a plain tclsh with stubs for the Vivado commands
(vivado_stub.tcl). Every case describes a build in a few lines of Tcl and looks
at the RESULT line, the exit status and the commands that were called.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORE = HERE.parent.parent

failures = []


def check(case, what, ok, detail=""):
    if not ok:
        failures.append(f"{case}: {what}")
        print(f"  FAIL {what}" + (f"\n{detail}" if detail else ""))


class Sandbox:
    """A temporary copy of the Tcl scripts, and one run of one of them."""

    def __init__(self, root):
        self.core = Path(root)
        for script in CORE.glob("*.tcl"):
            shutil.copy(script, self.core)

    def run(self, script, *args, scenario=""):
        (self.core / "scenario.tcl").write_text(scenario + "\n")
        calls = self.core / "calls.txt"
        if calls.exists():
            calls.unlink()
        p = subprocess.run(["tclsh", str(HERE / "vivado_stub.tcl"), "scenario.tcl",
                            script, *args],
                           cwd=str(self.core), stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           universal_newlines=True, timeout=60)
        self.status, self.out = p.returncode, p.stdout
        self.lines = self.out.splitlines()
        self.results = [line for line in self.lines if line.startswith("RESULT ")]
        self.calls = calls.read_text().splitlines() if calls.exists() else []


def expect(name, box, what, status, result):
    check(name, what, box.status == status and box.results == [result]
          and box.lines[-1] == result, f"status {box.status}\n{box.out}")


def case_build_ok(name, box):
    box.run("build_bitstream.tcl", "R6", "8")
    expect(name, box, "OK", 0, "RESULT R6 OK WNS=0.312 WHS=0.036"
           " bit=CORE-R6.runs/impl_1/mega65_r6.bit")
    check(name, "a clean synthesis, then everything up to the bitstream",
          [c for c in box.calls if c.split()[0] in
           ("open_project", "reset_run", "launch_runs", "wait_on_run")]
          == ["open_project CORE-R6.xpr", "reset_run synth_1",
              "launch_runs synth_1 -jobs 8", "wait_on_run synth_1",
              "launch_runs impl_1 -to_step write_bitstream -jobs 8",
              "wait_on_run impl_1"], "\n".join(box.calls))


def case_build_failed(name, box):
    box.run("build_bitstream.tcl", "R3", scenario='''
        set prop(run:synth_1,PROGRESS) 40%
        set prop(run:synth_1,STATUS) "synth_design ERROR"''')
    expect(name, box, "synthesis failed", 1,
           "RESULT R3 FAILED synth_1: synth_design ERROR")
    check(name, "no implementation after a failed synthesis",
          not any("impl_1" in c for c in box.calls), "\n".join(box.calls))
    box.run("build_bitstream.tcl", "R3", scenario='''
        set prop(run:impl_1,STATUS) "route_design ERROR"''')
    expect(name, box, "implementation failed", 1,
           "RESULT R3 FAILED impl_1: route_design ERROR")
    box.run("build_bitstream.tcl", "R2")
    expect(name, box, "unknown board", 1,
           "RESULT ? FAILED bad board 'R2' (expected R3|R4|R5|R6)")


def case_build_timing(name, box):
    for wns, whs in (("-0.100", "0.036"), ("0.312", "-0.055"), ("-9.1", "-0.5"),
                     ("", "0.036"), ("0.312", "")):
        box.run("build_bitstream.tcl", "R4", scenario=f'''
            set prop(run:impl_1,STATS.WNS) "{wns}"
            set prop(run:impl_1,STATS.WHS) "{whs}"''')
        expect(name, box, f"WNS '{wns}' and WHS '{whs}' are a miss", 2,
               f"RESULT R4 TIMING-FAILED WNS={wns} WHS={whs}")
    box.run("build_bitstream.tcl", "R4", scenario='''
        set prop(run:impl_1,STATS.WNS) 0.000
        set prop(run:impl_1,STATS.WHS) 0.000''')
    check(name, "a slack of exactly 0 is met", box.status == 0, box.out)


def main():
    if not shutil.which("tclsh"):
        print("RESULT: FAIL tclsh is not installed")
        return 1
    cases = [(n[5:], f) for n, f in globals().items() if n.startswith("case_")]
    for name, function in cases:
        print(name)
        with tempfile.TemporaryDirectory(prefix="build_tcl_test.") as tmp:
            function(name, Sandbox(tmp))
    if failures:
        print(f"RESULT: FAIL {len(failures)} checks, the first one is {failures[0]}")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
