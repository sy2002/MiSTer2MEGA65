----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a video_mixer that writes its input to a file, or plays its output from one
--
-- The real video_mixer.sv with the scandoubler is Verilog, and nvc does not run it.
-- So the bench runs in three steps: tb_demo_vga.vhd with this file writes
-- mixer_in.txt, tb_mixer_play.v sends it through the real mixer and writes
-- mixer_out.txt, and the same bench runs again and finds this file. Both runs have
-- the same clocks, so the parts behind the mixer see the real picture.
--
-- mixer_in.txt:  clock, scandoubler, HSYNC, VSYNC, HBLANK, VBLANK and color at each change.
--                The first line has the clock of the first pixel enable and the distance to the next.
-- mixer_out.txt: clock, HSYNC, VSYNC, DE and color at each change
--
-- M2M/vhdl/tests/analog_adjust has a simpler one that only knows a white picture.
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
   signal output : std_logic_vector(26 downto 0) := (others => '0');
begin

   p_file : process
      file     f_out  : text;
      file     f_in   : text;
      variable status : file_open_status;
      variable l      : line;
      variable input  : std_logic_vector(28 downto 0);
      variable last   : std_logic_vector(28 downto 0) := (others => '0');
      variable clock  : natural := 0;
      variable enable : natural := 0;                         -- clock of the last pixel enable
      variable count  : natural := 0;                         -- pixel enables so far, up to 2
      variable at     : integer := 0;                         -- clock of the next change
      variable value  : std_logic_vector(27 downto 0) := (others => '0');

      procedure read_change is
      begin
         at := -1;
         if not endfile(f_out) then
            readline(f_out, l);
            read(l, at);
            hread(l, value);
         end if;
      end procedure read_change;

   begin
      file_open(status, f_out, "mixer_out.txt", read_mode);
      if status = open_ok then
         read_change;
         loop
            if at = clock then
               output <= value(26 downto 0);
               read_change;
            end if;
            wait until rising_edge(CLK_VIDEO);
            clock := clock + 1;
         end loop;
      else
         file_open(f_in, "mixer_in.txt", write_mode);
         loop
            wait until rising_edge(CLK_VIDEO);
            if ce_pix = '1' then
               if count = 1 then
                  write(l, integer'image(enable) & " " & integer'image(clock - enable));
                  writeline(f_in, l);
               end if;
               count  := minimum(count + 1, 2);
               enable := clock;
            end if;
            input := scandoubler & HSync & VSync & HBlank & VBlank & std_logic_vector(R & G & B);
            if count = 2 and input /= last then
               write(l, integer'image(clock) & " " & to_string(to_bitvector(input(28 downto 24))) & " " &
                        to_hstring(to_bitvector(input(23 downto 0))));
               writeline(f_in, l);
               last := input;
            end if;
            clock := clock + 1;
         end loop;
      end if;
   end process p_file;

   VGA_HS      <= output(26);
   VGA_VS      <= output(25);
   VGA_DE      <= output(24);
   VGA_R       <= output(23 downto 16);
   VGA_G       <= output(15 downto 8);
   VGA_B       <= output(7 downto 0);
   CE_PIXEL    <= ce_pix;
   freeze_sync <= '0';
   gamma_bus   <= (others => 'Z');

end architecture model;
