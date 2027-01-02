----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Shared by the benches of the Avalon blocks in M2M/vhdl/memory
--
-- Master and memory know the same start values, byte by byte. So they agree on
-- the contents of the memory even when they see it through buses of different
-- widths.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

package avm_test_pkg is

   -- Value of a byte of the memory before the first write
   function init_byte(address : natural) return std_logic_vector;

   -- A random number from low to high
   procedure random(variable seed1, seed2 : inout positive;
                    constant low, high    : in    integer;
                    variable result       : out   integer);

   -- True in percent of all calls
   procedure chance(variable seed1, seed2 : inout positive;
                    constant percent      : in    natural;
                    variable result       : out   boolean);

end package avm_test_pkg;

package body avm_test_pkg is

   function init_byte(address : natural) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned((address * 37 + address / 256 * 11 + 5) mod 256, 8));
   end function init_byte;

   procedure random(variable seed1, seed2 : inout positive;
                    constant low, high    : in    integer;
                    variable result       : out   integer) is
      variable r : real;
   begin
      uniform(seed1, seed2, r);
      result := low + integer(floor(r * real(high - low + 1)));
   end procedure random;

   procedure chance(variable seed1, seed2 : inout positive;
                    constant percent      : in    natural;
                    variable result       : out   boolean) is
      variable r : real;
   begin
      uniform(seed1, seed2, r);
      result := r * 100.0 < real(percent);
   end procedure chance;

end package body avm_test_pkg;
