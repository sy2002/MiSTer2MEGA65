----------------------------------------------------------------------------------------------------
-- Test of cdc_stable.vhd: a bus that crosses into another clock domain never shows a mix of two values
--
-- A register at 50 MHz takes a new random value every 160 ns to 1.5 us. Each bit has its own delay of
-- 0 to 3 ns on the way to the other clock domain. A bit that changes within 0.2 ns before the clock
-- edge is sampled with a random value (metastability). The other clock runs at 31.527778 MHz.
--
-- The output has to show every value, in the right order. For comparison the same bits go through two
-- flip-flops each, as in xpm_cdc_array_single. This model has to show mixed values: otherwise the test
-- proves nothing.
--
-- It comes from tb_amiga_cdc of C64MEGA65.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity cdc_stable_test is
   generic (
      G_CHANGES : natural := 5_000
   );
end entity cdc_stable_test;

architecture sim of cdc_stable_test is

   constant C_SRC_HALF : time := 10 ns;
   constant C_DST_HALF : time := 0.5 sec / 31_527_778;
   constant C_META     : time := 200 ps;

   subtype bus_t is std_logic_vector(31 downto 0);

   signal running      : boolean := true;
   signal src_clk      : std_logic := '0';
   signal dst_clk      : std_logic := '0';
   signal src_data     : bus_t := (others => '0');            -- the register at 50 MHz
   signal routed       : bus_t := (others => '0');            -- the same with the delay of each bit
   signal changed      : time_vector(bus_t'range) := (others => 0 ns);
   signal sampled      : bus_t := (others => '0');            -- first flip-flop with metastability
   signal per_bit      : bus_t := (others => '0');            -- second flip-flop
   signal dst_data     : bus_t;

   -- The value with the number k: a pseudo-random function, so that the check can follow the sequence
   function value(k : natural) return bus_t is
      variable x : unsigned(bus_t'range) := to_unsigned(k, 32);
   begin
      for i in 1 to 2 loop
         x := x xor shift_right(x, 16);
         x := resize(x * unsigned'(x"7FEB352D"), 32);
         x := x xor shift_right(x, 15);
         x := resize(x * unsigned'(x"846CA68B"), 32);
      end loop;
      return bus_t(x xor shift_right(x, 16));
   end function value;

begin

   src_clk <= not src_clk after C_SRC_HALF when running;
   dst_clk <= not dst_clk after C_DST_HALF when running;

   route : for b in bus_t'range generate
      routed(b)  <= transport src_data(b) after ((b * 37 + 11) mod 31) * 100 ps;
      changed(b) <= now when routed(b)'event;
   end generate route;

   i_cdc_stable : entity work.cdc_stable
      generic map (
         G_REGISTER_SRC => false,
         G_DATA_SIZE    => 32
      )
      port map (
         src_clk_i  => src_clk,
         src_data_i => routed,
         dst_clk_i  => dst_clk,
         dst_data_o => dst_data
      ); -- i_cdc_stable

   two_flipflops : process (dst_clk)
      variable seed1, seed2 : positive := 2;
      variable x            : real;
   begin
      if rising_edge(dst_clk) then
         for b in bus_t'range loop
            sampled(b) <= routed(b);
            if now - changed(b) < C_META then
               uniform(seed1, seed2, x);
               sampled(b) <= '1' when x < 0.5 else '0';
            end if;
         end loop;
         per_bit <= sampled;
      end if;
   end process two_flipflops;

   check : process
      -- A checker follows the sequence: the output is the current value or the next one
      type follower_t is record
         pos     : natural;
         current : bus_t;
         coming  : bus_t;
      end record follower_t;

      variable stable    : follower_t := (0, value(0), value(1));
      variable flipflops : follower_t := (0, value(0), value(1));
      variable mixed     : natural := 0;
      variable ok        : boolean;

      procedure follow(data : bus_t; f : inout follower_t; ok : out boolean) is
      begin
         ok := data = f.current or data = f.coming;
         if data /= f.current and data = f.coming then
            f := (f.pos + 1, f.coming, value(f.pos + 2));
         end if;
      end procedure follow;

   begin
      wait until falling_edge(dst_clk) and not is_x(dst_data);
      while running loop
         follow(dst_data, stable, ok);
         assert ok report "cdc_stable shows " & to_hstring(dst_data) & ", but the value changes from " &
                          to_hstring(stable.current) & " to " & to_hstring(stable.coming) severity failure;
         follow(per_bit, flipflops, ok);
         if not ok then
            mixed := mixed + 1;
         end if;
         wait until falling_edge(dst_clk) or not running;
      end loop;
      assert stable.pos = G_CHANGES report "cdc_stable lost a value" severity failure;
      assert mixed > 0 report "the two flip-flops show no mixed value" severity failure;
      report integer'image(G_CHANGES) & " values: cdc_stable shows each of them, two flip-flops per bit show " &
             integer'image(mixed) & " mixed values";
      report "cdc_stable_test: done";
      wait;
   end process check;

   source : process
      variable seed1, seed2 : positive := 3;
      variable x            : real;
   begin
      for i in 1 to G_CHANGES loop
         uniform(seed1, seed2, x);
         for c in 0 to 7 + integer(x * 67.0) loop
            wait until rising_edge(src_clk);
         end loop;
         src_data <= value(i);
      end loop;
      wait for 1 us;
      running <= false;
      wait;
   end process source;

end architecture sim;
