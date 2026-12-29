#!/usr/bin/env python3
"""Test of CORE/build_all.sh without Vivado.

Every case works in a temporary copy of the folder CORE: the real build_all.sh,
empty project files, two small scripts instead of make_qasm.sh and make_rom.sh,
and a fake program "vivado" in front of the PATH. The fake writes down how it
was called and then acts out a plan: it prints the lines and touches the files
that a real run would leave behind.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORE = HERE.parent.parent
BOARDS = ["R3", "R4", "R5", "R6"]

# A plan is a list of lines. A normal line is printed and logged. These act:
#   @touch <file>   create a file, with its folder
#   @exit <n>       end with this status
#   @dead           end before Vivado opens its log, as without a license
FAKE_VIVADO = r'''#!/usr/bin/env python3
import os, sys
from pathlib import Path
args = sys.argv[1:]
opt = lambda name: args[args.index(name) + 1]
tclargs = args[args.index("-tclargs") + 1:]
with open("calls.txt", "a") as f:
    f.write("vivado " + " ".join(args) + "\n")
plan = Path("plan") / (Path(opt("-source")).stem + "." + tclargs[0])
lines = plan.read_text().splitlines() if plan.exists() else []
if "@dead" in lines:
    sys.exit(1)
Path(opt("-journal")).write_text("fake journal\n")
os.utime(opt("-journal"), (1000000000, 1000000000))
status = 0
with open(opt("-log"), "w") as log:
    for line in ["# start of the fake log"] + lines:
        if line.startswith("@touch "):
            path = Path(line.split(None, 1)[1])
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("fake\n")
        elif line.startswith("@exit "):
            status = int(line.split()[1])
        else:
            print(line)
            log.write(line + "\n")
sys.exit(status)
'''

failures = []


def check(case, what, ok, detail=""):
    if not ok:
        failures.append(f"{case}: {what}")
        print(f"  FAIL {what}" + (f"\n{detail}" if detail else ""))


class Sandbox:
    """A temporary folder CORE with the fakes, and one run of build_all.sh."""

    def __init__(self, root):
        self.root = Path(root)
        self.core = self.root / "CORE"
        (self.core / "m2m-rom").mkdir(parents=True)
        (self.core / "plan").mkdir()
        shutil.copy2(CORE / "build_all.sh", self.core)
        for board in BOARDS:
            (self.core / f"CORE-{board}.xpr").touch()
        self.script("make_qasm.sh", "echo make_qasm >> calls.txt")
        self.script("m2m-rom/make_rom.sh", "echo make_rom >> ../calls.txt")
        (self.root / "bin").mkdir()
        fake = self.root / "bin" / "vivado"
        fake.write_text(FAKE_VIVADO)
        fake.chmod(0o755)

    def script(self, name, body):
        path = self.core / name
        path.write_text("#!/usr/bin/env bash\n" + body + "\n")
        path.chmod(0o755)

    def plan(self, tcl, board, *lines):
        (self.core / "plan" / f"{tcl}.{board}").write_text("\n".join(lines) + "\n")

    def run(self, *args, env=None, vivado=True, cwd=None):
        # A real Vivado on this machine must never start from this test.
        path = [d for d in os.environ["PATH"].split(os.pathsep)
                if d and not os.access(os.path.join(d, "vivado"), os.X_OK)]
        if vivado:
            path.insert(0, str(self.root / "bin"))
        environ = {k: v for k, v in os.environ.items()
                   if k not in ("JOBS", "REROLL_MAX_MISS")}
        environ["PATH"] = os.pathsep.join(path)
        environ.update(env or {})
        p = subprocess.run([str(self.core / "build_all.sh"), *args],
                           cwd=str(cwd or self.core), env=environ,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, universal_newlines=True,
                           timeout=60)
        self.status, self.out = p.returncode, p.stdout
        # Everything below the headline "=== Summary <date> ==="
        self.summary = []
        lines = self.out.splitlines()
        for i, line in enumerate(lines):
            if line.startswith("=== Summary "):
                self.summary = lines[i + 1:]
        calls = self.core / "calls.txt"
        self.calls = calls.read_text().splitlines() if calls.exists() else []


def build_call(board, jobs="4"):
    return (f"vivado -mode batch -notrace -source build_bitstream.tcl"
            f" -log build_{board}.log -journal build_{board}.jou"
            f" -tclargs {board} {jobs}")


def ok_line(board):
    return (f"RESULT {board} OK WNS=0.312 WHS=0.036"
            f" bit=CORE-{board}.runs/impl_1/mega65_{board.lower()}.bit")


def case_all_boards_ok(name, box):
    for board in BOARDS:
        box.plan("build_bitstream", board, ok_line(board))
    box.run()
    check(name, "exit status 0", box.status == 0, box.out)
    check(name, "one summary line per board",
          box.summary == [ok_line(b) for b in BOARDS], box.out)
    check(name, "the firmware is built once and first, then each board",
          box.calls == ["make_qasm", "make_rom"] + [build_call(b) for b in BOARDS],
          "\n".join(box.calls))


def case_subset_and_jobs(name, box):
    for board in BOARDS:
        box.plan("build_bitstream", board, ok_line(board))
    box.run("r6", "R3", env={"JOBS": "8"}, cwd=box.root)
    check(name, "exit status 0", box.status == 0, box.out)
    check(name, "only these boards, in this order, with 8 jobs",
          box.calls[2:] == [build_call("R6", "8"), build_call("R3", "8")],
          "\n".join(box.calls))
    check(name, "summary", box.summary == [ok_line("R6"), ok_line("R3")], box.out)


def case_signoff_failed(name, box):
    gates = ["GATE R4: clock hr_clk missing (common.xdc)",
             "GATE R4: HyperRAM: i_framework/i_hyperram resolves to 0 cells instead of 1"]
    result = "RESULT R4 SIGNOFF-FAILED WNS=0.312 WHS=0.036"
    box.plan("build_bitstream", "R4", *gates, result, "@exit 3")
    box.plan("build_bitstream", "R6", ok_line("R6"))
    box.run("R4", "R6")
    check(name, "exit status 1", box.status == 1, box.out)
    check(name, "the summary names the problems",
          box.summary == [result] + ["    " + g for g in gates] + [ok_line("R6")],
          box.out)


def case_nothing_checked(name, box):
    """A bus skew report without constraints is no problem, but worth a line."""
    line = "BUS-SKEW R6: no constraints in this design, nothing was checked"
    box.plan("build_bitstream", "R6", line, ok_line("R6"))
    box.run("R6")
    check(name, "the summary says so", box.status == 0
          and box.summary == [ok_line("R6"), "    " + line], box.out)
    box.plan("build_bitstream", "R6", "BUS-SKEW R6: 4 constraints, 0 violated, 0 without paths",
             ok_line("R6"))
    box.run("R6")
    check(name, "nothing to say about a normal report", box.summary == [ok_line("R6")], box.out)


def case_every_result(name, box):
    timing = "RESULT R4 TIMING-FAILED WNS=-1.250 WHS=0.031"
    synth = "RESULT R5 FAILED synth_1: synth_design ERROR"
    box.plan("build_bitstream", "R3", ok_line("R3"))
    box.plan("build_bitstream", "R4", timing, "@exit 2")
    box.plan("build_bitstream", "R5", synth, "@exit 1")
    box.plan("build_bitstream", "R6", "INFO: killed in the middle", "@exit 137")
    box.run()
    check(name, "exit status 1", box.status == 1, box.out)
    check(name, "a failed board does not stop the others",
          box.calls[2:] == [build_call(b) for b in BOARDS], "\n".join(box.calls))
    results = [line for line in box.summary if line.startswith("RESULT ")]
    check(name, "summary",
          results == [ok_line("R3"), timing, synth,
                      "RESULT R6 FAILED - see build_R6.log"], box.out)


def case_one_failure_is_enough(name, box):
    for board in BOARDS:
        box.plan("build_bitstream", board, ok_line(board))
    box.plan("build_bitstream", "R3", "RESULT R3 FAILED impl_1: place_design ERROR",
             "@exit 1")
    box.run()
    check(name, "exit status 1", box.status == 1, box.out)


def case_old_log(name, box):
    (box.core / "build_R6.log").write_text(ok_line("R6") + "\n")
    box.plan("build_bitstream", "R6", "@dead")
    box.run("R6")
    check(name, "the log of an earlier run does not count",
          box.status == 1
          and box.summary == ["RESULT R6 FAILED - see build_R6.log"], box.out)


def case_refused(name, box):
    for args, text in ((["R7"], "unknown board 'R7'"),
                       (["--fast"], "unknown option '--fast'")):
        box.run(*args)
        check(name, f"{args[0]} is refused with an explanation",
              box.status == 1 and text in box.out, box.out)
    box.run("R6", vivado=False)
    check(name, "without Vivado it says so",
          box.status == 1 and "vivado is not on the PATH" in box.out, box.out)
    check(name, "nothing was started", box.calls == [], "\n".join(box.calls))


def case_firmware_fails(name, box):
    box.script("m2m-rom/make_rom.sh", "echo broken; exit 1")
    box.run()
    check(name, "a broken firmware stops the run before Vivado",
          box.status == 1 and box.calls == ["make_qasm"], box.out)
    box.script("m2m-rom/make_rom.sh", "echo make_rom >> ../calls.txt")
    box.script("make_qasm.sh", "echo no compiler; exit 1")
    box.run()
    check(name, "an assembler that does not compile stops it, too",
          box.status == 1 and box.calls == ["make_qasm"], box.out)


def case_help(name, box):
    box.run("--help", vivado=False)
    check(name, "prints its header and nothing else",
          box.status == 0 and "Usage: ./build_all.sh" in box.out
          and "licensed under GPL v3" in box.out
          and "set -u" not in box.out and "#!/" not in box.out, box.out)
    check(name, "nothing was started", box.calls == [], "\n".join(box.calls))


def main():
    cases = [(n[5:], f) for n, f in globals().items() if n.startswith("case_")]
    for name, function in cases:
        print(name)
        with tempfile.TemporaryDirectory(prefix="build_all_test.") as tmp:
            function(name, Sandbox(tmp))
    if failures:
        print(f"RESULT: FAIL {len(failures)} checks, the first one is {failures[0]}")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
