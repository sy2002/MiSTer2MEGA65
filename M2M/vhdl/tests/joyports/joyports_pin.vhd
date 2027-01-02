----------------------------------------------------------------------------------
-- Joystick ports test: model of one digital line of a joystick socket
--
-- A line has a pull-up and nothing that drives it high. It is low while the board (board_n_i, the
-- output enable of the open-drain driver) or a device (dev_n_i) pulls it, and for a rise time after
-- the last release. The rise time is drawn anew for every release, uniformly from rise_min_i to
-- rise_max_i; a pull during the rise starts the next rise at its release. The fall is immediate
-- (the driver of the board needs 17 to 39 ns), which gives the earliest echo of the own pull-down.
--
-- releases_o and rise_last_o are for the coverage checks of the benches.
--
-- It comes from tb_joyports of C64MEGA65.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;

entity joyports_pin is
   generic (
      G_SEED      : positive
   );
   port (
      board_n_i   : in  std_logic;                 -- '0': the board pulls the line low
      dev_n_i     : in  std_logic;                 -- '0': a device pulls the line low
      rise_min_i  : in  time;
      rise_max_i  : in  time;
      level_o     : out std_logic;                 -- the level of the line ('1': high)
      releases_o  : out natural;
      rise_last_o : out time
   );
end entity joyports_pin;

architecture model of joyports_pin is
   signal pulled : std_logic;
begin

   pulled <= '1' when board_n_i = '0' or dev_n_i = '0' else '0';

   line_proc : process
      variable s1      : positive := G_SEED;
      variable s2      : positive := 7919 + G_SEED * 31;
      variable r       : real;
      variable rise    : time;
      variable n       : natural := 0;
   begin
      level_o    <= '1';
      releases_o <= 0;
      loop
         if pulled /= '1' then
            wait until pulled = '1';
         end if;
         level_o <= '0';
         -- low until a release is followed by a full rise time without a new pull
         loop
            if pulled = '1' then
               wait until pulled = '0';
            end if;
            uniform(s1, s2, r);
            rise := rise_min_i + (rise_max_i - rise_min_i) * r;
            if rise = 0 fs then
               exit;
            end if;
            wait until pulled = '1' for rise;
            exit when pulled = '0';
         end loop;
         level_o     <= '1';
         n           := n + 1;
         releases_o  <= n;
         rise_last_o <= rise;
      end loop;
   end process line_proc;

end architecture model;
