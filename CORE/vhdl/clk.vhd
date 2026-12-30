-------------------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework  
--
-- Clock Generator using the Xilinx specific MMCME2_ADV:
--
--   @TODO YOURCORE expects 54 MHz
--
-- The core has two clocks: its original one, and a second one that is a little faster ("flicker-free").
--
-- HDMI shows exactly 50 pictures per second. With its original clock of 54 MHz the demo core makes only
-- 49.920, like most machines for PAL televisions: 54,000,000 Hz / (4 x 864 x 313) clock cycles per picture.
-- The scaler has one frame buffer, so every 12 seconds the reader (HDMI) would overtake the writer (the core),
-- and then the upper and the lower part of the screen show two different pictures: a tear line. With the
-- faster clock the core makes 50.039 pictures per second. mega65.vhd switches between the two clocks, so that
-- the core makes exactly 50.000 on average.
--
-- @PORT-TODO: Find the two clocks of your core. One of them is the original clock. The other one has to bring
-- the frame rate of the core to the other side of the frame rate of HDMI, and not more than about 0.5 percent
-- away from the original. A machine that is too fast for HDMI, like the C64 with 50.124 Hz, needs a slower twin.
--
-- The numbers. The board has 100 MHz.
--
--              CLKFBOUT_MULT_F   VCO         CLKOUT0_DIVIDE_F   main_clk        pictures per second
--    original       6.750        675.0 MHz        12.500        54.000000 MHz        49.920
--    faster         7.375        737.5 MHz        13.625        54.128440 MHz        50.039
--
-- The limits of the MMCM in the FPGA of the MEGA65 (xc7a200t, speed grade -2: Xilinx DS181 and UG472):
-- VCO 600 to 1440 MHz, phase detector (100 MHz / DIVCLK_DIVIDE) 10 to 500 MHz, CLKFBOUT_MULT_F 2 to 64 and
-- CLKOUT0_DIVIDE_F 1 to 128, both in steps of 0.125.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
-------------------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

library unisim;
use unisim.vcomponents.all;

library xpm;
use xpm.vcomponents.all;

entity clk is
   port (
      sys_clk_i       : in  std_logic;   -- expects 100 MHz

      -- 0 = original clock, 1 = the faster one. The signal can change at any time and in any clock domain.
      core_speed_i    : in  std_logic;

      main_clk_o      : out std_logic;   -- main's @TODO 54 MHz main clock
      main_rst_o      : out std_logic    -- main's reset, synchronized
   );
end entity clk;

architecture rtl of clk is

signal main_fb            : std_logic;
signal main_fb_mmcm       : std_logic;
signal main_clk_mmcm      : std_logic;
signal main_locked        : std_logic;

signal fast_fb            : std_logic;
signal fast_fb_mmcm       : std_logic;
signal fast_clk_mmcm      : std_logic;
signal fast_locked        : std_logic;

begin

   -------------------------------------------------------------------------------------
   -- The original clock of the core
   -------------------------------------------------------------------------------------

   i_clk_main : MMCME2_ADV
      generic map (
         BANDWIDTH            => "OPTIMIZED",
         CLKOUT4_CASCADE      => FALSE,
         COMPENSATION         => "ZHOLD",
         STARTUP_WAIT         => FALSE,
         CLKIN1_PERIOD        => 10.0,       -- INPUT @ 100 MHz
         REF_JITTER1          => 0.010,
         DIVCLK_DIVIDE        => 1,
         CLKFBOUT_MULT_F      => 6.750,      -- 675 MHz
         CLKFBOUT_PHASE       => 0.000,
         CLKFBOUT_USE_FINE_PS => FALSE,
         CLKOUT0_DIVIDE_F     => 12.500,     -- 54 MHz
         CLKOUT0_PHASE        => 0.000,
         CLKOUT0_DUTY_CYCLE   => 0.500,
         CLKOUT0_USE_FINE_PS  => FALSE
      )
      port map (
         -- Output clocks
         CLKFBOUT            => main_fb_mmcm,
         CLKOUT0             => main_clk_mmcm,
         -- Input clock control
         CLKFBIN             => main_fb,
         CLKIN1              => sys_clk_i,
         CLKIN2              => '0',
         -- Tied to always select the primary input clock
         CLKINSEL            => '1',
         -- Ports for dynamic reconfiguration
         DADDR               => (others => '0'),
         DCLK                => '0',
         DEN                 => '0',
         DI                  => (others => '0'),
         DO                  => open,
         DRDY                => open,
         DWE                 => '0',
         -- Ports for dynamic phase shift
         PSCLK               => '0',
         PSEN                => '0',
         PSINCDEC            => '0',
         PSDONE              => open,
         -- Other control and status signals
         LOCKED              => main_locked,
         CLKINSTOPPED        => open,
         CLKFBSTOPPED        => open,
         PWRDWN              => '0',
         RST                 => '0'
      ); -- i_clk_main

   -------------------------------------------------------------------------------------
   -- The faster twin
   --
   -- Each clock has an MMCM of its own, and both always run: the switch below waits for an edge of the
   -- clock that it leaves and for one of the clock that it goes to.
   -- CORE.xdc names the instance i_clk_fast. If you rename it, rename it there, too.
   -------------------------------------------------------------------------------------

   i_clk_fast : MMCME2_ADV
      generic map (
         BANDWIDTH            => "OPTIMIZED",
         CLKOUT4_CASCADE      => FALSE,
         COMPENSATION         => "ZHOLD",
         STARTUP_WAIT         => FALSE,
         CLKIN1_PERIOD        => 10.0,       -- INPUT @ 100 MHz
         REF_JITTER1          => 0.010,
         DIVCLK_DIVIDE        => 1,
         CLKFBOUT_MULT_F      => 7.375,      -- 737.5 MHz
         CLKFBOUT_PHASE       => 0.000,
         CLKFBOUT_USE_FINE_PS => FALSE,
         CLKOUT0_DIVIDE_F     => 13.625,     -- 54.12844 MHz
         CLKOUT0_PHASE        => 0.000,
         CLKOUT0_DUTY_CYCLE   => 0.500,
         CLKOUT0_USE_FINE_PS  => FALSE
      )
      port map (
         -- Output clocks
         CLKFBOUT            => fast_fb_mmcm,
         CLKOUT0             => fast_clk_mmcm,
         -- Input clock control
         CLKFBIN             => fast_fb,
         CLKIN1              => sys_clk_i,
         CLKIN2              => '0',
         -- Tied to always select the primary input clock
         CLKINSEL            => '1',
         -- Ports for dynamic reconfiguration
         DADDR               => (others => '0'),
         DCLK                => '0',
         DEN                 => '0',
         DI                  => (others => '0'),
         DO                  => open,
         DRDY                => open,
         DWE                 => '0',
         -- Ports for dynamic phase shift
         PSCLK               => '0',
         PSEN                => '0',
         PSINCDEC            => '0',
         PSDONE              => open,
         -- Other control and status signals
         LOCKED              => fast_locked,
         CLKINSTOPPED        => open,
         CLKFBSTOPPED        => open,
         PWRDWN              => '0',
         RST                 => '0'
      ); -- i_clk_fast

   -------------------------------------------------------------------------------------
   -- Output buffering
   -------------------------------------------------------------------------------------

   main_fb_bufg : BUFG
      port map (
         I => main_fb_mmcm,
         O => main_fb
      );

   fast_fb_bufg : BUFG
      port map (
         I => fast_fb_mmcm,
         O => fast_fb
      );

   -- This buffer changes between two clocks without a shortened pulse
   main_clk_bufgmux : BUFGMUX_CTRL
      port map (
         I0 => main_clk_mmcm,
         I1 => fast_clk_mmcm,
         S  => core_speed_i,
         O  => main_clk_o
      );

   -------------------------------------
   -- Reset generation
   -------------------------------------

   i_xpm_cdc_async_rst_main : xpm_cdc_async_rst
      generic map (
         RST_ACTIVE_HIGH => 1,
         DEST_SYNC_FF    => 6
      )
      port map (
         -- The core waits for both clocks. If the switch went to a clock that does not run yet, the core would stop.
         src_arst  => not (main_locked and fast_locked),   -- 1-bit input: Source reset signal.
         dest_clk  => main_clk_o,        -- 1-bit input: Destination clock.
         dest_arst => main_rst_o         -- 1-bit output: src_rst synchronized to the destination clock domain.
                                         -- This output is registered.
      );

end architecture rtl;

