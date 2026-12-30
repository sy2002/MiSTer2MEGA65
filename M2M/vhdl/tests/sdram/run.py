#!/usr/bin/env python3
"""Benches for the frame buffer of the HDMI scaler in the SDRAM (boards R4, R5 and R6).

    run.py quick             the controller, the scaler with a small picture, the wiring of all boards
    run.py wiring            only the wiring
    run.py full              the scaler with the picture of the demo core in seven HDMI modes, and
                             with one that has twice as many lines per second
    run.py mutants           broken versions of the sources, and the benches have to find each of them
    run.py [...] --keep      keep the build folder

README.md describes the benches. Needs nvc ($NVC or nvc on the path). The last line is
"RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "M2M", "tools"))
sys.dont_write_bytecode = True
import cut_entity  # noqa: E402
import vhdl_reader  # noqa: E402

VHDL = "M2M/vhdl/"
SDRAM = VHDL + "controllers/SDRAM/sdram.vhd"
FRAMEWORK = VHDL + "framework.vhd"
TOP = VHDL + "top_mega65-{0}.vhd"
BOARDS = ("r3", "r4", "r5", "r6")

# The time between the last write data and PRECHARGE: t_DPL in the data sheet of the chip (Rev. B1,
# page 17) for the speed grade of the MEGA65.
DPL_NS = 12

# The chip wants a refresh every 781 clocks on average. A running burst delays it, see README.md.
MAX_REFRESH_CLOCKS = 830

# Two expressions of the scaler are negative for a moment after the start, as long as it has not seen
# a picture. The hardware wraps, a simulator stops. They get the wrap in writing.
ASCAL_WRAP = [
    ("          o_pshift<=o_off(0) -1;", "          o_pshift<=(o_off(0) + 15) MOD 16;"),
    ("            o_ihsizem<=o_ihsize + o_off(0) - 2;",
     "            o_ihsizem<=(o_ihsize + o_off(0) + 4094) MOD 4096;")]


# The run "full": the number of the HDMI mode in tb_sdram_scaler.vhd, its name, the source, and how many
# wrong pixels a picture may have. The demo core has to get along without any. A source with 31 kHz is
# too fast for 720p with 60 Hz, see README.md: there the end of some lines comes too late.
DEMO, FAST = "720 x 288 pixels with 15 kHz", "720 x 576 pixels with 31 kHz"
FULL_MODES = [(2, "720p with 60 Hz", DEMO, 0), (5, "720p with 59.94 Hz", DEMO, 0), (1, "720p with 50 Hz", DEMO, 0),
              (3, "576p with 50 Hz", DEMO, 0), (7, "576p with 50 Hz for 5:4", DEMO, 0),
              (6, "480p with 59.94 Hz", DEMO, 0), (4, "800 x 600 with 60 Hz", DEMO, 0),
              (2, "720p with 60 Hz", FAST, 10000)]


class Failed(Exception):
    pass


def read(path):
    with open(path, encoding="latin-1") as f:
        return f.read()


class Bench:
    """A build folder with a library, and the sources of the repository with changes."""

    def __init__(self, folder, changes=()):
        self.folder = folder
        self.changes = {}               # path in the repository: [(old, new)]
        for path, old, new in changes:
            self.changes.setdefault(path, []).append((old, new))
        os.makedirs(folder)
        self.nvc("--work=unisim", "-a", os.path.join(HERE, "../stubs/unisim_vcomponents.vhd"),
                 os.path.join(HERE, "oddr.vhd"))
        self.nvc("--work=xpm", "-a", os.path.join(HERE, "../stubs/xpm_vcomponents.vhd"))

    def nvc(self, *arguments, check=True):
        command = [os.environ.get("NVC", "nvc"), "-H", "512m", "--std=2008", "-L", "."] + list(arguments)
        result = subprocess.run(command, cwd=self.folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                universal_newlines=True, errors="replace")
        if check and result.returncode != 0:
            print("\n".join(result.stdout.splitlines()[:20]))
            raise Failed("nvc: " + " ".join(os.path.basename(a) for a in arguments[:4]))
        return result.stdout

    def write(self, name, text):
        path = os.path.join(self.folder, name)
        with open(path, "w", encoding="latin-1") as f:
            f.write(text)
        return path

    def source(self, path):
        """The path of a source, with its changes if there are any."""
        changes = self.changes.get(path)
        if path.endswith("/ascal.vhd"):
            changes = ASCAL_WRAP + (changes or [])
        if not changes:
            return os.path.join(REPO, path)
        text = read(os.path.join(REPO, path))
        for old, new in changes:
            if text.count(old) != 1:
                raise Failed("%s: found %d times, not once: %s" % (path, text.count(old), old.strip()))
            text = text.replace(old, new)
        return self.write(os.path.basename(path), text)

    def analyze(self, *paths):
        for path in paths:
            self.nvc("-a", "--relaxed", path)

    def run(self, unit, stop=None, **generics):
        options = ["-gG_%s=%s" % (name.upper(), str(value).lower()) for name, value in generics.items()]
        self.nvc("-e", *(options + [unit]))
        return self.nvc("-r", "--ieee-warnings=off", *((["--stop-time=" + stop] if stop else []) + [unit]), check=False)

    # ----------------------------------------------------------------------------------------------

    def counters(self, unit, **generics):
        """Run a bench and return its counters."""
        output = self.run(unit, dpl_ns=DPL_NS, **generics)
        match = re.search(r"COUNTERS (.*)", output)
        if not match:
            print("\n".join("      " + line for line in output.splitlines()
                            if re.match(r"\*\* (Error|Failure|Fatal)", line)))
            raise Failed(unit + " did not finish")
        told = set()                    # each message once, with its first time
        for line in output.splitlines():
            note = re.match(r"\*\* Note: (\S+?)\+\d+: (.*)", line)
            if note and "COUNTERS" not in line:
                kind = re.sub(r"\d+", "", note.group(2))
                if kind not in told:
                    print("      %s: %s" % note.groups())
                told.add(kind)
        return {name: int(value) for name, value in (item.split("=") for item in match.group(1).split())}

    def add_controller(self):
        self.analyze(self.source(VHDL + "axi_fifo_small.vhd"), self.source(SDRAM), os.path.join(HERE, "sdram_model.vhd"))

    def add_scaler(self):
        self.analyze(self.source(VHDL + "av_pipeline/ascal.vhd"), self.source(VHDL + "memory/avm_decrease.vhd"),
                     os.path.join(HERE, "tb_sdram_scaler.vhd"))


def judge(what, counters, zero, more=()):
    """Return the problems: counters that have to be 0, and (text, condition)."""
    print("   " + what + ": " + " ".join("%s=%d" % item for item in counters.items()))
    problems = ["%s: %s=%d" % (what, name, counters[name]) for name in zero if counters[name] != 0]
    problems += ["%s: %s" % (what, text) for text, ok in more if not ok]
    return problems


# --------------------------------------------------------------------------------------------------
# The three benches
# --------------------------------------------------------------------------------------------------

def controller(bench, bursts, resets, out_ps=4000, in_ps=2000):
    counters = bench.counters("tb_sdram", bursts=bursts, resets=resets, out_ps=out_ps, in_ps=in_ps)
    return judge("%.1f ns to the chip and back, %d resets" % ((out_ps + in_ps) / 1000, resets), counters,
                 ("violations", "errors", "lost", "extra"),
                 [("the refresh comes too rarely", counters["refresh_clocks"] <= MAX_REFRESH_CLOCKS),
                  ("a burst of 64 words takes too long", counters["write_clocks"] <= 80 and counters["read_clocks"] <= 80)])


def scaler(bench, what, may_be_wrong=0, **generics):
    counters = bench.counters("tb_sdram_scaler", **generics)
    return judge(what, counters, ("violations", "limits", "dark"),
                 [("the refresh comes too rarely", counters["refresh_clocks"] <= MAX_REFRESH_CLOCKS),
                  ("%d wrong pixels per picture" % counters["wrong"], counters["wrong"] <= may_be_wrong),
                  ("too few resets hit a write request", 2 * counters["hits"] >= generics["resets"])])


def top_bench(entity, ports):
    """A bench around a board top: its clock, all other inputs low, and the chip at its pins."""
    lines = ["library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;",
             "entity tb_wiring is end entity tb_wiring;",
             "architecture simulation of tb_wiring is"]
    for port in ports.values():
        vector = "(" in port.type
        start = ("(others => '0')" if vector else "'0'") if port.direction == "in" else None
        lines.append("   signal %s : %s%s;" % (port.name, port.type, " := " + start if start else ""))
    if "sdram_clk_o" in ports:
        lines += ["   signal chip_clk : std_logic;",
                  "   signal violations, writes, reads : natural;"]
    lines += ["begin",
              "   clk_i <= not clk_i after 5 ns;",
              "   top_inst : entity work.%s port map (" % entity,
              ",\n".join("      %s => %s" % (p.name, p.name) for p in ports.values()) + ");"]
    if "sdram_clk_o" in ports:
        # The round trip of the signals is in the clock here, because the data lines have two directions
        lines += ["   chip_clk <= transport sdram_clk_o after 3 ns;",
                  "   chip_inst : entity work.sdram_model",
                  "      generic map (G_T_DPL => %d ns)" % DPL_NS,
                  "      port map (chip_clk, sdram_cke_o, sdram_cs_n_o, sdram_ras_n_o, sdram_cas_n_o, sdram_we_n_o,",
                  "                sdram_ba_o, sdram_a_o, sdram_dqmh_o & sdram_dqml_o, sdram_dq_io,",
                  "                violations, open, writes, reads);",
                  "   process begin",
                  "      wait for 185 us;",
                  "      report \"SDRAM violations=\" & integer'image(violations) & \" writes=\" & integer'image(writes)",
                  "         & \" reads=\" & integer'image(reads);",
                  "      wait;",
                  "   end process;"]
    return "\n".join(lines + ["end architecture simulation;"]) + "\n"


def wiring(bench, boards=BOARDS):
    """The real board tops and the real framework.vhd: who uses which memory?"""
    problems = []
    files = {}                          # entity: file
    packages = {}                       # package: file
    code = {}
    for folder in ("M2M/vhdl", "M2M/QNICE/vhdl", "CORE/vhdl"):
        for path, subfolders, names in os.walk(os.path.join(REPO, folder)):
            subfolders[:] = sorted(s for s in subfolders if s not in ("test", "tests"))
            for name in sorted(names):
                if re.search(r"\.vhdl?$", name):
                    file = os.path.relpath(os.path.join(path, name), REPO)
                    code[file] = cut_entity.blank_comments(read(os.path.join(REPO, file)))
                    # M2M has its own version of two files of QNICE, and it comes first
                    for entity, _, _ in cut_entity.find_entities(code[file]):
                        files.setdefault(entity.lower(), file)
                    for package in re.findall(r"^\s*package\s+(\w+)\s+is\b", code[file], re.I | re.M):
                        packages.setdefault(package.lower(), file)

    def children(file):
        return [i.unit for i in vhdl_reader.instances(code[file]) if i.kind == "entity" and i.library == "work"]

    order = []

    def add_packages(file):
        for name in re.findall(r"\bwork\.(\w+)", code[file]):
            package = packages.get(name.lower())
            if package and package != file and package not in order:
                add_packages(package)
                if package not in order:
                    order.append(package)

    real = [VHDL + "memory/avm_arbit.vhd", VHDL + "memory/avm_arbit_general.vhd"]
    tops = [TOP.format(board) for board in BOARDS]
    empty = []
    for file in [FRAMEWORK] + tops:
        for unit in children(file):
            if unit not in empty and unit not in ("framework", "sdram") and files[unit] not in real:
                empty.append(unit)
    for unit in empty:
        add_packages(files[unit])
    add_packages(FRAMEWORK)

    bench.analyze(*[bench.source(file) for file in order])
    for unit in empty:
        bench.analyze(bench.write("empty_" + unit + ".vhd", cut_entity.cut(read(os.path.join(REPO, files[unit])), unit)))
    bench.analyze(os.path.join(HERE, "wiring.vhd"), *[bench.source(file) for file in real])
    bench.add_controller()
    bench.analyze(bench.source(FRAMEWORK))

    for board in boards:
        file = TOP.format(board)
        entity, start, end = cut_entity.find_entities(code[file])[0]
        ports = vhdl_reader.ports_of(code[file][start:end])
        bench.analyze(bench.source(file), bench.write("tb_wiring.vhd", top_bench(entity, ports)))
        output = bench.run("tb_wiring", stop="190us")
        found = {}
        for line in re.findall(r"(?:USER|HYPERRAM|SDRAM) .*=\d+", output):
            print("      %s: %s" % (board.upper(), line))
            key = " ".join(re.findall(r"^\w+(?: [a-z]+(?= ))?", line))
            found[key] = {name: int(value) for name, value in re.findall(r"(\w+)=(\d+)", line)}

        def check(ok, text):
            if not ok:
                problems.append("wiring of %s: %s" % (board.upper(), text))
        for user in ("scaler", "core", "qnice"):
            result = found.get("USER " + user, {"words": 0, "errors": 0})
            check(result["words"] >= 8 and result["errors"] == 0, "%s does not get its data" % user)
        hyperram = found.get("HYPERRAM", dict(scaler=0, core=0, qnice=0, other=0))
        check(hyperram["core"] > 0 and hyperram["qnice"] > 0, "the core and QNICE have to use the HyperRAM")
        check(hyperram["other"] == 0, "a wrong address")
        if board == "r3":
            check(hyperram["scaler"] > 0, "the scaler has to use the HyperRAM")
            check("SDRAM" not in found, "R3 has no SDRAM")
        else:
            check(hyperram["scaler"] == 0, "the scaler must not use the HyperRAM")
            sdram = found.get("SDRAM", dict(violations=1, writes=0, reads=0))
            check(sdram["violations"] == 0, "the chip sees wrong commands")
            check(sdram["writes"] == 1024 and sdram["reads"] == 512, "the SDRAM does not see the words of the scaler")
    return problems


# --------------------------------------------------------------------------------------------------
# The runs
# --------------------------------------------------------------------------------------------------

def quick(folder):
    problems = []
    print("controller")
    bench = Bench(os.path.join(folder, "controller"))
    bench.add_controller()
    bench.analyze(os.path.join(HERE, "tb_sdram.vhd"))
    problems += controller(bench, 1000, 80)
    # The slowest and the fastest way to the chip and back that sdram.vhd can stand, see README.md
    problems += controller(bench, 100, 0, 2000, 1000)
    problems += controller(bench, 100, 0, 6000, 3500)
    print("scaler")
    bench = Bench(os.path.join(folder, "scaler"))
    bench.add_controller()
    bench.add_scaler()
    problems += scaler(bench, "small picture", resets=16)
    print("wiring")
    problems += wiring(Bench(os.path.join(folder, "wiring")))
    return problems


def full(folder):
    problems = []
    bench = Bench(os.path.join(folder, "scaler"))
    bench.add_controller()
    bench.add_scaler()
    for mode, name, source, may_be_wrong in FULL_MODES:
        problems += scaler(bench, source + " in " + name, may_be_wrong, mode=mode, pictures=1, resets=0,
                           **{"31khz": source == FAST})
        sys.stdout.flush()
    return problems


MUTANTS = [
    # name, bench, file, old, new
    ("power-up time too short", "controller", SDRAM, ":= 102 * G_CLOCK_SPEED_MHZ;", ":= 90 * G_CLOCK_SPEED_MHZ;"),
    ("CAS latency 2 in the chip", "controller", SDRAM, 'sdram_a(6 downto 4) <= "011";', 'sdram_a(6 downto 4) <= "010";'),
    ("ACTIVE to READ and WRITE too short", "controller", SDRAM,
     "C_TIME_RCD : natural                            := 3;", "C_TIME_RCD : natural                            := 1;"),
    ("PRECHARGE too short", "controller", SDRAM,
     "C_TIME_RP : natural                             := 3;", "C_TIME_RP : natural                             := 1;"),
    ("PRECHARGE too soon after a write", "controller", SDRAM,
     "                  avm_write   <= '0';\n                  state       <= WRITE_RECOVERY_ST;\n",
     "                  avm_write   <= '0';\n                  sdram_cs_n  <= '0';\n"
     "                  sdram_ras_n <= C_PRECHARGE_BANK(2);\n                  sdram_cas_n <= C_PRECHARGE_BANK(1);\n"
     "                  sdram_we_n  <= C_PRECHARGE_BANK(0);\n                  sdram_a(10) <= '1';\n"
     "                  timer_cmd   <= C_TIME_RP - 1;\n                  state       <= PRECHARGE_ST;\n"),
    ("refresh too rare", "controller", SDRAM, "* 1000 * 64 / 8192 - 12;", "* 1000 * 64 / 4096 - 12;"),
    ("refresh cut short", "controller", SDRAM, "timer_cmd     <= C_TIME_RC;", "timer_cmd     <= 1;"),
    ("byte mask lost", "controller", SDRAM,
     "               if afs_m_valid then\n                  sdram_dqmh    <= not avm_byteenable(1);",
     "               if afs_m_valid then\n                  sdram_dqmh    <= '0';"),
    ("wrong row bits", "controller", SDRAM, "avm_address_i(22 downto 10);", "avm_address_i(23 downto 11);"),
    ("wrong bank", "controller", SDRAM, "avm_address_i(24 downto 23);", "avm_address_i(23 downto 22);"),
    ("read data sampled a clock too early", "controller", SDRAM,
     "if timer_cmd + 1 <= avm_burstcount then", "if timer_cmd > 0 and timer_cmd <= avm_burstcount then"),
    ("write FIFO too small", "controller", SDRAM, "G_RAM_DEPTH => C_TIME_RCD + 2", "G_RAM_DEPTH => C_TIME_RCD"),
    ("reset does not start the chip again", "controller", SDRAM,
     "            state               <= INIT_POWER_ON_ST;\n", ""),
    ("scaler sends the wrong burst length", "scaler", VHDL + "memory/avm_decrease.vhd",
     "s_avm_burstcount <= s_avm_burstcount_i sll C_ADDR_SHIFT;",
     "s_avm_burstcount <= s_avm_burstcount_i sll (C_ADDR_SHIFT - 1);"),
    ("scaler keeps its request in the reset", "scaler", VHDL + "av_pipeline/ascal.vhd",
     "\n      avl_write_i<='0';\n      avl_write_sync<='0';", "\n      avl_write_sync<='0';"),
    ("byte masks swapped in the framework", "wiring", FRAMEWORK,
     "sdram_dqmh_o        => sdram_dqmh_o,\n            sdram_dqml_o        => sdram_dqml_o,",
     "sdram_dqmh_o        => sdram_dqml_o,\n            sdram_dqml_o        => sdram_dqmh_o,"),
    ("scaler in the HyperRAM on R6", "wiring", FRAMEWORK,
     'sdram_gen : if G_BOARD = "MEGA65_R3" generate', 'sdram_gen : if G_BOARD = "MEGA65_R3" or G_BOARD = "MEGA65_R6" generate'),
    ("answers of the core and QNICE swapped", "wiring", FRAMEWORK,
     "=> hr_qnice_readdata,\n            s_avm_readdatavalid_o(1) => hr_core_readdatavalid_o,\n"
     "            s_avm_readdatavalid_o(0) => hr_qnice_readdatavalid,",
     "=> hr_qnice_readdata,\n            s_avm_readdatavalid_o(1) => hr_qnice_readdatavalid,\n"
     "            s_avm_readdatavalid_o(0) => hr_core_readdatavalid_o,"),
    ("addresses of the core and QNICE swapped", "wiring", FRAMEWORK,
     "=> hr_core_address_i       & hr_qnice_address,", "=> hr_qnice_address        & hr_core_address_i,"),
    ("two command lines swapped on R4", "wiring", TOP.format("r4"),
     "sdram_ras_n_o           => sdram_ras_n_o,\n      sdram_cas_n_o           => sdram_cas_n_o,",
     "sdram_ras_n_o           => sdram_cas_n_o,\n      sdram_cas_n_o           => sdram_ras_n_o,"),
]


def mutants(folder):
    survivors = []
    for number, (name, kind, path, old, new) in enumerate(MUTANTS, 1):
        print("%d. %s" % (number, name))
        bench = Bench(os.path.join(folder, "mutant%d" % number), [(path, old, new)])
        try:
            if kind == "controller":
                bench.add_controller()
                bench.analyze(os.path.join(HERE, "tb_sdram.vhd"))
                problems = controller(bench, 300, 40)
            elif kind == "scaler":
                bench.add_controller()
                bench.add_scaler()
                problems = scaler(bench, "small picture", resets=8)
            else:
                problems = wiring(bench)
        except Failed as reason:
            if "did not finish" not in str(reason):
                raise
            problems = [str(reason)]
        print("   found: " + problems[0] if problems else "   NOT FOUND")
        if not problems:
            survivors.append(name)
        shutil.rmtree(bench.folder)
    return ["not found: " + ", ".join(survivors)] if survivors else []


def main():
    parser = argparse.ArgumentParser(description="Benches for the frame buffer in the SDRAM")
    parser.add_argument("runs", nargs="*", default=["quick"], help="quick, wiring, full, mutants")
    parser.add_argument("--keep", action="store_true", help="keep the build folder")
    arguments = parser.parse_args()
    runs = {"quick": quick, "wiring": lambda folder: wiring(Bench(folder)), "full": full, "mutants": mutants}
    for name in arguments.runs:
        if name not in runs:
            parser.error("unknown run: " + name)

    if not shutil.which(os.environ.get("NVC", "nvc")):
        print("RESULT: FAIL nvc not found")
        return 1
    folder = tempfile.mkdtemp(prefix="m2m-sdram.")
    problems = []
    try:
        for name in arguments.runs:
            start = time.time()
            problems += runs[name](os.path.join(folder, name))
            print("%s: %.0f seconds" % (name, time.time() - start))
    except Failed as reason:
        problems.append(str(reason))
    finally:
        if arguments.keep:
            print("build folder: " + folder)
        else:
            shutil.rmtree(folder)
    for problem in problems:
        print("   " + problem)
    print("RESULT: FAIL " + problems[0] if problems else "RESULT: PASS")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
