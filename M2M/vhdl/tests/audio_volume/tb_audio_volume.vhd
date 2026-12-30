----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Testbench of audio_volume.vhd: applies one line of the file of test_audio_volume.py
-- in each clock cycle and compares the output behind the clock edge.
--
-- Line: menu line bits of the volume (binary), of the Stereo Mix (binary), left and
-- right sample, expected left and right output (decimal).
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_audio_volume is
   generic (
      G_VECTORS : string
   );
end entity tb_audio_volume;

architecture sim of tb_audio_volume is

   signal clk         : std_logic := '0';
   signal volume_menu : std_logic_vector(20 downto 0) := (others => '0');
   signal stereo_menu : std_logic_vector(3 downto 0)  := (others => '0');
   signal left_in     : signed(15 downto 0) := (others => '0');
   signal right_in    : signed(15 downto 0) := (others => '0');
   signal left_out    : signed(15 downto 0);
   signal right_out   : signed(15 downto 0);

begin

   dut : entity work.audio_volume
      port map (
         clk_i         => clk,
         volume_menu_i => volume_menu,
         stereo_menu_i => stereo_menu,
         audio_left_i  => left_in,
         audio_right_i => right_in,
         audio_left_o  => left_out,
         audio_right_o => right_out
      ); -- dut

   test_proc : process
      file     f                      : text open read_mode is G_VECTORS;
      variable l                      : line;
      variable volume_bits            : bit_vector(20 downto 0);
      variable stereo_bits            : bit_vector(3 downto 0);
      variable left, right            : integer;
      variable want_left, want_right  : integer;
      variable cycles, errors         : natural := 0;
   begin
      while not endfile(f) loop
         readline(f, l);
         read(l, volume_bits);
         read(l, stereo_bits);
         read(l, left);
         read(l, right);
         read(l, want_left);
         read(l, want_right);
         volume_menu <= to_stdlogicvector(volume_bits);
         stereo_menu <= to_stdlogicvector(stereo_bits);
         left_in     <= to_signed(left, 16);
         right_in    <= to_signed(right, 16);
         wait for 5 ns;
         clk <= '1';
         wait for 5 ns;
         cycles := cycles + 1;
         if to_integer(left_out) /= want_left or to_integer(right_out) /= want_right or is_x(std_logic_vector(left_out & right_out)) then
            errors := errors + 1;
            if errors <= 5 then
               write(output, "line " & integer'image(cycles) & ": " & integer'image(to_integer(left_out)) & " " &
                             integer'image(to_integer(right_out)) & " instead of " & integer'image(want_left) & " " &
                             integer'image(want_right) & LF);
            end if;
         end if;
         clk <= '0';
      end loop;
      write(output, "cycles " & integer'image(cycles) & ", errors " & integer'image(errors) & LF);
      wait;
   end process test_proc;

end architecture sim;
