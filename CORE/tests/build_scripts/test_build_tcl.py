#!/usr/bin/env python3
"""Test of the Vivado scripts in CORE without Vivado.

The scripts run in a plain tclsh with stubs for the Vivado commands
(vivado_stub.tcl). Every case describes a build in a few lines of Tcl and looks
at the RESULT line, the exit status and the commands that were called.

The design of these builds has exactly the clocks, cells, pins and ports that the
constraint files name, main_clk has the period that the MMCM in clk.vhd makes,
the two buffers of the scaler are in LUTRAM if ascal.vhd says so, and a word that
crosses in cdc_stable.vhd has the bits that common.xdc finds. A vector in a
constraint has as many cells as its declaration says. So the sign-off gates pass
only if signoff_gates.tcl, the constraint files, clk.vhd, ascal.vhd,
framework.vhd, cdc_stable.vhd and CORE_CLK_SPEED in globals.vhd agree.

A core that switches between several clocks is timed at one of them: set_case_analysis
in CORE.xdc has to select the clock that CORE.xdc calls main_clk, this has to be the
fastest one, and CORE_CLK_SPEED has to be the original one.

design_names.py reads the names of all instances, registers and ports from the
VHDL files of the Vivado projects. Every name in a constraint file and in the
gates has to be one of them.

The lists SIZES, REVIEWED_SEARCHES and REVIEWED_ASSERTIONS are empty in the
template. They are for what the test cannot find out in your core.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import functools
import re
import shutil
import subprocess
import sys
import tempfile
from fnmatch import fnmatchcase
from pathlib import Path
from xml.etree import ElementTree

import design_names

HERE = Path(__file__).resolve().parent
CORE = HERE.parent.parent
ROOT = CORE.parent
BOARDS = ["R3", "R4", "R5", "R6"]

# A core with two clocks has the second one for flicker-free, so they are close together. Write
# a larger number here if yours has two that are far apart, for example for PAL and NTSC.
CLOCK_DISTANCE = 1                      # percent

failures = []


def check(case, what, ok, detail=""):
    if not ok:
        failures.append(f"{case}: {what}")
        print(f"  FAIL {what}" + (f"\n{detail}" if detail else ""))


# The options of get_cells, get_pins and so on. Vivado accepts the beginning of an
# option as well, for example -hier. These have a value behind them:
WITH_VALUE = ("-filter", "-of_objects", "-hsc", "-match_style")
OPTIONS = WITH_VALUE + ("-hierarchical", "-regexp", "-nocase", "-leaf", "-quiet", "-verbose",
                        "-include_replicated", "-include_replicated_objects", "-include_generated_clocks")

# Searches in a constraint file that the test cannot check, for example with -filter and
# without a NAME in it: the text between the brackets, with one blank between two words.
# Look in Vivado whether the search finds what it should before you add it here.
REVIEWED_SEARCHES = ()


def read_search(text):
    """[(name, options)] of what follows get_cells or get_pins, or None if the test cannot
    check this search. A name in a -filter has the option "-filter": Vivado compares it
    with the complete path."""
    word = r"\{(?:[^{}]|\{[^{}]*\})*\}|\"[^\"]*\"|(?:\[(?:[^][]|\[(?:[^][]|\[[^][]*\])*\])*\]|[^][\s])+"
    words = re.findall(word, text)
    names, options, values = [], set(), {}
    while words:
        word = words.pop(0)
        if word.startswith("-"):
            option = next((o for o in OPTIONS if o.startswith(word)), word)
            options.add(option)
            if option in WITH_VALUE and words:
                values[option] = words.pop(0).strip('{}"')
        else:
            names += re.sub(r'[{}"]', " ", re.sub(r"^\[list\s(.*)\]$", r"\1", word, flags=re.S)).split()
    search = options & {"-hierarchical", "-regexp"}
    found = [(name, search) for name in names]
    found += [(name, search - {"-hierarchical"} | {"-filter"}) for name in
              re.findall(r"\bNAME\s*=[=~]\s*\"?([^\s\"&|()]+)", values.get("-filter", ""), re.I)]
    # The objects behind -of_objects are a search of their own.
    if options <= set(OPTIONS) - {"-nocase", "-hsc", "-match_style"} \
            and (found or "[get_" in values.get("-of_objects", "")):
        return found
    return None


def find_searches(text, commands="cells|pins"):
    """(command, search) for each [get_cells ..] and [get_pins ..] of a constraint file"""
    for start in re.finditer(rf"\[\s*get_({commands})\s", text):
        depth, end = 1, start.end()
        while depth:                            # up to the bracket that closes it
            depth += {"[": 1, "]": -1}.get(text[end], 0)
            end += 1
        yield start.group(1), " ".join(text[start.end():end - 1].split())


def objects(text, commands="cells|pins"):
    """(command, name, options) for each name in the searches of a constraint file. The
    options are those that change what the name means: -hierarchical, -regexp, -filter."""
    return [(command, name, options) for command, search in find_searches(text, commands)
            for name, options in read_search(search) or []]


def object_names(text, commands="cells|pins"):
    """The names of single objects, so without the searches."""
    return [name for _, name, options in objects(text, commands) if not options]


# What the gates have to look at, apart from the clocks
GATED_CELLS = ("i_framework/i_hyperram", "i_framework/sdram_gen")


# Lines that a case adds to CORE.xdc
extra_constraints = []


def constraint_text(board):
    """The constraint files of a board without their comments."""
    lines = list(extra_constraints)
    for path in (ROOT / "M2M" / "common.xdc", ROOT / "M2M" / f"MEGA65-{board}.xdc",
                 CORE / "CORE.xdc"):
        lines += [line for line in path.read_text().splitlines()
                  if not line.lstrip().startswith("#")]
    return "\n".join(lines).replace("\\\n", " ")


def searches(board):
    """The searches with -regexp {..} in the set_max_delay lines of a board."""
    return [s for line in constraint_text(board).splitlines()
            if line.startswith("set_max_delay")
            for s in re.findall(r"-regexp\s+\{([^{}]*)\}", line)]


def constraints(board):
    """The clocks and the other names in the constraint files of a board."""
    text = constraint_text(board)
    clocks = re.findall(r"^\s*create(?:_generated)?_clock\b.*?-name\s+(\S+)", text, re.M)
    return clocks, object_names(text)


def main_clk_pin(xdc):
    """The MMCM or PLL that makes main_clk, and its output: CORE.xdc names the pin."""
    line = re.search(r"^\s*create_generated_clock\s+-name\s+main_clk\s.*", xdc, re.M).group(0)
    return tuple(object_names(line)[0].split("/")[-2:])


def main_clk_period():
    """The period of main_clk in ns. clk.vhd has the settings of its clock generator."""
    return clock_period((CORE / "vhdl" / "clk.vhd").read_text(), *main_clk_pin((CORE / "CORE.xdc").read_text()))


def clock_period(vhdl, instance, output):
    """The period of an output of an MMCM or PLL in clk.vhd, in ns"""
    vhdl = re.sub(r"--.*", "", vhdl)
    settings = re.search(rf"\b{instance}\s*:[^;]*?generic\s+map\s*\((.*?)\)\s*port\s+map",
                         vhdl, re.S | re.I)
    if not settings:
        raise ValueError(f"clk.vhd has no clock generator {instance}, which CORE.xdc names")

    def setting(name):
        return float(re.search(rf"\b{name}(?:_F)?\s*=>\s*([0-9.]+)", settings.group(1), re.I).group(1))
    return (setting("CLKIN1_PERIOD") * setting("DIVCLK_DIVIDE") * setting(output + "_DIVIDE")
            / setting("CLKFBOUT_MULT"))


def clock_tree(vhdl, clock="main_clk_o", selects=()):
    """[(selects, MMCM, its output)] for each clock that a signal of clk.vhd can be. selects
    are the values of the multiplexers on the way: {signal at the input S: 0 or 1}. If the way
    ends at a signal that no such part drives, the MMCM is None and this signal is the output."""
    for label, kind, maps in re.findall(r"\b(\w+)\s*:\s*(BUFG\w*|MMCM\w+|PLL\w+)\b([^;]*);",
                                        re.sub(r"--.*", "", vhdl), re.I):
        ports = {port.upper(): signal.lower() for port, signal in re.findall(r"(\w+)\s*=>\s*(\w+(?:\(\d+\))?)", maps)}
        output = [port for port, signal in ports.items() if signal == clock and re.fullmatch(r"O|CLKOUT\d", port)]
        if output and {"I0", "I1", "S"} <= set(ports):
            return [leaf for value in (0, 1) for leaf in
                    clock_tree(vhdl, ports[f"I{value}"], selects + ((ports["S"], value),))]
        if output and (output[0] != "O" or "I" in ports):
            return [(dict(selects), label, output[0])] if output[0] != "O" else clock_tree(vhdl, ports["I"], selects)
    return [(dict(selects), None, clock)]


def clock_problems(xdc, vhdl, top, speed):
    """What is wrong with the timing of a core that switches between several clocks.
    xdc, vhdl and top: the text of CORE.xdc, clk.vhd and mega65.vhd. speed: CORE_CLK_SPEED"""
    clocks = clock_tree(vhdl)
    lost = [signal for _, label, signal in clocks if label is None]
    if lost:
        return ["CORE/vhdl/clk.vhd: this test cannot follow %s: it is at the output of no BUFG, BUFGMUX, MMCM or PLL that the"
                " test knows, so nobody would check set_case_analysis in CORE.xdc. Connect the port of the part"
                " directly, without a signal in between" % " and ".join(lost)]
    if len(clocks) < 2:
        return []

    def pin(select):                   # the register that drives an input S of a multiplexer
        port, _, index = select.rstrip(")").partition("(")
        signal = re.search(rf"^\s*{port}\s*=>\s*(\w+)", top, re.M | re.I).group(1)
        return f"CORE/{signal}_reg" + (f"[{index}]" if index else "") + "/Q"

    fixed = {name: int(value) for value, name in
             re.findall(r"^\s*set_case_analysis\s+([01])\s+\[get_pins\s+\{?(CORE/[\w./]+(?:\[\d+\])?/Q)", xdc, re.M)}
    timed = [(label, output) for selects, label, output in clocks
             if all(fixed.get(pin(select)) == value for select, value in selects.items())]
    main_clk = main_clk_pin(xdc)
    result = []
    if timed != [main_clk]:
        result.append("set_case_analysis in CORE.xdc selects %s, but main_clk is %s" % (
            " ".join("/".join(clock) for clock in timed) or "no clock", "/".join(main_clk)))
    periods = {(label, output): clock_period(vhdl, label, output) for _, label, output in clocks}
    fastest = min(periods, key=periods.get)
    if main_clk in periods and periods[main_clk] > periods[fastest]:
        result.append("main_clk in CORE.xdc is %s, but %s is faster" % ("/".join(main_clk), "/".join(fastest)))
    original = [(label, output) for selects, label, output in clocks if not any(selects.values())][0]
    if abs(1e9 / periods[original] - speed) > 1:
        result.append("the original clock %s has %.0f Hz, but CORE_CLK_SPEED in globals.vhd says %d" % (
            "/".join(original), 1e9 / periods[original], speed))
    if len(periods) == 2 and max(periods.values()) / min(periods.values()) > 1 + CLOCK_DISTANCE / 100:
        result.append("CORE/vhdl/clk.vhd makes two clocks that do not belong together: %s. The second one is for"
                      " flicker-free and may be at most %g percent away from the first one. Change both generators, or see"
                      " CLOCK_DISTANCE in test_build_tcl.py" % (" and ".join(
                          "%s with %s Hz" % ("/".join(clock), format(1e9 / period, ",.0f"))
                          for clock, period in periods.items()), CLOCK_DISTANCE))
    return result


def scaler_objects():
    """The pins and cells of ascal.vhd that the timing of its two buffers needs. In a
    block RAM a buffer has no pin CLK, and its output register is a part of it."""
    folder = ROOT / "M2M" / "vhdl" / "av_pipeline"
    vhdl = re.sub(r"--.*", "", (folder / "ascal.vhd").read_text(encoding="latin-1"))
    width = int(re.search(r"constant\s+C_AVM_DATA_SIZE\s*:\s*integer\s*:=\s*(\d+)",
                          (folder / "digital_pipeline.vhd").read_text(), re.I).group(1))
    path = "i_framework/i_av_pipeline/i_digital_pipeline/i_ascal/"
    objects = []
    for register, ram in re.findall(r"^\s*(\w+)\s*<=\s*([io]_dpram)\(", vhdl, re.M):
        if re.search(rf'attribute\s+ram_style\s+of\s+{ram}\s*:\s*signal\s+is\s+"distributed"',
                     vhdl, re.I):
            objects += [f"{path}{ram}_reg_0_15_{i}_{i + 5}/CLK" for i in range(0, width, 6)]
            objects += [f"{path}{register}_reg[{i}]" for i in range(width)]
    return objects


def crossings(board):
    """{cell: (pins, number)} of the words that cross in a cdc_stable of framework.vhd:
    the pins that take a bit over from the other clock, if the set_max_delay lines of
    common.xdc find them."""
    folder = ROOT / "M2M" / "vhdl"
    vhdl = re.sub(r"--.*", "", (folder / "cdc_stable.vhd").read_text())
    label = re.search(r"^\s*(\w+)\s*:\s*if\s+true\s+generate", vhdl, re.M | re.I).group(1)
    register = re.search(r"^\s*(\w+)\s*<=\s*src_data\s*;", vhdl[vhdl.index(label):], re.M).group(1)
    limited = re.findall(r'^set_max_delay\b.*-datapath_only.*\s-to\s+\[get_pins -hierarchical "([^"]+)"\]',
                         constraint_text(board), re.M)
    vhdl = re.sub(r"--.*", "", (folder / "framework.vhd").read_text())
    result = {}
    for instance, width in re.findall(r"^\s*(\w+)\s*:\s*entity\s+work\.cdc_stable\s+generic\s+map"
                                      r"[^;]*?\bG_DATA_SIZE\s*=>\s*(\d+)", vhdl, re.M | re.I):
        pins = f"i_framework/{instance}/{label}.{register}_reg[*]/D"
        found = any(fnmatchcase(pins, name.replace("[", "[[]")) for name in limited)
        result[f"i_framework/{instance}"] = (pins, int(width) if found else 0)
    return result


# How many cells a name with [*] in a constraint stands for: {name: number}. Only for a
# vector that the test cannot count, for example one in a Verilog module. Without a
# number here it has one cell.
SIZES = {}


@functools.lru_cache(maxsize=None)
def design_of(board):
    return design_names.Names(board)


def size_of(board, name):
    """How many cells or pins a name in a constraint stands for, None if nobody knows it."""
    if "[*]" not in name:
        return 1
    return SIZES.get(name) or design_of(board).number_of(name)


def design(board):
    """The design as Tcl for the stub: one object per name, and all bits for [*]."""
    clocks, names = constraints(board)
    tcl = [f"set clocks({c}) 10.000" for c in clocks]
    tcl += [f"set clocks(main_clk) {main_clk_period():.3f}"]
    tcl += [f"set {{found({n})}} {size_of(board, n) or 1}" for n in names]
    tcl += [f"set {{found({n})}} 1" for n in object_names(constraint_text(board), "ports")]
    tcl += ["set objects {%s}" % "\n".join(scaler_objects())]
    for cell, (pins, number) in crossings(board).items():
        tcl += [f"set {{found({cell})}} 1"] + [f"set {{found({pins})}} {number}"] * (number > 0)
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
        failed = "\n".join(box.gates)
        unknown = [n for n in constraints(board)[1] if n in failed and size_of(board, n) is None]
        check(name, f"{board}: all gates pass" + (" (the test cannot count these cells, see SIZES: "
              + ", ".join(unknown) + ")") * bool(unknown), box.status == 0 and not box.gates, box.out)
        looked = {c.split(None, 1)[1] for c in box.calls
                  if c.startswith(("look ", "clock "))}
        clocks, names = constraints(board)
        wanted = set(clocks) | {n for n in names if n.startswith(GATED_CELLS)}
        check(name, f"{board}: a gate for every clock and every name of the HyperRAM and the SDRAM",
              len(clocks) > 5 and wanted <= looked, str(sorted(wanted - looked)))
        searched = {c.split(None, 1)[1] for c in box.calls if c.startswith("search ")}
        wanted = set(searches(board))
        check(name, f"{board}: a gate for both ends of every set_max_delay line with -regexp",
              len(wanted) > 3 and wanted <= searched, str(sorted(wanted - searched)))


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


def bus_skews(*reports):
    """Tcl for the stub: what report_bus_skew says, one text each time that the script asks."""
    return "set bus_skew [list " + " ".join("{%s}" % report for report in reports) + "]\n"


GATED = "RESULT R6 SIGNOFF-FAILED WNS=0.312 WHS=0.036"


def dead_searches(board, text):
    """What is wrong with the names in the constraints of a board."""
    result = [f"the design has no {command} {path}, which a constraint names"
              for command, path, options in objects(text) if not design_of(board).is_known(path, options)]
    result += [f"the test cannot check [get_{command} {search}], see REVIEWED_SEARCHES"
               for command, search in find_searches(text, "cells|pins|clocks|ports")
               if read_search(search) is None and search not in REVIEWED_SEARCHES]
    return result


def case_names_match_sources(name, box):
    """Every instance, register and pin that a constraint or a gate names is in the
    design, at this place in the hierarchy."""
    for board in BOARDS:
        design_of_board = design_of(board)
        text = constraint_text(board)
        check(name, f"{board}: the constraints name something", len(objects(text)) > 20)
        for problem in dead_searches(board, text):
            check(name, f"{board}: {problem}", False)

        box.run("build_bitstream.tcl", board)
        paths = [c.split(None, 1)[1] for c in box.calls if c.startswith("look ")]
        check(name, f"{board}: the gates look something up", len(paths) > 5)
        for path in paths:
            check(name, f"{board}: the design has no {path}, which signoff_gates.tcl names",
                  design_of_board.is_known(path))
        for search in (c.split(None, 1)[1] for c in box.calls if c.startswith("search ")):
            check(name, f"{board}: the design has nothing like {search}, which signoff_gates.tcl names",
                  design_of_board.is_known(search, {"-regexp"}))

        clocks = constraints(board)[0]
        for _, clock, _ in objects(text, "clocks"):
            check(name, f"{board}: no constraint makes the clock {clock}", clock in clocks)


def case_searches_in_constraints(name, box):
    """A constraint that finds nothing is a problem in every way to write it."""
    dead, unclear = "the design has no", "the test cannot check"
    div = "i_framework/i_video_out_clock/clki_div_reg"
    for search, problem in (
            (f"get_cells {div}", None), ("get_cells clki_div_reg", dead),
            ("get_cells -hier clki_div_reg", None), ("get_pins -hier clki_div_reg/C", None),
            ("get_pins -quiet -hierarchical {clki_div_reg/C no_such_reg/C}", dead),
            ("get_pins -hier no_such_reg[*]/C", dead), ("get_cells -hier *i_clock/clki_div_reg", dead),
            ("get_cells -hier -regexp {.*/clki_div_reg}", None), ("get_cells -hier -regexp clki_div_reg", dead),
            ("get_cells -hier -filter {NAME =~ */clki_div_reg}", None),
            ("get_cells -hier -filter {NAME =~ clki_div_reg}", dead),
            ("get_cells -hierarchical -filter \"NAME =~ */clki_div_reg && IS_SEQUENTIAL\"", None),
            ("get_cells -hier -filter {REF_NAME == FDRE && NAME =~ */no_such_reg}", dead),
            (f"get_cells -filter {{NAME == {div} || NAME == no_such_reg}}", dead),
            ("get_cells -hier -filter {REF_NAME == IDDR}", unclear), ("get_cells -hier -filter $wanted", unclear),
            ("get_cells -hier -nocase CLKI_DIV_REG", unclear), ("get_cells -new clki_div_reg", unclear),
            (f"get_cells -of_objects [get_pins {div}/C]", None), ("get_cells -of [get_pins no_such_reg/C]", dead),
            ("get_cells [list clk_mux_reg {no_such_reg}]", dead),
            # Verilog modules: scandoubler.v has a register pix_len
            ("get_pins -hier pix_len_reg[*]/C", None), ("get_cells -hier *no_such_word*", dead)):
        found = dead_searches("R6", f"set_false_path -from [{search}]")
        check(name, f"[{search}]: {problem or 'fine'}",
              found and all(f.startswith(problem) for f in found) if problem else not found, str(found))


def case_gate_for_a_vector(name, box):
    """A core adds a constraint for a vector and a gate that counts its cells, for example
    for the paddles. The test takes the number of cells from the VHDL."""
    crossing = "i_framework/i_qnice2main_paddles"
    ends = [f"{crossing}/input_reg_gen.src_data_reg[*]", f"{crossing}/cdc_stable_gen.dst_data_d_reg[*]"]
    extra_constraints.append("set_bus_skew -from [get_cells {%s}] -to [get_cells {%s}] 10.000" % tuple(ends))
    try:
        box.change("signoff_gates.tcl", r"^    return \$gate\n\}\n\n# Bus skew sign-off", f"""
    foreach cells {{{{{ends[0]}}} {{{ends[1]}}}}} {{
        set n [llength [get_cells -quiet $cells]]
        if {{$n != $::paddle_bits}} {{ lappend gate "paddles: $cells resolves to $n cells" }}
    }}
    return $gate
}}

# Bus skew sign-off""")
        for bits, lost in ((32, 0), (31, 2)):
            box.run("build_bitstream.tcl", "R6", scenario=f"set paddle_bits {bits}")
            check(name, f"a gate that expects {bits} cells: {lost} GATE lines", len(box.gates) == lost
                  and all("resolves to 32 cells" in gate for gate in box.gates), box.out)
        names = design_of("R6")
        for path, number in (("i_framework/i_hyperram/hyperram_rx_inst/iddr_dq_gen[*].iddr_dq_inst", 8),
                             ("i_framework/i_hyperram/hyperram_rx_inst/iddr_dq_gen[3].iddr_dq_inst", 1),
                             ("i_framework/i_qnice2main_rtc/cdc_stable_gen.dst_data_d_reg[*]/D", 65),
                             ("i_framework/no_such_reg[*]", None)):
            check(name, f"{path} has {number} cells", names.number_of(path) == number, str(names.number_of(path)))
    finally:
        extra_constraints.clear()


def case_ports_of_the_gates(name, box):
    """At least one board has each port that signoff_gates.tcl asks for. One board may
    lack it: a gate can ask for a pin to find out whether the board has a chip."""
    designs = {board: design_of(board) for board in BOARDS}
    some = next(port for port in designs["R6"].ports if not designs["R3"].has_port(port))
    box.change("signoff_gates.tcl", r"^proc signoff_gates \{\} \{$",
               f"proc signoff_gates {{}} {{\n    get_ports -quiet {some}\n    get_ports -quiet no_such_port")
    wanted = set()
    for board in BOARDS:
        box.run("build_bitstream.tcl", board)
        wanted |= {c.split(None, 1)[1] for c in box.calls if c.startswith("port ")}
    check(name, f"the gates look for {some} and no_such_port", {some, "no_such_port"} <= wanted, box.out)
    missing = {port for port in wanted if not any(d.has_port(port) for d in designs.values())}
    check(name, "the test notices a port that no board has", "no_such_port" in missing)
    missing -= {"no_such_port"}
    check(name, f"no board has the ports {sorted(missing)}, which signoff_gates.tcl names", not missing)


def case_gates_find_a_loss(name, box):
    """One lost object is one GATE line that names it, and the build fails."""
    clocks, names = constraints("R6")
    lost = [(f"unset {{clocks({c})}}", c) for c in clocks]
    lost += [(f"unset {{found({n})}}", n) for n in names
             if n.startswith(GATED_CELLS) or "clk_mux" in n]
    check(name, "the SDRAM is one of them", any("sdram" in what for _, what in lost), str(lost))
    for scenario, what in lost:
        box.run("build_bitstream.tcl", "R6", scenario=scenario)
        expect(name, box, f"{what} is lost", 3, GATED)
        check(name, f"one GATE line about {what}",
              len(box.gates) == 1 and what in box.gates[0], box.out)
    for what in ("i_dpram_reg", "avl_dr_reg", "o_dpram_reg", "o_dr_reg"):
        box.run("build_bitstream.tcl", "R6", scenario="set objects"
                f" [lsearch -all -inline -not -regexp $objects {{/{what}}}]")
        expect(name, box, f"{what} of the scaler is lost", 3, GATED)
        check(name, f"one GATE line about {what} of the scaler",
              len(box.gates) == 1 and what in box.gates[0], box.out)
    box.run("build_bitstream.tcl", "R6", scenario="set objects [lrange $objects 0 end-1]")
    expect(name, box, "127 of 128 registers of the scaler", 3, GATED)
    box.run("build_bitstream.tcl", "R6", scenario="""
        set {found(i_framework/i_hyperram/hyperram_rx_inst/iddr_dq_gen[*].iddr_dq_inst)} 7""")
    expect(name, box, "7 of 8 input flip-flops", 3, GATED)


def case_gate_date_and_time(name, box):
    """The crossing of the date and time keeps the limit of its delay."""
    cell = "i_framework/i_qnice2main_rtc"
    pins, number = crossings("R6")[cell]
    check(name, "common.xdc finds all bits of the vector", number == 65, str(number))
    for count, lost in ((65, False), (57, False), (56, True), (0, True)):
        box.run("build_bitstream.tcl", "R6", scenario=f"set {{found({pins})}} {count}"
                if count else f"unset {{found({pins})}}")
        check(name, f"{count} bits: {'a' if lost else 'no'} GATE line",
              box.status == (3 if lost else 0) and len(box.gates) == lost
              and all(f"{pins} resolves to {count} pins" in g for g in box.gates), box.out)
    # Vivado removes what the core does not use
    box.run("build_bitstream.tcl", "R6", scenario=f"unset {{found({pins})}} {{found({cell})}}")
    check(name, "no crossing in the design: no GATE line", box.status == 0 and not box.gates, box.out)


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


def core_clock_problem(box, made=None):
    """What is wrong if clk.vhd makes another clock than CORE_CLK_SPEED says, or None.
    Then the gate for main_clk fails in every build of this test, so main looks here
    first and stops with this text: the other cases would only hide the reason.
    made: the period in ns, if it does not come from clk.vhd"""
    made = made or main_clk_period()
    box.run("build_bitstream.tcl", "R6", scenario=f"set clocks(main_clk) {made:.3f}")
    gates = [gate for gate in box.gates if gate.startswith("main_clk")]
    clock = f"CORE/vhdl/clk.vhd makes a main_clk of {1e9 / made:,.0f} Hz ({made:.3f} ns)"
    if not gates:
        # The gate accepts 0.1 percent, because Vivado rounds the period to picoseconds. But the
        # core counts milliseconds and the time of day with CORE_CLK_SPEED, so it has to be exact.
        # A core with several clocks is timed at the fastest one, which can be another one.
        several = re.search(r'^set signoff_main_clk_period (?!"")', (box.core / "signoff_gates.tcl").read_text(), re.M)
        speed = re.search(r"^ *constant +CORE_CLK_SPEED *: *natural *:= *([0-9_]+) *;",
                          (box.core / "vhdl" / "globals.vhd").read_text(), re.M | re.I)
        if several or not speed or abs(1e9 / made - int(speed.group(1).replace("_", ""))) < 1:
            return None
        return (f"{clock}, but CORE_CLK_SPEED in CORE/vhdl/globals.vhd says {speed.group(1)} Hz."
                " It has to be the exact number")
    fastest = re.search(r"but signoff_main_clk_period says ([0-9.]+) ns", gates[0])
    if fastest:
        return (f"{clock}, but signoff_main_clk_period in CORE/signoff_gates.tcl says"
                f" {1e9 / float(fastest.group(1)):,.0f} Hz ({fastest.group(1)} ns)")
    speed = re.search(r"^ *constant +CORE_CLK_SPEED *: *natural *:= *([^;]+?) *;",
                      (box.core / "vhdl" / "globals.vhd").read_text(), re.M | re.I)
    if speed and "is not a plain number" not in gates[0]:
        return f"{clock}, but CORE_CLK_SPEED in CORE/vhdl/globals.vhd says {speed.group(1)} Hz"
    return gates[0]


def case_core_clock_problem(name, box):
    """The message names both numbers and the two files that they come from."""
    speed = r"^( *constant +CORE_CLK_SPEED *: *natural *:= *)[^;]+;"
    period = r"^set signoff_main_clk_period .*"
    box.change("signoff_gates.tcl", period, 'set signoff_main_clk_period ""')
    box.change("vhdl/globals.vhd", speed, r"\g<1>32_000_000;")
    off = ("CORE/vhdl/clk.vhd makes a main_clk of %s Hz (%.3f ns), but CORE_CLK_SPEED in CORE/vhdl/globals.vhd says"
           " 32_000_000 Hz. It has to be the exact number")
    for what, made, text in (
            ("they agree", 1000 / 32, None),
            ("they agree, and the clock has a fraction of a Hertz", 1e9 / 32000000.9, None),
            ("0.09 percent too fast", 1e9 / 32028800, off % ("32,028,800", 1e9 / 32028800)),
            ("two Hertz too slow", 1e9 / 31999998, off % ("31,999,998", 31.25)),
            ("they differ", 1000 / 54, "CORE/vhdl/clk.vhd makes a main_clk of 54,000,000 Hz (18.519 ns),"
             " but CORE_CLK_SPEED in CORE/vhdl/globals.vhd says 32_000_000 Hz")):
        found = core_clock_problem(box, made)
        check(name, what, found == text, str(found))
    box.change("vhdl/globals.vhd", speed, r"\g<1>CORE_CLK_SPEED_PAL;")
    found = core_clock_problem(box, 1000 / 32)
    check(name, "CORE_CLK_SPEED is not a number", found is not None
          and "CORE_CLK_SPEED of globals.vhd is not a plain number" in found, str(found))
    box.change("signoff_gates.tcl", period, "set signoff_main_clk_period 25.000")
    found = core_clock_problem(box, 1000 / 32)
    check(name, "a core with several clocks", found ==
          "CORE/vhdl/clk.vhd makes a main_clk of 32,000,000 Hz (31.250 ns), but signoff_main_clk_period"
          " in CORE/signoff_gates.tcl says 40,000,000 Hz (25.000 ns)", str(found))


def case_several_clocks(name, box):
    """Vivado times a core with several clocks at the fastest one, and CORE_CLK_SPEED is the original one."""
    xdc, vhdl, top, text = [(CORE / path).read_text() for path in (
        "CORE.xdc", "vhdl/clk.vhd", "vhdl/mega65.vhd", "vhdl/globals.vhd")]
    speeds = dict(re.findall(r"^ *constant +(CORE_CLK_SPEED\w*) *: *natural *:= *(\w+) *;", text, re.M | re.I))
    speed = speeds["CORE_CLK_SPEED"]                                       # a number, or the name of another constant
    problems = clock_problems(xdc, vhdl, top, int(speeds.get(speed, speed).replace("_", "")))
    check(name, "; ".join(problems), not problems)

    # An example that does not depend on the core: 27 MHz, and a faster clock with 27.064 MHz
    generator = ("%s : MMCME2_ADV generic map (CLKIN1_PERIOD => 10.0, DIVCLK_DIVIDE => 1, CLKFBOUT_MULT_F => %s,"
                 " CLKOUT0_DIVIDE_F => %s) port map (CLKOUT0 => %s, LOCKED => open);\n")
    vhdl = (generator % ("i_original", "6.750", "25.000", "a") + generator % ("i_fast", "7.375", "27.250", "b") +
            "i_mux : BUFGMUX_CTRL port map (I0 => a, I1 => b, S => core_speed_i(0), O => c);\n"
            "i_out : BUFG port map (I => c, O => main_clk_o);\n")
    top = "clk_gen : entity work.clk port map (\n   core_speed_i => hr_core_speed,\n   main_clk_o => main_clk);\n"
    xdc = ("set_case_analysis %s [get_pins CORE/hr_core_speed_reg[0]/Q]\n"
           "create_generated_clock -name main_clk [get_pins CORE/clk_gen/%s/CLKOUT0]\n")
    wrong_clock = "set_case_analysis in CORE.xdc selects %s, but main_clk is %s"
    for what, constraints, hertz, found in (
            ("timed at the faster clock", xdc % (1, "i_fast"), 27000000, []),
            ("the wrong value", xdc % (0, "i_fast"), 27000000, [wrong_clock % ("i_original/CLKOUT0", "i_fast/CLKOUT0")]),
            ("no set_case_analysis", xdc[xdc.index("\n") + 1:] % "i_fast", 27000000,
             [wrong_clock % ("no clock", "i_fast/CLKOUT0")]),
            ("timed at the slower clock", xdc % (0, "i_original"), 27000000,
             ["main_clk in CORE.xdc is i_original/CLKOUT0, but i_fast/CLKOUT0 is faster"]),
            ("a wrong CORE_CLK_SPEED", xdc % (1, "i_fast"), 27000100,
             ["the original clock i_original/CLKOUT0 has 27000000 Hz, but CORE_CLK_SPEED in globals.vhd says 27000100"])):
        result = clock_problems(constraints, vhdl, top, hertz)
        check(name, f"{what}: {found or 'fine'}", result == found, str(result))

    # A clk.vhd that the test cannot follow, with a mistake behind it. One clock without a multiplexer is fine.
    for what, old, new, lost in (
            ("a signal in front of the port", "O => main_clk_o);", "O => d);\nmain_clk_o <= d;", "main_clk_o"),
            ("a signal in front of the multiplexer", "I1 => b,", "I1 => d,", "d"),
            ("a multiplexer with another input", "S => core_speed_i(0),", "S1 => core_speed_i(0),", "c")):
        result = clock_problems(xdc % (0, "i_fast"), vhdl.replace(old, new), top, 27000000)
        check(name, f"{what}: a problem that names {lost}", old in vhdl and len(result) == 1
              and f"cannot follow {lost}:" in result[0] and "set_case_analysis" in result[0], str(result))
    result = clock_problems(xdc % (0, "i_original"), generator % ("i_original", "6.750", "25.000", "main_clk_o"), top, 27000000)
    check(name, "one clock: nothing to check", result == [], str(result))

    # Somebody has changed the first clock and has forgotten the second one, which is 54.128 MHz now
    timed = xdc % (1, "i_fast")
    result = clock_problems(timed, vhdl.replace("27.250", "13.625"), top, 27000000)
    check(name, "two clocks that do not belong together: both frequencies, and what to change", len(result) == 1
          and all(text in result[0] for text in ("i_original/CLKOUT0", "27,000,000 Hz", "i_fast/CLKOUT0", "54,128,440 Hz",
                                                 "CORE/vhdl/clk.vhd")), str(result))
    for divider, percent, good in (("27.500", -0.67, True), ("27.000", 1.17, False), ("27.625", -1.12, False)):
        result = clock_problems(timed if percent > 0 else xdc % (0, "i_original"), vhdl.replace("27.250", divider), top, 27000000)
        check(name, f"the second clock {percent} percent away: {'fine' if good else 'too far'}", (result == []) == good, str(result))


def case_gate_bus_skew(name, box):
    def build(report):
        box.run("build_bitstream.tcl", "R6", scenario=bus_skews(report))

    for slacks, bad, line in (
            ((), 0, "no constraints in this design, nothing was checked"),
            ((8.7, 9.1), 0, "2 constraints, 0 violated, 0 without paths"),
            ((8.7, None), 0, "2 constraints, 0 violated, 1 without paths"),
            ((8.7, -0.2, 9.1), 1, "3 constraints, 1 violated, 0 without paths"),
            ((-1, -2), 2, "2 constraints, 2 violated, 0 without paths"),
            ((-2, -1), 2, "2 constraints, 2 violated, 0 without paths")):
        build(bus_skew_report(*slacks))
        # Another placement can repair a violation, so this is a miss of the timing: status 2
        check(name, f"slacks {slacks}: {bad} problems",
              len(box.gates) == bad and box.status == (2 if bad else 0), box.out)
        if bad:
            worst = min(slack for slack in slacks if slack is not None)
            expect(name, box, f"slacks {slacks}: the result names the worst one", 2,
                   f"RESULT R6 TIMING-FAILED WNS=0.312 WHS=0.036 BUS-SKEW={worst:.3f}")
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
    box.run("build_bitstream.tcl", "R6", scenario="unset clocks(hr_clk)\n" + bus_skews(bus_skew_report(-0.2)))
    expect(name, box, "a violation next to a lost clock is not repaired by another placement", 3, GATED)
    check(name, "both have a GATE line", len(box.gates) == 2, box.out)


def case_gate_pulse_width(name, box):
    """A clock can be too fast for a part of the FPGA, for example for a block RAM. This is neither
    in WNS nor in WHS, and no other placement repairs it."""
    def build(change):
        box.run("build_bitstream.tcl", "R6", scenario=f"set timing_summary [{change}]")

    def slack(text):
        return "string map {{      0.264} {%11s}} $timing_summary" % text

    for text, good in (("0.264", True), ("0.000", True), ("NA", True), ("-0.345", False), ("-12.500", False)):
        build(slack(text))
        if good:
            check(name, f"a pulse width slack of {text} is fine", box.status == 0 and not box.gates, box.out)
        else:
            expect(name, box, f"a pulse width slack of {text}", 3, GATED)
            check(name, f"{text}: one GATE line with the number", len(box.gates) == 1
                  and box.gates[0].startswith("pulse width") and text in box.gates[0], box.out)
    met = "All user specified timing constraints are met."
    for what, change in (("an empty report", "format %s {}"),
                         ("another text", "format %s {ERROR: no routed design}"),
                         ("a table without this column", "string map {WPWS(ns) Other(ns)} $timing_summary"),
                         ("a row that is too short", "string map {{    0.264   } {}} $timing_summary"),
                         ("a word in the place of the number", slack("bad")),
                         ("a table without a row", "string range $timing_summary 0 [string last -- $timing_summary]")):
        build(f"string map {{{{{met}}} {{}}}} [{change}]")
        expect(name, box, f"{what} is a problem, too", 3, GATED)
        check(name, f"{what}: one GATE line that names the setting", len(box.gates) == 1
              and box.gates[0].startswith("pulse width: cannot read")
              and "signoff_check_pulse_width" in box.gates[0], box.out)
        if "table" in what or "row" in what:
            build(f"format %s\\n%s\\n [{change}] {{{met}}}")
            check(name, f"{what}, but Vivado says that all is met", box.status == 0 and not box.gates, box.out)
    box.run("build_bitstream.tcl", "R6", scenario="""
        proc report_timing_summary {args} { error "no routed design" }""")
    expect(name, box, "no report is a problem, too", 3, GATED)

    # Setup and hold are met here, so this sentence is about the pulse width
    box.run("build_bitstream.tcl", "R6", scenario='set timing_summary "Timing constraints are not met."')
    expect(name, box, "a report with nothing but 'not met'", 3, GATED)
    check(name, "'not met': the GATE line does not send the user to the setting", len(box.gates) == 1
          and "too fast" in box.gates[0] and "signoff_check_pulse_width" not in box.gates[0], box.out)

    # A Vivado whose report the gate cannot read
    box.change("signoff_gates.tcl", r"^set signoff_check_pulse_width 1$", "set signoff_check_pulse_width 0")
    build("format %s {another text}")
    check(name, "the gate can be switched off", box.status == 0 and not box.gates
          and not any(c.startswith("report_timing_summary") for c in box.calls), box.out)
    check(name, "switched off: one line says so",
          sum(line.startswith("PULSE-WIDTH: nothing was checked") for line in box.lines) == 1, box.out)
    box.change("signoff_gates.tcl", r"^set signoff_check_pulse_width 0$", "set signoff_check_pulse_width 1")


RUN = "CORE-R3.runs/impl_1"
FIRST_BIT = "bitstream of the failed first pass\n"
STEPS = ("open_checkpoint", "place_design", "phys_opt_design", "route_design",
         "close_design")


def reroll(box, wns, whs, slacks="", scenario="", jobs="4", missing="", skew=None):
    """Re-roll R3 after a first pass with these slacks."""
    folder = box.core / RUN
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    for name in ("opt", "physopt", "postroute_physopt"):
        if name != missing:
            (folder / f"mega65_r3_{name}.dcp").touch()
    (folder / "mega65_r3.bit").write_text(FIRST_BIT)
    if slacks:
        scenario = f"set slacks {{{slacks}}}\n" + scenario
    box.run("reroll_bitstream.tcl", "R3", jobs, wns, whs, *([skew] * (skew is not None)), scenario=scenario)
    box.bit = (folder / "mega65_r3.bit").read_text()
    # What each attempt does, as one line without its checkpoint names. The
    # first two checkpoints are opened for the gates only.
    steps = [c.replace(RUN + "/mega65_r3_", "").replace("-directive ", "")
             for c in box.calls if c.split()[0] in STEPS]
    box.attempts = " ".join(steps).split("open_checkpoint ")[3:]
    box.attempts = [a.replace(" close_design", "").strip() for a in box.attempts]
    box.log = [line for line in box.lines if re.match(r"REROLL R3 \d+/\d+ ", line)]


def case_reroll_hold(name, box):
    """A hold miss gets new placements, the first good one wins."""
    reroll(box, "0.345", "-0.055", "{0.301 -0.012} {0.312 0.036}")
    what = "place_design ExtraTimingOpt, route_design Explore"
    expect(name, box, "the second attempt wins", 0,
           f"RESULT R3 OK after re-roll 2/15 ({what}) WNS=0.312 WHS=0.036"
           f" bit={RUN}/mega65_r3.bit")
    check(name, "both attempts start before the placement", box.attempts == [
        "opt.dcp place_design ExtraPostPlacementOpt phys_opt_design Explore"
        " route_design Explore phys_opt_design Explore",
        "opt.dcp place_design ExtraTimingOpt phys_opt_design Explore"
        " route_design Explore phys_opt_design Explore"], "\n".join(box.attempts))
    check(name, "one line per attempt", len(box.log) == 2
          and ": fail WNS=0.301 WHS=-0.012 (" in box.log[0]
          and ": PASS WNS=0.312 WHS=0.036 (" in box.log[1], box.out)
    check(name, "the winner replaces the bitstream",
          box.bit == "written by write_bitstream\n", box.bit)
    files = {p.name for p in (box.core / RUN).iterdir()}
    check(name, "the files of the winner", {
        "mega65_r3.mmi", "mega65_r3_reroll.txt", "mega65_r3_reroll.dcp",
        "mega65_r3_reroll_timing.rpt", "mega65_r3_reroll_bus_skew.rpt"} <= files
        and "mega65_r3_reroll.bit" not in files, str(sorted(files)))
    text = (box.core / RUN / "mega65_r3_reroll.txt").read_text()
    check(name, "the text file names the first pass and the winner",
          "WNS=0.345 WHS=-0.055" in text and f"attempt 2 of 15: {what}" in text, text)


def case_reroll_setup(name, box):
    """A setup miss keeps the placement first."""
    reroll(box, "-0.120", "0.031", "{-0.050 0.031} {-0.020 0.030} {0.010 0.030}")
    expect(name, box, "wins with a harder phys_opt_design", 0,
           "RESULT R3 OK after re-roll 2/16 (placement kept, route_design"
           " NoTimingRelaxation, phys_opt_design AggressiveExplore)"
           f" WNS=0.010 WHS=0.030 bit={RUN}/mega65_r3.bit")
    check(name, "the steps", box.attempts == [
        "postroute_physopt.dcp phys_opt_design AggressiveExplore",
        "physopt.dcp route_design NoTimingRelaxation phys_opt_design Explore"
        " phys_opt_design AggressiveExplore"], "\n".join(box.attempts))


def case_reroll_nothing_works(name, box):
    for wns, whs, total in (("0.345", "-0.055", 15), ("-0.120", "0.031", 16)):
        reroll(box, wns, whs, "{0.300 -0.010}")
        expect(name, box, f"all {total} attempts miss", 2,
               f"RESULT R3 REROLL-FAILED none of {total} attempts met timing"
               f" (first pass WNS={wns} WHS={whs})")
        check(name, f"{total} different attempts", len(box.log) == total
              and len(set(box.attempts)) == total, "\n".join(box.attempts))
        check(name, "none repeats the first pass", not any(
            "place_design Explore" in a or a.startswith("physopt.dcp route_design Explore")
            for a in box.attempts), "\n".join(box.attempts))
        check(name, "the bitstream stays", box.bit == FIRST_BIT, box.bit)


def case_reroll_other_strategy(name, box):
    """A project with the Vivado defaults: Explore comes first, Default never."""
    reroll(box, "0.345", "-0.055", "{0.300 -0.010}", scenario="""
        set prop(run:impl_1,STEPS.PLACE_DESIGN.ARGS.DIRECTIVE) Default
        set prop(run:impl_1,STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE) Default""")
    check(name, "Explore is the first placement",
          "place_design Explore" in box.attempts[0], "\n".join(box.attempts))
    check(name, "Default is left out", len(box.attempts) == 16
          and not any("place_design Default" in a for a in box.attempts),
          "\n".join(box.attempts))


def case_reroll_errors(name, box):
    """An error of Vivado costs one attempt and nothing else."""
    reroll(box, "0.345", "-0.055", scenario="""
        proc place_design {args} {
            note place_design {*}$args
            if {[lsearch $args ExtraPostPlacementOpt] >= 0} { error "no license" }
        }""")
    check(name, "place_design fails once: the next attempt wins",
          box.status == 0 and "ERROR" in box.log[0] and "PASS" in box.log[1], box.out)
    reroll(box, "0.345", "-0.055", scenario="""
        proc write_bitstream {args} { error "disk full" }""")
    check(name, "no bitstream, no winner", box.status == 2
          and box.results[0].startswith("RESULT R3 REROLL-FAILED")
          and box.bit == FIRST_BIT, box.out)
    for checkpoint in ("opt", "physopt", "postroute_physopt"):
        reroll(box, "0.345", "-0.055", missing=checkpoint)
        expect(name, box, f"{checkpoint} is missing", 2,
               f"RESULT R3 REROLL-FAILED {RUN}/mega65_r3_{checkpoint}.dcp not found")


def case_reroll_gates(name, box):
    reroll(box, "0.345", "-0.055", scenario="unset clocks(hr_clk)")
    expect(name, box, "a lost constraint stops it at once", 3,
           "RESULT R3 SIGNOFF-FAILED before the first re-roll attempt"
           " (first pass WNS=0.345 WHS=-0.055)")
    check(name, "without an attempt",
          box.attempts == [] and len(box.gates) == 1, box.out)
    too_fast = "set timing_summary [string map {{  0.264} { -0.264}} $timing_summary]"
    for wns, whs in (("0.345", "-0.055"), ("-0.100", "0.036")):
        reroll(box, wns, whs, scenario=too_fast)
        expect(name, box, f"WNS {wns}: a clock that is too fast stops it at once", 3,
               f"RESULT R3 SIGNOFF-FAILED before the first re-roll attempt (first pass WNS={wns} WHS={whs})")
        check(name, "without an attempt, and with the slack", box.attempts == [] and len(box.gates) == 1
              and "-0.264" in box.gates[0] and not any(c.startswith("place_design") for c in box.calls), box.out)
    reroll(box, "0.345", "-0.055", scenario="set timing_summary {another text}")
    check(name, "a timing summary that nobody can read stops it as well", box.status == 3 and box.attempts == []
          and len(box.gates) == 1 and "signoff_check_pulse_width" in box.gates[0], box.out)

    # The first pass has missed its timing, so "not met" says nothing about the pulse width there
    reroll(box, "0.345", "-0.055", scenario="""
        set timing_summary "Timing constraints are not met."
        proc place_design {args} { set ::timing_summary "All user specified timing constraints are met." }""")
    check(name, "a timing summary without its table does not stop it", box.status == 0 and not box.gates, box.out)

    late = "proc place_design {args} { global timing_summary; %s }" % too_fast
    for what, scenario in (("a report that nobody can read", bus_skews("another text")),
                           ("a clock that is too fast", late)):
        reroll(box, "0.345", "-0.055", scenario=scenario)
        check(name, f"a winner with {what} is no winner", box.status == 3
              and box.results[0].startswith("RESULT R3 SIGNOFF-FAILED on the design of attempt 1/15")
              and box.bit == FIRST_BIT, box.out)


def case_reroll_bus_skew(name, box):
    """The bits of a word can arrive too far apart in one placement and not in the next one."""
    bad, good = bus_skew_report(8.7, -0.212), bus_skew_report(8.7, 0.3)
    reroll(box, "0.345", "-0.055", scenario=bus_skews(bad, good))
    check(name, "a violated bus skew costs one attempt, the next one wins", box.status == 0 and len(box.log) == 2
          and ": fail WNS=0.312 WHS=0.036 BUS-SKEW=-0.212 (" in box.log[0] and ": PASS WNS=0.312 WHS=0.036 (" in box.log[1], box.out)
    check(name, "a line names the constraint and the attempt", len(box.gates) == 1
          and box.gates[0].startswith("attempt 1/15: bus skew constraint 2 is violated"), box.out)
    check(name, "the winner replaces the bitstream", box.bit == "written by write_bitstream\n", box.bit)

    # The first pass has met setup and hold and has only missed a bus skew
    reroll(box, "0.312", "0.036", skew="-0.212", scenario=bus_skews(good))
    check(name, "a first pass with a violated bus skew gets a new placement first",
          box.status == 0 and box.attempts[0].startswith("opt.dcp place_design"), box.out)
    text = (box.core / RUN / "mega65_r3_reroll.txt").read_text()
    check(name, "the text file names what the first pass missed", "WNS=0.312 WHS=0.036 BUS-SKEW=-0.212." in text, text)
    reroll(box, "0.312", "0.036", skew="-0.212", scenario=bus_skews(bad))
    expect(name, box, "no attempt repairs it", 2, "RESULT R3 REROLL-FAILED none of 15 attempts met timing"
           " (first pass WNS=0.312 WHS=0.036 BUS-SKEW=-0.212)")
    check(name, "all attempts were made, and the bitstream stays", len(box.log) == 15 and box.bit == FIRST_BIT, box.out)


def case_reroll_threads(name, box):
    for jobs, threads in (("4", "4"), ("16", "8")):
        reroll(box, "0.345", "-0.055", jobs=jobs)
        check(name, f"{jobs} jobs: {threads} threads",
              f"set_param general.maxThreads {threads}" in box.calls, "\n".join(box.calls))


def case_projects_write_the_checkpoints(name, box):
    """The re-roll needs the checkpoint of the physical optimization after routing."""
    for board in BOARDS:
        root = ElementTree.parse(str(CORE / f"CORE-{board}.xpr")).getroot()
        run = [r for r in root.iter("Run") if r.get("Id") == "impl_1"][0]
        steps = [s.get("EnableStepBool") for s in run.iter("Step")
                 if s.get("Id") == "post_route_phys_opt_design"]
        strategy = run.find("Strategy/StratHandle").get("Name")
        check(name, f"the strategy {strategy} of CORE-{board}.xpr does it", steps == ["1"])


def case_build_assertions(name, box):
    """Vivado evaluates the assertions of the VHDL only with the option -assert."""
    prop = "STEPS.SYNTH_DESIGN.ARGS.ASSERT"
    line = "ASSERT R3: the option -assert of synth_design was off in CORE-R3.xpr, so it is switched on"
    for value in ("0", "false", ""):
        box.run("build_bitstream.tcl", "R3", scenario=f'set prop(run:synth_1,{prop}) "{value}"')
        calls = [c for c in box.calls if c.startswith(("open_project", "set_property", "launch_runs"))]
        check(name, f"off ('{value}'): switched on between the project and the synthesis",
              calls[:3] == ["open_project CORE-R3.xpr", f"set_property {prop} true run:synth_1",
                            "launch_runs synth_1 -jobs 4"] and box.status == 0, "\n".join(box.calls))
        check(name, f"off ('{value}'): one line about it", box.lines.count(line) == 1, box.out)
    # A changed property goes into the project file at once, also without a change.
    for value in ("1", "true"):
        box.run("build_bitstream.tcl", "R3", scenario=f'set prop(run:synth_1,{prop}) "{value}"')
        check(name, f"on ('{value}'): the project is not written", box.status == 0
              and not any(c.startswith("set_property") for c in box.calls)
              and "ASSERT" not in box.out, box.out)


def case_before_the_synthesis(name, box):
    """synth_pre.tcl builds the firmware and hides warnings that are harmless."""
    run = box.core / "CORE" / "CORE-R6.runs" / "synth_1"
    firmware = box.core / "CORE" / "m2m-rom"
    run.mkdir(parents=True)
    firmware.mkdir()
    shutil.copy(CORE / "m2m-rom" / "synth_pre.tcl", firmware)
    (run / "hook.tcl").write_text("source ../../m2m-rom/synth_pre.tcl\nputs \"ends in [pwd]\"\n")
    (run / "scenario.tcl").touch()

    def start(status):
        (firmware / "make_rom.sh").write_text(f"#!/usr/bin/env bash\necho firmware in $PWD\nexit {status}\n")
        (firmware / "make_rom.sh").chmod(0o755)
        p = subprocess.run(["tclsh", str(HERE / "vivado_stub.tcl"), "scenario.tcl", "hook.tcl"],
                           cwd=str(run), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, universal_newlines=True, timeout=60)
        return p.returncode, p.stdout

    status, out = start(1)
    check(name, "a firmware that fails stops the synthesis", status != 0
          and f"firmware in {firmware.resolve()}" in out and "ends in" not in out, out)
    status, out = start(0)
    check(name, "it ends in the folder where it started", status == 0
          and f"firmware in {firmware.resolve()}" in out and f"ends in {run.resolve()}" in out, out)
    rules = [c for c in (run / "calls.txt").read_text().splitlines() if c.startswith("set_msg_config")]
    check(name, "there are rules, each with an id, a string and -suppress", len(rules) > 0 and all(
        re.fullmatch(r"set_msg_config -id [A-Z]\w+ \d+-\d+ -string \{?[\w./]{4,}\}? -suppress", r)
        for r in rules), "\n".join(rules))
    check(name, "each rule is there once", len(set(rules)) == len(rules), "\n".join(rules))


def case_projects_evaluate_assertions(name, box):
    for board in BOARDS:
        root = ElementTree.parse(str(CORE / f"CORE-{board}.xpr")).getroot()
        run = [r for r in root.iter("Run") if r.get("Id") == "synth_1"][0]
        step = [s for s in run.iter("Step") if s.get("Id") == "synth_design"][0]
        check(name, f"CORE-{board}.xpr has the option Assert in the step synth_design",
              [o.text for o in step.findall("Option") if o.get("Id") == "Assert"] == ["1"])


# Files with an assertion over signals that cannot be hidden, for example because they
# belong to a submodule. Look at each of them before you add its path here: the
# synthesis must not stop at it.
REVIEWED_ASSERTIONS = ()


def assertions_over_signals(text):
    """The lines of a VHDL file with an assertion that depends on the running design. The
    synthesis can only evaluate a constant one. A "report" counts if it is in a process
    and not only a note: then a signal decides whether the design gets there. A signal that
    reaches the assertion as the parameter of a function or as an alias is not found."""
    text = text.lower()
    text = re.sub(r"--\s*(?:synthesis|synopsys|pragma)\s+translate_off.*?--\s*\w+\s+translate_on",
                  lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)
    text = re.sub(r"--[^\n]*", "", text)
    text = re.sub(r'"[^"\n]*"', '""', text)
    lists = re.findall(r"\bsignal\s+([\w\s,]+?):", text)
    lists += re.findall(r"\b(\w+(?:\s*,\s*\w+)*)\s*:\s*(?:in|out|inout|buffer)\b", text)
    for start in re.finditer(r"\bport\s*\(", text):              # a port without a mode is an input
        depth, end = 1, start.end()
        while depth and end < len(text):
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        lists += re.findall(r"\b(\w+(?:\s*,\s*\w+)*)\s*:", text[start.end():end])
    signals = {n.strip() for names in lists for n in names.split(",")}
    processes = [(m.start(), m.end()) for m in
                 re.finditer(r"\bprocess\b(?:(?!\bend\s+process\b).)*\bend\s+process\b", text, re.S)]
    result = []
    for statement in re.finditer(r"\b(assert|report)\b([^;]*);", text):
        inside = [text[a:b] for a, b in processes if a <= statement.start() < b]
        condition = re.split(r"\b(?:report|severity)\b", statement.group(2))[0]
        if statement.group(1) == "report":
            bad = inside and re.search(r"\bseverity\s+(?:error|failure)\b", statement.group(2))
        else:
            # The length of a signal is constant, and so are its other bounds.
            condition = re.sub(r"\w+'(?:length|range|high|low|left|right)\b", "", condition)
            names = set(re.findall(r"(?<![.'\w])[a-z]\w*", condition))
            for process in inside:
                signals |= {n.strip() for found in re.findall(r"\bvariable\s+([\w\s,]+?):", process)
                            for n in found.split(",")}
            bad = names & signals or inside and names == {"false"}
        if bad:
            result.append(text.count("\n", 0, statement.start()) + 1)
    return result


def case_assertions_over_signals(name, box):
    """A check for the simulator must not stop a build, so it is hidden from the synthesis."""
    sources = set()
    for board in BOARDS:
        for item in ElementTree.parse(str(CORE / f"CORE-{board}.xpr")).getroot().iter("File"):
            path = (CORE / item.get("Path").replace("$PPRDIR/", "")).resolve()
            if path.suffix.lower() in (".vhd", ".vhdl"):
                sources.add(path)
    check(name, "the projects have VHDL files", len(sources) > 50, str(len(sources)))
    # Files that are in no project of the template: a core can add them at any time, for example a cache
    vhdl = (ROOT / "M2M" / "vhdl").resolve()
    sources |= {path for path in vhdl.rglob("*.vhd*") if "tests" not in path.relative_to(vhdl).parts}
    for path in sorted(sources):
        short = path.relative_to(ROOT.resolve()).as_posix()
        if short not in REVIEWED_ASSERTIONS:
            lines = assertions_over_signals(path.read_text(encoding="latin-1"))
            check(name, f"{short}: hide the assertion over signals in line"
                  f" {', '.join(map(str, lines))} with \"-- synthesis translate_off\"", not lines)

    # The check itself finds the hidden ones of the template, and no constant one
    memory = ROOT / "M2M" / "vhdl" / "memory"
    for path, number in ((memory / "avm_arbit.vhd", 2), (memory / "avm_decrease.vhd", 1),
                         (ROOT / "M2M" / "vhdl" / "controllers" / "SDRAM" / "sdram.vhd", 1)):
        text = path.read_text(encoding="latin-1")
        shown = assertions_over_signals(re.sub(r"-- synthesis translate_o\w+", "", text))
        check(name, f"{path.name} has {number} of them", len(shown) == number, str(shown))
    process = "architecture a of e is signal s : bit; begin process (s) variable v : bit; begin\n%s\nend process;"
    for line, bad in (("assert s = '1';", True), ("assert v = '1' severity note;", True),
                      ("assert false report s;", True), ("report x severity failure;", True),
                      ('report "Init completed";', False), ("assert s'length = 1;", False),
                      ("assert C_SIZE > 0 report \"s = v;\" severity failure;", False),
                      ("assert record.s > 0;", False),
                      ("-- synthesis translate_off\nassert s = '1';\n-- synthesis translate_on", False)):
        check(name, f"{line!r}: {'over signals' if bad else 'fine'}",
              bool(assertions_over_signals(process % line)) == bad)
    entity = "entity e is generic (G_X : natural);\nport (%s : bit_vector(0 to 1); q_o : out bit);\nend;\n"
    for port in ("r_i", "r_i, s_i", "r_i : in bit; t_i"):
        check(name, f"the port {port!r}, with and without a mode", assertions_over_signals(
            entity % port + "architecture a of e is begin\nassert G_X > 0;\nassert r_i = \"00\";\nend;") == [6])


def main():
    if not shutil.which("tclsh"):
        print("RESULT: FAIL tclsh is not installed")
        return 1
    with tempfile.TemporaryDirectory(prefix="build_tcl_test.") as tmp:
        try:
            problem = core_clock_problem(Sandbox(tmp))
        except Exception as e:                      # a line that main_clk_period does not find
            problem = f"cannot read the clock from CORE.xdc and clk.vhd ({type(e).__name__}: {e})"
    if problem:
        print(f"RESULT: FAIL {problem}")
        return 1
    cases = [(n[5:], f) for n, f in globals().items() if n.startswith("case_")]
    for name, function in cases:
        print(name)
        with tempfile.TemporaryDirectory(prefix="build_tcl_test.") as tmp:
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
