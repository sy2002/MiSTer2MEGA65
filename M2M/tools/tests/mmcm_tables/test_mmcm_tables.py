#!/usr/bin/env python3
"""Check the pixel clock tables of video_out_clock.vhd, and the tool that does it.

The first case is the check of the real file. The others feed the tool with
broken copies, which it has to reject, and with tables that it made itself.

The last line is "RESULT: PASS" or "RESULT: FAIL ..".

done by sy2002 in 2026 and licensed under GPL v3
"""

import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
TOOL = ROOT / "M2M" / "tools" / "mmcm_tables.py"
VHDL = ROOT / "M2M" / "vhdl" / "controllers" / "HDMI" / "video_out_clock.vhd"

failures = []


def check(what, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + what)
    if not ok:
        failures.append(what)
        print(detail)


def tool(*args):
    p = subprocess.run([sys.executable, str(TOOL), *map(str, args)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, universal_newlines=True, timeout=60)
    return p.returncode, p.stdout


def check_text(text):
    """Run "check" on a file with this text."""
    with tempfile.TemporaryDirectory(prefix="mmcm_tables_test.") as tmp:
        path = Path(tmp) / "video_out_clock.vhd"
        path.write_text(text)
        return tool("check", "--vhdl", path)


def broken_copies(vhdl):
    """(what is broken, the text): each one is a mistake of copying by hand."""
    def change(pattern, new, count=1):
        text, n = re.subn(pattern, new, vhdl, count=count)
        assert n, f"{pattern} is not in {VHDL.name}"
        return text

    # A table starts at 32 times the value of sel; sel = 0110 is 74.176 MHz
    row = r'(when x"%s" => data := x".." & x)"....'
    yield "an output counter that is switched off", change(row % "C3", r'\1"00C0')
    yield "a wrong feedback counter", change(row % "CE", r'\1"128B')
    yield "a wrong lock word", change(row % "D1", r'\1"00C3')
    yield "a wrong mask", change(r'(when x"D0" => data := x"16" & x"...." & x)"C000', r'\1"8000')
    yield "a missing row", change(r'\n[^\n]*when x"C8" =>[^\n]*', "")
    yield "a row twice", change(r'(when x"C)8(" =>)', r"\g<1>7\2")
    yield "a last row without the end mark", change(r'(when x"D6" => data := x)"CF', r'\1"4F')
    yield "another divider in the comment", change(
        r"(Desired frequency = 74\.176[\s\S]*?CLKOUT1_DIVIDE    = )10", r"\g<1>5")
    yield "a comment that belongs to another frequency", change(
        r"Desired frequency = 74\.176", "Desired frequency = 25.175")
    yield "a table for 27.000 MHz that is labeled 27.027 MHz", change(
        r"Desired frequency = 27\.000", "Desired frequency = 27.027")
    yield "a comment without the parameters", change(
        r"(Desired frequency = 74\.176[^\n]*\n)[^\n]*CLKFBOUT_MULT_F[^\n]*\n", r"\1")
    yield "no table at all", "entity video_out_clock is\n"


def main():
    status, out = tool("check")
    print(out)
    check("the tables of video_out_clock.vhd", status == 0 and "RESULT: PASS" in out)

    vhdl = VHDL.read_text(errors="replace")
    for what, text in broken_copies(vhdl):
        status, out = check_text(text)
        check(f"finds {what}", status == 1 and "RESULT: FAIL" in out, out)

    # The file has a second function, whose addresses start at 0 again. A third one with the same
    # addresses is fine, but not a second one with the same name.
    status, out = check_text(vhdl)
    number = out.count(" ok")
    function = re.search(r"\n *function cfg_tbl [\s\S]*?end function cfg_tbl;", vhdl).group(0)
    for name, good in (("cfg_tbl_more", True), ("cfg_tbl", False)):
        another = re.sub(r"(function )cfg_tbl\b", rf"\g<1>{name}", function)
        status, out = check_text(vhdl.replace(function, function + "\n" + another))
        check(f"one more function {name}: {'8 more good tables' if good else 'every address twice'}",
              (status == 0) == good and out.count(" ok") == (number + 8 if good else number - 8)
              and out.count("there is more than one table at") == (0 if good else 16), out)

    # Odd, even and fractional counters, and dividers of 1
    for setting in ((13, 1, 4, 20), ("9.75", 1, 3, 15), (64, 5, 10, 50), ("37.125", 5, 1, 5),
                    ("62.875", 5, 2, 10), ("28.375", 3, 7, 35),
                    ("2.125", 1, "2.5", 13), (10, 1, 25, 125)):
        _, out = tool("gen", *setting, "--sel", 5)
        table = "\n".join(line for line in out.splitlines() if not line.startswith("WARNING"))
        status, out = check_text(table)
        serializer = "the serializer clock is" in out
        check(f"gen {setting}: check agrees with the table",
              (status == 0) != serializer and serializer == (setting[2] == "2.5")
              and "the rows program" not in out and "calculated" not in out, table + "\n" + out)

    status, out = tool("gen", 40, 5, 2, 10, "--sel", 3)
    check("gen counts the rows from 32 times sel",
          status == 0 and 'when x"60"' in out and 'when x"76" => data := x"CF"' in out, out)
    status, out = tool("gen", 40, 5, 2, 10, "--sel", 11)
    check("gen starts again at 0 for the second function",
          status == 0 and 'when x"60"' in out and 'when x"76" => data := x"CF"' in out, out)
    for setting in ((65, 1, 4, 20), (13, 0, 4, 20), (13, 1, 4, 200), ("9.7", 1, 3, 15)):
        status, out = tool("gen", *setting)
        check(f"gen {setting} is refused", status == 2 and "error:" in out, out)

    for mhz, best in (("74.25", "+0 ppm"), ("65", "+0 ppm"), ("27.027", "-118 ppm")):
        status, out = tool("find", mhz, "--count", 1)
        lines = out.splitlines()
        check(f"find {mhz}", status == 0 and len(lines) == 3 and lines[2].endswith(best), out)
        m, d, o0, o1 = lines[2].split()[:4]
        status, out = tool("limits", m, d, o0, o1)
        check(f"find {mhz}: the setting is inside of the limits", status == 0, out)
    check("limits: 148.5 MHz is too fast for the serializer", tool("limits", "37.125", 5, 1, 5)[0] == 1)

    if failures:
        print(f"RESULT: FAIL {len(failures)} checks, the first one is: {failures[0]}")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
