----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a quick model of the scaler and its frame buffer
--
-- The real scaler needs a minute of simulation for a picture. Flicker-free needs
-- seconds of machine time to find its place, and that are hundreds of pictures. So
-- this model only knows when the scaler writes and reads which line:
--
--    write   A line of the core has G_BURSTS blocks of 64 words. A block is written
--            as soon as its pixels are there. The model writes four blocks of a line:
--            at a quarter, at the half, at three quarters and at the end.
--    read    Two lines are fetched before the picture begins, three and two lines
--            above it. After that a line of the core is fetched whenever the scaler
--            moves on to the next one, with the same arithmetic as in ascal.vhd. The
--            model reads the first and the last block of a line.
--
-- test_flicker_free.py compares it with the real scaler. The accesses go to the
-- outputs as they are on the real bus: an access stands there until the memory takes
-- it, here for two clocks. hr_clk_o only ticks when something happens, which makes
-- the simulation quick.
--
-- The model also looks after the picture. It notes which picture of the core each
-- line of the frame buffer belongs to, and an HDMI frame that shows lines of two
-- pictures has a tear line.
--
-- With G_INTERLACED the core sends every second line of the frame buffer: the even
-- ones in a picture with G_LINES lines, and the odd ones in the next picture, which
-- has one line less.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity scaler_accesses is
   generic (
      -- What the scaler gets from the core: visible lines, all lines, blocks of 64 words per line
      G_DY           : positive;
      G_LINES        : positive;
      G_BURSTS       : positive;
      G_INTERLACED   : boolean := false;
      G_VISIBLE      : real := 0.8        -- visible part of a line
   );
   port (
      core_line_i    : in  std_logic;     -- changes at the start of each line of the core
      core_time_i    : in  time;          -- how long a line of the core lasts

      hdmi_line_i    : in  std_logic;     -- changes at the start of each line of HDMI
      hdmi_lines_i   : in  positive;      -- all lines of an HDMI frame
      hdmi_vmin_i    : in  natural;       -- the lines that show the picture of the core
      hdmi_vmax_i    : in  natural;

      hr_clk_o       : out std_logic := '0';
      hr_write_o     : out std_logic := '0';
      hr_read_o      : out std_logic := '0';
      hr_address_o   : out std_logic_vector(31 downto 0) := (others => '0');

      core_picture_o : out natural := 0;  -- pictures of the core
      frame_o        : out natural := 0;  -- changes after each HDMI frame. For the last one:
      torn_o         : out natural := 0;  --    the first line that is not of the same picture, 0 = none
      distance_o     : out integer := 0;  --    smallest distance between writer and reader, in words
      top_o          : out integer := 0   --    distance at the first line, in words
   );
end entity scaler_accesses;

architecture model of scaler_accesses is

   pure function step return positive is
   begin
      if G_INTERLACED then
         return 2;
      end if;
      return 1;
   end function step;

   constant C_STRIDE    : natural := G_BURSTS * 64;
   constant C_STEP      : natural := step;
   constant C_DY        : natural := G_DY * C_STEP;       -- lines of the frame buffer

   signal   write_req   : std_logic := '0';               -- toggles
   signal   write_line  : natural := 0;
   signal   write_burst : natural := 0;
   signal   read_req    : std_logic := '0';
   signal   read_line   : natural := 0;
   signal   read_end    : std_logic := '0';               -- toggles after the last line of a frame

begin

   p_core : process
      variable y     : natural := G_DY;
      variable field : natural := 0;
   begin
      wait on core_line_i;
      y := y + 1;
      if y >= G_LINES - field then
         y              := 0;
         field          := (field + 1) mod C_STEP;
         core_picture_o <= core_picture_o + 1;
      end if;
      if y < G_DY then
         for quarter in 1 to 4 loop
            wait for core_time_i * (G_VISIBLE / 4.0);
            write_line  <= y * C_STEP + field;
            write_burst <= G_BURSTS * quarter / 4 - 1;
            write_req   <= not write_req;
         end loop;
      end if;
   end process p_core;

   p_hdmi : process
      variable v    : natural := 0;
      variable acc  : natural := 0;
      variable rows : natural;
      variable line : natural := 0;
   begin
      wait on hdmi_line_i;
      v    := (v + 1) mod hdmi_lines_i;
      rows := hdmi_vmax_i - hdmi_vmin_i + 1;
      if (v + 3) mod hdmi_lines_i = hdmi_vmin_i then
         read_line <= 0;
         read_req  <= not read_req;
      elsif (v + 2) mod hdmi_lines_i = hdmi_vmin_i then
         acc       := rows + C_DY;
         line      := 1;
         read_line <= 1;
         read_req  <= not read_req;
      elsif (v + 1) mod hdmi_lines_i >= hdmi_vmin_i and (v + 1) mod hdmi_lines_i < hdmi_vmax_i then
         if acc >= 2 * rows then
            while acc >= 2 * rows loop         -- more than once if HDMI has fewer rows than the core has lines
               acc  := acc - 2 * rows;
               line := line + 1;
            end loop;
            if line < C_DY then
               read_line <= line;
               read_req  <= not read_req;
            end if;
         end if;
         acc := acc + 2 * C_DY;
      elsif v = hdmi_vmax_i then
         read_end <= not read_end;
      end if;
   end process p_hdmi;

   p_bus : process
      type     pictures_t is array(natural range <>) of natural;
      variable pictures : pictures_t(0 to C_DY - 1)   := (others => 0);     -- what the frame buffer holds
      variable shown    : pictures_t(0 to C_STEP - 1) := (others => 0);     -- the even lines and the odd ones
      variable torn     : natural := 0;
      variable distance : integer := integer'high;
      variable writer   : integer := 0;                     -- address
      variable following: boolean := false;                 -- the core still writes the picture that HDMI reads
      variable picture  : natural := 0;

      procedure access_bus(write, read : std_logic; address : natural) is
      begin
         hr_address_o <= std_logic_vector(to_unsigned(address, 32));
         hr_write_o   <= write;
         hr_read_o    <= read;
         -- The access stays for two clocks. One more is enough: the clocks of the next access finish the calculation
         for i in 1 to 3 loop
            wait for 1 ns;
            hr_clk_o <= '1';
            wait for 1 ns;
            hr_clk_o <= '0';
            if i >= 2 then
               hr_write_o <= '0';
               hr_read_o  <= '0';
            end if;
         end loop;
      end procedure access_bus;

      variable write_seen, read_seen, end_seen : std_logic := '0';
   begin
      if write_req = write_seen and read_req = read_seen and read_end = end_seen then
         wait on write_req, read_req, read_end;
      end if;
      if write_req /= write_seen then
         write_seen := write_req;
         writer     := write_line * C_STRIDE + write_burst * 64;
         if write_line < C_STEP and write_burst = G_BURSTS / 4 - 1 then
            following := false;
         end if;
         pictures(write_line) := core_picture_o;
         access_bus('1', '0', writer);
         if write_line >= C_DY - C_STEP and write_burst = G_BURSTS - 1 then
            following := false;
         end if;
      end if;
      if read_req /= read_seen then
         read_seen := read_req;
         if read_line < C_STEP then
            shown(read_line) := pictures(read_line);
         end if;
         if read_line = 0 then
            torn      := 0;
            following := writer < (C_DY - C_STEP) * C_STRIDE + (G_BURSTS - 1) * 64;
            distance  := writer;
            top_o     <= writer;
         end if;
         if pictures(read_line) /= shown(read_line mod C_STEP) and torn = 0 then
            torn := read_line;
         end if;
         access_bus('0', '1', read_line * C_STRIDE);
         if following then
            distance := minimum(distance, writer - read_line * C_STRIDE - (G_BURSTS - 1) * 64);
         end if;
         access_bus('0', '1', read_line * C_STRIDE + (G_BURSTS - 1) * 64);
      end if;
      if read_end /= end_seen then
         end_seen   := read_end;
         torn_o     <= torn;
         distance_o <= distance;
         frame_o    <= frame_o + 1;
      end if;
   end process p_bus;

end architecture model;
