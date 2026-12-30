----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Runs the firmware of strrom_sim_test.asm on the real QNICE CPU, with the real
-- device decoder and the real string ROM of qnice_wrapper.vhd. What the firmware
-- prints goes to the standard output. See strrom_sim_test.py, which also gives
-- all inputs of qnice_wrapper a default value: only the ones that matter are here.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

-- The UART of QNICE without a serial line: always ready, and it prints each
-- character at once. The real one needs 4752 clock cycles per character.
architecture print of bus_uart is
begin
   tx           <= '1';
   cts          <= '0';
   uart_cpu_ws  <= '0';
   cpu_data_out <= x"0002" when uart_en = '1' and uart_we = '0' and uart_reg = "01"     -- status: ready to transmit
              else x"0000";

   p_print : process (clk)
      variable char : character;
      variable text : line;
   begin
      if rising_edge(clk) and uart_en = '1' and uart_we = '1' and uart_reg = "11" then
         char := character'val(to_integer(unsigned(cpu_data_in(7 downto 0))));
         if char = LF then
            writeline(output, text);
         else
            write(text, char);
         end if;
      end if;
   end process p_print;
end architecture print;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity strrom_sim_tb is
generic (
   G_TIMEOUT : natural := 20                       -- in milliseconds, three times of what it needs
);
end entity strrom_sim_tb;

architecture sim of strrom_sim_tb is

   -- The device of the testbench (TB_DEV, TB_WIN) has this text in its window
   constant C_TEXT      : string := "Text of a device" & NUL;

   type vram_t is array (natural range <>) of std_logic_vector(15 downto 0);

   signal clk           : std_logic := '0';
   signal rst           : std_logic := '1';
   signal done          : boolean := false;

   signal gp_reg        : std_logic_vector(255 downto 0);
   signal dev           : std_logic_vector(15 downto 0);
   signal addr          : std_logic_vector(27 downto 0);
   signal data_from_cpu : std_logic_vector(15 downto 0);
   signal data_to_cpu   : std_logic_vector(15 downto 0) := x"EEEE";
   signal vram          : vram_t(0 to 4095) := (others => (others => '0'));
   signal vram_data     : std_logic_vector(15 downto 0) := x"0000";
   signal vram_we       : std_logic;

begin

   clk <= not clk after 10 ns when not done;       -- 50 MHz

   dut : entity work.qnice_wrapper
      generic map (
         G_BOARD                 => "MEGA65_R6"
      )
      port map (
         clk_i                   => clk,
         rst_i                   => rst,
         uart_rxd_i              => '1',
         sd_cd_i                 => '1',
         sd2_cd_i                => '1',
         qnice_gp_reg_o          => gp_reg,
         qnice_vram_data_i       => vram_data,
         qnice_vram_we_o         => vram_we,
         qnice_ramrom_dev_o      => dev,
         qnice_ramrom_addr_o     => addr,
         qnice_ramrom_data_out_o => data_from_cpu,
         qnice_ramrom_data_in_i  => data_to_cpu
      ); -- dut

   -- QNICE reads and writes at the falling clock edge
   p_devices : process (clk)
      variable index : natural;
   begin
      if falling_edge(clk) and rst = '0' then
         index := to_integer(unsigned(addr(11 downto 0)));
         if vram_we = '1' then
            vram(index) <= data_from_cpu;
         end if;
         vram_data <= vram(index);

         if dev = x"0100" and addr(27 downto 12) = x"0123" and index < C_TEXT'length then
            data_to_cpu <= std_logic_vector(to_unsigned(character'pos(C_TEXT(index + 1)), 16));
         else
            data_to_cpu <= x"EEEE";
         end if;
      end if;
   end process p_devices;

   p_control : process
   begin
      wait for 200 ns;
      rst <= '0';
      wait until gp_reg(15 downto 0) = x"600D" for G_TIMEOUT * 1 ms;
      assert gp_reg(15 downto 0) = x"600D"
         report "the firmware did not come to an end" severity error;
      done <= true;
      wait;
   end process p_control;

end architecture sim;
