----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: settings of the core that both outputs share arrive at the right place
--
-- The real framework.vhd and av_pipeline.vhd, with empty shells for the analog
-- and the digital pipeline. The bench sets the inputs of the framework and looks
-- at the ports of the two shells:
--
-- * the size of the menu: the lowest bit that is '1' selects it, and it stays when
--   no bit is '1', as in the moment in which the firmware changes the menu lines.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

entity tb_av_wiring is
end entity tb_av_wiring;

architecture simulation of tb_av_wiring is
begin

   i_box : entity work.framework_box;

   p_clk : process
      alias qnice_clk is <<signal .tb_av_wiring.i_box.i_framework.qnice_clk : std_logic>>;
      alias hdmi_clk  is <<signal .tb_av_wiring.i_box.i_framework.hdmi_clk  : std_logic>>;
      alias video_clk is <<signal .tb_av_wiring.i_box.video_clk_i           : std_logic>>;
   begin
      qnice_clk <= force '0';
      hdmi_clk  <= force '0';
      video_clk <= force '0';
      wait for 5 ns;
      qnice_clk <= force '1';
      hdmi_clk  <= force '1';
      video_clk <= force '1';
      wait for 5 ns;
   end process p_clk;

   p_test : process
      alias size_bits  is <<signal .tb_av_wiring.i_box.qnice_osm_cfg_scaling_i : std_logic_vector(8 downto 0)>>;
      alias video_size is <<signal .tb_av_wiring.i_box.i_framework.i_av_pipeline.i_analog_pipeline.video_osm_cfg_scaling_i : integer>>;
      alias hdmi_size  is <<signal .tb_av_wiring.i_box.i_framework.i_av_pipeline.i_digital_pipeline.hdmi_osm_cfg_scaling_i : integer>>;

      variable bad : natural := 0;

      procedure check(name : string; good : boolean) is
      begin
         if not good then
            report "FAIL " & name;
            bad := bad + 1;
         end if;
      end procedure check;

      procedure check_size(bits : std_logic_vector(8 downto 0); size : natural) is
      begin
         size_bits <= force bits;
         wait for 200 ns;
         check("menu size with the bits " & to_string(bits) & ": " & integer'image(video_size) & " on VGA, " &
               integer'image(hdmi_size) & " on HDMI, wanted " & integer'image(size),
               video_size = size and hdmi_size = size);
      end procedure check_size;
   begin
      check_size("111111111", 0);
      for size in 8 downto 0 loop
         check_size(std_logic_vector(to_unsigned(2 ** size, 9)), size);
         check_size("000000000", size);
      end loop;
      check_size("110010000", 4);

      report "CHECKED, " & integer'image(bad) & " errors";
      finish;
   end process p_test;

end architecture simulation;
