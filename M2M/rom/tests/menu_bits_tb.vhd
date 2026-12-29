----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Runs the ROM of menu_bits_test.asm in the real QNICE and looks at the result:
-- the word in control_d_o, and the bits of the menu in control_m_o. See
-- menu_bits_test.py.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity menu_bits_tb is
generic (
   G_ROM     : string;                             -- ROM file
   G_TIMEOUT : natural := 200000                   -- in microseconds
);
end entity menu_bits_tb;

architecture sim of menu_bits_tb is

   type idx_array is array (natural range <>) of natural;
   constant C_IDX       : idx_array := (0, 15, 16, 255, 256, 300, 511);   -- TB_IDX in menu_bits_test.asm

   signal clk           : std_logic := '0';
   signal reset_n       : std_logic := '0';
   signal done          : boolean := false;
   signal control_d     : std_logic_vector(255 downto 0);
   signal control_m     : std_logic_vector(511 downto 0);

begin

   clk <= not clk after 10 ns when not done;      -- 50 MHz

   dut : entity work.QNICE
      generic map (
         G_FIRMWARE        => G_ROM,
         G_VGA_DX          => 720,
         G_VGA_DY          => 576,
         G_FONT_DX         => 16,
         G_FONT_DY         => 16
      )
      port map (
         clk50_i           => clk,
         reset_n_i         => reset_n,
         uart_rxd_i        => '1',
         uart_txd_o        => open,
         sd_reset_o        => open,
         sd_clk_o          => open,
         sd_mosi_o         => open,
         sd_miso_i         => '1',
         sd_cd_i           => '1',
         sd2_reset_o       => open,
         sd2_clk_o         => open,
         sd2_mosi_o        => open,
         sd2_miso_i        => '1',
         sd2_cd_i          => '1',
         csr_reset_o       => open,
         csr_pause_o       => open,
         csr_osm_o         => open,
         csr_keyboard_o    => open,
         csr_joy1_o        => open,
         csr_joy2_o        => open,
         osm_xy_o          => open,
         osm_dxdy_o        => open,
         ascal_mode_i      => (others => '0'),
         ascal_mode_o      => open,
         keys_n_i          => (others => '1'),
         control_d_o       => control_d,
         control_m_o       => control_m,
         special_i         => (others => '0'),
         general_i         => (others => '0'),
         ramrom_dev_o      => open,
         ramrom_addr_o     => open,
         ramrom_data_o     => open,
         ramrom_data_i     => (others => '0'),
         ramrom_ce_o       => open,
         ramrom_wait_i     => '0',
         ramrom_we_o       => open
      );

   stim : process
      variable expected : std_logic_vector(511 downto 0);
   begin
      reset_n <= '0';
      wait for 200 ns;
      reset_n <= '1';

      wait until control_d(15 downto 0) /= x"0000" for G_TIMEOUT * 1 us;
      wait for 100 ns;

      expected := (others => '0');
      for i in C_IDX'range loop
         expected(C_IDX(i)) := '1';
      end loop;

      assert control_d(15 downto 0) /= x"0000"
         report "the program did not come to an end" severity failure;
      assert control_d(15 downto 0) = x"600D"
         report "the result of the program is " & to_hstring(control_d(15 downto 0)) severity failure;
      assert control_m = expected
         report "the bits of the menu are " & to_hstring(control_m) severity failure;
      report "menu_bits_tb: done";
      done <= true;
      wait;
   end process;

end architecture sim;
