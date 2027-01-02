----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Prints what config.vhd and globals.vhd offer to the firmware, in the format of
-- shell_emu.c. So the firmware runs in the emulator with the real menu, the real
-- help pages and the real settings of the core.
--
-- shell_emu.py runs it.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.textio.all;

library work;
use work.globals.all;

entity shell_devices is
   generic (
      G_LINES   : natural;    -- OPTM_SIZE
      G_TOPICS  : natural;    -- WHS_RECORDS
      G_PAGES   : natural     -- WHS_MAX_PAGES
   );
end entity shell_devices;

architecture sim of shell_devices is

   type natural_vector is array (natural range <>) of natural;

   -- Selectors of config.vhd: strings, tables with one word per menu line, and single words
   constant C_STRINGS : natural_vector := (16#0100#, 16#0101#, 16#0200#, 16#0300#, 16#0308#, 16#030A#, 16#0312#);
   constant C_TABLES  : natural_vector := (16#0301#, 16#0302#, 16#0303#, 16#0304#, 16#0306#, 16#0307#, 16#0310#, 16#0311#, 16#0313#);

   constant C_CONFIG  : natural := 16#0002#;
   constant C_SYSINFO : natural := 16#00FF#;
   constant C_BOARD   : string  := "MEGA65_R6";

   signal clk     : std_logic := '0';
   signal address : std_logic_vector(27 downto 0) := (others => '0');
   signal data    : std_logic_vector(15 downto 0);

begin

   i_config : entity work.config
      port map (
         clk_i     => clk,
         address_i => address,
         data_o    => data
      );

   p_print : process
      variable l : line;

      procedure read_word(selector : natural; index : natural) is
      begin
         address <= std_logic_vector(to_unsigned(selector, 16)) & std_logic_vector(to_unsigned(index, 12));
         wait for 10 ns;
         clk <= '1';
         wait for 10 ns;
         clk <= '0';          -- config.vhd works with the falling edge
         wait for 10 ns;
      end procedure read_word;

      procedure start(device : natural; number : natural; offset : natural) is
      begin
         write(l, string'("M "));
         hwrite(l, std_logic_vector(to_unsigned(device, 16)));
         write(l, ' ');
         hwrite(l, std_logic_vector(to_unsigned(number, 16)));
         write(l, ' ');
         hwrite(l, std_logic_vector(to_unsigned(offset, 16)));
      end procedure start;

      procedure put(word : std_logic_vector(15 downto 0)) is
      begin
         write(l, ' ');
         hwrite(l, word);
      end procedure put;

      procedure print_words(selector : natural; first : natural; amount : natural) is
      begin
         start(C_CONFIG, selector, first);
         for i in first to first + amount - 1 loop
            read_word(selector, i);
            put(data);
         end loop;
         writeline(output, l);
      end procedure print_words;

      procedure print_string(selector : natural) is
      begin
         start(C_CONFIG, selector, 0);
         for i in 0 to 4094 loop
            read_word(selector, i);
            put(data);
            exit when data = x"0000";
         end loop;
         writeline(output, l);
      end procedure print_string;

      procedure print_one(number : natural; offset : natural; word : std_logic_vector(15 downto 0)) is
      begin
         start(C_SYSINFO, number, offset);
         put(word);
         writeline(output, l);
      end procedure print_one;

   begin
      for i in C_STRINGS'range loop
         print_string(C_STRINGS(i));
      end loop;
      for i in C_TABLES'range loop
         print_words(C_TABLES(i), 0, G_LINES);
      end loop;
      print_words(16#0305#, 0, 1);
      print_words(16#0309#, 0, 2);
      print_words(16#0313#, 4095, 1);
      print_words(16#0110#, 0, 32);
      for topic in 0 to G_TOPICS - 1 loop
         for page in 0 to G_PAGES - 1 loop
            print_string(16#1000# + topic * 256 + page);
            print_words(16#1000# + topic * 256 + page, 4095, 1);
         end loop;
      end loop;

      -- The device "system info" of qnice_wrapper.vhd
      print_one(16#00#, 0, std_logic_vector(to_unsigned(C_VDNUM, 16)));
      print_one(16#00#, 1, C_VD_DEVICE);
      for i in 0 to C_VDNUM - 1 loop
         print_one(16#00#, 16#100# + i, C_VD_BUFFER(i));
      end loop;
      print_one(16#20#, 0, std_logic_vector(to_unsigned(C_CRTROMS_MAN_NUM, 16)));
      print_one(16#20#, 1, std_logic_vector(to_unsigned(C_CRTROMS_AUTO_NUM, 16)));
      for i in C_CRTROMS_MAN'range loop
         print_one(16#20#, 16#100# + i, C_CRTROMS_MAN(i));
      end loop;
      for i in C_CRTROMS_AUTO'range loop
         print_one(16#20#, 16#200# + i, C_CRTROMS_AUTO(i));
      end loop;
      for i in C_CRTROMS_AUTO_NAMES'range loop
         print_one(16#20#, 16#300# + i - 1, std_logic_vector(to_unsigned(character'pos(C_CRTROMS_AUTO_NAMES(i)), 16)));
      end loop;
      for i in 16 to 17 loop                       -- VGA and HDMI: the menu fills the screen
         print_one(i, 0, std_logic_vector(to_unsigned(CHARS_DX * 256 + CHARS_DY, 16)));
         print_one(i, 1, x"0000");
         print_one(i, 2, std_logic_vector(to_unsigned(CHARS_DX * 256 + CHARS_DY, 16)));
      end loop;
      for i in C_BOARD'range loop                  -- the name of the board
         print_one(16#40#, i - 1, std_logic_vector(to_unsigned(character'pos(C_BOARD(i)), 16)));
      end loop;
      wait;
   end process p_print;

end architecture sim;
