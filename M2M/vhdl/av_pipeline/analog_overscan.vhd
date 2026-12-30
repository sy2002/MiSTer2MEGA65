----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Overscan of the analog picture: moves the four edges of the visible window
--
-- The output is a new blanking for the analog pipeline. This block hides or
-- reveals pixels at the edges of the picture, and analog_positioner.vhd moves the
-- picture. The scaler and thereby HDMI keep the blanking of the core. The
-- On-Screen-Menu follows the new window.
--
-- The scandoubler starts its lines at the end of the horizontal blanking, and it
-- works in whole pixels. So behind it a new left edge does two things more:
--
-- * It moves HSYNC once, for about two lines inside of VSYNC. After a large step one
--   pulse can be much longer there, and one can be missing. If a position is set,
--   the positioner has to measure the syncs again: for some pictures the position does
--   not count.
-- * If edge_left_i is not a whole number of pixels, the picture can move by one pixel.
--
-- How it works: measure where the core starts and ends its window, add the four
-- offsets, and blank everything outside of the result. So the window of a picture is
-- the one that the core had in the picture before, or in the last field of the same
-- kind if the picture is interlaced. The rules:
--
-- * If all offsets are zero, the blanking of the core passes through without any
--   logic in between.
-- * It starts after a few complete pictures, when the window has been measured. If there
--   are more than 4094 clocks between two HSYNC pulses, the line cannot be measured and the
--   offsets have no effect. The same is true for a core that has no horizontal blanking
--   between two pictures.
-- * New offsets are taken over at the first HSYNC after the start of VSYNC. So each
--   picture has one window.
-- * An edge that moves outwards stops before the sync pulses, because a monitor takes
--   its black level around them: 8 clocks stay blank on each side of HSYNC, one line
--   before VSYNC and two lines after it. The blocks behind this one can make the pulses
--   longer and the picture later, hs_width_i, vs_lines_i and delay_i tell how much. An
--   edge with the offset zero stays where the core has it. Without the scandoubler the mixer
--   shows HSYNC and the picture with the next pixel, so there the black behind HSYNC can
--   be almost one pixel shorter than 8 clocks.
-- * If the offsets would hide more than half of the columns or of the lines, the offsets
--   of this direction do not count. Otherwise a wrong setting could make the screen
--   black, and with it the menu that the user needs to correct it.
-- * The new vertical blanking changes shortly after the start of HSYNC, never inside of
--   a visible line, whatever the core does.
-- * The new horizontal blanking is the same in every line, also during VSYNC, because
--   the scandoubler finds its lines by it.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity analog_overscan is
   port (
      clk_i         : in  std_logic;
      rst_i         : in  std_logic;

      -- Offsets, positive = to the right and down. They may arrive bit by bit (clock domain
      -- crossing) and are taken over once per picture.
      edge_left_i   : in  signed(11 downto 0);   -- in clocks of clk_i
      edge_right_i  : in  signed(11 downto 0);
      edge_top_i    : in  signed(11 downto 0);   -- in lines
      edge_bottom_i : in  signed(11 downto 0);

      -- What the blocks behind this one do, in clocks and lines of the core: the length of the pulses
      -- at the connector (0 = not longer than the ones of the core), and by how many clocks the
      -- picture is later there against HSYNC
      hs_width_i    : in  unsigned(13 downto 0);
      vs_lines_i    : in  unsigned( 5 downto 0);
      delay_i       : in  unsigned( 9 downto 0);

      -- From the core, high-active
      hs_i          : in  std_logic;
      vs_i          : in  std_logic;
      hblank_i      : in  std_logic;
      vblank_i      : in  std_logic;
      -- Interlace: the field flag of the core, otherwise constant. It may change at any time between
      -- the first clock of the last visible line of a field and the start of the next field's picture.
      field_i       : in  std_logic;

      -- To the analog pipeline
      hblank_o      : out std_logic;
      vblank_o      : out std_logic
   );
end entity analog_overscan;

architecture synthesis of analog_overscan is

   constant C_GUARD_H        : natural := 8;     -- clocks
   constant C_GUARD_V_BEFORE : natural := 1;     -- lines
   constant C_GUARD_V_AFTER  : natural := 2;

   subtype column_t   is natural range 0 to 4095;
   subtype row_t      is natural range 0 to 4095;
   subtype offset_t   is integer range -2048 to 2047;
   subtype position_t is integer range -8192 to 32767;

   signal hs_d         : std_logic := '0';
   signal vs_d         : std_logic := '0';
   signal hblank_d     : std_logic := '0';
   signal vblank_d     : std_logic := '0';

   -- Columns count from the end of HSYNC on. The core shows the clocks with
   -- h_first <= column < h_end, and the next HSYNC starts at h_sync. h_width is the length of HSYNC.
   signal column       : column_t := 0;
   signal h_first      : column_t := 0;
   signal h_end        : column_t := 0;
   signal h_sync       : column_t := 0;
   signal h_count      : column_t := 0;
   signal h_width      : column_t := 0;

   -- Lines count from the first line behind the picture on, and "row" is the number of the line that
   -- is visible after the next HSYNC. Only its end shows that a line is not a line of the picture, so
   -- the first line behind the picture still has the next number of the picture until it is over.
   signal row          : row_t := 0;
   signal visible      : std_logic := '0';       -- the last line was a visible one

   -- The two fields of an interlaced picture differ by one line or by half a line, therefore each
   -- measured value exists for both of them. If the picture is not interlaced, both are the same.
   type rows_t is array (0 to 1) of row_t;
   signal shown        : natural range 0 to 1 := 0;     -- the field of the last visible lines
   signal before       : natural range 0 to 1 := 0;     -- the one before the last vertical blanking
   signal interlaced   : std_logic := '0';
   signal v_lines      : rows_t := (others => 0);       -- visible lines of this field
   signal v_first      : rows_t := (others => 0);       -- first visible line in the picture behind it
   signal vs_first     : rows_t := (others => 0);       -- first and last line of the VSYNC behind it
   signal vs_last      : rows_t := (others => 0);

   signal pictures     : natural range 0 to 4 := 0;     -- measured since the reset, 4 = enough

   -- The offsets of this picture
   signal take         : std_logic := '0';
   signal active       : std_logic := '0';
   signal off_left     : offset_t := 0;
   signal off_right    : offset_t := 0;
   signal off_top      : offset_t := 0;
   signal off_bottom   : offset_t := 0;

   -- The values of the two fields that count for this picture, and the limits
   signal first_row    : row_t := 0;
   signal end_row      : position_t := 0;
   signal top_limit    : position_t := 0;
   signal bottom_limit : position_t := 0;
   signal left_limit   : position_t := 0;
   signal right_limit  : position_t := 0;
   signal hidden_h     : natural range 0 to 4095 := 0;  -- how much of the picture the offsets hide
   signal hidden_v     : natural range 0 to 4095 := 0;
   signal h_valid      : std_logic := '0';
   signal v_valid      : std_logic := '0';

   -- The new window: first <= column < end, the same for the rows, and more_rows lines behind the
   -- picture of the core, which are the rows from 0 on
   signal new_h_first  : position_t := 0;
   signal new_h_end    : position_t := 0;
   signal new_v_first  : position_t := 0;
   signal new_v_end    : position_t := 0;
   signal more_rows    : position_t := 0;

   signal hs_delay     : std_logic_vector(4 downto 0) := (others => '1');
   signal hblank_new   : std_logic := '1';
   signal vblank_new   : std_logic := '1';

   pure function smaller(a : integer; b : integer) return integer is
   begin
      if a < b then
         return a;
      else
         return b;
      end if;
   end function smaller;

   pure function larger(a : integer; b : integer) return integer is
   begin
      if a > b then
         return a;
      else
         return b;
      end if;
   end function larger;

begin

   -- Never a picture during a sync pulse, also when the core changes its video mode and the measured
   -- window is wrong
   hblank_o <= hblank_new or hs_i when active = '1' else hblank_i;
   vblank_o <= vblank_new or vs_i when active = '1' else vblank_i;

   ---------------------------------------------------------------------------
   -- Measure the window of the core
   ---------------------------------------------------------------------------

   p_measure : process (clk_i)
      variable v_row     : row_t;
      variable v_visible : std_logic;
      variable v_field   : natural range 0 to 1;
   begin
      if rising_edge(clk_i) then
         hs_d     <= hs_i;
         vs_d     <= vs_i;
         hblank_d <= hblank_i;
         vblank_d <= vblank_i;

         -- Columns
         if hs_i = '1' then
            column <= 0;
         elsif column /= 4095 then
            column <= column + 1;
         end if;

         if hs_i = '1' and hs_d = '0' then
            h_sync  <= column;
            h_count <= 1;
         elsif hs_i = '1' and h_count /= 4095 then
            h_count <= h_count + 1;
         end if;
         if hs_i = '0' and hs_d = '1' then
            h_width <= h_count;
         end if;
         if hblank_i = '0' and hblank_d = '1' then
            h_first <= column;
         end if;

         -- The end of a line. Its last visible clock tells whether the core shows this line: some
         -- cores change VBLANK at the end of a line, others at the start.
         v_row     := row;
         v_visible := visible;
         if hblank_i = '1' and hblank_d = '0' then
            h_end     <= column;
            v_visible := not vblank_d;
            if v_row /= 4095 then
               v_row := v_row + 1;
            end if;

            if visible = '0' and vblank_d = '0' then
               -- The first line of a picture. Here the field flag is steady in every core.
               v_field := 0;
               if field_i = '1' then
                  v_field := 1;
               end if;
               shown           <= v_field;
               v_first(before) <= row;
               interlaced      <= '1';
               if v_field = before then
                  v_first    <= (others => row);
                  interlaced <= '0';
               end if;
            end if;

            if visible = '1' and vblank_d = '1' then
               -- The first line behind the picture, number 0. The next one is number 1.
               v_row          := 1;
               before         <= shown;
               v_lines(shown) <= row - v_first(before);
               if interlaced = '0' then
                  v_lines <= (others => row - v_first(before));
               end if;
               if pictures /= 4 then
                  pictures <= pictures + 1;
               end if;
            end if;
         end if;
         row     <= v_row;
         visible <= v_visible;

         -- VSYNC. A line that ends in the clock of the change is complete. In the first line behind
         -- the picture "row" is still the number of a visible line.
         if vs_i = '1' and vs_d = '0' then
            if v_visible = '1' then
               v_row := 0;
            end if;
            vs_first(shown) <= v_row;
            if interlaced = '0' then
               vs_first <= (others => v_row);
            end if;
         end if;
         if vs_i = '0' and vs_d = '1' then
            v_row := row;
            if visible = '1' then
               v_row := 0;
            end if;
            vs_last(shown) <= v_row;
            if interlaced = '0' then
               vs_last <= (others => v_row);
            end if;
         end if;

         -- New offsets
         if vs_i = '1' and vs_d = '0' then
            take <= '1';
         elsif take = '1' and hs_i = '1' and hs_d = '0' then
            take       <= '0';
            active     <= '0';
            off_left   <= 0;
            off_right  <= 0;
            off_top    <= 0;
            off_bottom <= 0;
            if pictures = 4 and column /= 4095 and
               (edge_left_i or edge_right_i or edge_top_i or edge_bottom_i) /= 0 then
               active     <= '1';
               off_left   <= to_integer(edge_left_i);
               off_right  <= to_integer(edge_right_i);
               off_top    <= to_integer(edge_top_i);
               off_bottom <= to_integer(edge_bottom_i);
            end if;
         end if;

         if rst_i = '1' then
            row        <= 0;
            visible    <= '0';
            pictures   <= 0;
            take       <= '0';
            active     <= '0';
            off_left   <= 0;
            off_right  <= 0;
            off_top    <= 0;
            off_bottom <= 0;
         end if;
      end if;
   end process p_measure;

   ---------------------------------------------------------------------------
   -- The new window, from values that change once per line at most
   ---------------------------------------------------------------------------

   p_window : process (clk_i)
   begin
      if rising_edge(clk_i) then
         -- First step: choose the field, limits. The rows of a window begin with the blanking in
         -- front of it ("before") and end with the VSYNC behind it ("shown").
         first_row    <= v_first(before);
         end_row      <= v_first(before) + v_lines(shown);
         top_limit    <= larger(vs_last(before), vs_first(before) + to_integer(vs_lines_i))
                         + C_GUARD_V_AFTER + 1;
         bottom_limit <= vs_first(shown) - C_GUARD_V_BEFORE;
         left_limit   <= C_GUARD_H + larger(to_integer(hs_width_i) - h_width, 0);
         right_limit  <= h_sync - C_GUARD_H - to_integer(delay_i);
         hidden_h     <= larger(off_left, 0) + larger(-off_right, 0);
         hidden_v     <= larger(off_top, 0) + larger(-off_bottom, 0);

         -- Second step: is enough left? Both fields have to come to the same result, so this looks at
         -- one of them.
         h_valid <= '0';
         if h_end - h_first - hidden_h >= (h_end - h_first) / 2 then
            h_valid <= '1';
         end if;
         v_valid <= '0';
         if v_lines(0) - hidden_v >= v_lines(0) / 2 then
            v_valid <= '1';
         end if;

         -- Third step: the window
         new_h_first <= h_first;
         new_h_end   <= h_end;
         if h_valid = '1' then
            new_h_first <= larger(h_first + off_left, smaller(h_first, left_limit));
            new_h_end   <= smaller(h_end + off_right, larger(h_end, right_limit));
         end if;
         new_v_first <= first_row;
         new_v_end   <= end_row;
         more_rows   <= 0;
         if v_valid = '1' then
            new_v_first <= larger(first_row + off_top, smaller(first_row, top_limit));
            new_v_end   <= end_row + smaller(off_bottom, 0);
            more_rows   <= smaller(off_bottom, bottom_limit);
         end if;
      end if;
   end process p_window;

   ---------------------------------------------------------------------------
   -- The new blanking
   ---------------------------------------------------------------------------

   p_blank : process (clk_i)
   begin
      if rising_edge(clk_i) then
         -- The register makes this one clock late, therefore it looks one column ahead
         hblank_new <= '1';
         if hs_i = '0' and column + 1 >= new_h_first and column + 1 < new_h_end then
            hblank_new <= '0';
         end if;

         -- Some clocks after the start of HSYNC, because a core can end a line and take over new
         -- offsets in this clock, and the window needs three more clocks
         hs_delay <= hs_delay(3 downto 0) & hs_i;
         if hs_delay(4 downto 3) = "01" then
            vblank_new <= '1';
            if row >= new_v_first and row < new_v_end then
               vblank_new <= '0';
            end if;
            -- Lines behind the picture. The first of them still has the number of a visible line.
            if more_rows > 0 and (row = end_row or row < more_rows) then
               vblank_new <= '0';
            end if;
         end if;

         -- Up to the next HSYNC behind VSYNC
         if vs_i = '1' then
            vblank_new <= '1';
         end if;
      end if;
   end process p_blank;

end architecture synthesis;
