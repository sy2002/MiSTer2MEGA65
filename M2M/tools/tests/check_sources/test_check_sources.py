#!/usr/bin/env python3
"""Test of M2M/tools/check_sources.py: it accepts a small repository with two projects, and it finds
each mistake that is put into a copy of it.

    test_check_sources.py <tool> [<tool> ...]

The tools are nvc, ghdl and iverilog. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import contextlib
import io
import os
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
import check_sources  # noqa: E402
import check_xpr  # noqa: E402

TOP = """library ieee;
use ieee.std_logic_1164.all;
use work.types.all;

entity mega65_r{0} is
   port (clk_i : in std_logic; data_o : out t_data);
end entity;

architecture synthesis of mega65_r{0} is
begin
   i_part : entity work.part
      generic map (G_FILE => "../../../CORE/m2m-rom/m2m-rom.rom")
      port map (clk_i => clk_i, data_o => data_o);
   i_vendor : entity work.vendor generic map (G_VENDOR => work.vendor_types.C_VENDOR);
end architecture;
"""
PART = """library ieee;
use ieee.std_logic_1164.all;
use std.textio.all;
use work.types.all;

library unisim;
use unisim.vcomponents.all;

entity part is
   generic (G_FILE : string);
   port (clk_i : in std_logic; data_o : out t_data);
end entity;

architecture synthesis of part is
   component filter is
      port (Clk : in std_logic; d : in std_logic_vector(7 downto 0); q : out std_logic_vector(7 downto 0));
   end component;

   impure function lines_in(name : string) return natural is
      file f : text open read_mode is name;
      variable l : line;
      variable result : natural := 0;
   begin
      while not endfile(f) loop
         readline(f, l);
         result := result + 1;
      end loop;
      return result;
   end function;

   constant C_LINES : natural := lines_in(G_FILE);
   constant C_FONT  : natural := lines_in("../font/font.rom");
   signal clk  : std_logic;
   signal sync : std_logic;
   signal data : t_data;
begin
   i_bufg : bufg port map (i => clk_i, o => clk);
   i_csync : entity work.csync generic map (LENGTH => 5) port map (clk => clk, hsync => '0', csync => sync);
   data <= (0 => sync, others => '0');
   -- Only R6 has this file
   gen_dac : if false generate
      i_dac : entity work.dac port map (clk_i => clk);
   end generate gen_dac;
   i_filter : filter port map (Clk => clk, d => data, q => data_o);
end architecture;
"""
SOURCES = {
    "M2M/vhdl/top_r{0}.vhd": TOP,
    "M2M/r{0}.xdc": "# pins\n",
    "M2M/vhdl/part.vhd": PART,
    "M2M/vhdl/types.vhd": "library ieee;\nuse ieee.std_logic_1164.all;\npackage types is\n"
                          "   subtype t_data is std_logic_vector(7 downto 0);\nend package;\n",
    # A file that no simulator reads
    "M2M/vhdl/vendor.vhd": "package vendor_types is\n   constant C_VENDOR : natural := 1;\nend package;\n"
                           "entity vendor is\n   generic (G_VENDOR : natural);\nend entity;\n"
                           "architecture synthesis of vendor is\nbegin\n   vendor syntax;\nend architecture;\n",
    "M2M/vhdl/vendor.sv": "module vendor_sv #(parameter W = 2) (input clk, input [W-1:0] d);\n   vendor syntax here;\nendmodule\n",
    "M2M/vhdl/csync.sv": "module csync #(parameter LENGTH = 16'h0004, parameter OTHER = 2) (\n   input clk, hsync, // a comment, with a comma\n   output reg csync\n);\n"
                         "always @(posedge clk) csync <= hsync ^ late;\nreg late = 0;\nendmodule\n",
    "M2M/vhdl/filter.v": "module filter(clk, d, q);\ninput clk;\ninput [7:0] d;\noutput [7:0] q;\n"
                         "stage #(.W(8)) s(.clk(clk), .d(d), .q(q));\n"
                         "marker #(.DEPTH(3)) m(.CLK(clk));\nvendor_sv #(.W(8)) v(.clk(clk), .d(d));\nendmodule\n",
    "M2M/vhdl/marker.vhd": "entity marker is\n   generic (Depth : natural);\n   port (Clk : in bit);\nend entity;\narchitecture a of marker is\nbegin\nend architecture;\n",
    "M2M/vhdl/dac.vhd": "library ieee;\nuse ieee.std_logic_1164.all;\nentity dac is\n   port (clk_i : in std_logic);\nend entity;\n"
                        "architecture a of dac is\nbegin\nend architecture;\n",
    "M2M/vhdl/stage.v": "module stage #(parameter W = 4) (input clk, input [W-1:0] d, output reg [W-1:0] q);\n"
                        "always @(posedge clk) q <= d;\nendmodule\n",
}
EXCEPTIONS = """# tool, file, reason
nvc       M2M/vhdl/vendor.vhd  a syntax of its own
ghdl      M2M/vhdl/vendor.vhd  a syntax of its own
iverilog  M2M/vhdl/vendor.sv   a syntax of its own
"""
VHDL = ("nvc", "ghdl")

FILE = """      <File Path="$PPRDIR/../{0}">
        <FileInfo{1}>
          <Attr Name="UsedIn" Val="synthesis"/>
        </FileInfo>
      </File>
"""

# (name, tools, file, old text, new text, what the message contains, or None if the script accepts it)
P, F = "M2M/vhdl/part.vhd", "M2M/vhdl/filter.v"
XPR, LIST = "CORE/CORE-R{0}.xpr", "unchecked.txt"
CASES = (
    # The top names the ROM of the firmware as Vivado sees it, and Vivado also looks next to the source file
    ("a file of a build step, relative to the source file", ("nvc",), "M2M/vhdl/top_r{0}.vhd", "../../../CORE/m2m-rom/", "../../CORE/m2m-rom/", None),
    ("no VHDL behind the begin", VHDL, P, "begin\n   i_bufg", "begin\n   this is not vhdl at all;\n   i_bufg", "part.vhd"),
    ("no VHDL in the top of one board", VHDL, "M2M/vhdl/top_r6.vhd", "begin\n", "begin\n   this is not vhdl at all;\n", "top_r6.vhd"),
    ("a wrong width", ("nvc",), P, "d => data,", "d => data(6 downto 0),", "nvc: length of value 7"),
    ("a data file does not exist", ("nvc",), P, "font/font.rom", "font/fond.rom", "failed to open ../font/fond.rom"),
    ("a component with a port that the module does not have", VHDL, P, "Clk : in std_logic; d ", "Clock : in std_logic; d ",
     "the Verilog module filter has no port clock"),
    ("a component with a wrong width", VHDL, P, "q : out std_logic_vector(7", "q : out std_logic_vector(8", "the port q of the Verilog module filter has 8 bits"),
    ("a component with a wrong direction", VHDL, P, "Clk : in ", "Clk : out ", "the port clk of the Verilog module filter is an input"),
    ("an instance with a wrong port of a module", VHDL, P, "hsync => '0'", "hsink => '0'", "i_csync connects hsink"),
    ("an instance with a wrong parameter of a module", VHDL, P, "LENGTH => 5", "WIDTH => 5", "part.vhd:38"),
    ("an instance without an input of a module", VHDL, P, "hsync => '0', ", "", "part.vhd:38"),
    ("a unit that only another board has", ("nvc",), "M2M/vhdl/top_r3.vhd", "i_vendor : entity work.vendor generic", "i_top : entity work.mega65_r6 generic", "top_r3.vhd"),
    ("no Verilog", ("iverilog",), F, "input clk;", "input clk clk;", "filter.v"),
    ("a wrong name in Verilog", ("iverilog",), F, ".d(d), .q", ".e(d), .q", "is not a port of s"),
    ("a file that only Verilog uses is not in the projects", ("iverilog",), XPR, FILE.format("M2M/vhdl/stage.v", ""), "", "Unknown module type: stage"),
    ("a wrong port of a VHDL entity in Verilog", ("iverilog",), F, ".CLK(clk)", ".CLOCK(clk)", "is not a port of m"),
    ("a wrong generic of a VHDL entity in Verilog", ("iverilog",), F, ".DEPTH(3)", ".HEIGHT(3)", "HEIGHT"),
    ("a VHDL entity that Verilog uses is not in the projects", ("iverilog",), XPR, FILE.format("M2M/vhdl/marker.vhd", ' SFType="VHDL2008"'), "",
     "Unknown module type: marker"),
    ("an unknown kind of file", ("nvc", "iverilog"), XPR, "r{0}.xdc", "core.xci", "nobody checks M2M/core.xci"),
    ("a file that nobody can read and that is not in the list", VHDL, LIST, "{1:<10}M2M/vhdl/vendor.vhd  a syntax of its own\n", "", "vendor.vhd"),
    ("the same in Verilog", ("iverilog",), LIST, "iverilog  M2M/vhdl/vendor.sv   a syntax of its own\n", "", "vendor.sv"),
    ("a readable file in the list", VHDL, "M2M/vhdl/vendor.vhd", "   vendor syntax;\n", "", "vendor.vhd is readable"),
    ("a readable Verilog file in the list", ("iverilog",), "M2M/vhdl/vendor.sv", "   vendor syntax here;\n", "", "vendor.sv is readable"),
    ("a file of the list that is in no project", ("nvc",), LIST, "nvc       M2M/vhdl/vendor.vhd", "nvc       M2M/vhdl/vendor2.vhd", "vendor2.vhd is in the list of exceptions, but in no project"),
    # csync.sv does the same outside of a generate block, and there Vivado takes the right signal
    ("a generate block uses a signal above its declaration", ("iverilog",), F, "marker #",
     "/* a comment\n */ wire [1:0] y;\ngenerate genvar i;\nfor (i = 0; i < 2; i = i + 1) begin : g\n   assign y[i] = any;\nend\nendgenerate\n"
     "wire any;\nassign any = d[0];\nmarker #", "filter.v:10: a generate block uses any above its declaration"),
    ("no reason", ("nvc",), LIST, "ghdl      M2M/vhdl/vendor.vhd  a syntax of its own", "ghdl      M2M/vhdl/vendor.vhd", "unchecked.txt:3"),
)


def write_repository(root):
    """Return {path: text}."""
    files = {"M2M/font/font.rom": "0000\n", "M2M/core.xci": "\n", LIST: EXCEPTIONS}
    for board in "36":
        entries = ""
        for pattern, text in SOURCES.items():
            name = pattern.format(board)
            files[name] = text.format(board) if name != pattern else text
            if board == "6" or not name.endswith("dac.vhd"):
                entries += FILE.format(name, ' SFType="VHDL2008"' if name.endswith(".vhd") else "")
        files[XPR.format(board)] = (
            '<Project>\n  <FileSets>\n    <FileSet Name="sources_1" Type="DesignSrcs">\n' + entries +
            '      <Config>\n        <Option Name="TopModule" Val="mega65_r' + board + '"/>\n      </Config>\n'
            "    </FileSet>\n  </FileSets>\n</Project>\n")
    for name, text in files.items():
        os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
        with open(os.path.join(root, name), "w") as f:
            f.write(text)
    return files


def run(root, tool):
    """Run the script in this process, because starting Python for every case takes time. Return its
    status and what it prints."""
    del check_sources.errors[:], check_xpr.errors[:]
    sys.argv[1:] = [os.path.join(root, LIST), "--tool", tool, "--root", root]
    with contextlib.redirect_stdout(io.StringIO()) as output:
        try:
            status = check_sources.main()
        except SystemExit as stop:                      # a text is the message, and the status is 1
            print(stop.code)
            status = 1
    return status, output.getvalue()


def main():
    failed = []
    for tool in sys.argv[1:]:
        for name, tools, path, old, new, message in (("no mistake", (tool,), "", "", "", None),) + CASES:
            if tool not in tools:
                continue
            root = tempfile.mkdtemp(prefix="m2m-test-sources.")
            changes = 0
            try:
                files = write_repository(root)
                for board in "36" if "{0}" in path else "3" if path else "":
                    source = path.format(board)
                    text, wanted = files[source], old.format(board, tool)
                    changes += text.count(wanted) == 1
                    with open(os.path.join(root, source), "w") as f:
                        f.write(text.replace(wanted, new.format(board)))
                status, output = run(root, tool)
            finally:
                shutil.rmtree(root)
            last = output.splitlines()[-1] if output else ""
            if message is None:
                good = status == 0 and last == "RESULT: PASS" and (changes or not path)
            else:
                good = status == 1 and last.startswith("RESULT: FAIL ") and message in output and changes
            print("{0} {1}: {2}: {3}".format("ok  " if good else "BAD ", tool, name, last))
            if not good:
                failed.append("{0}: {1}".format(tool, name))
                print("     " + output.replace("\n", "\n     "))
    print("RESULT: FAIL " + ", ".join(failed) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
