#!/usr/bin/env python3
"""Test of make_release.py without Vivado and without the MEGA65 tools.

Every case works in a temporary folder with a copy of make_release.py and of the
files that it reads. Small files act as bitstreams, logs and reports, and a fake
program "coretool" in front of the PATH writes the .cor files. The logs have the
lines with the start and the end of a Vivado session and the bitstreams have the
header with their time, because the script compares these times.

Run it without arguments. The last line is "RESULT: PASS" or "RESULT: FAIL ..".
"""

import datetime
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent.parent
COPIES = ("make_release.py", "CORE/release.toml", "CORE/vhdl/config.vhd",
          "M2M/tools/make_config.sh")

# The .cor file of the fake: the options, and the bitstream that it was made of
FAKE_CORETOOL = r'''#!/usr/bin/env python3
import sys
args = sys.argv[1:]
opt = lambda name: args[args.index(name) + 1]
with open(opt("-B"), "wb") as f:
    f.write((opt("--target") + " " + opt("--bit-version") + "\n").encode())
    f.write(open(opt("--bit"), "rb").read())
'''

# The first bytes of a .bit file that Vivado 2024.1 has written
VIVADO_HEADER = bytes.fromhex(
    "00090ff00ff00ff00ff0000001610032"
    "64657369676e5f315f77726170706572"
    "3b5573657249443d3058464646464646"
    "46463b56657273696f6e3d323032342e"
    "31006200 0c377a303230636c67343030"
    "0063000b323032342f30392f31300064"
    "000932323a30363a34390065003dbafc")

NOW = datetime.datetime.now().replace(microsecond=0)
EARLIER = NOW - datetime.timedelta(hours=5)
MINUTE = datetime.timedelta(minutes=1)

MET = "All user specified timing constraints are met."
NOT_MET = ("Timing constraints are not met.\n\n"
           "Slack (VIOLATED) :        -0.055ns  (arrival time - required time)")

failures = []


def check(case, what, ok, detail=""):
    if not ok:
        failures.append(f"{case}: {what}")
        print(f"  FAIL {what}" + (f"\n{detail}" if detail else ""))


def ok_line(board):
    return (f"RESULT {board} OK WNS=0.312 WHS=0.036"
            f" bit=CORE-{board}.runs/impl_1/mega65_{board.lower()}.bit")


def reroll_line(board):
    return (f"RESULT {board} OK after re-roll 2/15 (place_design ExtraTimingOpt, route_design"
            f" Explore) WNS=0.312 WHS=0.036 bit=CORE-{board}.runs/impl_1/mega65_{board.lower()}.bit")


def missed_line(board):
    return f"RESULT {board} TIMING-FAILED WNS=0.345 WHS=-0.055"


def bit_header(board, when):
    fields = ((b"a", f"mega65_{board.lower()};UserID=0XFFFFFFFF;Version=2022.2"),
              (b"b", "7a200tfbg484"), (b"c", when.strftime("%Y/%m/%d")),
              (b"d", when.strftime("%H:%M:%S")))
    data = bytes.fromhex("00090ff00ff00ff00ff0000001")
    for name, text in fields:
        data += name + (len(text) + 1).to_bytes(2, "big") + text.encode() + b"\0"
    return data + b"e" + (4).to_bytes(4, "big")


class Sandbox:
    """The temporary folder, and one run of make_release.py."""

    def __init__(self, root):
        self.root = Path(root) / "core"
        self.home = Path(root) / "home"
        self.home.mkdir()
        for name in COPIES:
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / name, self.root / name)
        # An alpha version of a core needs no list of versions here.
        toml = self.root / "CORE" / "release.toml"
        toml.write_text(re.sub(r'^inofficial_md *=.*', 'inofficial_md = "skip"',
                               toml.read_text(), flags=re.M))
        (self.root / "VERSIONS.md").write_text("The versions\n")
        (self.root / "bin").mkdir()
        fake = self.root / "bin" / "coretool"
        fake.write_text(FAKE_CORETOOL)
        fake.chmod(0o755)
        spec = importlib.util.spec_from_file_location("release_under_test",
                                                      str(self.root / "make_release.py"))
        self.script = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = self.script
        spec.loader.exec_module(self.script)
        self.config = self.script.load_release_config(self.root)
        self.boards = list(self.config.boards)
        # The script itself knows how to find the version of the core.
        self.version = "V1"
        self.run("V987654321")
        found = re.search(r" has '([^']+)'", self.out)
        if found:
            self.version = found.group(1)

    def write(self, name, data, when):
        """name: below CORE. when: the time of the file"""
        path = self.root / "CORE" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data if isinstance(data, bytes) else data.encode())
        os.utime(str(path), (when.timestamp(), when.timestamp()))
        return path

    def folder(self, board):
        return f"CORE-{board}.runs/impl_1/mega65_{board.lower()}"

    def bit(self, board, when=NOW, file_time=None, header=None):
        if header is None:
            header = bit_header(board, when)
        self.write(self.folder(board) + ".bit", header + b" data of " + board.encode(),
                   file_time or when)

    def log(self, board, *lines, reroll=False, end=NOW + MINUTE, file_time=None, killed=False):
        """The log of a Vivado session of 30 minutes. The synthesis is a process of its own
        and says when it ends. killed: the session itself has not come to its end."""
        start = end - 30 * MINUTE
        text = ["#" + "-" * 59, "# Vivado v2022.2 (64-bit)",
                f"# Start of session at: {start.ctime()}", "#" + "-" * 59,
                "INFO: [Common 17-206] Exiting Vivado at " + (start + MINUTE).ctime() + "...", *lines]
        if not killed:
            text.append(f"INFO: [Common 17-206] Exiting Vivado at {end.ctime()}...")
        self.write(f"build_{board}{'_reroll' if reroll else ''}.log",
                   "\n".join(text) + "\n", file_time or end)

    def note(self, board, when=NOW, file_time=None):
        """The text file that reroll_bitstream.tcl writes next to the bitstream"""
        b = f"mega65_{board.lower()}"
        stamp = when.strftime("%a %b %d %H:%M:%S CET %Y")
        self.write(self.folder(board) + "_reroll.txt",
                   f"{b}.bit and {b}.mmi were written by a build_all.sh re-roll on {stamp}.\n"
                   f"The first pass with the strategy of CORE-{board}.xpr missed timing:"
                   " WNS=0.345 WHS=-0.055.\n"
                   "Winning attempt 2 of 15: place_design ExtraTimingOpt, route_design Explore.\n"
                   f"Result: WNS=0.312 WHS=0.036. Details: {b}_reroll_timing.rpt and {b}_reroll.dcp.\n",
                   file_time or when)

    def report(self, board, text, when=NOW - MINUTE, step="postroute_physopted"):
        self.write(f"{self.folder(board)}_timing_summary_{step}.rpt",
                   f"Timing Summary Report\n\n{text}\n", when)

    def good(self, *boards):
        for board in boards or self.boards:
            self.bit(board)
            self.log(board, ok_line(board))

    def run(self, *args):
        environ = dict(os.environ, HOME=str(self.home), NO_COLOR="1")
        environ["PATH"] = str(self.root / "bin") + os.pathsep + environ["PATH"]
        self.parent = self.root / "out"
        self.out_folder = self.parent / f"{self.config.file_base}-{args[0]}"
        p = subprocess.run([sys.executable, str(self.root / "make_release.py"), args[0],
                            str(self.parent), *args[1:]],
                           cwd=str(self.root), env=environ, stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           universal_newlines=True, timeout=60)
        self.status, self.out = p.returncode, p.stdout
        # Paths and line breaks do not matter for the checks
        self.words = " ".join(self.out.split())

    def release(self, *args):
        shutil.rmtree(str(self.root / "out"), ignore_errors=True)
        self.run(self.version, *args)

    def empty_settings(self):
        """What make_config.sh makes. Only this script knows how long the file has to be."""
        path = self.root / "settings"
        subprocess.run(["bash", "./make_config.sh", str(path), "auto"],
                       cwd=str(self.root / "M2M" / "tools"), stdin=subprocess.DEVNULL,
                       stdout=subprocess.DEVNULL, timeout=60, check=True)
        return path.read_bytes()

    def files(self):
        if not self.out_folder.exists():
            return []
        return sorted(p.name for p in self.out_folder.iterdir())


UNKNOWN = "nobody knows whether this bitstream is good"


def passes(name, box, what, *args):
    box.release(*args)
    # Not every warning: the script also warns about bitstreams that were not built today,
    # and the test can start before midnight and end after it.
    check(name, f"{what}: the release is made, without a warning about the build", box.status == 0
          and box.files() and UNKNOWN not in box.words and "A FAILED BUILD" not in box.words,
          f"status {box.status}\n{box.out}")


def warns(name, box, what, board, *texts):
    box.release(board)
    check(name, f"{what}: the release is made, and the summary has the warning", box.status == 0
          and box.files() and f"{board}: {UNKNOWN}" in box.words, f"status {box.status}\n{box.out}")
    for text in texts + ("Build the board with CORE/build_all.sh", "timing-closure.md"):
        check(name, f"{what}: '{text}'", text in box.words, box.out)


def stops(name, box, what, board, *lines):
    box.release(board)
    check(name, f"{what}: the script stops and writes nothing", box.status == 1
          and not box.parent.exists(), f"status {box.status}\n{box.out}")
    for line in lines:
        check(name, f"{what}: '{line}'", line in box.words, box.out)


def case_normal_release(name, box):
    box.good()
    passes(name, box, "all boards are good")
    base = f"{box.config.file_base}-{box.version}"
    expected = {f"{base}-{board}.{kind}" for board in box.boards for kind in ("bit", "cor")}
    if box.config.shell_config_enabled:
        settings = box.script.format_pattern(box.config.shell_config_filename, box.config, box.version)
        expected.add(settings)
        made = box.empty_settings()
        check(name, "the settings file is the one that make_config.sh makes", len(made) > 0
              and (box.out_folder / settings).read_bytes() == made, f"{len(made)} bytes")
    if box.config.versions_md_policy != "skip":
        expected.add("VERSIONS.md")
    check(name, "exactly the files of a release", set(box.files()) == expected, str(box.files()))
    for board in box.boards:
        bit = (box.out_folder / f"{base}-{board}.bit").read_bytes()
        check(name, f"{board}: its own bitstream", bit.endswith(b" data of " + board.encode()))
        check(name, f"{board}: the .cor file is made of it, for this board and version",
              (box.out_folder / f"{base}-{board}.cor").read_bytes()
              == f"mega65{board.lower()} {box.version}\n".encode() + bit)
    box.release("--verbatim")
    for board in box.boards:
        check(name, f"{board}: --verbatim shows the result", f"[{board}] {ok_line(board)}" in box.out,
              box.out)


def case_other_checks(name, box):
    box.good()
    box.run("V987654321")
    check(name, "a version that is not the one of the core", box.config.version_check == "none"
          or box.status == 1 and "Version mismatch" in box.out, box.out)
    box.run("six")
    check(name, "a name that is no version", box.status == 1 and "is not a valid version" in box.out,
          box.out)
    (box.root / "CORE" / (box.folder(box.boards[-1]) + ".bit")).unlink()
    stops(name, box, "a missing bitstream", box.boards[-1], "Missing bitstream")


def case_every_result(name, box):
    """The forms of the RESULT line, see doc/developers/building.md."""
    b = box.boards[0]
    box.bit(b)
    box.log(b, ok_line(b))
    passes(name, box, "OK", b)
    gates = [f"GATE {b}: clock hr_clk missing (common.xdc)",
             f"GATE {b}: HyperRAM: i_framework/i_hyperram resolves to 0 cells instead of 1"]
    for lines in ([f"RESULT {b} FAILED synth_1: synth_design ERROR"],
                  [f"RESULT {b} FAILED impl_1: place_design ERROR"],
                  [missed_line(b)],
                  gates + [f"RESULT {b} SIGNOFF-FAILED WNS=0.312 WHS=0.036"]):
        box.log(b, *lines)
        stops(name, box, lines[-1], b, *lines)
    box.log(b, "INFO: something went wrong")
    stops(name, box, "a log without a result", b, f"RESULT {b} FAILED - see build_{b}.log")
    # The last line counts, and only a line of this board
    box.log(b, ok_line(b), missed_line(b))
    stops(name, box, "two results", b, missed_line(b))
    box.log(b, ok_line(b), "RESULT R9 FAILED synth_1: ERROR", "echo " + missed_line(b))
    passes(name, box, "lines that are no result of this board", b)

    box.log(b, missed_line(b), end=NOW - 5 * MINUTE)
    box.report(b, NOT_MET, when=NOW - 10 * MINUTE)
    box.log(b, reroll_line(b), reroll=True)
    passes(name, box, "OK after re-roll", b)
    for lines in ([f"RESULT {b} REROLL-FAILED none of 16 attempts met timing (first pass WNS=-0.1 WHS=0.1)"],
                  gates[:1] + [f"RESULT {b} SIGNOFF-FAILED before the first re-roll attempt"]):
        box.log(b, *lines, reroll=True)
        stops(name, box, lines[-1], b, *lines)
    box.log(b, "INFO: something went wrong", reroll=True)
    stops(name, box, "a re-roll without a result", b,
          f"RESULT {b} REROLL-FAILED - see build_{b}_reroll.log")


def case_old_bitstream(name, box):
    """After a build that failed early, the bitstream of an older one is still there."""
    b = box.boards[0]
    box.bit(b, EARLIER)
    box.log(b, f"RESULT {b} FAILED synth_1: synth_design ERROR")
    stops(name, box, "an old bitstream", b, "synth_design ERROR",
          "is still the one of an earlier build")


def case_killed_build(name, box):
    """Vivado was killed while it wrote the bitstream, for example with Ctrl-C. The file is
    there and maybe not complete, and the log ends in the middle."""
    b = box.boards[0]
    box.report(b, MET)
    box.log(b, "Creating bitstream...", end=NOW, killed=True)
    for seconds in (0, 20, 290):
        box.bit(b, file_time=NOW + datetime.timedelta(seconds=seconds))
        stops(name, box, f"the file is {seconds} s newer than the log", b,
              f"RESULT {b} FAILED - see build_{b}.log")
    # Hours later somebody has built the board in the IDE. The old log is still there.
    box.log(b, "Creating bitstream...", end=EARLIER, killed=True)
    box.bit(b)
    warns(name, box, "the bitstream of a later build", b, f"newer than CORE/build_{b}.log")
    box.log(b, ok_line(b), killed=True)
    warns(name, box, "a log that says OK and has no end", b, "cannot be read")


def case_one_bad_board(name, box):
    bad, others = box.boards[-1], box.boards[:-1]
    box.good(*others)
    box.bit(bad)
    box.log(bad, missed_line(bad))
    box.release()
    check(name, "one bad board stops the whole release", box.status == 1
          and not box.parent.exists(), box.out)
    check(name, "the message names this board and no other", missed_line(bad) in box.words
          and f"Failed build: {bad}." in box.words and UNKNOWN not in box.words, box.out)
    if others:
        log = box.root / "CORE" / f"build_{others[0]}.log"
        log.rename(log.with_suffix(".away"))
        box.release()
        check(name, "the message also names a board without a result", box.status == 1
              and not box.parent.exists() and f"Failed build: {bad}." in box.words
              and f"{others[0]}: {UNKNOWN}. There is no log CORE/{log.name}." in box.words, box.out)
        log.with_suffix(".away").rename(log)
        passes(name, box, "the other boards", ",".join(others))
    # An existing release folder stays as it is, also with --force
    box.out_folder.mkdir(parents=True, exist_ok=True)
    (box.out_folder / "old.txt").write_text("old")
    before = box.files()
    for option in ("--force", "--ignore"):
        box.run(box.version, option)
        check(name, f"{option} does not help, and nothing changes", box.status == 1
              and box.files() == before and missed_line(bad) in box.words, box.out)
    box.release("--allow-failed-build")
    check(name, "--allow-failed-build packages it, with a warning in the summary", box.status == 0
          and len([f for f in box.files() if f.endswith(".cor")]) == len(box.boards)
          and f"{bad}: A FAILED BUILD" in box.words and missed_line(bad) in box.words, box.out)
    check(name, "the warning is about this board only", box.out.count("A FAILED BUILD") == 1, box.out)


def case_force(name, box):
    """--force writes into the folder of an earlier run. The files of other boards stay there,
    so a release can hold bitstreams of two builds."""
    text = "The release folder also has files of an earlier run"
    box.good()
    box.release()
    check(name, "a new folder: no word about an earlier run", box.status == 0 and text not in box.words, box.out)
    everything = box.files()
    board, others = box.boards[0], box.boards[1:]
    box.run(box.version, "--force")
    check(name, "all boards again: no word about an earlier run", box.status == 0 and box.files() == everything
          and text not in box.words, box.out)
    box.run(box.version, board, "--force")
    left = [f"{box.config.file_base}-{box.version}-{other}.{kind}" for other in others for kind in ("bit", "cor")]
    check(name, "one board again: the files of the others stay", box.status == 0 and box.files() == everything, box.out)
    if others:
        check(name, "and the summary names each of them", text in box.words
              and all(file in box.words for file in left), box.out)
        check(name, "but not the files of this board", f"{box.version}-{board}." not in box.words.partition(text)[2], box.out)

    # A run that ends in the middle leaves no core file of the earlier run next to a new bitstream
    tool = box.root / "bin" / "coretool"
    last = box.boards[-1]
    for what, script in (("writes nothing and says nothing", "#!/bin/sh\nexit 0\n"),
                         ("fails at the last board", FAKE_CORETOOL.replace("args = ", f"if any(a.endswith('-{last}.cor') for a in"
                                                                          " sys.argv): sys.exit(3)\nargs = "))):
        tool.write_text(FAKE_CORETOOL)
        box.release()
        complete = box.files() == everything
        tool.write_text(script)
        box.run(box.version, "--force")
        there = [file for file in box.files() if file.endswith(".cor")]
        new = [] if "nothing" in what else [f"{box.config.file_base}-{box.version}-{b}.cor" for b in box.boards[:-1]]
        check(name, f"a tool that {what}: an error, and no old core file is left",
              complete and box.status == 1 and there == new, box.out + "\n".join(there))
    tool.write_text(FAKE_CORETOOL)


def case_no_log(name, box):
    """A build in the Vivado IDE leaves no log and no RESULT line."""
    b = box.boards[0]
    box.bit(b)
    warns(name, box, "neither a log nor a report", b, f"There is no log CORE/build_{b}.log",
          "no timing report")
    box.report(b, MET)
    warns(name, box, "timing met, gates not checked", b, "nobody has checked the sign-off gates")
    box.report(b, MET, when=NOW + MINUTE)
    warns(name, box, "a report of a later run", b, "newer than the bitstream")
    box.report(b, "Something else")
    warns(name, box, "a report that nobody understands", b, "No result found")
    for text, line in ((NOT_MET, "Slack (VIOLATED) : -0.055ns"),
                       ("Timing constraints are not met.", "Timing constraints are not met.")):
        box.report(b, text)
        stops(name, box, "a report with a violation", b, line, "timing_summary_postroute_physopted.rpt")
    # Without the optimization after the routing there is only this report. With
    # it, the report after the routing describes a design that was improved later.
    box.report(b, MET)
    box.report(b, NOT_MET, step="routed")
    warns(name, box, "the last report counts", b, "nobody has checked the sign-off gates")
    (box.root / "CORE" / (box.folder(b) + "_timing_summary_postroute_physopted.rpt")).unlink()
    stops(name, box, "the report after the routing", b, "timing_summary_routed.rpt")


def case_old_log(name, box):
    """A bitstream that is newer than the log comes from another build."""
    b = box.boards[0]
    box.bit(b)
    box.log(b, ok_line(b), end=EARLIER)
    warns(name, box, "an old log that says OK", b, "belongs to another bitstream")
    box.report(b, NOT_MET)
    stops(name, box, "an old log that says OK, a report with a violation", b, "Slack (VIOLATED)")
    box.report(b, MET)
    box.log(b, missed_line(b), end=EARLIER)
    warns(name, box, "an old log that says TIMING-FAILED", b, "newer than CORE/build_", missed_line(b))
    box.log(b, reroll_line(b), end=EARLIER, reroll=True)
    warns(name, box, "an old log of a re-roll", b, f"CORE/build_{b}_reroll.log belongs to another")


def case_reroll_by_hand(name, box):
    """It leaves a text file and no log. The timing report describes the failed first pass."""
    b = box.boards[0]
    box.bit(b)
    box.report(b, NOT_MET, when=EARLIER)
    box.note(b)
    passes(name, box, "a re-roll after a build in the IDE", b)
    box.log(b, missed_line(b), end=EARLIER)
    passes(name, box, "a re-roll after build_all.sh --no-reroll", b)
    box.log(b, f"RESULT {b} REROLL-FAILED none of 15 attempts met timing", end=EARLIER, reroll=True)
    passes(name, box, "a re-roll after one that failed", b)
    box.release(b, "--verbatim")
    check(name, "--verbatim says where this comes from",
          f"{b} OK after a re-roll by hand, WNS=0.312 WHS=0.036, see mega65_" in box.words, box.out)
    # A later build in the IDE: the text file and its bitstream are gone or old
    box.note(b, EARLIER)
    stops(name, box, "the text file of an earlier re-roll does not count", b, "Slack (VIOLATED)")
    # A re-roll by hand that fails leaves the bitstream of the failed build
    (box.root / "CORE" / f"build_{b}_reroll.log").unlink()
    (box.root / "CORE" / (box.folder(b) + "_reroll.txt")).unlink()
    box.log(b, missed_line(b))
    stops(name, box, "a re-roll that failed", b, missed_line(b))


def case_lost_file_times(name, box):
    """A copy of the folder can give the files new times in any order. The times inside
    of the files stay, and a good result needs both."""
    b = box.boards[0]
    copied, later = NOW + 60 * MINUTE, NOW + 61 * MINUTE
    box.bit(b, file_time=copied)
    box.log(b, ok_line(b), end=EARLIER, file_time=later)
    warns(name, box, "the log of another build looks newer now", b, "belongs to another bitstream")
    box.log(b, missed_line(b), end=EARLIER, file_time=later)
    warns(name, box, "the same with a failure", b, missed_line(b))
    box.bit(b, file_time=later)
    box.log(b, ok_line(b), file_time=copied)
    warns(name, box, "the right log looks older now", b, "lost the file times")
    box.log(b, missed_line(b), file_time=copied)
    stops(name, box, "the right log is a failure and looks older now", b, missed_line(b))
    # A re-roll by hand: the report of the first pass must not stop the release
    box.log(b, missed_line(b), end=EARLIER, file_time=copied)
    box.report(b, NOT_MET, when=copied)
    box.note(b, file_time=copied)
    warns(name, box, "the text file of a re-roll looks older now", b, "_reroll.txt describes a re-roll")
    # A folder without any times inside
    box = Sandbox(tempfile.mkdtemp(dir=str(box.home)))
    box.bit(b, header=b"no header", file_time=NOW)
    box.log(b, ok_line(b))
    warns(name, box, "a bitstream without a header", b, "cannot be read")
    box.bit(b)
    box.write(f"build_{b}.log", ok_line(b) + "\n", NOW + MINUTE)
    warns(name, box, "a log without the times of the session", b, "cannot be read")
    box.write(f"build_{b}.log", missed_line(b) + "\n", NOW + MINUTE)
    stops(name, box, "such a log with a failure", b, missed_line(b))


def case_header_of_vivado(name, box):
    path = box.root / "real.bit"
    path.write_bytes(VIVADO_HEADER)
    check(name, "the time in the header of a real file",
          box.script.bitstream_time(path) == datetime.datetime(2024, 9, 10, 22, 6, 49))
    for length in range(0, len(VIVADO_HEADER) - 6, 7):
        path.write_bytes(VIVADO_HEADER[:length])
        check(name, f"a file of {length} bytes has no time", box.script.bitstream_time(path) is None)


def main():
    cases = [(n[5:], f) for n, f in globals().items() if n.startswith("case_")]
    for name, function in cases:
        print(name)
        with tempfile.TemporaryDirectory(prefix="make_release_test.") as tmp:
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
