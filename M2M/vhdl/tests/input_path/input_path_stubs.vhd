----------------------------------------------------------------------------------------------------
-- Stand-ins for the entities inside of framework.vhd that feed the input path. run.py cuts the entity
-- declarations out of the real files; these bodies replace the real ones.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

architecture test of clk_m2m is
   signal qnice_clk : std_logic := '0';
begin
   qnice_clk         <= not qnice_clk after 10 ns;          -- 50 MHz
   qnice_clk_o       <= qnice_clk;
   qnice_rst_o       <= '0';
   hr_clk_o          <= '0';
   hr_clk_del_o      <= '0';
   hr_delay_refclk_o <= '0';
   hr_rst_o          <= '0';
   audio_clk_o       <= '0';
   audio_rst_o       <= '0';
   sys_pps_o         <= '0';
end architecture test;

use work.input_path_pkg.all;

architecture test of QNICE is
begin
   csr_reset_o    <= qnice_csr(0);
   csr_pause_o    <= qnice_csr(1);
   csr_keyboard_o <= qnice_csr(2);
   csr_joy1_o     <= qnice_csr(3);
   csr_joy2_o     <= qnice_csr(4);
   control_m_o    <= qnice_osm(control_m_o'range);
   control_d_o    <= qnice_gp_reg;
end architecture test;

use work.input_path_pkg.all;

architecture test of mouse_input is
begin
   pota_x      <= unsigned(paddle_pins( 7 downto  0));
   pota_y      <= unsigned(paddle_pins(15 downto  8));
   potb_x      <= unsigned(paddle_pins(23 downto 16));
   potb_y      <= unsigned(paddle_pins(31 downto 24));
   paddle_type <= atari_paddles_b & atari_paddles_a;
end architecture test;

use work.input_path_pkg.all;

architecture test of m2m_keyb is
begin
   mega_key_n_o <= mega_key_n;
end architecture test;

use work.input_path_pkg.all;

architecture test of rtc_wrapper is
begin
   rtc_o <= qnice_rtc;
end architecture test;
