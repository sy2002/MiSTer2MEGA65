----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: draws one picture with the menu on top and writes it to a file
--
-- The bench feeds video_overlay.vhd with a picture whose colors tell the position
-- of each pixel, and with a menu memory from a file. Then it writes the visible
-- pixels of the frame number G_FRAME to G_OUT, one text line per picture line, six
-- hexadecimal digits per pixel. check_osm.py computes the same picture and
-- compares. The bench also counts the clocks outside of the visible picture in
-- which the output is not black: a monitor takes its black level there.
--
-- The visible part of the frame number G_SHORT ends after half of its lines, as
-- when a core changes its video mode.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.textio.all;
use std.env.all;

entity tb_video_overlay is
   generic (
      G_CANVAS_DX : natural := 480;    -- the canvas of the menu in pixels
      G_CANVAS_DY : natural := 320;
      G_VIS_DX    : natural := 480;    -- the visible picture
      G_VIS_DY    : natural := 320;
      G_SHIFT     : natural := 0;
      G_SCALING   : natural := 0;
      G_R15KHZ    : natural := 0;
      G_CE_DIV    : natural := 1;      -- clocks per pixel
      G_FRAME     : natural := 1;      -- the overlay needs two frames to measure the picture
      G_SHORT     : natural := 99;
      G_X         : natural := 0;      -- the menu window in characters
      G_Y         : natural := 0;
      G_DX        : natural := 30;
      G_DY        : natural := 20;
      G_FONT      : string  := "Anikki-8x8-m2m.rom";
      G_VRAM      : string  := "vram.txt";
      G_OUT       : string  := "picture.txt"
   );
end entity tb_video_overlay;

architecture simulation of tb_video_overlay is

   constant C_H_FP    : natural := 8;
   constant C_H_PULSE : natural := 16;
   constant C_H_TOTAL : natural := G_VIS_DX + 48;
   constant C_V_FP    : natural := 1;
   constant C_V_PULSE : natural := 2;
   constant C_V_TOTAL : natural := G_VIS_DY + 6;

   constant C_CELLS   : natural := (G_CANVAS_DX / 16) * (G_CANVAS_DY / 16);

   type vram_t is array (0 to C_CELLS - 1) of std_logic_vector(15 downto 0);

   impure function read_vram(name : string) return vram_t is
      file     f      : text open read_mode is name;
      variable l      : line;
      variable v      : std_logic_vector(15 downto 0);
      variable result : vram_t;
   begin
      for i in result'range loop
         readline(f, l);
         hread(l, v);
         result(i) := v;
      end loop;
      return result;
   end function read_vram;

   signal vram      : vram_t := read_vram(G_VRAM);

   signal clk       : std_logic := '0';
   signal ce_cnt    : natural range 0 to 15 := 0;
   signal h_cnt     : natural := 0;
   signal v_cnt     : natural := 0;
   signal frame_cnt : natural := 0;
   signal v_visible : natural := G_VIS_DY;

   signal vga_ce    : std_logic := '0';
   signal vga_red   : std_logic_vector(7 downto 0) := (others => '0');
   signal vga_green : std_logic_vector(7 downto 0) := (others => '0');
   signal vga_blue  : std_logic_vector(7 downto 0) := (others => '0');
   signal vga_hs    : std_logic := '0';
   signal vga_vs    : std_logic := '0';
   signal vga_de    : std_logic := '0';

   signal vram_addr : std_logic_vector(15 downto 0);
   signal vram_data : std_logic_vector(15 downto 0) := (others => '0');

   signal ovl_ce    : std_logic;
   signal ovl_red   : std_logic_vector(7 downto 0);
   signal ovl_green : std_logic_vector(7 downto 0);
   signal ovl_blue  : std_logic_vector(7 downto 0);
   signal ovl_vs    : std_logic;
   signal ovl_de    : std_logic;

begin

   clk <= not clk after 5 ns;

   v_visible <= G_VIS_DY / 2 when frame_cnt = G_SHORT else G_VIS_DY;

   -- The picture: red and blue tell the column, green tells the line. Blue is
   -- never 00, 7F, FF or a step of the menu font because its low bits are "101".
   p_raster : process (clk)
      variable x : unsigned(10 downto 0);
      variable y : unsigned(10 downto 0);
   begin
      if rising_edge(clk) then
         vga_ce <= '0';
         if ce_cnt = G_CE_DIV - 1 then
            ce_cnt <= 0;
            vga_ce <= '1';

            if h_cnt = C_H_TOTAL - 1 then
               h_cnt <= 0;
               v_cnt <= (v_cnt + 1) mod C_V_TOTAL;
               if v_cnt = C_V_TOTAL - 1 then
                  frame_cnt <= frame_cnt + 1;
               end if;
            else
               h_cnt <= h_cnt + 1;
            end if;

            x         := to_unsigned(h_cnt, 11);
            y         := to_unsigned(v_cnt, 11);
            vga_red   <= std_logic_vector(x(7 downto 0));
            vga_green <= std_logic_vector(y(7 downto 0));
            vga_blue  <= std_logic_vector(x(10 downto 8)) & std_logic_vector(y(9 downto 8)) & "101";
            vga_de    <= '1' when h_cnt < G_VIS_DX and v_cnt < v_visible else '0';
            vga_hs    <= '1' when h_cnt >= G_VIS_DX + C_H_FP and
                                  h_cnt <  G_VIS_DX + C_H_FP + C_H_PULSE else '0';
            vga_vs    <= '1' when v_cnt >= G_VIS_DY + C_V_FP and
                                  v_cnt <  G_VIS_DY + C_V_FP + C_V_PULSE else '0';
         else
            ce_cnt <= ce_cnt + 1;
         end if;
      end if;
   end process p_raster;

   -- The menu memory answers one clock later, like the block RAM in av_pipeline.vhd
   p_vram : process (clk)
   begin
      if rising_edge(clk) then
         if to_integer(unsigned(vram_addr)) < C_CELLS then
            vram_data <= vram(to_integer(unsigned(vram_addr)));
         else
            vram_data <= (others => 'X');
         end if;
      end if;
   end process p_vram;

   i_video_overlay : entity work.video_overlay
      generic map (
         G_VGA_DX          => G_CANVAS_DX,
         G_VGA_DY          => G_CANVAS_DY,
         G_FONT_FILE       => G_FONT,
         G_FONT_DX         => 16,
         G_FONT_DY         => 16
      )
      port map (
         vga_clk_i         => clk,
         vga_ce_i          => vga_ce,
         vga_red_i         => vga_red,
         vga_green_i       => vga_green,
         vga_blue_i        => vga_blue,
         vga_hs_i          => vga_hs,
         vga_vs_i          => vga_vs,
         vga_de_i          => vga_de,
         vga_cfg_scaling_i => G_SCALING,
         vga_cfg_shift_i   => G_SHIFT,
         vga_cfg_enable_i  => '1',
         vga_cfg_r15kHz_i  => std_logic'val(G_R15KHZ + 2),
         vga_cfg_xy_i      => std_logic_vector(to_unsigned(G_X, 8) & to_unsigned(G_Y, 8)),
         vga_cfg_dxdy_i    => std_logic_vector(to_unsigned(G_DX, 8) & to_unsigned(G_DY, 8)),
         vga_vram_addr_o   => vram_addr,
         vga_vram_data_i   => vram_data,
         vga_ce_o          => ovl_ce,
         vga_red_o         => ovl_red,
         vga_green_o       => ovl_green,
         vga_blue_o        => ovl_blue,
         vga_hs_o          => open,
         vga_vs_o          => ovl_vs,
         vga_de_o          => ovl_de
      ); -- i_video_overlay

   p_write : process (clk)
      file     f         : text open write_mode is G_OUT;
      variable l         : line;
      variable frame     : natural := 0;
      variable vs_d      : std_logic := '0';
      variable de_d      : std_logic := '0';
      variable not_black : natural := 0;
   begin
      if rising_edge(clk) then
         if frame > 0 and ovl_de = '0' and (ovl_red & ovl_green & ovl_blue) /= x"000000" then
            not_black := not_black + 1;
         end if;
         if ovl_ce = '1' then
            if frame = G_FRAME then
               if ovl_de = '1' then
                  hwrite(l, ovl_red & ovl_green & ovl_blue);
               elsif de_d = '1' then
                  writeline(f, l);
               end if;
            end if;
            if vs_d = '0' and ovl_vs = '1' then
               if frame = G_FRAME then
                  report "PICTURE WRITTEN, " & integer'image(not_black) & " clocks of the blanking are not black";
                  finish;
               end if;
               frame := frame + 1;
            end if;
            vs_d := ovl_vs;
            de_d := ovl_de;
         end if;
      end if;
   end process p_write;

end architecture simulation;
