----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: plays the rasters of check_overscan.py into analog_overscan.vhd
--
-- Each line of the file G_IN begins with two numbers, what to do and how long:
--
--    0 n hs vs hblank vblank field     these signals for n clocks
--    1 0 left right top bottom hs_width vs_lines delay     new offsets
--    2 n                               n clocks of reset
--
-- G_OUT gets a line for each change of the output: the clock, HBLANK and VBLANK.
-- Its last line is the number of clocks. check_overscan.py knows what has to come
-- out.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;
use std.textio.all;

entity tb_overscan_rasters is
   generic (
      G_IN  : string := "rasters.txt";
      G_OUT : string := "blanking.txt"
   );
end entity tb_overscan_rasters;

architecture simulation of tb_overscan_rasters is

   signal clk      : std_logic := '0';
   signal rst      : std_logic := '0';
   signal hs       : std_logic := '0';
   signal vs       : std_logic := '0';
   signal hblank   : std_logic := '1';
   signal vblank   : std_logic := '1';
   signal field    : std_logic := '0';
   signal left     : signed(11 downto 0) := (others => '0');
   signal right    : signed(11 downto 0) := (others => '0');
   signal top      : signed(11 downto 0) := (others => '0');
   signal bottom   : signed(11 downto 0) := (others => '0');
   signal hs_width : unsigned(13 downto 0) := (others => '0');
   signal vs_lines : unsigned( 5 downto 0) := (others => '0');
   signal delay    : unsigned( 9 downto 0) := (others => '0');
   signal hblank_o : std_logic;
   signal vblank_o : std_logic;

begin

   clk <= not clk after 5 ns;

   i_dut : entity work.analog_overscan
      port map (
         clk_i         => clk,
         rst_i         => rst,
         edge_left_i   => left,
         edge_right_i  => right,
         edge_top_i    => top,
         edge_bottom_i => bottom,
         hs_width_i    => hs_width,
         vs_lines_i    => vs_lines,
         delay_i       => delay,
         hs_i          => hs,
         vs_i          => vs,
         hblank_i      => hblank,
         vblank_i      => vblank,
         field_i       => field,
         hblank_o      => hblank_o,
         vblank_o      => vblank_o
      ); -- i_dut

   p_play : process
      file     f_in     : text open read_mode is G_IN;
      file     f_out    : text open write_mode is G_OUT;
      variable l_in     : line;
      variable l_out    : line;
      variable what     : integer;
      variable n        : integer;
      variable values   : integer_vector(1 to 7);
      variable clock    : natural := 0;
      variable last     : std_logic_vector(1 downto 0) := "UU";

      procedure read_values(count : natural) is
      begin
         for i in 1 to count loop
            read(l_in, values(i));
         end loop;
      end procedure read_values;

      pure function bit_of(value : integer) return std_logic is
      begin
         if value = 1 then
            return '1';
         end if;
         return '0';
      end function bit_of;

   begin
      while not endfile(f_in) loop
         readline(f_in, l_in);
         read(l_in, what);
         read(l_in, n);
         case what is
            when 0 =>
               read_values(5);
               hs     <= bit_of(values(1));
               vs     <= bit_of(values(2));
               hblank <= bit_of(values(3));
               vblank <= bit_of(values(4));
               field  <= bit_of(values(5));
            when 1 =>
               read_values(7);
               left     <= to_signed(values(1), 12);
               right    <= to_signed(values(2), 12);
               top      <= to_signed(values(3), 12);
               bottom   <= to_signed(values(4), 12);
               hs_width <= to_unsigned(values(5), 14);
               vs_lines <= to_unsigned(values(6), 6);
               delay    <= to_unsigned(values(7), 10);
            when others =>
               rst <= '1';
         end case;
         for i in 1 to n loop
            wait until rising_edge(clk);
            -- what was there before this edge belongs to this clock
            if (hblank_o & vblank_o) /= last then
               last := hblank_o & vblank_o;
               write(l_out, integer'image(clock) & " " & std_logic'image(hblank_o)(2) & " " &
                            std_logic'image(vblank_o)(2));
               writeline(f_out, l_out);
            end if;
            clock := clock + 1;
         end loop;
         if what = 2 then
            rst <= '0';
         end if;
      end loop;
      write(l_out, clock);
      writeline(f_out, l_out);
      file_close(f_out);
      report "RASTERS PLAYED";
      finish;
   end process p_play;

end architecture simulation;
