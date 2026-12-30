----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a video_mixer that writes its input to a file, or plays its output from one
--
-- The real video_mixer.sv with the scandoubler is Verilog, and nvc does not run it.
-- So check_analog_pins.py simulates in three steps: analog_pipeline.vhd with this
-- file writes mixer_in.txt, tb_mixer_file.v sends it through the real mixer and
-- writes mixer_out.txt, and the same bench runs again and finds this file. Every
-- run has the same clocks, so the parts behind the mixer see the real picture.
--
-- mixer_in.txt:  number of clocks, HSYNC, VSYNC, HBLANK, VBLANK and the pixel enable
-- mixer_out.txt: clock, HSYNC, VSYNC and DE at each change
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.textio.all;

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
   signal hs, vs, de : std_logic := '0';
begin

   p_file : process
      file     f_out  : text;
      file     f_in   : text;
      variable status : file_open_status;
      variable l      : line;
      variable n      : natural := 0;                         -- clocks without a change
      variable input  : std_logic_vector(1 to 5) := "00110";
      variable clock  : natural := 0;
      variable at     : integer := 0;                         -- clock of the next change
      variable value  : bit_vector(1 to 3) := "000";

      procedure read_change is
      begin
         at := -1;
         if not endfile(f_out) then
            readline(f_out, l);
            read(l, at);
            read(l, value);
         end if;
      end procedure read_change;

   begin
      file_open(status, f_out, "mixer_out.txt", read_mode);
      if status = open_ok then
         read_change;
         loop
            if at = clock then
               (hs, vs, de) <= to_stdlogicvector(value);
               read_change;
            end if;
            wait until rising_edge(CLK_VIDEO);
            clock := clock + 1;
         end loop;
      else
         file_open(f_in, "mixer_in.txt", write_mode);
         loop
            wait until rising_edge(CLK_VIDEO);
            if std_logic_vector'(HSync & VSync & HBlank & VBlank & ce_pix) /= input then
               write(l, integer'image(n) & " " & to_string(to_bitvector(input)));
               writeline(f_in, l);
               input := HSync & VSync & HBlank & VBlank & ce_pix;
               n     := 0;
            end if;
            n := n + 1;
         end loop;
      end if;
   end process p_file;

   VGA_HS      <= hs;
   VGA_VS      <= vs;
   VGA_DE      <= de;
   VGA_R       <= (others => de);
   VGA_G       <= (others => de);
   VGA_B       <= (others => de);
   CE_PIXEL    <= ce_pix;
   freeze_sync <= '0';
   gamma_bus   <= (others => 'Z');

end architecture model;
