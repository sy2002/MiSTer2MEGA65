library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.numeric_std_unsigned.all;

-- This module tells the core whether it is too fast or too slow for HDMI. A core with two clocks, one of
-- them a little too slow for the frame rate of HDMI and the other one a little too fast, switches between
-- them with these two signals (CORE/vhdl/mega65.vhd), and no tear line appears.
--
-- The scaler has one frame buffer: in the HyperRAM on R3 and in the SDRAM on R4, R5 and R6. The core writes
-- its picture into it, and HDMI reads the picture a little later. The reader must never overtake the writer,
-- because from there on it would show the picture before. So this module watches the two addresses. The
-- distance between them is not the same everywhere in a frame:
--
--    distance = size of the frame buffer that the core has written - and that HDMI has read
--
--    HDMI needs longer for the picture than the core:   the distance is smallest at the first line and grows.
--    HDMI is faster, for example 540 of 625 lines in    HDMI catches up. The distance is smallest at the
--    576p for displays with 5:4:                        moment in which the core has finished its picture.
--
-- What counts is the smallest distance of a frame. It has to stay between the two generics, in words of
-- 16 bits. The time that each side needs depends on the raster of the core, the HDMI mode and the size of the
-- picture (HDMI_VIEW and "Zoom-in"), but none of this has to be known here. How often the core changes its
-- clock depends on its two speeds: less than once a second with the ones of the C64 core, about twice a second
-- with the ones of the Amiga and the Game Boy core.
--
-- As soon as the core has finished its picture, the reader can come as close to the last written address as
-- it wants. So the measurement of a frame ends there. The module knows the last address from the pictures
-- before. With interlace the two fields end at different lines, therefore it takes the smaller address of the
-- last two pictures.

entity hdmi_flicker_free is
generic (
   G_THRESHOLD_LOW  : std_logic_vector(31 downto 0);
   G_THRESHOLD_HIGH : std_logic_vector(31 downto 0)
);
port (
   hr_clk_i       : in  std_logic;
   hr_write_i     : in  std_logic;
   hr_read_i      : in  std_logic;
   hr_address_i   : in  std_logic_vector(31 downto 0);
   high_o         : out std_logic;  -- CORE is too fast
   low_o          : out std_logic   -- CORE is too slow
);
end entity hdmi_flicker_free;

architecture synthesis of hdmi_flicker_free is

   constant C_HR_FREQ_HZ    : natural := 100_000_000;

   -- The scaler uses 22 bits of the address: 8 MB
   subtype address_t is unsigned(21 downto 0);

   -- The access, one clock cycle later
   signal write             : std_logic := '0';
   signal read              : std_logic := '0';
   signal address           : address_t := (others => '0');

   signal core_address      : address_t := (others => '0');  -- where the core writes
   signal hdmi_address      : address_t := (others => '0');  -- where HDMI reads
   signal core_end          : address_t := (others => '0');  -- last address of the picture before
   signal core_end_d        : address_t := (others => '0');  -- and of the one before that
   signal second_half       : std_logic := '0';              -- HDMI has reached the second half of the picture
   signal new_frame         : std_logic := '0';              -- HDMI starts to read a picture
   signal running           : std_logic := '0';              -- the core still writes the picture that HDMI reads

   signal diff              : signed(22 downto 0) := (others => '0');  -- negative: HDMI has overtaken the core
   signal diff_new_frame    : std_logic := '0';
   signal diff_valid        : std_logic := '0';
   signal smallest          : signed(22 downto 0) := (others => '0');  -- smallest distance of this frame so far
   signal last_diff         : signed(22 downto 0) := (others => '0');  -- and the one of the last frame

   -- Debug signals
   signal dbg_low_d         : std_logic;
   signal dbg_high_d        : std_logic;
   signal dbg_low_cnt       : std_logic_vector(15 downto 0);
   signal dbg_high_cnt      : std_logic_vector(15 downto 0);
   signal dbg_min_diff      : signed(22 downto 0);
   signal dbg_max_diff      : signed(22 downto 0);
   signal dbg_min_stored    : signed(22 downto 0);
   signal dbg_max_stored    : signed(22 downto 0);
   signal dbg_sec1_cnt      : natural range 0 to C_HR_FREQ_HZ-1;
   signal dbg_sec1          : std_logic;

begin

   p_address : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         write     <= hr_write_i;
         read      <= hr_read_i;
         address   <= unsigned(hr_address_i(address_t'range));
         new_frame <= '0';

         if write = '1' then
            core_address <= address;
            if address < core_address then      -- the core starts a new picture
               core_end   <= core_address;
               core_end_d <= core_end;
               running    <= '0';
            elsif address >= core_end or address >= core_end_d then
               running    <= '0';               -- it has reached the end
            end if;
         end if;

         if read = '1' then
            hdmi_address <= address;
            -- The scaler can read the first line more than once. Only the first time is a new frame.
            if address = 0 and second_half = '1' then
               second_half <= '0';
               new_frame   <= '1';
               running     <= '1' when core_address < core_end and core_address < core_end_d else '0';
            elsif address >= core_end / 2 then
               second_half <= '1';
            end if;
         end if;
      end if;
   end process p_address;

   -- In the first access of a frame the distance always counts, because it tells how far the core is when it
   -- has finished its picture long ago.
   p_smallest : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         diff           <= signed('0' & core_address) - signed('0' & hdmi_address);
         diff_valid     <= running or new_frame;
         diff_new_frame <= new_frame;

         if diff_new_frame = '1' then
            last_diff <= smallest;
            smallest  <= diff;
         elsif diff_valid = '1' and diff < smallest then
            smallest  <= diff;
         end if;
      end if;
   end process p_smallest;

   p_output : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         low_o  <= '0';
         high_o <= '0';

         if last_diff < signed('0' & G_THRESHOLD_LOW(address_t'range)) then
            low_o <= '1';
         end if;

         if last_diff > signed('0' & G_THRESHOLD_HIGH(address_t'range)) then
            high_o <= '1';
         end if;
      end if;
   end process p_output;

   -- Pulse every second
   p_debug_sec1 : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         if dbg_sec1_cnt < C_HR_FREQ_HZ-1 then
            dbg_sec1_cnt <= dbg_sec1_cnt + 1;
            dbg_sec1     <= '0';
         else
            dbg_sec1_cnt <= 0;
            dbg_sec1     <= '1';
         end if;
      end if;
   end process p_debug_sec1;

   -- Debug statistics
   p_debug : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         dbg_low_d  <= low_o;
         dbg_high_d <= high_o;

         if dbg_low_d = '0' and low_o = '1' then
            dbg_low_cnt <= dbg_low_cnt + 1;
         end if;
         if dbg_high_d = '0' and high_o = '1' then
            dbg_high_cnt <= dbg_high_cnt + 1;
         end if;

         if last_diff > dbg_max_diff then
            dbg_max_diff <= last_diff;
         end if;
         if last_diff < dbg_min_diff then
            dbg_min_diff <= last_diff;
         end if;

         if dbg_sec1 = '1' then
            dbg_max_diff   <= last_diff;
            dbg_min_diff   <= last_diff;
            dbg_max_stored <= dbg_max_diff;
            dbg_min_stored <= dbg_min_diff;
         end if;
      end if;
   end process p_debug;

end architecture synthesis;

