----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the key bits that m2m_keyb.vhd offers to the firmware
--
-- A model of the MEGA65 keyboard presses keys. The real keyboard chain of M2M
-- turns them into qnice_keys_n_o. Every step compares all 16 bits with the
-- list in sysdef.asm (M2M$KEY_*).
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity shortcut_keys_test is
end entity shortcut_keys_test;

architecture sim of shortcut_keys_test is

   constant C_CLK_SPEED : natural := 54_000_000;
   constant C_PERIOD    : time    := 1 sec / C_CLK_SPEED;

   -- numbers of the MEGA65 keys
   constant K_CRSR_DOWN : natural := 7;
   constant K_RETURN    : natural := 1;
   constant K_F1        : natural := 4;
   constant K_F3        : natural := 5;
   constant K_LSHIFT    : natural := 15;
   constant K_A         : natural := 10;
   constant K_RSHIFT    : natural := 52;
   constant K_F9        : natural := 68;
   constant K_F11       : natural := 69;
   constant K_F13       : natural := 70;

   signal clk           : std_logic := '0';
   signal running       : boolean   := true;

   signal kio8          : std_logic;
   signal kio9          : std_logic;
   signal kio10         : std_logic := '1';
   signal enable_core   : std_logic := '1';
   signal key_num       : integer range 0 to 79;
   signal key_pressed_n : std_logic;
   signal qnice_keys_n  : std_logic_vector(15 downto 0);

   signal keys_n        : std_logic_vector(0 to 127) := (others => '1');  -- the keyboard, low active

begin

   clk <= not clk after C_PERIOD / 2 when running;

   i_m2m_keyb : entity work.m2m_keyb
      port map (
         clk_main_i       => clk,
         clk_main_speed_i => C_CLK_SPEED,
         kio8_o           => kio8,
         kio9_o           => kio9,
         kio10_i          => kio10,
         enable_core_i    => enable_core,
         key_num_o        => key_num,
         key_pressed_n_o  => key_pressed_n,
         capslock_n_o     => open,
         mega_key_n_o     => open,
         osm_key_a_i      => 67,                                        -- the menu key is Help
         osm_key_b_i      => 63,
         osm_combo_i      => '0',
         power_led_i      => '1',
         power_led_col_i  => x"00FF00",
         drive_led_i      => '0',
         drive_led_col_i  => x"FFFF00",
         qnice_keys_n_o   => qnice_keys_n
      ); -- i_m2m_keyb

   -- The keyboard sends one bit per clock of kio8 on kio10: bit n is key n. A long high phase of kio8
   -- is the sync pulse, which starts from the beginning. Key 0 and key 1 are sent a second time at the
   -- positions 76 and 77, and mega65kbd_to_matrix.vhdl uses these.
   p_keyboard : process (clk)
      variable kio8_d    : std_logic := '1';
      variable high_time : natural   := 0;
      variable synced    : boolean   := false;
      variable position  : integer   := -1;                             -- -1: no sync pulse yet
   begin
      if rising_edge(clk) then
         high_time := high_time + 1 when kio8 = '1' else 0;
         if high_time = 300 then
            synced := true;
         end if;
         if kio8_d = '1' and kio8 = '0' then
            if synced then
               synced   := false;
               position := 1;
            elsif position >= 0 and position < 127 then
               position := position + 1;
            end if;
         end if;
         kio8_d := kio8;

         case position is
            when -1     => kio10 <= '1';
            when 76     => kio10 <= keys_n(0);
            when 77     => kio10 <= keys_n(1);
            when others => kio10 <= keys_n(position);
         end case;
      end if;
   end process p_keyboard;

   p_test : process

      type int_list is array (natural range <>) of integer;
      constant C_NONE : int_list(1 to 0) := (others => 0);

      -- press these keys and no others, then these bits have to be low and no others
      procedure check(what : string; pressed : int_list; bits : int_list) is
         variable expected : std_logic_vector(15 downto 0) := (others => '1');
         variable keys     : std_logic_vector(0 to 127)    := (others => '1');
      begin
         for i in pressed'range loop
            keys(pressed(i)) := '0';
         end loop;
         for i in bits'range loop
            expected(bits(i)) := '0';
         end loop;
         keys_n <= keys;
         wait for 2.5 ms;                                               -- several scans of the keyboard
         assert qnice_keys_n = expected
            report what & ": the firmware sees " & to_string(qnice_keys_n) & ", expected " & to_string(expected)
            severity failure;
         report what & ": ok";
      end procedure check;

   begin
      wait for 2 ms;
      check("no key",                                 C_NONE,                             C_NONE);
      check("F9",                                     (0 => K_F9),                        (0 => 10));
      check("F9 released",                            C_NONE,                             C_NONE);
      check("F11",                                    (0 => K_F11),                       (0 => 11));
      check("F13",                                    (0 => K_F13),                       (0 => 12));
      check("left Shift",                             (0 => K_LSHIFT),                    (0 => 13));
      check("right Shift",                            (0 => K_RSHIFT),                    (0 => 13));
      check("both Shift keys",                        (K_LSHIFT, K_RSHIFT),               (0 => 13));
      check("only the right one is still held",       (0 => K_RSHIFT),                    (0 => 13));
      check("F10: right Shift and F9",                (K_RSHIFT, K_F9),                   (10, 13));
      check("F12: left Shift and F11",                (K_LSHIFT, K_F11),                  (11, 13));
      check("F14: left Shift and F13",                (K_LSHIFT, K_F13),                  (12, 13));
      check("a key that the firmware does not know",  (0 => K_A),                         C_NONE);
      check("some of the other bits",                 (K_CRSR_DOWN, K_RETURN, K_F1, K_F3), (1, 4, 8, 9));
      enable_core <= '0';
      check("F10 while the core gets no keys",        (K_LSHIFT, K_F9),                   (10, 13));
      report "shortcut_keys_test: done";
      running <= false;
      wait;
   end process p_test;

end architecture sim;
