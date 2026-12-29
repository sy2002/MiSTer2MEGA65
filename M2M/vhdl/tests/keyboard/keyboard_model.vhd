----------------------------------------------------------------------------------------------------
-- Model of the MEGA65 keyboard
--
-- The keyboard is a serial device. m2m_keyb sends a clock on kio8. A long high level of kio8 starts a
-- new frame, and then the keyboard answers each falling edge with the state of the next key on kio10,
-- low active. A frame takes about 0.46 ms.
--
-- keys_n_i holds the key states by key number, low active. The numbers are those of keyboard.vhd.
-- The keyboard sends INS/DEL (0) and Return (1) at the positions 76 and 77 of the frame, too, and m2m_keyb
-- takes them from there. So the model does not use the bits 76 and 77 of keys_n_i.
-- Bit 72 is the Caps Lock state, which the keyboard toggles by itself together with the LED.
-- While glitch_i is '1', the keyboard sends the Caps Lock bit inverted, as a disturbed line would do.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity keyboard_model is
   port (
      kio8_i   : in  std_logic;
      kio10_o  : out std_logic := '1';
      keys_n_i : in  std_logic_vector(0 to 79);
      glitch_i : in  std_logic := '0'
   );
end entity keyboard_model;

architecture sim of keyboard_model is
   constant C_CAPSLOCK : natural := 72;
   signal   frame_n    : std_logic_vector(0 to 79);
begin

   frame_n <= keys_n_i(0 to 75) & keys_n_i(0) & keys_n_i(1) & keys_n_i(78 to 79);

   answer : process (kio8_i)
      variable high_since : time    := 0 ns;
      variable position   : integer := -1;      -- -1: no frame has started yet
   begin
      if rising_edge(kio8_i) then
         high_since := now;
      elsif falling_edge(kio8_i) then
         if now - high_since > 10 us then
            position := 1;                      -- m2m_keyb expects the data two clocks late
         elsif position >= 0 and position < 127 then
            position := position + 1;
         end if;
      end if;

      if position < 0 or position > keys_n_i'high then
         kio10_o <= '1';
      elsif position = C_CAPSLOCK and glitch_i = '1' then
         kio10_o <= not frame_n(position);
      else
         kio10_o <= frame_n(position);
      end if;
   end process answer;

end architecture sim;
