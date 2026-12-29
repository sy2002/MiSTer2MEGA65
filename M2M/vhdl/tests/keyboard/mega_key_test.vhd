----------------------------------------------------------------------------------------------------
-- Test of the MEGA key state in m2m_keyb.vhd
--
-- The right click of an Amiga mouse needs to know whether the MEGA key is held, also while the menu is
-- open. The test runs the real keyboard chain with a model of the keyboard: a press arrives at
-- mega_key_n_o within 1.7 ms and a release within 2.8 ms, and no other key moves the signal.
--
-- The checks come from tb_amiga_keyb of C64MEGA65.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity mega_key_test is
   generic (
      G_CLK_SPEED : natural := 5_000_000
   );
end entity mega_key_test;

architecture sim of mega_key_test is

   constant C_MEGA     : natural := 61;                     -- key number of keyboard.vhd

   signal clk          : std_logic := '0';
   signal running      : boolean   := true;
   signal kio8         : std_logic;
   signal kio10        : std_logic;
   signal keys_n       : std_logic_vector(0 to 79) := (others => '1');
   signal enable_core  : std_logic := '1';
   signal mega_key_n   : std_logic;
   signal changes      : natural := 0;

begin

   clk <= not clk after 0.5 sec / G_CLK_SPEED when running;

   i_m2m_keyb : entity work.m2m_keyb
      port map (
         clk_main_i       => clk,
         clk_main_speed_i => G_CLK_SPEED,
         kio8_o           => kio8,
         kio9_o           => open,
         kio10_i          => kio10,
         enable_core_i    => enable_core,
         key_num_o        => open,
         key_pressed_n_o  => open,
         capslock_n_o     => open,
         mega_key_n_o     => mega_key_n,
         osm_key_a_i      => C_MEGA,                        -- the menu key may use the same key
         osm_key_b_i      => 63,
         osm_combo_i      => '1',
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
         glitch_i => '0'
      ); -- i_keyboard

   count : process (mega_key_n)
   begin
      if now > 0 ns then
         changes <= changes + 1;
      end if;
   end process count;

   test : process
   begin
      wait for 5 ms;
      assert mega_key_n = '1' and changes = 0 report "the key is pressed after the start" severity failure;

      for i in 0 to 9 loop
         enable_core <= not enable_core;
         keys_n(C_MEGA) <= '0';
         wait until mega_key_n = '0' for 1.7 ms;
         assert mega_key_n = '0' report "a press does not arrive within 1.7 ms" severity failure;
         wait for 3.3 ms + i * 0.13 ms;
         assert mega_key_n = '0' report "the key does not stay pressed" severity failure;
         keys_n(C_MEGA) <= '1';
         wait until mega_key_n = '1' for 2.8 ms;
         assert mega_key_n = '1' report "a release does not arrive within 2.8 ms" severity failure;
         wait for 3 ms;
      end loop;
      assert changes = 20 report "the signal changed " & to_string(changes) & " times" severity failure;

      -- all other keys at once
      keys_n <= (C_MEGA => '1', others => '0');
      wait for 5 ms;
      assert changes = 20 report "another key moves the signal" severity failure;

      report "mega_key_test: done";
      running <= false;
      wait;
   end process test;

end architecture sim;
