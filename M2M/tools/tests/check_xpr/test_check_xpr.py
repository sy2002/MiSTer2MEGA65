#!/usr/bin/env python3
"""Test of M2M/tools/check_xpr.py: it accepts four small projects, and it finds each mistake that
is put into a copy of them.

Needs Python 3 only. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import os
import shutil
import subprocess
import sys
import tempfile

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "check_xpr.py")
BOARDS = "3456"

SOURCES = {
    "M2M/vhdl/top_r{0}.vhd": "entity mega65_r{0} is\nend entity;\narchitecture a of mega65_r{0} is\nbegin\n"
                             "   i_core : entity work.core;\nend architecture;\n",
    "M2M/r{0}.xdc": "# pins\n",
    "M2M/vhdl/Core.vhd": "use work.types.all;\nentity core is\nend entity;\narchitecture a of core is\n"
                         "   component filter is port (clk : in bit); end component;\nbegin\n"
                         "   -- entity work.ghost\n"
                         "   i_filter : filter port map (clk => '0');\n"
                         "   i_buffer : bufg port map (o => open, i => '0');\n"
                         "   i_blink  : component work.types.blink port map (clk => '0');\n"
                         "   -- R3 has no audio.vhd\n"
                         "   g_audio : if false generate\n      i_audio : entity work.audio;\n   end generate;\nend architecture;\n",
    "M2M/vhdl/types.vhd": "package types is\nend package types;\n",
    "M2M/vhdl/blink.vhd": "entity blink is\n   port (clk : in bit);\nend entity;\n",
    "M2M/vhdl/filter.v": "module filter(input clk);\nendmodule\n",
    "M2M/vhdl/audio.vhd": "entity audio is\nend entity;\n",
    "CORE/old.vhd": "-- VHDL-93\n",
}
BOARD_LIST = """# boards and files
R3  M2M/vhdl/top_r3.vhd
R4  M2M/vhdl/top_r4.vhd
R5  M2M/vhdl/top_r5.vhd
R6  M2M/vhdl/top_r6.vhd
R3  M2M/r3.xdc
R4  M2M/r4.xdc
R5  M2M/r5.xdc
R6  M2M/r6.xdc
R4,R5,R6  M2M/vhdl/audio.vhd
"""
FILE = """      <File Path="$PPRDIR/{path}">
        <FileInfo{type}>
          <Attr Name="UsedIn" Val="synthesis"/>
        </FileInfo>
      </File>
"""
CORE = '<File Path="$PPRDIR/../M2M/vhdl/Core.vhd">\n        <FileInfo SFType="VHDL2008">\n'
SYNTHESIS = '          <Attr Name="UsedIn" Val="synthesis"/>\n'


def entry(name):
    path = "../" + name if name.startswith("M2M/") else name.split("/", 1)[1]
    kind = ' SFType="VHDL2008"' if name.startswith("M2M/") and name.endswith(".vhd") else ""
    return FILE.format(path=path, type=kind)


# (name, boards or a file, old text, new text, what the message contains)
CASES = (
    ("a file is missing in one project", "5", entry("M2M/vhdl/types.vhd"), "", "types.vhd is missing in CORE-R5.xpr"),
    ("a package is missing in all projects", BOARDS, entry("M2M/vhdl/types.vhd"), "", "no listed file contains types"),
    ("an entity is missing in all projects", BOARDS, entry("M2M/vhdl/Core.vhd"), "", "no listed file contains core"),
    ("a component is missing in all projects", BOARDS, entry("M2M/vhdl/blink.vhd"), "", "no listed file contains blink"),
    ("a Verilog module is missing in all projects", BOARDS, entry("M2M/vhdl/filter.v"), "", "no listed file contains filter"),
    ("a file of other boards", "3", entry("M2M/vhdl/types.vhd"), entry("M2M/vhdl/types.vhd") + entry("M2M/vhdl/audio.vhd"),
     "audio.vhd does not belong into CORE-R3.xpr"),
    ("a file is listed twice", "6", entry("M2M/vhdl/types.vhd"), 2 * entry("M2M/vhdl/types.vhd"), "types.vhd is listed twice"),
    ("a file does not exist", BOARDS, "vhdl/types.vhd", "vhdl/type.vhd", "type.vhd does not exist"),
    ("wrong capital letters in a file name", BOARDS, "vhdl/Core.vhd", "vhdl/core.vhd", "core.vhd is called M2M/vhdl/Core.vhd"),
    ("wrong capital letters in a folder", BOARDS, "M2M/vhdl/Core.vhd", "M2M/VHDL/Core.vhd", "is called M2M/vhdl/Core.vhd"),
    ("an absolute path", "4", "$PPRDIR/../M2M/vhdl/types.vhd", "/home/me/M2M/vhdl/types.vhd", "does not start with $PPRDIR"),
    ("an unknown type", BOARDS, CORE, CORE.replace("VHDL2008", "VHDL 2008"), "unknown type VHDL 2008"),
    ("no type", BOARDS, CORE, CORE.replace(' SFType="VHDL2008"', ""), "needs the type VHDL2008"),
    ("another type on one board", "4", "old.vhd\">\n        <FileInfo", "old.vhd\">\n        <FileInfo SFType=\"VHDL2008\"",
     "not the same type and use"),
    ("not used in synthesis", BOARDS, CORE + SYNTHESIS, CORE, "is not used in synthesis"),
    ("disabled", BOARDS, CORE, CORE + '          <Attr Name="UserDisabled" Val="1"/>\n', "Core.vhd is disabled"),
    ("wrong top unit", "5", 'Val="mega65_r5"', 'Val="mega65_r6"', "the top unit is mega65_r6"),
    ("damaged project", "6", "</Project>", "", "is damaged"),
    ("the top of one board uses an entity that only other boards have", "M2M/vhdl/top_r3.vhd", "entity work.core", "entity work.audio",
     "CORE-R3.xpr: no listed file contains audio"),
    ("a line of the board list without a file", "boards.txt", "R4,R5,R6  M2M/vhdl/audio.vhd", "R4,R5,R6", "boards.txt:10: a line is the boards and one file"),
)


def write_projects(root):
    for board in BOARDS:
        entries = {"DesignSrcs": "", "Constrs": ""}
        for pattern, text in SOURCES.items():
            name = pattern.format(board)
            os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
            with open(os.path.join(root, name), "w") as f:
                f.write(text.format(board) if "{" in text else text)
            if board != "3" or not name.endswith("audio.vhd"):
                entries["Constrs" if name.endswith(".xdc") else "DesignSrcs"] += entry(name)
        with open(os.path.join(root, "CORE/CORE-R{0}.xpr".format(board)), "w") as f:
            f.write('<Project>\n  <FileSets>\n    <FileSet Name="sources_1" Type="DesignSrcs">\n' + entries["DesignSrcs"] +
                    '      <Config>\n        <Option Name="TopModule" Val="mega65_r' + board + '"/>\n      </Config>\n    </FileSet>\n'
                    '    <FileSet Name="constrs_1" Type="Constrs">\n' + entries["Constrs"] + "    </FileSet>\n  </FileSets>\n</Project>\n")
    with open(os.path.join(root, "boards.txt"), "w") as f:
        f.write(BOARD_LIST)


def main():
    failed = []
    for name, boards, old, new, message in (("no mistake", "", "", "", None),) + CASES:
        root = tempfile.mkdtemp(prefix="m2m-test-xpr.")
        try:
            write_projects(root)
            paths = [boards] if "." in boards else ["CORE/CORE-R{0}.xpr".format(board) for board in boards]
            changes = 0
            for path in paths:
                with open(os.path.join(root, path)) as f:
                    text = f.read()
                changes += text.count(old)
                with open(os.path.join(root, path), "w") as f:
                    f.write(text.replace(old, new))
            result = subprocess.run([sys.executable, SCRIPT, os.path.join(root, "boards.txt"), "--root", root],
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        finally:
            shutil.rmtree(root)
        output = result.stdout
        if message is None:
            good = result.returncode == 0 and output.endswith("RESULT: PASS\n")
        else:
            good = result.returncode == 1 and message in output and changes == len(paths)
        print("{0} {1}: {2}".format("ok  " if good else "BAD ", name, output.splitlines()[-1]))
        if not good:
            failed.append(name)
            print("     " + output.replace("\n", "\n     "))
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
