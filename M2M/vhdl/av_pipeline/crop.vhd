----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Optional crop/zoom feature used by the digital pipeline.
--
-- Nothing is cut here: we raise hblank and vblank outside of the window. ascal measures its input
-- from the blanking, so it sees a smaller picture and scales it up to the size that HDMI_VIEW asks for.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;

entity crop is
   generic (
      G_WINDOWS         : zoom_windows_t
   );
   port (
      video_crop_mode_i : in  std_logic;
      video_window_i    : in  std_logic;  -- selects one of the two windows

      -- Input video stream
      video_clk_i       : in  std_logic;
      video_rst_i       : in  std_logic;
      video_ce_i        : in  std_logic;
      video_red_i       : in  std_logic_vector(7 downto 0);
      video_green_i     : in  std_logic_vector(7 downto 0);
      video_blue_i      : in  std_logic_vector(7 downto 0);
      video_hs_i        : in  std_logic;
      video_vs_i        : in  std_logic;
      video_hblank_i    : in  std_logic;
      video_vblank_i    : in  std_logic;

      -- Output video stream
      video_ce_o        : out std_logic;
      video_red_o       : out std_logic_vector(7 downto 0);
      video_green_o     : out std_logic_vector(7 downto 0);
      video_blue_o      : out std_logic_vector(7 downto 0);
      video_hs_o        : out std_logic;
      video_vs_o        : out std_logic;
      video_hblank_o    : out std_logic;
      video_vblank_o    : out std_logic
   );
end entity crop;

architecture synthesis of crop is

   signal video_hblank_d : std_logic;
   signal video_vblank_d : std_logic;

   -- x_count is 0 on the first visible pixel of a line. y_count is 0 on the first visible line, or 1,
   -- if the core ends the vertical blanking before the horizontal one.
   signal x_count : natural range 0 to 2047;
   signal y_count : natural range 0 to 1023;

   signal x_min   : natural range 0 to 2047;
   signal x_max   : natural range 0 to 2047;
   signal y_min   : natural range 0 to 1023;
   signal y_max   : natural range 0 to 1023;

   signal crop_active : std_logic;

begin

   p_count : process (video_clk_i)
   begin
      if rising_edge(video_clk_i) then
         if video_ce_i = '1' then
            video_hblank_d <= video_hblank_i;
            video_vblank_d <= video_vblank_i;

            x_count <= x_count + 1;
            if video_hblank_d = '1' and video_hblank_i = '0' then
               x_count <= 0;
               y_count <= y_count + 1;
            end if;

            if video_vblank_d = '1' and video_vblank_i = '0' then
               y_count <= 0;
            end if;
         end if;

         video_ce_o    <= video_ce_i;
         video_red_o   <= video_red_i;
         video_green_o <= video_green_i;
         video_blue_o  <= video_blue_i;
         video_hs_o    <= video_hs_i;
         video_vs_o    <= video_vs_i;
      end if;
   end process p_count;

   assert G_WINDOWS(0).LEFT + G_WINDOWS(0).WIDTH <= 2048 and G_WINDOWS(0).TOP + G_WINDOWS(0).HEIGHT <= 1024 and
          G_WINDOWS(1).LEFT + G_WINDOWS(1).WIDTH <= 2048 and G_WINDOWS(1).TOP + G_WINDOWS(1).HEIGHT <= 1024
      report "crop: a window of HDMI_ZOOM_WINDOWS ends behind pixel 2047 or line 1023"
      severity failure;

   x_min <= G_WINDOWS(1).LEFT                            when video_window_i = '1' else
            G_WINDOWS(0).LEFT;
   x_max <= G_WINDOWS(1).LEFT + G_WINDOWS(1).WIDTH - 1   when video_window_i = '1' else
            G_WINDOWS(0).LEFT + G_WINDOWS(0).WIDTH - 1;
   y_min <= G_WINDOWS(1).TOP                             when video_window_i = '1' else
            G_WINDOWS(0).TOP;
   y_max <= G_WINDOWS(1).TOP + G_WINDOWS(1).HEIGHT - 1   when video_window_i = '1' else
            G_WINDOWS(0).TOP + G_WINDOWS(0).HEIGHT - 1;

   crop_active <= video_crop_mode_i when x_count < x_min or x_count > x_max or
                                         y_count < y_min or y_count > y_max else '0';

   video_hblank_o <= video_hblank_d or crop_active;
   video_vblank_o <= video_vblank_d or crop_active;

end architecture synthesis;

