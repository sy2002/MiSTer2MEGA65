----------------------------------------------------------------------------------------------------
-- Test of the menu key in m2m_keyb.vhd
--
-- The real keyboard chain of M2M runs with a model of the keyboard and a model of the Shell. The model
-- of the Shell does what KEYB$SCAN and KEYB$GETKEY of keyboard.asm do: a key counts once when it goes
-- down, and the key with the lowest bit comes first. The menu key opens and closes the menu, Run/Stop
-- closes it. The test presses keys and checks whether the menu is open afterwards.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity menu_key_test is
   generic (
      G_CLK_SPEED : natural := 5_000_000
   );
end entity menu_key_test;

architecture sim of menu_key_test is

   -- key numbers of keyboard.vhd
   constant C_INS_DEL  : natural := 0;
   constant C_RETURN   : natural := 1;
   constant C_F1       : natural := 4;
   constant C_MEGA     : natural := 61;
   constant C_RUN_STOP : natural := 63;
   constant C_HELP     : natural := 67;
   constant C_F11      : natural := 69;
   constant C_F13      : natural := 70;
   constant C_UP       : natural := 73;

   -- bits of qnice_keys_n, see sysdef.asm
   constant C_BIT_UP       : natural := 0;
   constant C_BIT_RETURN   : natural := 4;
   constant C_BIT_RUN_STOP : natural := 6;
   constant C_BIT_MENU     : natural := 7;

   -- One round of the key scan takes 1.11 ms. After this time every change has reached the Shell.
   constant C_SETTLE   : time := 3 ms;

   signal clk          : std_logic := '0';
   signal running      : boolean   := true;
   signal kio8         : std_logic;
   signal kio10        : std_logic;
   signal keys_n       : std_logic_vector(0 to 79) := (others => '1');
   signal qnice_keys_n : std_logic_vector(15 downto 0);
   signal menu_key_n   : std_logic;
   signal key_num      : integer range 0 to 79;
   signal key_n        : std_logic;
   signal core_keys_n  : std_logic_vector(0 to 79) := (others => '1');

   signal osm_key_a    : integer range 0 to 79 := C_HELP;
   signal osm_key_b    : integer range 0 to 79 := C_HELP;
   signal osm_combo    : std_logic := '0';

   signal menu_open    : boolean := false;
   signal enable_core  : std_logic;

begin

   clk <= not clk after 0.5 sec / G_CLK_SPEED when running;

   -- the Shell takes the keyboard away from the core while the menu is open
   enable_core <= '0' when menu_open else '1';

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
         capslock_n_o     => open,
         mega_key_n_o     => open,
         osm_key_a_i      => osm_key_a,
         osm_key_b_i      => osm_key_b,
         osm_combo_i      => osm_combo,
         power_led_i      => '1',
         power_led_col_i  => x"00FF00",
         drive_led_i      => '0',
         drive_led_col_i  => x"000000",
         qnice_keys_n_o   => qnice_keys_n
      ); -- i_m2m_keyb

   i_keyboard : entity work.keyboard_model
      port map (
         kio8_i   => kio8,
         kio10_o  => kio10,
         keys_n_i => keys_n,
         glitch_i => '0'
      ); -- i_keyboard

   menu_key_n <= qnice_keys_n(C_BIT_MENU);

   -- what the core sees
   core : process (clk)
   begin
      if rising_edge(clk) then
         core_keys_n(key_num) <= key_n;
      end if;
   end process core;

   shell : process
      variable last, new_keys : std_logic_vector(15 downto 0) := (others => '0');
   begin
      while running loop
         wait for 50 us;
         new_keys := new_keys or (not qnice_keys_n and not last);
         last     := not qnice_keys_n;
         for i in new_keys'low to new_keys'high loop
            if new_keys(i) = '1' then
               new_keys(i) := '0';
               if i = C_BIT_MENU then
                  menu_open <= not menu_open;
               elsif i = C_BIT_RUN_STOP then
                  menu_open <= false;
               end if;
               exit;
            end if;
         end loop;
      end loop;
      wait;
   end process shell;

   test : process

      procedure press(key : natural) is
      begin
         keys_n(key) <= '0';
         wait for C_SETTLE;
      end procedure press;

      procedure let_go(key : natural) is
      begin
         keys_n(key) <= '1';
         wait for C_SETTLE;
      end procedure let_go;

      procedure tap(key : natural) is
      begin
         press(key);
         let_go(key);
      end procedure tap;

      procedure expect(is_open : boolean; step : string) is
      begin
         assert menu_open = is_open
            report step & ": the menu is " & to_string(menu_open) & ", expected " & to_string(is_open)
            severity failure;
      end procedure expect;

      procedure choose(a, b : natural; combo : std_logic) is
      begin
         osm_key_a <= a;
         osm_key_b <= b;
         osm_combo <= combo;
         wait for C_SETTLE;
      end procedure choose;

      -- Holds key a, presses key b, and releases them with the given delays
      procedure pair(a, b : natural; delay_a, delay_b : time) is
      begin
         press(a);
         press(b);
         keys_n(a) <= '1' after delay_a;
         keys_n(b) <= '1' after delay_b;
         wait for delay_a + delay_b + C_SETTLE;
      end procedure pair;

      type delays_t is array (natural range <>) of time;
      constant C_DELAYS : delays_t := (0 ms, 0.4 ms, 2.5 ms);

   begin
      wait for 2 * C_SETTLE;
      assert qnice_keys_n = x"FFFF" report "a key is pressed after the start" severity failure;

      report "one key: Help";
      press(C_HELP);
      expect(true, "Help is held");
      let_go(C_HELP);
      expect(true, "Help is released");
      tap(C_HELP);
      expect(false, "Help again");
      tap(C_HELP);
      tap(C_RUN_STOP);
      expect(false, "Run/Stop closes the menu");
      tap(C_RUN_STOP);
      tap(C_F11);
      tap(C_MEGA);
      tap(C_F1);
      expect(false, "other keys do not open the menu");
      keys_n(C_INS_DEL) <= '0';
      press(C_RETURN);
      assert qnice_keys_n(C_BIT_RETURN) = '0' report "the Shell does not see Return" severity failure;
      assert core_keys_n(C_INS_DEL) = '0' and core_keys_n(C_RETURN) = '0'
         report "the core does not see INS/DEL and Return" severity failure;
      keys_n(C_INS_DEL) <= '1';
      let_go(C_RETURN);

      report "one key: F11, while the second key and the core do not matter";
      choose(C_F11, C_HELP, '0');
      tap(C_HELP);
      expect(false, "Help does nothing");
      press(C_F11);
      expect(true, "F11 opens");
      assert core_keys_n(C_F11) = '1' report "a key reached the core while the menu is open" severity failure;
      let_go(C_F11);
      tap(C_F11);
      expect(false, "F11 closes");
      keys_n(C_HELP) <= '0';
      wait for C_SETTLE;
      assert core_keys_n(C_HELP) = '0' report "the core does not see Help" severity failure;
      let_go(C_HELP);
      choose(C_F11, C_RUN_STOP, '0');
      press(C_F11);
      tap(C_RUN_STOP);
      expect(false, "Run/Stop closes the menu while F11 is held: it is no part of a pair");
      let_go(C_F11);

      report "two keys: MEGA and Run/Stop";
      choose(C_MEGA, C_RUN_STOP, '1');
      tap(C_MEGA);
      tap(C_RUN_STOP);
      tap(C_HELP);
      expect(false, "one key alone does not open the menu");
      for a in C_DELAYS'range loop
         for b in C_DELAYS'range loop
            pair(C_MEGA, C_RUN_STOP, C_DELAYS(a), C_DELAYS(b));
            expect(true, "the pair opens, MEGA released after " & to_string(C_DELAYS(a)) &
                         ", Run/Stop after " & to_string(C_DELAYS(b)));
            pair(C_MEGA, C_RUN_STOP, C_DELAYS(a), C_DELAYS(b));
            expect(false, "the pair closes, MEGA released after " & to_string(C_DELAYS(a)) &
                          ", Run/Stop after " & to_string(C_DELAYS(b)));
         end loop;
      end loop;
      pair(C_MEGA, C_RUN_STOP, 0 ms, 0 ms);
      press(C_MEGA);
      expect(true, "MEGA alone does not close the menu");
      let_go(C_MEGA);
      tap(C_RUN_STOP);
      expect(false, "Run/Stop alone closes the menu");
      press(C_RUN_STOP);
      press(C_MEGA);
      expect(true, "Run/Stop first, then MEGA");
      let_go(C_MEGA);
      expect(true, "Run/Stop is still held");
      let_go(C_RUN_STOP);
      tap(C_RUN_STOP);
      expect(false, "Run/Stop closes the menu again");

      report "a new choice while MEGA is held does not close the menu";
      for i in 0 to 7 loop                                                 -- at any time within the key scan
         choose(C_MEGA, C_RUN_STOP, '1');
         pair(C_MEGA, C_RUN_STOP, 0 ms, 0 ms);
         press(C_MEGA);
         wait for i * 0.14 ms;
         choose(C_F11, C_RUN_STOP, '0');
         expect(true, "F11 is the new menu key, and MEGA is held");
         assert menu_key_n = '1' and menu_key_n'last_event > C_SETTLE
            report "the new choice looks like the menu key" severity failure;
         let_go(C_MEGA);
         tap(C_F11);
         expect(false, "F11 closes the menu");
      end loop;

      report "debug mode: Run/Stop, Cursor Up and the menu key at the same time";
      choose(C_HELP, C_HELP, '0');
      press(C_RUN_STOP);
      press(C_UP);
      press(C_HELP);
      assert qnice_keys_n(C_BIT_UP) = '0' and qnice_keys_n(C_BIT_RUN_STOP) = '0' and qnice_keys_n(C_BIT_MENU) = '0'
         report "the debug mode cannot be reached with Help" severity failure;
      keys_n <= (others => '1');
      wait for C_SETTLE;
      choose(C_MEGA, C_RUN_STOP, '1');
      press(C_RUN_STOP);
      press(C_UP);
      press(C_MEGA);
      assert qnice_keys_n(C_BIT_UP) = '0' and qnice_keys_n(C_BIT_RUN_STOP) = '1' and qnice_keys_n(C_BIT_MENU) = '0'
         report "Run/Stop is a part of the pair and must not count" severity failure;
      keys_n <= (others => '1');
      wait for C_SETTLE;
      choose(C_MEGA, C_F13, '1');
      press(C_RUN_STOP);
      press(C_UP);
      press(C_MEGA);
      press(C_F13);
      assert qnice_keys_n(C_BIT_UP) = '0' and qnice_keys_n(C_BIT_RUN_STOP) = '0' and qnice_keys_n(C_BIT_MENU) = '0'
         report "the debug mode cannot be reached with MEGA and F13" severity failure;

      report "menu_key_test: done";
      running <= false;
      wait;
   end process test;

end architecture sim;
