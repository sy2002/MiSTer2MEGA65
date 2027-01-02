#!/usr/bin/env python3
"""Test of check.py: it accepts a small design with four tops, and it finds each mistake that is
put into a copy of this design.

    test_check.py [part of the name of a case]

The design contains the legal constructs that are easy to misread: a signal that is read only
on the left of "<=" in a comparison, a signal that a component drives, aliases, functions and
procedures in front of the "begin" of the architecture or of a process, a process without
statements, generate statements that share the work for one signal, local signals with the same
name, qualified expressions, an array of vectors, a generate statement that is on for some values
of an index only, a vector with an initial value for the bits without a driver, and the different
ways to write get_ports.

Needs GHDL. The last line is "RESULT: PASS" or "RESULT: FAIL ...".

MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
"""

import contextlib
import io
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import check as board_tops  # noqa: E402

FRAMEWORK = """library ieee;
use ieee.std_logic_1164.all;

library xpm;
use xpm.vcomponents.all;

entity framework is
generic (
   G_BOARD       : string
);
port (
   clk_i         : in    std_logic;
   sda_io        : inout std_logic;
   main_data_o   : out   std_logic_vector(7 downto 0);
   main_ready_i  : in    std_logic
);
end entity framework;

architecture synthesis of framework is
   signal data   : std_logic_vector(7 downto 0);
   signal ready  : std_logic;
   signal unused : std_logic;
begin
   i_inner : entity work.inner
      port map (
         clk_i                  => clk_i,
         enable_i               => ready,
         std_logic_vector(data_o) => data
      );

   i_ready : xpm_cdc_single
      port map (src_clk => '0', src_in => main_ready_i, dest_clk => clk_i, dest_out => ready);

   main_data_o <= data;
   sda_io      <= '0' when ready = '1' else 'Z';
   sda_io      <= 'Z';
end architecture synthesis;
"""

INNER = """library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity inner is
port (
   clk_i    : in  std_logic;
   enable_i : in  std_logic;
   data_o   : out unsigned(7 downto 0)
);
end entity inner;

architecture synthesis of inner is
begin
   data_o <= (others => enable_i);
end architecture synthesis;
"""

MAIN = """library ieee;
use ieee.std_logic_1164.all;

entity main is
port (
   data_i        : in  std_logic_vector(7 downto 0);
   audio_o       : out std_logic_vector(7 downto 0)
);
end entity main;

architecture synthesis of main is
begin
   audio_o <= data_i;
end architecture synthesis;
"""

CORE = """library ieee;
use ieee.std_logic_1164.all;

entity MEGA65_Core is
generic (
   G_BOARD       : string
);
port (
   clk_i         : in  std_logic;
   main_data_i   : in  std_logic_vector(7 downto 0);
   f_wdata_o     : out std_logic;
   f_wgate_o     : out std_logic;
   main_ready_o  : out std_logic;
   main_led_o    : out std_logic
);
end entity MEGA65_Core;

architecture synthesis of MEGA65_Core is
begin
   f_wdata_o  <= '1';
   f_wgate_o  <= '1';
   main_led_o <= main_data_i(0);
   p_ready : process (clk_i)
   begin
      if rising_edge(clk_i) then
         main_ready_o <= '0';
         if main_data_i <= x"03" then
            main_ready_o <= '1';
         end if;
      end if;
   end process p_ready;
end architecture synthesis;
"""

TOP = """library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity mega65_r3 is
port (
   clk_i         : in    std_logic;
   Button_i      : in    std_logic;
   sda_io        : inout std_logic;
   leds_o        : out   std_logic_vector(3 downto 0);
   f_wdata_o     : out   std_logic;
   f_wgate_o     : out   std_logic;
   spare_o       : out   std_logic := '0'
);
end entity mega65_r3;

architecture synthesis of mega65_r3 is
   function invert(value : std_logic) return std_logic is
      variable result : std_logic;
   begin
      if value = '1' then
         result := '0';
      else
         result := '1';
      end if;
      return result;
   end function invert;

   procedure copy(signal source : in std_logic; signal target : out std_logic) is
   begin
      target <= source;
   end procedure copy;

   procedure nothing is begin end procedure nothing;

   signal main_data   : std_logic_vector(7 downto 0);
   signal main_ready  : std_logic;
   signal main_led    : std_logic;
   signal counter     : unsigned(3 downto 0) := (others => '0');
   signal button      : std_logic;
   signal branch      : std_logic;
   signal parity      : std_logic;
   signal nibbles     : std_logic_vector(7 downto 0);
   signal copied      : std_logic;
   signal toggle      : std_logic := '0';
   signal pair        : std_logic_vector(1 downto 0);
   signal level       : std_logic_vector(1 downto 0);
   signal low         : std_logic;
   signal audio_reset : std_logic;
   signal pads        : std_logic_vector(1 downto 0);
   alias pad_low      : std_logic is pads(0);
   alias pad_high     : std_logic is pads(1);
   type t_words is array (natural range <>) of std_logic_vector;
   signal words       : t_words(1 downto 0)(31 downto 0);
   signal marks       : std_logic_vector(7 downto 0);
   signal fixed       : std_logic_vector(3 downto 0) := "0010";
 begin
   p_empty : process (clk_i)
   begin
      -- counter <= (others => '0');
   end process p_empty;

   i_framework : entity work.framework
      generic map (
         G_BOARD       => "MEGA65_R3"
      )
      port map (
         clk_i         => clk_i,
         sda_io        => sda_io,
         main_data_o   => main_data,
         main_ready_i  => main_ready
      );

   CORE : entity work.MEGA65_Core
      generic map (
         G_BOARD       => "MEGA65_R3"
      )
      port map (
         clk_i         => clk_i,
         main_data_i   => main_data,
         f_wdata_o     => f_wdata_o,
         f_wgate_o     => F_WGATE_O,
         main_ready_o  => main_ready,
         main_led_o    => main_led
      );

   i_button : xpm_cdc_single
      port map (src_clk => '0', src_in => Button_i, dest_clk => clk_i, dest_out => button);

   p_count : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if button = '1' then
            counter <= counter + 1;
         end if;
      end if;
   end process p_count;

   gen_branch : if true generate
      branch <= invert(main_led);
   else generate
      branch <= main_led;
   end generate gen_branch;

   -- These two exclude each other, and only a reader of the conditions can know it
   gen_even : if main_data'length mod 2 = 0 generate
      signal local : std_logic;
   begin
      local  <= main_data(0);
      parity <= local;
   end generate gen_even;
   gen_odd : if main_data'length mod 2 /= 0 generate
      signal local : std_logic;
   begin
      local  <= main_data(1);
      parity <= local;
   end generate gen_odd;

   gen_low : for i in 0 to 3 generate
      nibbles(i) <= main_data(i);
   end generate gen_low;
   gen_high : for i in 4 to 7 generate
      nibbles(i) <= not main_data(i);
   end generate gen_high;

   copy(parity, copied);

   words(0)    <= (others => parity);
   words(1)    <= (others => '1');
   fixed(0)    <= button;
   gen_marks : for i in 0 to 15 generate
      gen_first : if i < 8 generate
         marks(i) <= words(i mod 2)(i) xor fixed(i mod 4);
      end generate gen_first;
   end generate gen_marks;

   p_toggle : process (clk_i)
      procedure change is
      begin
         toggle <= not toggle;
      end procedure change;
   begin
      if rising_edge(clk_i) and nibbles(0) = '1' then
         change;
      end if;
   end process p_toggle;

   -- Only a comparison reads this signal
   level     <= main_data(1 downto 0);
   audio_reset <= button;
   p_level : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if level <= "01" and audio_reset = '0' then
            low <= not low;
         end if;
      end if;
   end process p_level;

   pair      <= std_logic_vector'('0' & toggle);
   pad_low   <= branch xor copied;
   pad_high  <= main_led xor pair(0) xor pair(1) xor low xor marks(0);

   leds_o(0) <= '1' when counter <= x"3" else '0';
   leds_o(3 downto 1) <= pad_high & pad_low & '1';
end architecture synthesis;
"""

PINS = """# A comment with [get_ports {no_port}]
set_property -dict {PACKAGE_PIN A1  IOSTANDARD LVCMOS33} [get_ports {clk_i}];
set_property -dict {PACKAGE_PIN A2  IOSTANDARD LVCMOS33} [get_ports Button_i]
set_property -dict {PACKAGE_PIN A3  IOSTANDARD LVCMOS33} [get_ports -quiet {sda_io}]
set_property -dict {PACKAGE_PIN B0  IOSTANDARD LVCMOS33} [get_ports {leds_o[0]}]
set_property -dict {PACKAGE_PIN B1  IOSTANDARD LVCMOS33} [get_ports "leds_o[1]"]
set_property -dict {PACKAGE_PIN B2  IOSTANDARD LVCMOS33} [get_ports {leds_o[2]}]
set_property -dict {PACKAGE_PIN B3  IOSTANDARD LVCMOS33} [get_ports {leds_o[3]}]
set_property -dict {PACKAGE_PIN C1  IOSTANDARD LVCMOS33} [get_ports {spare_o}]
set_property -dict {PACKAGE_PIN C2  IOSTANDARD LVCMOS33} [get_ports {f_wdata_o}]
set_property -dict {PACKAGE_PIN C3  IOSTANDARD LVCMOS33} [get_ports {f_wgate_o}]
"""

COMMON = """create_clock -period 10.000 -name clk [get_ports {clk_i}]
set_false_path -from [get_ports [list Button_i sda_io]]
set_false_path -to [get_ports {leds_o[*] spare_o}]
set_false_path -to [get_ports leds_o]
"""

R3, R4, R5, R6 = ("M2M/vhdl/top_mega65-r{0}.vhd".format(i) for i in (3, 4, 5, 6))
FW, IN, CO = "M2M/vhdl/framework.vhd", "M2M/vhdl/inner.vhd", "CORE/vhdl/mega65.vhd"
MA = "CORE/vhdl/main.vhd"
XDC = "M2M/MEGA65-R5.xdc"

# (name, file, old text, new text, what the message contains)
STATIC = (
    ("input left out", R4, "         main_data_i   => main_data,\n", "", "CORE does not connect main_data_i"),
    ("output left out", R5, ",\n         main_led_o    => main_led\n", "\n", "CORE does not connect main_led_o"),
    ("port left out inside of the framework", FW, "         enable_i               => ready,\n", "", "does not connect enable_i"),
    ("port that does not exist", R6, "main_led_o    =>", "main_lamp_o   =>", "connects main_lamp_o"),
    ("output is open", R6, "main_led_o    => main_led", "main_led_o    => open", "nothing drives the signal main_led"),
    ("constant instead of a signal", R3, "main_ready_i  => main_ready", "main_ready_i  => '1'", "nothing reads the signal main_ready"),
    # The reset of the audio output is the one signal that R3 may leave unread
    ("a signal that R3 has no use for", R3, " and audio_reset = '0'", "", None),
    ("the same signal on another board", R4, " and audio_reset = '0'", "", "nothing reads the signal audio_reset"),
    ("wrong board", R5, "G_BOARD       => \"MEGA65_R5\"\n      )\n      port map (\n         clk_i         => clk_i,\n         sda_io",
     "G_BOARD       => \"MEGA65_R4\"\n      )\n      port map (\n         clk_i         => clk_i,\n         sda_io", "G_BOARD of i_framework"),
    ("two floppy pins swapped", R6, "f_wdata_o     => f_wdata_o,\n         f_wgate_o     => F_WGATE_O",
     "f_wdata_o     => f_wgate_o,\n         f_wgate_o     => f_wdata_o", "CORE connects the floppy port f_wdata_o to f_wgate_o"),
    ("inout became out", R4, "sda_io        : inout", "sda_io        : out  ", "sda_io has the direction out"),
    ("inout became out in the framework", FW, "sda_io        : inout", "sda_io        : out  ", "sda_io has the direction out"),
    ("name without a direction", CO, "main_led_o    :", "main_led      :", "main_led has the direction out"),
    ("output of main without a driver", MA, "   audio_o <= data_i;\n", "", "main.vhd: nothing drives the output audio_o"),
    ("bit of an output of main without a driver", MA, "audio_o <= data_i", "audio_o(6 downto 0) <= data_i(6 downto 0)", "main.vhd: nothing drives bit 7 of the output audio_o"),
    ("output of the core without a driver", CO, "   main_led_o <= main_data_i(0);\n", "", "mega65.vhd: nothing drives the output main_led_o"),
    ("output of the framework without a driver", FW, "   main_data_o <= data;\n", "", "nothing drives the output main_data_o"),
    ("output of a top without a driver", R3, "   spare_o       : out   std_logic := '0'", "   spare_o       : out   std_logic", "nothing drives the output spare_o"),
    ("input of the framework that nothing reads", FW, "src_in => main_ready_i", "src_in => '1'", "nothing reads the input main_ready_i"),
    ("two drivers in a top", R5, "   pad_low   <= branch", "   main_led  <= '0';\n   pad_low   <= branch", "main_led has two drivers"),
    ("two drivers through an alias", R5, "   pad_low   <= branch", "   pads(0)   <= '0';\n   pad_low   <= branch", "pads has two drivers"),
    ("two drivers in one line", R5, "   pad_low   <= branch", "   pads(0) <= '0'; pads(0) <= '1';\n   pad_low   <= branch", "pads has two drivers"),
    ("two drivers, one inside of a generate statement", R5, "   pad_low   <= branch", "   parity    <= '0';\n   pad_low   <= branch", "parity has two drivers"),
    ("two outputs of an instance on one signal", R5, "main_led_o    => main_led", "main_led_o    => main_ready", "main_ready has two drivers"),
    ("two drivers of a slice", R6, "leds_o(3 downto 1)", "leds_o(3 downto 0)", "leds_o has two drivers"),
    ("two drivers in the core", CO, "   p_ready : process", "   main_ready_o <= '0';\n   p_ready : process", "main_ready_o has two drivers"),
    ("two drivers, one is a component", R4, "   p_count : process", "   button <= '0';\n   p_count : process", "button has two drivers"),
    ("a bit of an output without a driver", R4, "leds_o(3 downto 1) <= pad_high & pad_low & '1'", "leds_o(2 downto 1) <= pad_low & '1'",
     "nothing drives bit 3 of the output leds_o"),
    ("bits of a signal without a driver", R4, "   pad_high  <=", "   leds_o(3) <=", "nothing drives bit 1 of the signal pads"),
    ("a branch without a driver", R4, "      branch <= main_led;\n", "", "the signal branch has no driver in some branch of the generate statement in line"),
    ("no branch for the other case", R4, "   else generate\n      branch <= main_led;\n", "", "the signal branch has no driver in some branch"),
    ("an output of the core on one board only", CO, "   main_led_o <= main_data_i(0);\n",
     "   gen_r6 : if G_BOARD = \"MEGA65_R6\" generate\n      main_led_o <= main_data_i(0);\n   end generate gen_r6;\n", "the output main_led_o has no driver in some branch"),
    ("a local signal without a driver", R4, "      local  <= main_data(1);\n", "", "nothing drives the signal local (declared in line"),
    ("a local signal without a reader", R4, "      parity <= local;\n   end generate gen_odd;", "      parity <= '1';\n   end generate gen_odd;", "nothing reads the signal local (declared in line"),
    ("G_BOARD without its name", R5, "G_BOARD       => \"MEGA65_R5\"\n      )\n      port map (\n         clk_i         => clk_i,\n         sda_io",
     "\"MEGA65_R4\"\n      )\n      port map (\n         clk_i         => clk_i,\n         sda_io", "i_framework does not name the generic G_BOARD"),
    ("pin of the debug header with the wrong direction", R6, "   Button_i      : in    std_logic;", "   Button_i      : in    std_logic;\n   dbg_io_11     : out   std_logic := '0';",
     "dbg_io_11 has the direction out"),
    ("pin used twice", XDC, "PACKAGE_PIN A2", "PACKAGE_PIN A1", "pin A1 belongs to"),
    ("second pin for a port", XDC, "{leds_o[2]}", "{leds_o[3]}", "second pin for leds_o[3]"),
    ("no pin", XDC, "{spare_o}", "{clk_i}", "no pin for spare_o"),
    ("no I/O standard", XDC, "A2  IOSTANDARD LVCMOS33", "A2 ", "no I/O standard for Button_i"),
    ("port name in the wrong case", XDC, "Button_i", "button_i", "has no port button_i"),
    ("wrong name behind an option", XDC, "-quiet {sda_io}", "-quiet {scl_io}", "has no port scl_io"),
    ("wrong name in a list", "M2M/common.xdc", "[list Button_i sda_io]", "[list Button_i sdb_io]", "has no port sdb_io"),
    ("wrong name in quotes", XDC, "\"leds_o[1]\"", "\"led_o[1]\"", "has no port led_o[1]"),
)
# GHDL looks only at the board that the message names, because one board is enough and takes less time
WITH_GHDL = (
    ("wrong width of a port", CO, "main_data_i   : in  std_logic_vector(7", "main_data_i   : in  std_logic_vector(6", "top_mega65-r3.vhd: GHDL"),
    ("wrong type of a signal", R4, "signal main_ready  : std_logic", "signal main_ready  : bit", "top_mega65-r4.vhd: GHDL"),
    ("wrong width of an assignment", R6, "leds_o(3 downto 1) <= pad_high & pad_low & '1'", "leds_o(3 downto 1) <= pad_high & pad_low", "top_mega65-r6.vhd: GHDL"),
    ("wrong width inside of the framework", IN, "data_o   : out unsigned(7", "data_o   : out unsigned(8", "framework.vhd in top_mega65-r5.vhd: GHDL"),
)


def write_design(root):
    files = {FW: FRAMEWORK, IN: INNER, CO: CORE, MA: MAIN, "M2M/common.xdc": COMMON, "CORE/CORE.xdc": "# empty\n"}
    for board in "3456":
        files["M2M/vhdl/top_mega65-r{0}.vhd".format(board)] = \
            TOP.replace("mega65_r3", "mega65_r" + board).replace("MEGA65_R3", "MEGA65_R" + board)
        files["M2M/MEGA65-R{0}.xdc".format(board)] = PINS
    for name, text in files.items():
        os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
        with open(os.path.join(root, name), "w") as f:
            f.write(text)
    return files


def check(root, boards, *options):
    """Run check.py in this process, because starting Python for every case takes longer than the case."""
    del board_tops.errors[:]
    board_tops.BOARDS = boards
    sys.argv[1:] = ["--root", root] + list(options)
    with contextlib.redirect_stdout(io.StringIO()) as output:
        status = board_tops.main()
    return status, output.getvalue()


def main():
    wanted = sys.argv[1] if len(sys.argv) > 1 else ""
    all_boards = board_tops.BOARDS
    failed = []
    cases = [("the design without a mistake", None, None, None, None, True)]
    cases += [case + (False,) for case in STATIC] + [case + (True,) for case in WITH_GHDL]
    for name, path, old, new, message, ghdl in cases:
        if wanted not in name:
            continue
        root = tempfile.mkdtemp(prefix="m2m-test-check.")
        try:
            files = write_design(root)
            if path:
                if files[path].count(old) != 1:
                    failed.append(name)
                    print("BAD  {0}: the text to change is there {1} times".format(name, files[path].count(old)))
                    continue
                with open(os.path.join(root, path), "w") as f:
                    f.write(files[path].replace(old, new))
            boards = [board for board in all_boards if ghdl and message and board in message] or all_boards
            status, output = check(root, boards, *([] if ghdl else ["--without-ghdl"]))
        finally:
            shutil.rmtree(root)
        last = output.splitlines()[-1] if output else ""
        good = (status == 0 and last == "RESULT: PASS") if message is None else (status == 1 and message in output)
        print("{0} {1}: {2}".format("ok  " if good else "BAD ", name, last))
        if not good:
            failed.append(name)
            print("     " + output.replace("\n", "\n     "))
    print("RESULT: FAIL {0}".format(", ".join(failed)) if failed else "RESULT: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
