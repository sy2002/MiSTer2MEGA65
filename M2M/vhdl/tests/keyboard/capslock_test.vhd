----------------------------------------------------------------------------------------------------
-- Test of the Caps Lock state in m2m_keyb.vhd
--
-- The keyboard toggles Caps Lock by itself and sends the state in every frame. m2m_keyb passes a new
-- state on after 4 ms. The test runs the real keyboard chain with a model of the keyboard:
--
--  * a change arrives at capslock_n_o after 4.0 to 4.6 ms: the filter and at most one frame
--  * it also arrives while the menu is open, when no key reaches the core
--  * a wrong Caps Lock bit in up to 7 frames changes nothing
--  * the key scan reports Caps Lock as key 72 as well
--  * the LED can already be on when the core starts
--
-- The checks come from tb_capslock of C64MEGA65.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity capslock_test is
   generic (
      G_CLK_SPEED : natural := 10_000_000
   );
end entity capslock_test;

architecture sim of capslock_test is

   constant C_CAPSLOCK : natural := 72;                    -- key numbers of keyboard.vhd
   constant C_I        : natural := 33;
   constant C_START_N  : std_logic_vector(0 to 1) := "10"; -- Caps Lock at power-on, low active
   constant C_FRAME    : time    := 141 * 2 * (G_CLK_SPEED / 625_000 + 1) * (1 sec / G_CLK_SPEED);
   constant C_MIN      : time    := 4.0 ms;
   constant C_MAX      : time    := 4.05 ms + C_FRAME;

   signal clk          : std_logic := '0';
   signal running      : boolean   := true;
   signal finished     : std_logic_vector(0 to 1) := "00";

begin

   clk <= not clk after 0.5 sec / G_CLK_SPEED when running;

   running <= finished /= "11";

   -- two machines: Caps Lock is off or on at power-on
   machines : for start in 0 to 1 generate
      signal kio8         : std_logic;
      signal kio10        : std_logic;
      signal keys_n       : std_logic_vector(0 to 79) := (C_CAPSLOCK => C_START_N(start), others => '1');
      signal glitch       : std_logic := '0';
      signal enable_core  : std_logic := '1';
      signal key_num      : integer range 0 to 79;
      signal key_n        : std_logic;
      signal core_keys_n  : std_logic_vector(0 to 79) := (others => '1');
      signal capslock_n   : std_logic;
      signal changes      : natural := 0;
   begin

      i_m2m_keyb : entity work.m2m_keyb
         port map (
            clk_main_i       => clk,
            clk_main_speed_i => G_CLK_SPEED,
            kio8_o           => kio8,
            kio9_o           => open,
            kio10_i          => kio10,
            enable_core_i    => enable_core,
            key_num_o        => key_num,
            key_pressed_n_o  => key_n,
            capslock_n_o     => capslock_n,
            mega_key_n_o     => open,
            osm_key_a_i      => 67,
            osm_key_b_i      => 67,
            osm_combo_i      => '0',
            power_led_i      => '1',
            power_led_col_i  => x"00FF00",
            drive_led_i      => '0',
            drive_led_col_i  => x"000000",
            qnice_keys_n_o   => open
         ); -- i_m2m_keyb

      i_keyboard : entity work.keyboard_model
         port map (
            kio8_i   => kio8,
            kio10_o  => kio10,
            keys_n_i => keys_n,
            glitch_i => glitch
         ); -- i_keyboard

      watch : process (clk)
      begin
         if rising_edge(clk) then
            core_keys_n(key_num) <= key_n;
         end if;
      end process watch;

      count : process (capslock_n)
      begin
         if now > 0 ns then
            changes <= changes + 1;
         end if;
      end process count;

      test : process

         -- The keyboard toggles Caps Lock, and the core sees it in time
         procedure toggle(expected_changes : natural; step : string) is
            constant C_NEW     : std_logic := not keys_n(C_CAPSLOCK);
            constant C_PRESSED : time      := now;
         begin
            keys_n(C_CAPSLOCK) <= C_NEW;
            wait until capslock_n = C_NEW for 2 * C_MAX;
            assert capslock_n = C_NEW report step & ": the new state does not arrive" severity failure;
            assert now - C_PRESSED >= C_MIN and now - C_PRESSED <= C_MAX
               report step & ": the new state arrives after " & to_string(now - C_PRESSED, us) severity failure;
            wait for 2 * C_MAX;
            assert changes = expected_changes report step & ": the state changes more than once" severity failure;
         end procedure toggle;

         procedure disturb(frames : positive) is
         begin
            glitch <= '1';
            wait for frames * C_FRAME;
            glitch <= '0';
            wait for 2 * C_MAX;
            assert changes = 1
               report "a wrong bit in " & to_string(frames) & " frames gets through" severity failure;
         end procedure disturb;

      begin
         if start = 0 then
            -- An ordinary key shows that the model of the keyboard and the scan agree about the bits
            keys_n(C_I) <= '0';
            wait for 3 ms;
            assert core_keys_n = (0 to C_I - 1 => '1') & '0' & (C_I + 1 to 79 => '1')
               report "the scan does not report exactly the pressed key" severity failure;
            keys_n(C_I) <= '1';
            wait for 7 ms;
            assert capslock_n = '1' and changes = 0 report "Caps Lock is off since power-on" severity failure;

            toggle(1, "Caps Lock on");
            assert core_keys_n(C_CAPSLOCK) = '0' report "the scan does not report key 72" severity failure;
            disturb(1);
            disturb(7);

            enable_core <= '0';
            wait for 3 ms;
            toggle(2, "Caps Lock off while the menu is open");
            toggle(3, "Caps Lock on while the menu is open");
            assert core_keys_n = (0 to 79 => '1') report "a key reaches the core while the menu is open"
               severity failure;
         else
            wait for C_MIN;
            assert capslock_n = '1' report "the filter does not work after power-on" severity failure;
            wait for C_MAX + C_FRAME - C_MIN;
            assert capslock_n = '0' and changes = 1 report "the LED is on at power-on" severity failure;
            wait for 3 ms;
            toggle(2, "Caps Lock off after a start with the LED on");
         end if;

         finished(start) <= '1';
         wait until not running;
         if start = 0 then
            report "capslock_test: done";
         end if;
         wait;
      end process test;

   end generate machines;

end architecture sim;
