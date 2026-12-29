---------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Reset Manager:
-- Distinguish between the reset of the core (only) and the reset of the whole system:
-- a) Core only: Immediately after the debounced reset signal arrives
-- b) Whole system: Duration defined by M2M_RST_TRIGGER (see below)
--
-- While a virtual drive holds unsaved data (hold_core_reset_i = '1'), a short press is ignored: the reset
-- would also hit the HyperRAM, from which the Shell writes the disk image back. Such a press only counts
-- when it reaches M2M_RST_TRIGGER, and then it resets both. So a long press always works.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 - 2026 and licensed under GPL v3
---------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity reset_manager is
   generic (
      BOARD_CLK_SPEED : natural
   );
   port (
      CLK               : in  std_logic;               -- 100 MHz clock
      RESET_N           : in  std_logic;               -- CPU reset button, active low
      hold_core_reset_i : in  std_logic;               -- '1': ignore a short press (synchronous to CLK)

      reset_m2m_n_o     : out std_logic;
      reset_core_n_o    : out std_logic
   );
end entity reset_manager;

architecture synthesis of reset_manager is

---------------------------------------------------------------------------------------------
-- Reset Control
---------------------------------------------------------------------------------------------

signal dbnce_reset_n          : std_logic;

-- Press the MEGA65's reset button long to activate the M2M reset, press it short for a core-only reset
constant M2M_RST_TRIGGER      : natural := 1500;   -- milliseconds => 1.5 sec
constant RST_DURATION         : natural := 50;     -- milliseconds
signal reset_pressed          : std_logic := '0';
signal core_reset_held        : std_logic;         -- the current press leaves the core alone
signal button_duration        : natural;
signal reset_duration         : natural;

begin

   -- 20 ms for the reset button
   i_dbnce_reset : entity work.debounce
      generic map (
         clk_freq    => BOARD_CLK_SPEED,
         stable_time => 20
      )
      port map (
         clk     => CLK,
         reset_n => '1',
         button  => RESET_N,
         result  => dbnce_reset_n
      ); -- i_dbnce_reset


   -- No reset and no initial values apart from reset_pressed: in the FPGA the debouncer starts at
   -- "pressed" and button_duration at 0, so both rails start low. This is the power-on reset.
   p_reset_manager : process (CLK)
   begin
      if rising_edge(CLK) then

         -- button pressed
         if dbnce_reset_n = '0' then
            reset_pressed        <= '1';
            if core_reset_held = '0' then
               reset_core_n_o    <= '0';  -- the core resets immediately on pressing the button
            end if;
            reset_duration       <= (BOARD_CLK_SPEED / 1000) * RST_DURATION;
            if button_duration = 0 then
               reset_m2m_n_o     <= '0';  -- the framework only resets if the trigger time is reached
               reset_core_n_o    <= '0';  -- and the core with it, also when the press left it alone so far
            else
               button_duration   <= button_duration - 1;
            end if;

         -- button released
         else
            if reset_pressed then
               if reset_duration = 0 then
                  reset_pressed  <= '0';
               else
                  reset_duration <= reset_duration - 1;
               end if;
            else
               reset_m2m_n_o     <= '1';
               reset_core_n_o    <= '1';
               button_duration   <= (BOARD_CLK_SPEED / 1000) * M2M_RST_TRIGGER;
               -- The decision for the next press: it is frozen from the clock cycle before the press
               -- begins until RST_DURATION after the release, so a press within RST_DURATION after a
               -- release continues the earlier one.
               core_reset_held   <= hold_core_reset_i;
            end if;
         end if;
      end if;
   end process p_reset_manager;

end architecture synthesis;

