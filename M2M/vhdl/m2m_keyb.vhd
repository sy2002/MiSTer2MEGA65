----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework  
--
-- MEGA65 keyboard controller
--
-- Runs in the clock domain of the core.
--
-- There are five purposes of this controller:
--
-- 1) Serve key_num and key_status to the core's keyboard.vhd, so that there the
--    core specific keyboard mapping can take place.
--
-- 2) Serve qnice_keys to QNICE and the firmware, so that the Shell can rely
--    on certain mappings (and behaviors) to be always available, independent
--    of the core specific way to handle the keyboard.
--
-- 3) Control the drive led
--
-- 4) Serve the Caps Lock state (capslock_n_o), which the keyboard sends on a line of its own
--
-- 5) Serve the MEGA key (mega_key_n_o) for the right click of an Amiga mouse in debouncer.vhd
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity m2m_keyb is
   generic (
      SCAN_FREQUENCY       : integer := 1000                   -- keyboard scan frequency in Herz, default: 1 kHz      
   );
   port (
      clk_main_i           : in std_logic;                     -- core clock
      clk_main_speed_i     : in natural;                       -- speed of core clock in Hz
       
      -- interface to the MEGA65 keyboard controller       
      kio8_o               : out std_logic;                    -- clock to keyboard
      kio9_o               : out std_logic;                    -- data output to keyboard
      kio10_i              : in std_logic;                     -- data input from keyboard
      
      -- interface to the core
      enable_core_i        : in std_logic;                     -- 0 = core is decoupled from the keyboard, 1 = standard operation      
      key_num_o            : out integer range 0 to 79;        -- cycles through all keys with SCAN_FREQUENCY
      key_pressed_n_o      : out std_logic;                    -- low active: debounced feedback: is kb_key_num_o pressed right now?

      -- Caps Lock state, low active: '0' while the Caps Lock LED is on. Independent of enable_core_i, so it
      -- stays valid while the on-screen menu is open. '1' until the keyboard has reported a stable state.
      capslock_n_o         : out std_logic;

      -- MEGA key state, low active: '0' while the MEGA key (key number 61) is pressed. Independent of
      -- enable_core_i, like capslock_n_o. '1' until the key scan has visited the key for the first time.
      mega_key_n_o         : out std_logic;

      -- The key that opens and closes the menu. The core chooses it: see the comment at osm_key_a_o in mega65.vhd
      osm_key_a_i          : in integer range 0 to 79;
      osm_key_b_i          : in integer range 0 to 79;
      osm_combo_i          : in std_logic;                     -- 0 = key A alone, 1 = keys A and B at the same time

      -- control the drive led on the MEGA65 keyboard
      power_led_i          : in std_logic;
      power_led_col_i      : in std_logic_vector(23 downto 0); -- RGB color of power led      
      drive_led_i          : in std_logic;
      drive_led_col_i      : in std_logic_vector(23 downto 0); -- RGB color of drive led
            
      -- interface to QNICE: used by the firmware and the Shell (see sysdef.asm for details)
      qnice_keys_n_o       : out std_logic_vector(15 downto 0)
   );
end m2m_keyb;

architecture beh of m2m_keyb is

signal matrix_col          : std_logic_vector(7 downto 0);
signal matrix_col_idx      : integer range 0 to 9 := 0;
signal key_num             : integer range 0 to 79;
signal key_status_n        : std_logic;
signal keys_n              : std_logic_vector(15 downto 0) := x"FFFF"; -- low active, "no key pressed"

-- Caps Lock: raw state from the keyboard controller and the filtered state (both low active)
signal capslock_raw_n      : std_logic;
signal capslock_n          : std_logic := '1';
signal capslock_cnt        : natural range 0 to 2**20 - 1 := 0;

-- MEGA key (low active)
signal mega_key_n          : std_logic := '1';

-- keys A and B of the menu key, low active
signal osm_key_a           : integer range 0 to 79 := 67;              -- the choice of key A one clock cycle ago
signal osm_key_a_n         : std_logic := '1';
signal osm_key_b_n         : std_logic := '1';
signal osm_key_b_used      : std_logic := '0';                         -- key B is pressed as a part of the pair

-- left and right Shift key (low active); qnice_keys_n_o reports Shift if either of them is pressed
signal shift_left_n        : std_logic := '1';
signal shift_right_n       : std_logic := '1';

begin
   -- output the keyboard interface for the core
   key_num_o         <= key_num;
   key_pressed_n_o   <= key_status_n when enable_core_i else '1';

   -- output the Caps Lock state
   capslock_n_o      <= capslock_n;

   -- output the MEGA key state
   mega_key_n_o      <= mega_key_n;

   -- output the keyboard interface for QNICE
   qnice_keys_n_o    <= keys_n;
   
   m65driver : entity work.mega65kbd_to_matrix
   port map
   (
       ioclock          => clk_main_i,
       clock_frequency  => clk_main_speed_i,
      
       -- _steady means that the led stays on steadily
       -- _blinking means that the led is blinking
       -- The colors are specified as BGR (reverse RGB)
       powerled_steady     => power_led_i,
       powerled_col        => power_led_col_i(7 downto 0) & power_led_col_i(15 downto 8) & power_led_col_i(23 downto 16), -- RGB to BGR
       driveled_steady     => drive_led_i,
       driveled_blinking   => '0',   
       driveled_col        => drive_led_col_i(7 downto 0) & drive_led_col_i(15 downto 8) & drive_led_col_i(23 downto 16), -- RGB to BGR    
       
       kio8             => kio8_o,
       kio9             => kio9_o,
       kio10            => kio10_i,
      
       matrix_col       => matrix_col,
       matrix_col_idx   => matrix_col_idx,
       
       capslock_out     => capslock_raw_n
   );
   
   m65matrix_to_keynum : entity work.matrix_to_keynum
   generic map
   (
      scan_frequency    => SCAN_FREQUENCY  
   )
   port map
   (
      clk               => clk_main_i,
      clock_frequency   => clk_main_speed_i,
      reset_in          => '0',

      matrix_col => matrix_col,
      matrix_col_idx => matrix_col_idx,
      
      m65_key_num => key_num,
      m65_key_status_n => key_status_n,
      
      suppress_key_glitches => '1',
      suppress_key_retrigger => '0',
      
      bucky_key => open   
   );
   
   matrix_col_idx_handler : process(clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if matrix_col_idx < 9 then
           matrix_col_idx <= matrix_col_idx + 1;
         else
           matrix_col_idx <= 0;
         end if;      
      end if;
   end process;      
   
   -- Caps Lock: the keyboard sends the line once per frame (about every 0.46 ms). We take a new state only
   -- after it was stable for 4 ms, so that a single corrupted frame on the serial link cannot flip it.
   handle_capslock : process(clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if capslock_raw_n = capslock_n then
            capslock_cnt <= 0;
         elsif capslock_cnt >= clk_main_speed_i / 250 then
            capslock_n   <= capslock_raw_n;
            capslock_cnt <= 0;
         else
            capslock_cnt <= capslock_cnt + 1;
         end if;
      end if;
   end process;

   -- MEGA key: matrix_to_keynum presents each key number together with the debounced state of that key
   -- and holds both until the next key; the register takes the state over whenever the scan is at key 61
   handle_mega_key : process(clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if key_num = 61 then
            mega_key_n <= key_status_n;
         end if;
      end if;
   end process;

   -- make qnice_keys_o a register and fill it
   -- see sysdef.asm for the key-to-bit mapping (M2M$KEY_* constants)
   --
   -- Bit 7 is the menu key. With a pair of keys, key B can have a meaning of its own in the Shell: Run/Stop
   -- closes the menu. So as soon as key B is pressed together with key A, it does not count as a key of its
   -- own until it is released. Otherwise the menu would close and open again at once, or it would close when
   -- the user lets go of key A a moment earlier than of key B.
   --
   -- F9, F11 and F13 are the physical keys; F10, F12 and F14 are Shift+F9, Shift+F11 and Shift+F13.
   -- The keyboard shortcuts of the Shell (M2M/rom/shortcuts.asm) use the bits 10 to 13.
   -- Bits 14 and 15 are unused and stay '1'.
   handle_qnice_keys : process(clk_main_i)
      variable status_n : std_logic;
   begin
      if rising_edge(clk_main_i) then      
         status_n := key_status_n;

         if key_num = osm_key_a_i then
            osm_key_a_n <= key_status_n;
         end if;

         if key_num = osm_key_b_i then
            osm_key_b_n <= key_status_n;
            if osm_combo_i = '1' and key_status_n = '0' and (osm_key_a_n = '0' or osm_key_b_used = '1') then
               status_n       := '1';
               osm_key_b_used <= '1';
            else
               osm_key_b_used <= '0';
            end if;
         end if;

         if osm_combo_i = '1' then
            keys_n(7) <= osm_key_a_n or osm_key_b_n;
         else
            keys_n(7) <= osm_key_a_n;
         end if;

         -- With a new choice of key A, the state of the old key means nothing. If the user still holds the old
         -- one, the menu would close.
         osm_key_a <= osm_key_a_i;
         if osm_key_a /= osm_key_a_i then
            osm_key_a_n <= '1';
            keys_n(7)   <= '1';
         end if;

         case key_num is
            when 73        => keys_n(0) <= status_n;         -- Cursor up
            when 7         => keys_n(1) <= status_n;         -- Cursor down
            when 74        => keys_n(2) <= status_n;         -- Cursor left
            when 2         => keys_n(3) <= status_n;         -- Cursor right
            when 1         => keys_n(4) <= status_n;         -- Return
            when 60        => keys_n(5) <= status_n;         -- Space
            when 63        => keys_n(6) <= status_n;         -- Run/Stop
            when 4         => keys_n(8) <= status_n;         -- F1
            when 5         => keys_n(9) <= status_n;         -- F3
            when 68        => keys_n(10) <= status_n;        -- F9
            when 69        => keys_n(11) <= status_n;        -- F11
            when 70        => keys_n(12) <= status_n;        -- F13
            when 15        => shift_left_n  <= status_n;     -- left Shift
            when 52        => shift_right_n <= status_n;     -- right Shift
            when others    => null;
         end case;

         -- bit 13: Shift, i.e. the left or the right Shift key (or both) is pressed
         keys_n(13) <= shift_left_n and shift_right_n;
      end if;
   end process;
end beh;
