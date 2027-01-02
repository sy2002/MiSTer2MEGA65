----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Runs the ROM of hdmi_filters_test.asm in the real QNICE, together with the real
-- qnice_wrapper.vhd. The testbench stands for the scaler: it stores what the
-- firmware writes into the memory for the filter tables. When the firmware
-- reports the end of a step, it prints one line:
--
--    <step> <mode of the scaler> <number of writes> <512 words of the memory>
--
-- See hdmi_filters_test.py, which also gives all inputs of qnice_wrapper a
-- default value: only the ones that matter are here.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity hdmi_filters_tb is
generic (
   G_TIMEOUT : natural := 100                      -- in milliseconds
);
end entity hdmi_filters_tb;

architecture sim of hdmi_filters_tb is

   type poly_t is array (0 to 1023) of std_logic_vector(15 downto 0);

   signal clk           : std_logic := '0';
   signal rst           : std_logic := '1';
   signal ended         : boolean := false;        -- the firmware has written its last word
   signal done          : boolean := false;

   signal gp_reg        : std_logic_vector(255 downto 0);
   signal addr          : std_logic_vector(27 downto 0);
   signal data_from_cpu : std_logic_vector(15 downto 0);
   signal poly_wr       : std_logic;
   signal ascal_mode    : std_logic_vector(4 downto 0);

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
         -- What the core wants: bicubic, and the polyphase mode has priority
         qnice_ascal_mode_i      => "11",
         qnice_ascal_polyphase_i => '1',
         qnice_ascal_mode_o      => ascal_mode,
         qnice_poly_wr_o         => poly_wr,
         qnice_gp_reg_o          => gp_reg,
         qnice_ramrom_addr_o     => addr,
         qnice_ramrom_data_out_o => data_from_cpu
      ); -- dut

   -- The scaler takes the tables at the rising edge of the clock, and it uses ten
   -- bits of the address and of the data (framework.vhd)
   p_scaler : process (clk)
      variable poly   : poly_t := (others => x"FFFF");
      variable writes : natural := 0;
      variable step   : std_logic_vector(15 downto 0) := x"0000";
      variable text   : line;
   begin
      if rising_edge(clk) and rst = '0' then
         if poly_wr = '1' then
            poly(to_integer(unsigned(addr(9 downto 0)))) := "000000" & data_from_cpu(9 downto 0);
            writes := writes + 1;
         end if;

         if gp_reg(15 downto 0) /= step then
            step := gp_reg(15 downto 0);
            write(text, to_hstring(step) & " " & to_hstring("000" & ascal_mode) & " " & to_string(writes));
            for i in 0 to 511 loop
               write(text, " " & to_hstring(poly(i)));
            end loop;
            writeline(output, text);
            writes := 0;
            ended  <= step(15) = '1' or step = x"600D";
         end if;
      end if;
   end process p_scaler;

   p_control : process
   begin
      wait for 200 ns;
      rst <= '0';
      wait until ended for G_TIMEOUT * 1 ms;
      assert ended report "the firmware did not come to an end" severity error;
      done <= true;
      wait;
   end process p_control;

end architecture sim;
