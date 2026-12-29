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

architecture test of qnice_wrapper is
begin
   qnice_csr_reset_o       <= qnice_csr(0);
   qnice_csr_pause_o       <= qnice_csr(1);
   qnice_csr_keyboard_on_o <= qnice_csr(2);
   qnice_csr_joy1_on_o     <= qnice_csr(3);
   qnice_csr_joy2_on_o     <= qnice_csr(4);
   qnice_osm_control_m_o   <= qnice_osm(qnice_osm_control_m_o'range);
   qnice_gp_reg_o          <= qnice_gp_reg;
   qnice_pot1_x_n_o        <= unsigned(qnice_paddles( 7 downto  0));
   qnice_pot1_y_n_o        <= unsigned(qnice_paddles(15 downto  8));
   qnice_pot2_x_n_o        <= unsigned(qnice_paddles(23 downto 16));
   qnice_pot2_y_n_o        <= unsigned(qnice_paddles(31 downto 24));
end architecture test;

use work.input_path_pkg.all;

architecture test of rtc_wrapper is
begin
   rtc_o <= qnice_rtc;
end architecture test;
