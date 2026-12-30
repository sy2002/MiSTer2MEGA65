----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- HDMI genlock for the raw modes, part 1: what the genlock has to know about the core
--
-- The scaler has one frame buffer. The core writes its picture into it, and the HDMI side reads it
-- a moment later. The genlock (hdmi_genlock.vhd) keeps the HDMI picture at a fixed distance behind
-- the picture of the core, and this file tells it when a picture of the core starts and how large
-- the distance has to be.
--
-- Interlace: the two fields of an interlaced picture are not equally long, for example 312 and 313
-- lines. If the genlock followed both, every HDMI frame would need another length than the one
-- before, by a whole line of the core. This is more than the genlock can do, and no display would
-- like it. So it gets only the start of every second field, the one with field_i = '0', and half_o
-- tells it that such a pulse has to do for two HDMI frames.
--
-- Distance: 2.0 ms are enough as long as the HDMI side takes as long for the picture as the core
-- does, or longer. But a picture that covers only a part of the HDMI frame is read in less time.
-- The reader would start 2.0 ms behind the writer and overtake it further down, and there the
-- viewer would see the lower part of the previous picture. So we measure how long the core writes,
-- from the first visible pixel to the last one, and make the distance so large that the reader
-- finishes at least 0.75 ms after the writer:
--
--    core  [######## writes the picture, "length" ########]
--    HDMI  |<-- target -->|<-- last_i ---------->|
--          |              [ border, then picture ]
--          |                                     |<- 0.75 ms or more after the core
--
-- The inputs from the core have crossed the clock domain as single bits. picture_i and de_i have to
-- describe the picture that the scaler gets, after everything that crops it.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdmi_genlock_ref is
   port (
      clk_i       : in  std_logic;                      -- HDMI pixel clock
      clk_khz_i   : in  natural range 0 to 2**18 - 1;   -- its frequency in kHz
      last_i      : in  natural range 0 to 2**23 - 1;   -- pixel clocks from the start of an HDMI frame to
                                                        -- the end of the last row of the core's picture

      -- from the core
      picture_i   : in  std_logic;                      -- '1' from the first visible pixel to the next vsync
      de_i        : in  std_logic;                      -- '1' while a visible pixel is sent
      field_i     : in  std_logic;                      -- field of the picture that has started

      -- to the genlock
      ref_o       : out std_logic;                      -- one clock cycle: the core starts a picture
      half_o      : out std_logic;                      -- '1': ref_o comes only for every second picture
      target_o    : out natural range 0 to 2**21 - 1;   -- wanted distance in pixel clocks
      band_o      : out natural range 0 to 2**20 - 1    -- so much more is good, too
   );
end entity hdmi_genlock_ref;

architecture synthesis of hdmi_genlock_ref is

   constant C_LENGTH_MAX : natural := 2**21 - 1;        -- 28 ms at 74.25 MHz
   constant C_TARGET_MAX : natural := 2**21 - 1;

   -- Shift register: the pulse is made two clock cycles after picture_i, because field_i takes a
   -- way of its own through the clock domain crossing and may arrive one clock cycle later.
   signal picture_d  : std_logic_vector(3 downto 0) := (others => '0');
   signal de_d       : std_logic := '0';

   signal field_last : std_logic := '0';                -- field of the previous picture
   signal ref        : std_logic := '0';
   signal half       : std_logic := '0';

   signal cnt        : natural range 0 to C_LENGTH_MAX := 0;   -- clock cycles since the picture started
   signal line_end   : natural range 0 to C_LENGTH_MAX := 0;   -- cnt at the end of the latest visible line
   signal length     : natural range 0 to C_LENGTH_MAX := 0;   -- of the last complete picture

   signal finish     : natural range 0 to 2**22 - 1 := 0;      -- length and margin
   signal need       : natural range 0 to C_TARGET_MAX := 0;
   signal target     : natural range 0 to C_TARGET_MAX := 0;

begin

   ref_o    <= ref;
   half_o   <= half;
   target_o <= target;
   band_o   <= 2 * clk_khz_i + clk_khz_i / 2;                  -- 2.5 ms

   start_proc : process (clk_i)
      variable interlaced : std_logic;
   begin
      if rising_edge(clk_i) then
         picture_d <= picture_d(2 downto 0) & picture_i;
         ref       <= '0';
         if picture_d(3) = '0' and picture_d(2) = '1' then
            -- a field that is not the one of the previous picture: the picture is interlaced
            interlaced := field_i xor field_last;
            field_last <= field_i;
            half       <= interlaced;
            ref        <= not (interlaced and field_i);
         end if;
      end if;
   end process start_proc;

   length_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         de_d <= de_i;
         if picture_d(0) = '0' and picture_i = '1' then
            cnt      <= 0;
            line_end <= 0;
         else
            if cnt /= C_LENGTH_MAX then
               cnt <= cnt + 1;
            end if;
            if de_d = '1' and de_i = '0' then
               line_end <= cnt;
            end if;
         end if;
         -- the vsync after the picture
         if picture_d(0) = '1' and picture_i = '0' then
            length <= line_end;
         end if;
      end if;
   end process length_proc;

   -- One step per clock cycle. The numbers change only with the mode or the picture of the core.
   target_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         finish <= length + clk_khz_i / 2 + clk_khz_i / 4;     -- 0.75 ms
         if finish <= last_i then
            need <= 0;
         elsif finish - last_i > C_TARGET_MAX then
            need <= C_TARGET_MAX;
         else
            need <= finish - last_i;
         end if;
         if need > 2 * clk_khz_i then
            target <= need;
         else
            target <= 2 * clk_khz_i;                           -- 2.0 ms
         end if;
      end if;
   end process target_proc;

end architecture synthesis;
