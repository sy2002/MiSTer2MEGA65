----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: stand-ins for two Verilog modules of the analog pipeline
--
-- video_mixer passes the picture on. A bench that wants a doubled picture feeds a
-- doubled one. The real module is tested in M2M/vhdl/tests/scandoubler.
-- csync is a plain XOR, without the pulses of the real one.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity video_mixer is
   generic (
      LINEDOUBLER : integer := 0
   );
   port (
      CLK_VIDEO   : in  std_logic;
      CE_PIXEL    : out std_logic;
      ce_pix      : in  std_logic;
      scandoubler : in  std_logic;
      hq2x        : in  std_logic;
      gamma_bus   : inout std_logic_vector(21 downto 0);
      R           : in  unsigned(7 downto 0);
      G           : in  unsigned(7 downto 0);
      B           : in  unsigned(7 downto 0);
      HSync       : in  std_logic;
      VSync       : in  std_logic;
      HBlank      : in  std_logic;
      VBlank      : in  std_logic;
      HDMI_FREEZE : in  std_logic;
      freeze_sync : out std_logic;
      VGA_R       : out std_logic_vector(7 downto 0);
      VGA_G       : out std_logic_vector(7 downto 0);
      VGA_B       : out std_logic_vector(7 downto 0);
      VGA_VS      : out std_logic;
      VGA_HS      : out std_logic;
      VGA_DE      : out std_logic
   );
end entity video_mixer;

architecture model of video_mixer is
begin
   process (CLK_VIDEO)
   begin
      if rising_edge(CLK_VIDEO) then
         VGA_R  <= std_logic_vector(R);
         VGA_G  <= std_logic_vector(G);
         VGA_B  <= std_logic_vector(B);
         VGA_VS <= VSync;
         VGA_HS <= HSync;
         VGA_DE <= not (HBlank or VBlank);
      end if;
   end process;

   CE_PIXEL    <= ce_pix;
   freeze_sync <= '0';
   gamma_bus   <= (others => 'Z');
end architecture model;

library ieee;
use ieee.std_logic_1164.all;

entity csync is
   port (
      clk   : in  std_logic;
      hsync : in  std_logic;
      vsync : in  std_logic;
      csync : out std_logic
   );
end entity csync;

architecture model of csync is
begin
   csync <= hsync xor vsync;
end architecture model;
