----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: analog_overscan.vhd moves the edges of the visible window
--
-- A small raster with two ways in which a core can end its vertical blanking:
-- together with the end of HBLANK, or at the start of HBLANK. It can also be
-- interlaced: every second field is one line shorter and has its VSYNC in the
-- middle of a line. Then each field has to pass every check. For every setting
-- the bench measures the window that comes out, in clocks and lines relative to
-- the raster, and compares it with the expected one:
--
-- * without offsets the blanking is the one of the core, clock by clock,
-- * each edge moves by its offset,
-- * extreme offsets leave a window that is not empty and does not touch the syncs,
-- * back at zero the blanking of the core returns,
-- * another raster is measured anew, and a reset starts from the beginning.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

entity tb_analog_overscan is
   generic (
      G_VBLANK_EARLY : boolean := false;   -- VBLANK changes at the start of HBLANK
      G_INTERLACED   : boolean := false
   );
end entity tb_analog_overscan;

architecture simulation of tb_analog_overscan is

   -- One line: 0 to 199 visible, HSYNC from 220 to 243, 300 clocks. One picture: lines 0 to 49
   -- visible, VSYNC in the lines 54 to 56, 66 lines.
   constant C_H_VISIBLE : natural := 200;
   constant C_HS_START  : natural := 220;
   constant C_HS_END    : natural := 244;
   constant C_VS_START  : natural := 54;
   constant C_VS_END    : natural := 57;

   constant C_LINE      : natural := 300 - (C_HS_END - C_HS_START);  -- clocks between two HSYNC
   -- VSYNC ends with the start of line 57, two more lines are blank
   constant C_TOP       : integer := (57 + 2 + 1) - 66;

   signal h_total   : natural := 300;
   signal v_visible : natural := 50;
   signal v_total   : natural := 66;

   signal clk       : std_logic := '0';
   signal rst       : std_logic := '1';
   signal h         : natural := 0;
   signal v         : natural := 0;
   signal field     : natural range 0 to 1 := 0;

   signal left      : integer := 0;
   signal right     : integer := 0;
   signal top       : integer := 0;
   signal bottom    : integer := 0;

   signal hs        : std_logic := '0';
   signal vs        : std_logic := '0';
   signal hblank    : std_logic := '1';
   signal vblank    : std_logic := '1';
   signal hblank_o  : std_logic;
   signal vblank_o  : std_logic;

   -- The window of the last complete picture. Lines are counted from the last VSYNC on, columns
   -- from the last HSYNC on, so that a window that begins in the blanking has no gap.
   signal first_col, last_col, first_line, last_line : integer := -1;
   signal picture   : natural := 0;
   signal window_of : natural range 0 to 1 := 0;    -- the field of this window
   signal settled   : boolean := true;      -- false while the raster changes
   signal differs   : boolean := false;     -- blanking differs from the one of the core
   signal ragged    : boolean := false;     -- the lines have different windows

   signal next_field : natural range 0 to 1 := 0;
   signal field_flag : std_logic;

begin

   clk <= not clk after 5 ns;

   field_flag <= '1' when next_field = 1 else '0';

   p_raster : process (clk)
      variable vb : boolean;
   begin
      if rising_edge(clk) then
         if h >= h_total - 1 then
            h <= 0;
            if v >= v_total - 1 - field then
               v <= 0;
            else
               v <= v + 1;
            end if;
         else
            h <= h + 1;
         end if;

         hs     <= '1' when h >= C_HS_START and h < C_HS_END else '0';
         if h = 150 * field then
            vs <= '1' when v >= C_VS_START and v < C_VS_END else '0';
            -- The core changes its field flag with the start of VSYNC. The next field starts
            -- then, and its VSYNC is the one that ends it.
            if v = C_VS_START and G_INTERLACED then
               next_field <= 1 - field;
            end if;
         end if;
         if v = C_VS_END + 1 and h = 0 then
            field <= next_field;
         end if;
         hblank <= '0' when h < C_H_VISIBLE else '1';
         vb := v >= v_visible;
         if G_VBLANK_EARLY and h >= C_H_VISIBLE then
            vb := v >= v_visible - 1 and v < v_total - 1 - field;
         end if;
         vblank <= '1' when vb else '0';
      end if;
   end process p_raster;

   i_dut : entity work.analog_overscan
      port map (
         clk_i         => clk,
         rst_i         => rst,
         edge_left_i   => to_signed(left, 12),
         edge_right_i  => to_signed(right, 12),
         edge_top_i    => to_signed(top, 12),
         edge_bottom_i => to_signed(bottom, 12),
         hs_width_i    => (others => '0'),
         vs_lines_i    => (others => '0'),
         delay_i       => (others => '0'),
         hs_i          => hs,
         vs_i          => vs,
         hblank_i      => hblank,
         vblank_i      => vblank,
         field_i       => field_flag,
         hblank_o      => hblank_o,
         vblank_o      => vblank_o
      ); -- i_dut

   p_window : process (clk)
      variable x, y             : natural := 0;
      variable x0, x1, y0, y1   : integer := -1;
      variable lx0, lx1         : integer := -1;
      variable diff, rag        : boolean := false;
      variable hs_d, vs_d       : std_logic := '0';
   begin
      if rising_edge(clk) then
         if hs = '0' and hs_d = '1' then          -- a line starts behind HSYNC
            if lx0 >= 0 then
               if y0 < 0 then
                  y0 := y;
                  x0 := lx0;
                  x1 := lx1;
               elsif x0 /= lx0 or x1 /= lx1 then
                  rag := true;
               end if;
               y1 := y;
            end if;
            lx0 := -1;
            x   := 0;
            y   := y + 1;
         else
            x := x + 1;
         end if;

         if hblank_o = '0' and vblank_o = '0' then
            assert not settled or (hs = '0' and vs = '0') report "TB FAILED visible during a sync" severity failure;
            if lx0 < 0 then
               lx0 := x;
            elsif lx1 /= x - 1 then
               rag := true;
            end if;
            lx1 := x;
         end if;
         diff := diff or hblank_o /= hblank or vblank_o /= vblank;

         if vs = '1' and vs_d = '0' then
            first_col  <= x0;
            last_col   <= x1;
            first_line <= y0;
            last_line  <= y1;
            differs    <= diff;
            ragged     <= rag;
            window_of  <= field;
            picture    <= picture + 1;
            y    := 0;
            y0   := -1;
            y1   := -1;
            diff := false;
            rag  := false;
         end if;
         hs_d := hs;
         vs_d := vs;
      end if;
   end process p_window;

   p_test : process
      type pair_t is array (0 to 1) of integer;
      variable x0, x1         : integer;    -- the window without offsets
      variable y0, y1         : pair_t := (others => -1);    -- for each field
      variable bad            : natural := 0;
      variable f              : natural range 0 to 1;

      procedure pictures(n : natural) is
      begin
         for i in 1 to n loop
            wait on picture;
         end loop;
         wait until rising_edge(clk);
      end procedure pictures;

      procedure set(l, r, t, b : integer) is
      begin
         left   <= l;
         right  <= r;
         top    <= t;
         bottom <= b;
         pictures(3);
      end procedure set;

      procedure show(name : string) is
      begin
         report name & ": columns " & integer'image(first_col) & " to " & integer'image(last_col) &
                ", lines " & integer'image(first_line) & " to " & integer'image(last_line);
      end procedure show;

      -- Expected movement of the four edges
      procedure expect(name : string; l, r, t, b : integer) is
         variable t_f : integer;
      begin
         for i in 0 to boolean'pos(G_INTERLACED) loop
            if i = 1 then
               pictures(1);
            end if;
            f   := window_of;
            t_f := t;
            if t = C_TOP then
               t_f := t + f;      -- the shorter field has one line less above its picture
            end if;
            show(name);
            if first_col /= x0 + l or last_col /= x1 + r or
               first_line /= y0(f) + t_f or last_line /= y1(f) + b or ragged
            then
               report "FAIL " & name & ": expected columns " & integer'image(x0 + l) & " to " &
                      integer'image(x1 + r) & ", lines " & integer'image(y0(f) + t_f) & " to " &
                      integer'image(y1(f) + b) & " ragged=" & boolean'image(ragged) severity warning;
               bad := bad + 1;
            end if;
         end loop;
      end procedure expect;

      procedure expect_core(name : string) is
      begin
         show(name);
         if differs then
            report "FAIL " & name & ": not the blanking of the core" severity warning;
            bad := bad + 1;
         end if;
      end procedure expect_core;

   begin
      wait for 100 ns;
      wait until rising_edge(clk);
      rst <= '0';
      pictures(6);
      x0 := first_col;
      x1 := last_col;
      for i in 0 to 1 loop
         y0(window_of) := first_line;
         y1(window_of) := last_line;
         expect_core("no offsets");
         pictures(1);
      end loop;

      set( 10,   0,  0,  0);  expect("left edge 10 to the right",   10,  0, 0,  0);
      set(-10,   0,  0,  0);  expect("left edge 10 to the left",   -10,  0, 0,  0);
      set(  0, -15,  0,  0);  expect("right edge 15 to the left",    0, -15, 0, 0);
      set(  0,   7,  0,  0);  expect("right edge 7 to the right",    0,  7, 0,  0);
      set(  0,   0,  5,  0);  expect("top edge 5 down",              0,  0, 5,  0);
      set(  0,   0, -3,  0);  expect("top edge 3 up",                0,  0, -3, 0);
      set(  0,   0,  0, -4);  expect("bottom edge 4 up",             0,  0, 0, -4);
      set(  0,   0,  0,  1);  expect("bottom edge 1 down",           0,  0, 0,  1);
      set(  0,   0,  0,  2);  expect("bottom edge 2 down",           0,  0, 0,  2);
      set( 12, -20,  6, -8);  expect("all edges",                   12, -20, 6, -8);
      set(  0,   0,  0,  0);  expect_core("back to zero");

      -- As far as the guard around the syncs allows: 8 clocks, one line before and two lines after
      -- VSYNC, which is in the lines 4 to 6 behind the picture
      set(-2048, 0, 0, 0);          expect("left edge far left",     8 - x0, 0, 0, 0);
      set(0, 2047, 0, 0);           expect("right edge far right",   0, C_LINE - 9 - x1, 0, 0);
      set(0, 0, -2048, 0);          expect("top edge far up",        0, 0, C_TOP, 0);
      set(0, 0, 0, 2047);           expect("bottom edge far down",   0, 0, 0, 3);
      set(-2048, 2047, -2048, 2047);
      expect("everything open",     8 - x0, C_LINE - 9 - x1, C_TOP, 3);

      -- Less than half of the picture is left: these offsets do not count
      set(2047, 0, 0, 0);           expect("left edge far right",    0, 0, 0, 0);
      set(0, -2048, -3, 0);         expect("right edge far left, top edge 3 up", 0, 0, -3, 0);
      set(-10, 0, 2047, 0);         expect("top edge far down, left edge 10 to the left", -10, 0, 0, 0);
      set(0, 0, 0, -2048);          expect("bottom edge far up",     0, 0, 0, 0);
      -- Exactly half is enough
      set(100, 0, 25, 0);           expect("half of the columns and lines", 100, 0, 25, 0);
      set(0, -101, 0, -25);         expect("less than half of the columns", 0, 0, 0, -25);
      set(50, -50, 13, -13);        expect("less than half of the lines", 50, -50, 0, 0);
      set(0, 0, 0, 0);              expect_core("back to zero again");

      -- Another raster
      left <= 10;
      top  <= 4;
      pictures(3);
      settled   <= false;
      h_total   <= 320;
      v_visible <= 40;
      v_total   <= 60;
      pictures(4);
      settled   <= true;
      pictures(2);
      show("another raster");
      if first_line < 0 or last_line - first_line /= 40 - 4 - 1 or
         last_col - first_col /= C_H_VISIBLE - 10 - 1 or ragged
      then
         report "FAIL another raster" severity warning;
         bad := bad + 1;
      end if;

      -- Reset: the blanking of the core at once, the offsets again after a few pictures
      rst <= '1';
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      rst <= '0';
      wait until rising_edge(clk);
      wait until falling_edge(clk);
      for i in 1 to 1000 loop
         if hblank_o /= hblank or vblank_o /= vblank then
            report "FAIL reset does not return to the blanking of the core" severity warning;
            bad := bad + 1;
            exit;
         end if;
         wait until falling_edge(clk);
      end loop;
      pictures(7);
      show("after the reset");
      if last_col - first_col /= C_H_VISIBLE - 10 - 1 then
         report "FAIL no offsets after the reset" severity warning;
         bad := bad + 1;
      end if;

      if bad = 0 then
         report "TB PASSED";
      else
         report "TB FAILED " & integer'image(bad) & " checks";
      end if;
      finish;
   end process p_test;

end architecture simulation;
