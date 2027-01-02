#!/usr/bin/env python3
"""Test of CORE/build_all.sh without Vivado.

Every case works in a temporary copy of the folder CORE: the real build_all.sh,
empty project files, two small scripts instead of make_qasm.sh and make_rom.sh,
and a fake program "vivado" in front of the PATH. The fake writes down how it
was called and then acts out a plan: it prints the lines and touches the files
that a real run would leave behind.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import fcntl
import os
import pty
import shutil
import signal
import subprocess
import sys
import tempfile
import termios
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORE = HERE.parent.parent
BOARDS = ["R3", "R4", "R5", "R6"]

# A plan is a list of lines. A normal line is printed and logged. These act:
#   @touch <file>   create a file, with its folder
#   @old <file>     the same, but older than the start of Vivado
#   @exit <n>       end with this status
#   @dead           end before Vivado opens its log, as without a license
#   @killed         end as if the system had stopped Vivado
#   @child          start a process that goes on for minutes
#   @other          the same in a process group of its own
#   @stubborn       from now on, SIGTERM does not end this Vivado and its children
#   @until <file>   write "waiting" into calls.txt and wait until there is this file
FAKE_VIVADO = r'''#!/usr/bin/env python3
import os, signal, subprocess, sys, time
from pathlib import Path
args = sys.argv[1:]
opt = lambda name: args[args.index(name) + 1]
tclargs = args[args.index("-tclargs") + 1:]
def note(name, line):
    with open(name, "a") as f:
        f.write(line + "\n")
note("calls.txt", "vivado " + " ".join(args))
note("pids.txt", str(os.getpid()))
note("stdin.txt", repr(sys.stdin.read()) + " " + str(os.isatty(0)))
plan = Path("plan") / (Path(opt("-source")).stem + "." + tclargs[0])
lines = plan.read_text().splitlines() if plan.exists() else []
if "@dead" in lines:
    sys.exit(1)
Path(opt("-journal")).write_text("fake journal\n")
os.utime(opt("-journal"), (1000000000, 1000000000))
status = 0
with open(opt("-log"), "w") as log:
    for line in ["# start of the fake log"] + lines:
        if line.startswith(("@touch ", "@old ")):
            path = Path(line.split(None, 1)[1])
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("fake\n")
            if line.startswith("@old "):
                os.utime(path, (900000000, 900000000))
        elif line.startswith("@exit "):
            status = int(line.split()[1])
        elif line == "@killed":
            os.kill(os.getpid(), signal.SIGKILL)
        elif line in ("@child", "@other"):
            child = subprocess.Popen(["sleep", "300"], start_new_session=line == "@other")
            note("pids.txt", str(child.pid))
        elif line == "@stubborn":
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
        elif line.startswith("@until "):
            note("calls.txt", "waiting")
            while not os.path.exists(line.split()[1]):
                time.sleep(0.02)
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

    def environ(self, env=None, vivado=True):
        # A real Vivado on this machine must never start from this test.
        path = [d for d in os.environ["PATH"].split(os.pathsep)
                if d and not os.access(os.path.join(d, "vivado"), os.X_OK)]
        if vivado:
            path.insert(0, str(self.root / "bin"))
        environ = {k: v for k, v in os.environ.items()
                   if k not in ("JOBS", "REROLL_MAX_MISS", "STOP_WAIT")}
        environ["PATH"] = os.pathsep.join(path)
        environ.update(env or {})
        return environ

    def run(self, *args, env=None, vivado=True, cwd=None):
        p = subprocess.run([str(self.core / "build_all.sh"), *args],
                           cwd=str(cwd or self.core), env=self.environ(env, vivado),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, universal_newlines=True,
                           timeout=60)
        self.look(p.returncode, p.stdout)

    def look(self, status, out):
        self.status, self.out = status, out
        # Everything below the headline "=== Summary <date> ==="
        self.summary = []
        lines = self.out.splitlines()
        for i, line in enumerate(lines):
            if line.startswith("=== Summary "):
                self.summary = lines[i + 1:]
        self.calls = self.lines("calls.txt")

    def lines(self, name):
        path = self.core / name
        return path.read_text().splitlines() if path.exists() else []

    def run_and_act(self, act, *args, env=None, before=(), terminal=False, output=None, ignored=()):
        """Start build_all.sh, wait until the fake waits, call act(process) and wait
        for the end. before: the command in front of the script. terminal: like a
        user who types, act gets a second argument, the file number of the terminal.
        output: a file number, instead of the file for self.out. ignored: signals that
        the script finds switched off."""
        def signals_of_a_shell():
            # A test runner in the background can have them switched off.
            for number in (signal.SIGINT, signal.SIGQUIT, signal.SIGTERM, signal.SIGHUP):
                signal.signal(number, signal.SIG_DFL)
            for number in ignored:
                signal.signal(number, signal.SIG_IGN)
            if terminal:
                fcntl.ioctl(0, termios.TIOCSCTTY, 0)

        for name in ("calls.txt", "pids.txt", "stdin.txt"):
            if (self.core / name).exists():
                (self.core / name).unlink()
        out = self.root / "out.txt"
        ends = pty.openpty() if terminal else ()
        if terminal:
            # Without the echo of ^C, which nobody reads here. On macOS a process does
            # not end as long as its terminal has text that nobody has read.
            mode = termios.tcgetattr(ends[1])
            mode[3] &= ~termios.ECHO
            termios.tcsetattr(ends[1], termios.TCSANOW, mode)
        with open(str(out), "w") as f:
            process = subprocess.Popen([*before, str(self.core / "build_all.sh"), *args],
                                       cwd=str(self.core), env=self.environ(env),
                                       stdin=ends[1] if terminal else subprocess.DEVNULL,
                                       stdout=f if output is None else output,
                                       stderr=subprocess.STDOUT, start_new_session=True,
                                       preexec_fn=signals_of_a_shell)
        try:
            end = time.monotonic() + 30
            while time.monotonic() < end and process.poll() is None \
                    and "waiting" not in self.lines("calls.txt"):
                time.sleep(0.02)
            self.started = [int(line) for line in self.lines("pids.txt")]
            self.alive_before = [pid for pid in self.started if is_alive(pid)]
            start = time.monotonic()
            act(process, *ends[:1])
            process.wait(timeout=60)
            self.seconds = time.monotonic() - start
            self.left = [pid for pid in self.started if is_alive(pid)]
        finally:
            for pid in [process.pid] * (process.poll() is None) + [int(n) for n in self.lines("pids.txt")]:
                if is_alive(pid):
                    os.kill(pid, signal.SIGKILL)
            for number in ends:
                os.close(number)
            process.wait()
        self.look(process.returncode, out.read_text())


def is_alive(pid):
    """A process that has ended and that nobody has asked for its status is not alive."""
    p = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], stdout=subprocess.PIPE,
                       universal_newlines=True)
    return p.stdout.strip() != "" and not p.stdout.strip().startswith("Z")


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


def missed(board, wns, whs, old=None, without=None, skew=""):
    """The plan of a build that misses timing, with its checkpoints."""
    lines = []
    for name in ("opt", "physopt", "postroute_physopt"):
        path = f"CORE-{board}.runs/impl_1/mega65_{board.lower()}_{name}.dcp"
        if name != without:
            lines.append(("@old " if name == old else "@touch ") + path)
    return lines + [f"RESULT {board} TIMING-FAILED WNS={wns} WHS={whs}" + (f" BUS-SKEW={skew}" if skew else ""), "@exit 2"]


def reroll_call(board, wns, whs, jobs="4"):
    return (f"vivado -mode batch -notrace -source reroll_bitstream.tcl"
            f" -log build_{board}_reroll.log -journal build_{board}_reroll.jou"
            f" -tclargs {board} {jobs} {wns} {whs}")


def case_reroll_wins(name, box):
    result = ("RESULT R3 OK after re-roll 2/15 (place_design ExtraTimingOpt,"
              " route_design Explore) WNS=0.312 WHS=0.036"
              " bit=CORE-R3.runs/impl_1/mega65_r3.bit")
    attempts = ["REROLL R3 1/15 place_design ExtraPostPlacementOpt, route_design"
                " Explore: fail WNS=0.301 WHS=-0.012 (10 min)",
                "REROLL R3 2/15 place_design ExtraTimingOpt, route_design Explore:"
                " PASS WNS=0.312 WHS=0.036 (10 min)"]
    box.plan("build_bitstream", "R3", *missed("R3", "0.345", "-0.055"))
    box.plan("build_bitstream", "R6", ok_line("R6"))
    box.plan("reroll_bitstream", "R3", *attempts, result)
    box.run("R3", "R6", env={"JOBS": "6"})
    check(name, "exit status 0", box.status == 0, box.out)
    check(name, "all boards are built before the re-roll starts",
          box.calls[2:] == [build_call("R3", "6"), build_call("R6", "6"),
                            reroll_call("R3", "0.345", "-0.055", "6")],
          "\n".join(box.calls))
    check(name, "the summary has the result, the first pass and the attempts",
          box.summary == [result, "    first pass: TIMING-FAILED WNS=0.345 WHS=-0.055"]
          + ["    " + a for a in attempts] + [ok_line("R6")], box.out)


def case_reroll_fails(name, box):
    first = "    first pass: TIMING-FAILED WNS=-0.120 WHS=0.031"
    for lines, summary in (
            (["RESULT R3 REROLL-FAILED none of 16 attempts met timing", "@exit 2"],
             ["RESULT R3 REROLL-FAILED none of 16 attempts met timing", first]),
            (["GATE R3: clock hr_clk missing (common.xdc)",
              "RESULT R3 SIGNOFF-FAILED before the first re-roll attempt", "@exit 3"],
             ["RESULT R3 SIGNOFF-FAILED before the first re-roll attempt", first,
              "    GATE R3: clock hr_clk missing (common.xdc)"]),
            (["@dead"],
             ["RESULT R3 REROLL-FAILED - see build_R3_reroll.log", first])):
        box.plan("build_bitstream", "R3", *missed("R3", "-0.120", "0.031"))
        box.plan("reroll_bitstream", "R3", *lines)
        box.run("R3")
        check(name, f"{lines[-2:]}: exit status 1", box.status == 1, box.out)
        check(name, f"{lines[-2:]}: summary", box.summary == summary, box.out)


def case_reroll_bus_skew(name, box):
    """A board that has only missed a bus skew is re-rolled, too, and the script gets the number."""
    result = "RESULT R3 OK after re-roll 1/15 (..) WNS=0.312 WHS=0.036 bit=CORE-R3.runs/impl_1/mega65_r3.bit"
    gate = "GATE R3: bus skew constraint 2 is violated: requirement 10.000 ns, slack -0.212 ns (..)"
    box.plan("build_bitstream", "R3", gate, *missed("R3", "0.312", "0.036", skew="-0.212"))
    box.plan("reroll_bitstream", "R3", result)
    box.run("R3")
    check(name, "exit status 0", box.status == 0, box.out)
    check(name, "the re-roll starts with the three slacks",
          box.calls[-1] == reroll_call("R3", "0.312", "0.036") + " -0.212", "\n".join(box.calls))
    check(name, "the summary says what the first pass missed", box.summary
          == [result, "    first pass: TIMING-FAILED WNS=0.312 WHS=0.036 BUS-SKEW=-0.212"], box.out)
    box.plan("build_bitstream", "R3", gate, *missed("R3", "0.312", "0.036", skew="-0.301"))
    box.run("R3")
    check(name, "a large miss is not re-rolled", box.status == 1 and not any("reroll_bitstream" in c for c in box.calls[-1:])
          and "larger than REROLL_MAX_MISS=0.3 ns" in box.summary[-1] and "    " + gate in box.summary, box.out)


def case_no_reroll(name, box):
    """Everything that must not be re-rolled, and why."""
    def expect(what, args, env, note):
        box.run(*args, env=env)
        check(name, f"{what}: exit status 1", box.status == 1, box.out)
        check(name, f"{what}: no re-roll",
              not any("reroll_bitstream" in c for c in box.calls), "\n".join(box.calls))
        check(name, f"{what}: the summary says why",
              len(box.summary) == (2 if note else 1)
              and note in box.summary[-1], box.out)

    box.plan("build_bitstream", "R3", *missed("R3", "0.345", "-0.055"))
    expect("--no-reroll", ["R3", "--no-reroll"], None, "not re-rolled: --no-reroll")
    expect("REROLL_MAX_MISS", ["R3"], {"REROLL_MAX_MISS": "0.05"},
           "larger than REROLL_MAX_MISS=0.05 ns")
    for wns, whs in (("-0.301", "0.036"), ("0.345", "-0.301"), ("", "0.036")):
        box.plan("build_bitstream", "R3", *missed("R3", wns, whs))
        expect(f"WNS={wns} WHS={whs}", ["R3"], None, "larger than REROLL_MAX_MISS=0.3 ns")
    for result in ("FAILED synth_1: synth_design ERROR",
                   "SIGNOFF-FAILED WNS=0.312 WHS=0.036"):
        box.plan("build_bitstream", "R3", f"RESULT R3 {result}", "@exit 1")
        expect(result, ["R3"], None, "")


def case_reroll_checkpoints(name, box):
    """The checkpoints have to come from this build."""
    for checkpoint in ("opt", "physopt", "postroute_physopt"):
        for change in ("old", "without"):
            shutil.rmtree(box.core / "CORE-R3.runs", ignore_errors=True)
            box.plan("build_bitstream", "R3",
                     *missed("R3", "0.345", "-0.055", **{change: checkpoint}))
            box.run("R3")
            check(name, f"{change} {checkpoint}.dcp: not re-rolled", box.status == 1
                  and not any("reroll_bitstream" in c for c in box.calls)
                  and f"mega65_r3_{checkpoint}.dcp is missing or older" in box.summary[-1],
                  box.out)


def case_old_reroll_files(name, box):
    """What an earlier re-roll left behind must not describe this build."""
    run = box.core / "CORE-R6.runs" / "impl_1"
    run.mkdir(parents=True)
    old = [run / "mega65_r6_reroll.txt", run / "mega65_r6_reroll_timing.rpt",
           run / "mega65_r6_reroll.dcp"]
    for path in old + [run / "mega65_r6.bit"]:
        path.touch()
    (box.core / "build_R6_reroll.log").write_text(
        "RESULT R6 OK after re-roll 1/15 (..) WNS=0.1 WHS=0.1 bit=..\n")
    box.plan("build_bitstream", "R6", *missed("R6", "0.345", "-0.055"))
    box.plan("reroll_bitstream", "R6", "@dead")
    box.run("R6")
    check(name, "they are deleted, the bitstream is not",
          not any(p.exists() for p in old) and (run / "mega65_r6.bit").exists())
    check(name, "the log of an earlier re-roll does not count",
          box.status == 1 and box.summary[0]
          == "RESULT R6 REROLL-FAILED - see build_R6_reroll.log", box.out)


def case_stopped(name, box):
    """Ctrl-C and kill end Vivado together with everything that it has started."""
    forever = ["@child", "@other", "@until never"]
    first = ("the first pass", [build_call("R3")])
    second = ("the re-roll", [build_call("R3"), build_call("R6"), reroll_call("R3", "0.345", "-0.055")])
    for (where, calls), number, status in ((first, signal.SIGINT, 130), (first, signal.SIGTERM, 143),
                                           (second, signal.SIGINT, 130), (second, signal.SIGTERM, 143)):
        what = f"{number.name} during {where}"
        box.plan("build_bitstream", "R3",
                 *(forever if where == first[0] else missed("R3", "0.345", "-0.055")))
        box.plan("build_bitstream", "R6", *missed("R6", "0.345", "-0.055"))
        box.plan("reroll_bitstream", "R3", *forever)
        box.run_and_act(lambda process: process.send_signal(number), "R3", "R6",
                        env={"STOP_WAIT": "40"})
        check(name, f"{what}: Vivado and its two children were running", len(box.alive_before) == 3,
              box.out)
        check(name, f"{what}: none of them is left", box.left == [], box.out)
        check(name, f"{what}: status {status}", box.status == status, f"{box.status}\n{box.out}")
        check(name, f"{what}: no other board and no re-roll starts",
              box.calls[2:] == calls + ["waiting"], "\n".join(box.calls))
        check(name, f"{what}: no summary", "Summary" not in box.out and "=== Stopped " in box.out,
              box.out)
        check(name, f"{what}: it does not wait longer than Vivado needs", box.seconds < 30,
              f"{box.seconds} s")


def case_stopped_by_force(name, box):
    """A Vivado that does not react gets a second signal that it cannot ignore."""
    box.plan("build_bitstream", "R3", "@stubborn", "@child", "@other", "@until never")
    box.run_and_act(lambda process: process.send_signal(signal.SIGINT), "R3", "R6",
                    env={"STOP_WAIT": "1"})
    check(name, "nothing is left, and the status is 130", len(box.alive_before) == 3
          and box.left == [] and box.status == 130, f"{box.left} {box.status}\n{box.out}")


def case_terminal(name, box):
    """Ctrl-C and Ctrl-\\ at a real terminal, and a Vivado that does not read from it"""
    box.plan("build_bitstream", "R3", "@child", "@until never")
    for what, key, status in (("Ctrl-C", b"\x03", 130), ("Ctrl-\\", b"\x1c", 131)):
        box.run_and_act(lambda process, terminal: os.write(terminal, key), "R3", "R6", terminal=True)
        check(name, f"{what} ends everything", len(box.alive_before) == 2 and box.left == []
              and box.status == status, f"{box.left} {box.status}\n{box.out}")
    box.plan("build_bitstream", "R3", "@until go", ok_line("R3"))
    box.run_and_act(lambda process, terminal: (box.core / "go").touch(), "R3", terminal=True)
    check(name, "a normal build", box.status == 0 and box.summary == [ok_line("R3")], box.out)
    check(name, "Vivado has no input", box.lines("stdin.txt") == ["'' False"],
          str(box.lines("stdin.txt")))


def case_nobody_reads(name, box):
    """./build_all.sh 2>&1 | tee build.out: Ctrl-C ends tee as well, and nobody reads
    the last messages of the script."""
    box.plan("build_bitstream", "R3", "@child", "@other", "@until never")
    for number, status in ((signal.SIGINT, 130), (signal.SIGTERM, 143)):
        reader, writer = os.pipe()

        def close_and_stop(process):
            os.close(reader)
            process.send_signal(number)
        box.run_and_act(close_and_stop, "R3", "R6", output=writer)
        os.close(writer)
        check(name, f"{number.name}: nothing is left, and the status is {status}", len(box.alive_before) == 3
              and box.left == [] and box.status == status, f"{box.left} {box.status}")

    # The headline of the board fails already. It has the date in it, and here the date is
    # the number of a process that has nothing to do with the build. STOP_WAIT is in the next
    # message and has the same number, so a script with a mistake hits nothing else.
    other = subprocess.Popen(["sleep", "300"], start_new_session=True)
    try:
        (box.root / "bin" / "date").write_text(f"#!/bin/sh\necho {other.pid}\n")
        (box.root / "bin" / "date").chmod(0o755)
        reader, writer = os.pipe()
        os.close(reader)
        box.run_and_act(lambda process: process.send_signal(signal.SIGTERM), "R3", output=writer,
                        ignored=[signal.SIGPIPE], env={"STOP_WAIT": str(other.pid)})
        os.close(writer)
        check(name, "a message that failed: nothing is left", len(box.alive_before) == 3
              and box.left == [] and box.status == 143, f"{box.left} {box.status}")
        check(name, "a number in a message is not a process of the build", other.poll() is None)
    finally:
        other.kill()
        other.wait()


def case_logout(name, box):
    """The call in the head of build_all.sh: with nohup the build goes on after a logout."""
    def hang_up_and_go_on(process):
        process.send_signal(signal.SIGHUP)
        time.sleep(0.3)
        (box.core / "go").touch()

    box.plan("build_bitstream", "R3", "@until go", ok_line("R3"))
    box.run_and_act(hang_up_and_go_on, "R3", before=["nohup"])
    check(name, "with nohup the build goes on", box.status == 0 and ok_line("R3") in box.summary, box.out)
    (box.core / "go").unlink()
    box.plan("build_bitstream", "R3", "@child", "@until never")
    box.run_and_act(lambda process: process.send_signal(signal.SIGHUP), "R3")
    check(name, "without nohup nothing is left", len(box.alive_before) == 2 and box.left == []
          and box.status == 129, f"{box.left} {box.status}\n{box.out}")


def case_killed_by_the_system(name, box):
    """Without enough memory. Only build_all.out can say this, so look for this word there."""
    box.plan("build_bitstream", "R3", "@killed")
    box.run("R3")
    check(name, "the output has the word Killed", "Killed" in box.out
          and box.summary == ["RESULT R3 FAILED - see build_R3.log"], box.out)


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
            try:
                function(name, Sandbox(tmp))
            except Exception as e:                  # a broken script can end anywhere
                check(name, f"{type(e).__name__}: {e}", False)
    if failures:
        print(f"RESULT: FAIL {len(failures)} checks, the first one is {failures[0]}")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
