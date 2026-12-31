----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the picture of the demo core on its way to the VGA connector
--
-- main.vhd as mega65.vhd uses it, and behind it the real analog_pipeline.vhd. The
-- user presses Space and then holds the cursor key, and he changes the VGA mode
-- while the picture runs. check_demo_vga.py starts the bench twice, because the
-- scandoubler is Verilog: mixer_play.vhd tells why.
--
-- Two files. The first number of each line is the clock.
--
--    core.txt   a line for the start of each picture of the core, with its character of G_MODES
--    pins.txt   a line for each change at the pins 13 and 14 of the connector and of the color
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.globals.all;
use work.video_modes_pkg.all;

library std;
use std.env.all;
use std.textio.all;

entity tb_demo_vga is
   generic (
      G_FONT  : string;
      G_PLAY  : boolean;             -- false: the first of the two runs, which ends at the mixer
      -- One character per picture: S = Standard, H = 15 kHz with HS/VS, C = 15 kHz with CSYNC, and the
      -- lower case letters with the menu. A point at the end stops the bench in this picture.
      G_MODES : string
   );
end entity tb_demo_vga;

architecture simulation of tb_demo_vga is

   signal clk         : std_logic := '0';
   signal rst         : std_logic := '1';

   signal scandoubler : std_logic := '1';
   signal retro15khz  : std_logic := '0';
   signal csync       : std_logic := '0';
   signal menu        : std_logic := '0';

   signal key_num     : natural range 0 to 79 := 0;
   signal key_n       : std_logic := '1';
   signal key_space   : boolean := false;
   signal key_right   : boolean := false;

   signal ce, ce_ovl  : std_logic;
   signal red, green, blue       : std_logic_vector(7 downto 0);
   signal hs, vs, hblank, vblank : std_logic;

   signal vram_addr   : std_logic_vector(15 downto 0);
   signal vram_data   : std_logic_vector(15 downto 0) := (others => '0');

   signal pin_red, pin_green, pin_blue : std_logic_vector(7 downto 0);
   signal pin_13, pin_14 : std_logic;

   signal clock       : natural := 0;

begin

   clk   <= not clk after 9259 ps;
   rst   <= '0' after 1 us;
   clock <= clock + 1 when rising_edge(clk);

   -- The keyboard of the MEGA65 shows its keys one after the other
   p_keyboard : process (clk)
   begin
      if rising_edge(clk) then
         key_num <= (key_num + 1) mod 80;
         key_n   <= '1';
         if (key_num = 59 and key_space) or (key_num = 1 and key_right) then      -- the keys 60 and 2
            key_n <= '0';
         end if;
      end if;
   end process p_keyboard;

   i_main : entity work.main
      generic map (
         G_VDNUM            => C_VDNUM
      )
      port map (
         clk_main_i         => clk,
         reset_soft_i       => rst,
         reset_hard_i       => rst,
         pause_i            => '0',
         clk_main_speed_i   => CORE_CLK_SPEED,
         video_retro15khz_i => retro15khz,
         new_game_i         => '0',
         ball_white_i       => '0',
         ball_rom_on_i      => '0',
         ball_rom_addr_o    => open,
         ball_rom_data_i    => (others => '0'),
         paddle_rom_on_i    => '0',
         paddle_rom_addr_o  => open,
         paddle_rom_data_i  => (others => '0'),
         video_ce_o         => ce,
         video_ce_ovl_o     => ce_ovl,
         video_red_o        => red,
         video_green_o      => green,
         video_blue_o       => blue,
         video_vs_o         => vs,
         video_hs_o         => hs,
         video_hblank_o     => hblank,
         video_vblank_o     => vblank,
         audio_left_o       => open,
         audio_right_o      => open,
         kb_key_num_i       => key_num,
         kb_key_pressed_n_i => key_n,
         joy_1_up_n_i       => '1',
         joy_1_down_n_i     => '1',
         joy_1_left_n_i     => '1',
         joy_1_right_n_i    => '1',
         joy_1_fire_n_i     => '1',
         joy_2_up_n_i       => '1',
         joy_2_down_n_i     => '1',
         joy_2_left_n_i     => '1',
         joy_2_right_n_i    => '1',
         joy_2_fire_n_i     => '1',
         pot1_x_i           => (others => '1'),
         pot1_y_i           => (others => '1'),
         pot2_x_i           => (others => '1'),
         pot2_y_i           => (others => '1')
      ); -- i_main

   -- The first run needs only the mixer
   gen_record : if not G_PLAY generate
      i_video_mixer : entity work.video_mixer
         port map (
            CLK_VIDEO   => clk,
            CE_PIXEL    => open,
            ce_pix      => ce,
            scandoubler => scandoubler,
            hq2x        => '0',
            gamma_bus   => open,
            R           => unsigned(red),
            G           => unsigned(green),
            B           => unsigned(blue),
            HSync       => hs,
            VSync       => vs,
            HBlank      => hblank,
            VBlank      => vblank,
            HDMI_FREEZE => '0',
            freeze_sync => open,
            VGA_R       => open,
            VGA_G       => open,
            VGA_B       => open,
            VGA_VS      => open,
            VGA_HS      => open,
            VGA_DE      => open
         );
   end generate gen_record;

   gen_play : if G_PLAY generate
      i_analog_pipeline : entity work.analog_pipeline
         generic map (
            G_VGA_DX                => VGA_DX,
            G_VGA_DY                => VGA_DY,
            G_FONT_FILE             => G_FONT,
            G_FONT_DX               => FONT_DX,
            G_FONT_DY               => FONT_DY,
            G_VGA_STD_SYNC          => VGA_STD_SYNC,
            G_VGA_LINEDOUBLER       => VGA_LINEDOUBLER,
            G_VGA_ADJUST            => VGA_ADJUST
         )
         port map (
            video_clk_i             => clk,
            video_rst_i             => rst,
            video_ce_i              => ce,
            video_ce_ovl_i          => ce_ovl,
            video_red_i             => red,
            video_green_i           => green,
            video_blue_i            => blue,
            video_hs_i              => hs,
            video_vs_i              => vs,
            video_hblank_i          => hblank,
            video_vblank_i          => vblank,
            audio_clk_i             => '0',
            audio_rst_i             => '0',
            audio_left_i            => (others => '0'),
            audio_right_i           => (others => '0'),
            video_scandoubler_i     => scandoubler,
            video_csync_i           => csync,
            video_retro15kHz_i      => retro15khz,
            video_pos_x_i           => (others => '0'),
            video_pos_y_i           => (others => '0'),
            video_edge_left_i       => (others => '0'),
            video_edge_right_i      => (others => '0'),
            video_edge_top_i        => (others => '0'),
            video_edge_bottom_i     => (others => '0'),
            video_fl_i              => '0',
            vga_red_o               => pin_red,
            vga_green_o             => pin_green,
            vga_blue_o              => pin_blue,
            vga_hs_o                => pin_13,
            vga_vs_o                => pin_14,
            vdac_clk_o              => open,
            vdac_syncn_o            => open,
            vdac_blankn_o           => open,
            video_osm_cfg_scaling_i => 0,
            video_osm_cfg_enable_i  => menu,
            video_osm_cfg_xy_i      => (others => '0'),
            video_osm_cfg_dxdy_i    => std_logic_vector(to_unsigned(CHARS_DX * 256 + CHARS_DY, 16)),
            video_osm_vram_addr_o   => vram_addr,
            video_osm_vram_data_i   => vram_data
         ); -- i_analog_pipeline
   end generate gen_play;

   -- A menu that fills the canvas with a checkerboard: blanks with a blue and a yellow background. The
   -- canvas has an odd number of columns, so the color follows the lowest bit of the address.
   p_vram : process (clk)
   begin
      if rising_edge(clk) then
         vram_data <= x"0820" when vram_addr(0) = '0' else x"3020";
      end if;
   end process p_vram;

   p_user : process
      file     f_core : text open write_mode is "core.txt";
      variable l      : line;
   begin
      wait until vblank = '0';
      for i in G_MODES'range loop
         -- The menu and the mode change during the vertical blanking, behind the sync pulse. In hardware
         -- they can change anywhere. A monitor needs some pictures to follow a new mode anyway.
         scandoubler <= '0';
         retro15khz  <= '1';
         csync       <= '0';
         menu        <= '0';
         case G_MODES(i) is
            when 'S' | 's' => scandoubler <= '1';
                              retro15khz  <= '0';
            when 'C' | 'c' => csync       <= '1';
            when others    => null;
         end case;
         if G_MODES(i) >= 'a' then
            menu <= '1';
         end if;
         -- The game starts with the second picture, and the paddle moves from the third one on
         key_space <= i = G_MODES'left + 1;
         key_right <= i > G_MODES'left + 1;
         wait until vblank = '0' and falling_edge(clk);
         write(l, integer'image(clock) & " " & G_MODES(i));
         writeline(f_core, l);
         exit when G_MODES(i) = '.';
         wait until vblank = '1';
         for line in 1 to 12 loop
            wait until hs = '1';
         end loop;
      end loop;
      report "PLAYED";
      finish;
   end process p_user;

   gen_pins : if G_PLAY generate
      p_pins : process (clk)
         file     f_pins : text open write_mode is "pins.txt";
         variable l      : line;
         variable value  : std_logic_vector(25 downto 0);
         variable last   : std_logic_vector(25 downto 0) := (others => '1');
      begin
         if rising_edge(clk) then
            value := pin_13 & pin_14 & pin_red & pin_green & pin_blue;
            if value /= last then
               write(l, integer'image(clock) & " " & to_string(value(25 downto 24)) & " " & to_hstring(value(23 downto 0)));
               writeline(f_pins, l);
            end if;
            last := value;
         end if;
      end process p_pins;
   end generate gen_pins;

   -- The overlay needs a pulse at the same moment of each pixel of the output
   p_enables : process (clk)
      variable since_ce, since_ovl : natural := 0;
      variable wanted              : natural;
   begin
      if rising_edge(clk) and now > 2 us then
         since_ce  := since_ce + 1;
         since_ovl := since_ovl + 1;
         assert (since_ce <= 4 and since_ovl <= 4) or now < 3 us
            report "the last video_ce_o was " & integer'image(since_ce) & " clocks ago, the last video_ce_ovl_o " &
                   integer'image(since_ovl) severity failure;
         if ce = '1' then
            assert since_ce = 4 or now < 3 us report "video_ce_o: " & integer'image(since_ce) & " clocks" severity failure;
            since_ce := 0;
         end if;
         if ce_ovl = '1' then
            wanted := 4 when retro15khz = '1' else 2;
            assert since_ovl = wanted or retro15khz'last_event < 1 us or now < 3 us
               report "video_ce_ovl_o: " & integer'image(since_ovl) & " clocks" severity failure;
            since_ovl := 0;
         end if;
      end if;
   end process p_enables;

end architecture simulation;
