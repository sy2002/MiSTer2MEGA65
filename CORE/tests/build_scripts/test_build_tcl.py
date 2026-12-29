#!/usr/bin/env python3
"""Test of the Vivado scripts in CORE without Vivado.

The scripts run in a plain tclsh with stubs for the Vivado commands
(vivado_stub.tcl). Every case describes a build in a few lines of Tcl and looks
at the RESULT line, the exit status and the commands that were called.

The design of these builds has exactly the clocks, cells and pins that the
constraint files name, and main_clk has the period that the MMCM in clk.vhd
makes. So the sign-off gates pass only if signoff_gates.tcl, the constraint
files, clk.vhd and CORE_CLK_SPEED in globals.vhd agree.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORE = HERE.parent.parent
ROOT = CORE.parent
BOARDS = ["R3", "R4", "R5", "R6"]

failures = []


def check(case, what, ok, detail=""):
    if not ok:
        failures.append(f"{case}: {what}")
        print(f"  FAIL {what}" + (f"\n{detail}" if detail else ""))


def object_names(text):
    """The names in all [get_cells ..] and [get_pins ..] of a constraint file.
    Searches with -hierarchical, -of and so on name no single object."""
    names = []
    for start in re.finditer(r"\[get_(?:cells|pins)\s", text):
        depth, end = 1, start.end()
        while depth:                            # up to the bracket that closes it
            depth += {"[": 1, "]": -1}.get(text[end], 0)
            end += 1
        words = re.sub(r"^\[list\s(.*)\]$", r"\1", text[start.end():end - 1].strip())
        words = words.replace("{", " ").replace("}", " ").split()
        if not any(w.startswith("-") for w in words if w not in ("-quiet", "-include_replicated")):
            names += [w for w in words if not w.startswith("-")]
    return names


def constraints(board):
    """The clocks and the other names in the constraint files of a board."""
    lines = []
    for path in (ROOT / "M2M" / "common.xdc", ROOT / "M2M" / f"MEGA65-{board}.xdc",
                 CORE / "CORE.xdc"):
        lines += [line for line in path.read_text().splitlines()
                  if not line.lstrip().startswith("#")]
    text = "\n".join(lines)
    clocks = re.findall(r"^\s*create(?:_generated)?_clock\b.*?-name\s+(\S+)", text, re.M)
    return clocks, object_names(text)


def main_clk_period():
    """The period of main_clk in ns: CORE.xdc names an output of an MMCM or PLL, and
    clk.vhd has the settings of that one."""
    line = re.search(r"^\s*create_generated_clock\s+-name\s+main_clk\s.*",
                     (CORE / "CORE.xdc").read_text(), re.M).group(0)
    instance, output = object_names(line)[0].split("/")[-2:]
    vhdl = re.sub(r"--.*", "", (CORE / "vhdl" / "clk.vhd").read_text())
    settings = re.search(rf"\b{instance}\s*:[^;]*?generic\s+map\s*\((.*?)\)\s*port\s+map",
                         vhdl, re.S | re.I).group(1)

    def setting(name):
        return float(re.search(rf"\b{name}(?:_F)?\s*=>\s*([0-9.]+)", settings, re.I).group(1))
    return (setting("CLKIN1_PERIOD") * setting("DIVCLK_DIVIDE") * setting(output + "_DIVIDE")
            / setting("CLKFBOUT_MULT"))


def design(board):
    """The design as Tcl for the stub: one object per name, and eight for [*], as
    many as the HyperRAM has data lines."""
    clocks, names = constraints(board)
    tcl = [f"set clocks({c}) 10.000" for c in clocks]
    tcl += [f"set clocks(main_clk) {main_clk_period():.3f}"]
    tcl += [f"set {{found({n})}} {8 if '[*]' in n else 1}" for n in names]
    return "\n".join(tcl) + "\n"


class Sandbox:
    """A temporary copy of the Tcl scripts, and one run of one of them."""

    def __init__(self, root):
        self.core = Path(root)
        for script in CORE.glob("*.tcl"):
            shutil.copy(script, self.core)
        (self.core / "vhdl").mkdir()
        shutil.copy(CORE / "vhdl" / "globals.vhd", self.core / "vhdl")

    def change(self, name, pattern, new):
        """Change one line of a file in the copy."""
        path = self.core / name
        text, n = re.subn(pattern, new, path.read_text(), flags=re.M)
        assert n == 1, f"{pattern} is {n} times in {name}"
        path.write_text(text)

    def run(self, script, board, *args, scenario=""):
        """scenario: Tcl that changes the build, see vivado_stub.tcl"""
        self.board = board
        start = design(board) if board in BOARDS else ""
        (self.core / "scenario.tcl").write_text(start + scenario + "\n")
        calls = self.core / "calls.txt"
        if calls.exists():
            calls.unlink()
        p = subprocess.run(["tclsh", str(HERE / "vivado_stub.tcl"), "scenario.tcl",
                            script, board, *args],
                           cwd=str(self.core), stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           universal_newlines=True, timeout=60)
        self.status, self.out = p.returncode, p.stdout
        self.lines = self.out.splitlines()
        self.results = [line for line in self.lines if line.startswith("RESULT ")]
        self.gates = [line[9:] for line in self.lines
                      if line.startswith(f"GATE {board}: ")]
        self.calls = calls.read_text().splitlines() if calls.exists() else []


def expect(name, box, what, status, result):
    check(name, what, box.status == status and box.results == [result]
          and box.lines[-1] == result, f"status {box.status}\n{box.out}")


def case_gates_match_constraints(name, box):
    """signoff_gates.tcl and the constraint files name the same objects."""
    for board in BOARDS:
        box.run("build_bitstream.tcl", board)
        check(name, f"{board}: all gates pass", box.status == 0 and not box.gates,
              box.out)
        looked = {c.split(None, 1)[1] for c in box.calls
                  if c.startswith(("look ", "clock "))}
        clocks, names = constraints(board)
        wanted = set(clocks) | {n for n in names if n.startswith("i_framework/i_hyperram")}
        check(name, f"{board}: a gate for every clock and every name of the HyperRAM",
              len(clocks) > 5 and wanted <= looked, str(sorted(wanted - looked)))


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


# What report_bus_skew prints, shortened. A slack of None is a constraint without
# paths. The format is the same in Vivado 2018 to 2025.
def bus_skew_report(*slacks):
    text = """
| Tool Version : Vivado v.2022.2
| Command      : report_bus_skew -return_string
| Design State : Routed

Bus Skew Report

"""
    if not slacks:
        return text + "No bus skew constraints\n"
    text += "2. Bus Skew Report Per Constraint\n---------------------------------\n"
    for i, slack in enumerate(slacks, 1):
        text += f"""
Id: {i}
set_bus_skew -from [get_cells fifo_{i}/src_gray_ff_reg*] -to [get_cells fifo_{i}/dest_graysync_ff_reg*] 10.000
Requirement: 10.000ns
Endpoints: {10 if slack is not None else 0}
"""
        if slack is None:
            text += "No bus skew paths found.\n"
        else:
            text += f"""
From Clock            To Clock              Endpoint Pin  Reference Pin  Corner  Actual(ns)  Slack(ns)

Slack ({'MET' if slack >= 0 else 'VIOLATED'}) :             {slack:.3f}ns  (requirement - actual skew)
  Requirement:            10.000ns
"""
    return text


GATED = "RESULT R6 SIGNOFF-FAILED WNS=0.312 WHS=0.036"


def case_gates_match_sources(name, box):
    """Every instance and register that a gate names is a word of the VHDL. This
    finds a name that is gone from all sources, and not one that moved."""
    box.run("build_bitstream.tcl", "R6")
    words = set()
    for folder in ("M2M/vhdl", "M2M/QNICE/vhdl", "CORE/vhdl"):
        for path in (ROOT / folder).rglob("*.vhd*"):
            text = path.read_text(encoding="latin-1")
            words |= set(re.findall(r"\w+", re.sub(r"--.*", "", text).lower()))
    paths = [c.split(None, 1)[1] for c in box.calls if c.startswith("look ")]
    check(name, "the gates look something up", len(paths) > 5)
    for path in paths:
        for part in re.split(r"[/.]", path):
            part = re.sub(r"(_reg)?(\[\*\])?$", "", part).lower()
            check(name, f"{part} of {path} is in the VHDL sources", part in words)


def case_gates_find_a_loss(name, box):
    """One lost object is one GATE line that names it, and the build fails."""
    clocks, names = constraints("R6")
    lost = [(f"unset {{clocks({c})}}", c) for c in clocks]
    lost += [(f"unset {{found({n})}}", n) for n in names
             if n.startswith("i_framework/i_hyperram") or "clk_mux" in n]
    for scenario, what in lost:
        box.run("build_bitstream.tcl", "R6", scenario=scenario)
        expect(name, box, f"{what} is lost", 3, GATED)
        check(name, f"one GATE line about {what}",
              len(box.gates) == 1 and what in box.gates[0], box.out)
    box.run("build_bitstream.tcl", "R6", scenario="""
        set {found(i_framework/i_hyperram/hyperram_rx_inst/iddr_dq_gen[*].iddr_dq_inst)} 7""")
    expect(name, box, "7 of 8 input flip-flops", 3, GATED)


def case_gate_main_clk(name, box):
    """main_clk has to be the clock that the core is made for."""
    def build(what, period, problem=None):
        box.run("build_bitstream.tcl", "R6", scenario=f"set clocks(main_clk) {period:.3f}")
        if problem:
            expect(name, box, what, 3, GATED)
            check(name, f"{what}: one GATE line with '{problem}'",
                  len(box.gates) == 1 and problem in box.gates[0], box.out)
        else:
            check(name, what, box.status == 0 and not box.gates, box.out)

    def core_clk_speed(value):
        box.change("vhdl/globals.vhd",
                   r"^( *constant +CORE_CLK_SPEED *: *natural *:= *)[^;]+;", rf"\g<1>{value};")

    build("the clock of clk.vhd and CORE_CLK_SPEED agree", main_clk_period())

    # From here on this does not depend on the clock of the core
    box.change("signoff_gates.tcl", r"^set signoff_main_clk_period .*", 'set signoff_main_clk_period ""')
    core_clk_speed("54_000_000")
    build("54 MHz", 1000 / 54)
    build("clk.vhd makes 32 MHz, globals.vhd says 54", 1000 / 32,
          "31.250 ns (clk.vhd, CORE.xdc), but CORE_CLK_SPEED of globals.vhd says 18.519 ns")
    core_clk_speed("32_000_000")
    build("a slower core: both say 32 MHz", 1000 / 32)
    build("globals.vhd says 32 MHz, clk.vhd makes 54", 1000 / 54, "18.519 ns")
    build("0.2 percent faster, like the next clock of the C64 core", 1000 / 32 / 1.002, "31.188 ns")
    core_clk_speed("CORE_CLK_SPEED_PAL")
    build("CORE_CLK_SPEED is not a number", 1000 / 32, "set signoff_main_clk_period")

    # A core with several clocks: the fastest one counts
    box.change("signoff_gates.tcl", r"^set signoff_main_clk_period .*",
               "set signoff_main_clk_period 30.497")
    build("the fastest clock", 30.497)
    build("the clock next to it", 30.556, "signoff_main_clk_period says 30.497 ns")


def case_gate_bus_skew(name, box):
    def build(report):
        box.run("build_bitstream.tcl", "R6", scenario=f"set bus_skew {{{report}}}")

    for slacks, bad, line in (
            ((), 0, "no constraints in this design, nothing was checked"),
            ((8.7, 9.1), 0, "2 constraints, 0 violated, 0 without paths"),
            ((8.7, None), 0, "2 constraints, 0 violated, 1 without paths"),
            ((8.7, -0.2, 9.1), 1, "3 constraints, 1 violated, 0 without paths"),
            ((-1, -2), 2, "2 constraints, 2 violated, 0 without paths")):
        build(bus_skew_report(*slacks))
        check(name, f"slacks {slacks}: {bad} problems",
              len(box.gates) == bad and box.status == (3 if bad else 0), box.out)
        check(name, f"slacks {slacks}: a line with the numbers",
              f"BUS-SKEW R6: {line}" in box.lines, box.out)

    # What the gate cannot read is a problem, also if there is no violation in it
    good = bus_skew_report(8.7)
    for what, report in (("an empty report", ""),
                         ("another text", "WARNING: no routed design"),
                         ("a title and nothing else", good.split("2. Bus Skew")[0]),
                         ("an indented report", good.replace("\nId:", "\n Id:")),
                         ("another word for the slack", good.replace("Slack (", "Margin (")),
                         ("another word for MET", good.replace("(MET)", "(OK)"))):
        build(report)
        expect(name, box, what, 3, GATED)
        check(name, f"{what}: one GATE line",
              len(box.gates) == 1 and "bus skew" in box.gates[0], box.out)
    box.run("build_bitstream.tcl", "R6", scenario="""
        proc report_bus_skew {args} { error "no routed design" }""")
    expect(name, box, "no report is a problem, too", 3, GATED)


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
