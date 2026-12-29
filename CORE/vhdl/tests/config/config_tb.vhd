----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test bench for the menu tables of config.vhd and for the switch RESET_KEEP:
-- reads them like QNICE does and prints one line per table: the selector and
-- then the words.
--
-- config_test.py runs it and judges the output.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.textio.all;

entity config_tb is
   generic (
      G_LINES : natural       -- number of menu lines
   );
end entity config_tb;

architecture sim of config_tb is

   type natural_vector is array (natural range <>) of natural;

   -- Tables with one word per menu line
   constant C_TABLES : natural_vector := (16#0301#, 16#0302#, 16#0303#, 16#0304#, 16#0306#, 16#0307#,
                                          16#0310#, 16#0311#, 16#0313#);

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

   p_test : process
      variable l : line;

      procedure read_word(selector : natural; index : natural) is
      begin
         address <= std_logic_vector(to_unsigned(selector, 16)) & std_logic_vector(to_unsigned(index, 12));
         wait for 10 ns;
         clk <= '1';
         wait for 10 ns;
         clk <= '0';          -- config.vhd works with the falling edge
         wait for 10 ns;
         write(l, ' ');
         hwrite(l, data);
      end procedure read_word;

      procedure start_line(selector : natural) is
      begin
         hwrite(l, std_logic_vector(to_unsigned(selector, 16)));
         write(l, string'(" :"));
      end procedure start_line;

   begin
      for t in C_TABLES'range loop
         start_line(C_TABLES(t));
         for i in 0 to G_LINES - 1 loop
            read_word(C_TABLES(t), i);
         end loop;
         writeline(output, l);
      end loop;

      -- The number of lines, and the format of the dependencies
      start_line(16#0305#);
      read_word(16#0305#, 0);
      writeline(output, l);
      start_line(16#0313#);
      read_word(16#0313#, 4095);
      writeline(output, l);

      -- RESET_KEEP
      start_line(16#0110#);
      read_word(16#0110#, 16);
      writeline(output, l);
      wait;
   end process p_test;

end architecture sim;
