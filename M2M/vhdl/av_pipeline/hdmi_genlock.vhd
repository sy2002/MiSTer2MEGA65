----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- HDMI genlock for the raw modes, part 2: the control loop
--
-- In the raw modes the core runs at its exact speed, and the HDMI side has to follow it. The scaler has
-- one frame buffer, so the HDMI picture has to start a little behind the picture of the core: target_i,
-- or up to band_i later than that. Our only knob is the line length (htotal) that the scaler gets. Once
-- per frame we measure the distance d and make up to 16 lines of the next vertical back porch longer.
-- All other lines keep htotal_i.
--
--               ref_i                               ref_i
--               v                                   v
--    Core       [####### frame n ###########]...    [####### frame n+1 .......
--               |<------ d ------>|
--    HDMI                         [###### HDMI frame ######]..[16 longer lines]..
--
--    d <= target_i                       k = target_i - d extra pixel clocks, at most 4080
--    target_i < d < target_i + band_i    k = 0
--    further away                        k = 4080 (we can only make frames longer, never shorter)
--    no new ref_i since the last d       keep k while locked, else 0
--
-- The k extra pixel clocks are spread over the 16 lines that begin when the vsync of the scaler ends.
-- Without them, an HDMI frame is as long as a frame of the core or shorter by a few pixel clocks, the
-- surplus. In the steady state k is the surplus, and d is one surplus below target_i.
--
-- With half_i = '1' the reference comes only for every second frame (interlace, see hdmi_genlock_ref.vhd).
-- Then the two HDMI frames share the correction: each one gets the half of target_i - d. If both got all
-- of it, d would jump around the target for ever.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdmi_genlock is
   port (
      clk_i       : in  std_logic;                      -- HDMI pixel clock
      rst_i       : in  std_logic;
      enable_i    : in  std_logic;                      -- '1' in the raw modes
      htotal_i    : in  natural range 0 to 4095;        -- nominal number of pixel clocks per line
      target_i    : in  natural range 0 to 2**21 - 1;   -- wanted distance in pixel clocks
      band_i      : in  natural range 0 to 2**20 - 1;   -- up to target_i + band_i is good, too
      hs_i        : in  std_logic;                      -- hsync of the scaler, high active
      vs_i        : in  std_logic;                      -- vsync of the scaler, high active
      de_i        : in  std_logic;                      -- data enable of the scaler
      ref_i       : in  std_logic;                      -- one clock cycle high: the core starts a picture (clk_i domain)
      half_i      : in  std_logic;                      -- '1': ref_i comes only for every second picture
      htotal_o    : out natural range 0 to 4095;        -- line length for the scaler
      locked_o    : out std_logic;                      -- the distance has been good for eight frames (for benches)
      stretch_o   : out natural range 0 to 4095         -- extra pixel clocks of the current frame (for benches)
   );
end entity hdmi_genlock;

architecture synthesis of hdmi_genlock is

   constant C_CNT_MAX     : natural := 2**22 - 1;   -- saturation of the distance counter
   constant C_K_MAX       : natural := 4080;        -- largest stretch of a frame: 16 lines of 255
   constant C_LOCK_FRAMES : natural := 8;           -- measurements in the window before locked_o
   constant C_LINES       : natural := 16;          -- stretch lines per frame
   constant C_HTOTAL_MAX  : natural := 4095;

   -- edge detectors
   signal hs_d     : std_logic;
   signal vs_d     : std_logic;
   signal de_d     : std_logic;

   -- measurement and decision
   signal cnt      : natural range 0 to C_CNT_MAX;  -- clock cycles since ref_i
   signal ref_new  : std_logic;                     -- a ref_i came since the last measurement
   signal armed    : std_logic;                     -- vs_i fell: the next rising edge of de_i is the picture start
   signal missed   : std_logic;                     -- the last measurement had no new ref_i
   signal stretch  : natural range 0 to C_K_MAX;    -- stretch k of the current frame
   signal good     : natural range 0 to C_LOCK_FRAMES;

   -- stretch lines
   signal vs_pend  : std_logic;                     -- vs_i fell: the next rising edge of hs_i starts the stretch lines
   signal line_idx : natural range 0 to C_LINES;    -- 0 to 15: index of the current stretch line, C_LINES: none
   signal extra    : natural range 0 to 255;        -- extra clock cycles of the current line

begin

   htotal_o  <= htotal_i                 when enable_i = '0' else
                C_HTOTAL_MAX             when htotal_i + extra > C_HTOTAL_MAX else
                htotal_i + extra;
   locked_o  <= '1' when enable_i = '1' and good = C_LOCK_FRAMES else '0';
   stretch_o <= stretch when enable_i = '1' else 0;

   genlock_proc : process (clk_i)
      variable vs_fall : boolean;
      variable valid   : boolean;
      variable d       : natural range 0 to C_CNT_MAX;
      variable frames  : natural range 1 to 2;         -- HDMI frames until the next measurement
      variable idx     : natural range 0 to C_LINES;
   begin
      if rising_edge(clk_i) then
         hs_d    <= hs_i;
         vs_d    <= vs_i;
         de_d    <= de_i;
         vs_fall := vs_i = '0' and vs_d = '1';

         -- distance counter: 1 in the clock cycle after ref_i, saturates while the reference is missing
         if ref_i = '1' then
            cnt     <= 1;
            ref_new <= '1';
         elsif cnt /= C_CNT_MAX then
            cnt <= cnt + 1;
         end if;

         -- measurement at the start of the HDMI picture (first rising edge of de_i after vs_i fell) and the
         -- decision. Without a new ref_i the counter shows the distance to an older picture of the core: not valid.
         if vs_fall then
            armed <= '1';
         elsif de_i = '1' and de_d = '0' and armed = '1' then
            armed   <= '0';
            ref_new <= ref_i;               -- a ref_i in this cycle belongs to the next measurement
            d       := cnt;
            valid   := ref_new = '1' and d /= C_CNT_MAX;
            missed  <= not ref_new;
            frames  := 1;
            if half_i = '1' then
               frames := 2;
            end if;
            if not valid then
               -- While locked, the stretch of the last frame stays. With half_i, every second measurement
               -- comes here, also before the lock.
               if good /= C_LOCK_FRAMES and (half_i = '0' or missed = '1') then
                  stretch <= 0;
               end if;
            elsif d <= target_i then
               if target_i - d > frames * C_K_MAX then
                  stretch <= C_K_MAX;
               elsif half_i = '1' then
                  stretch <= (target_i - d) / 2;      -- a constant: "/ frames" could become a real divider
               else
                  stretch <= target_i - d;
               end if;
            elsif d < target_i + band_i then
               stretch <= 0;
            else
               stretch <= C_K_MAX;
            end if;

            -- Lock window: from where one correction reaches the target, to the end of the band. So the
            -- surplus of a mode may be as large as the largest stretch. A measurement that is not valid
            -- leaves the lock counter alone.
            if valid then
               if d + frames * C_K_MAX >= target_i and d < target_i + band_i then
                  if good /= C_LOCK_FRAMES then
                     good <= good + 1;
                  end if;
               else
                  good <= 0;
               end if;
            end if;
         end if;

         -- stretch lines: the extra length of a line is set when its hsync begins. The scaler ends the line
         -- more than 100 clock cycles later, so htotal_o is stable around the end of every line.
         if hs_i = '1' and hs_d = '0' then
            if vs_pend = '1' or vs_fall then
               idx := 0;
            elsif line_idx /= C_LINES then
               idx := line_idx + 1;
            else
               idx := C_LINES;
            end if;
            vs_pend  <= '0';
            line_idx <= idx;
            if idx = C_LINES then
               extra <= 0;
            elsif idx < stretch mod C_LINES then
               extra <= stretch / C_LINES + 1;
            else
               extra <= stretch / C_LINES;
            end if;
         elsif vs_fall then
            vs_pend <= '1';
         end if;

         -- rst_i and enable_i = '0' clear all state but the edge detectors. A stretch line that is cut short
         -- is still htotal_i long.
         if rst_i = '1' or enable_i = '0' then
            cnt      <= C_CNT_MAX;
            ref_new  <= '0';
            armed    <= '0';
            missed   <= '0';
            stretch  <= 0;
            good     <= 0;
            vs_pend  <= '0';
            line_idx <= C_LINES;
            extra    <= 0;
         end if;
      end if;
   end process genlock_proc;

end architecture synthesis;
