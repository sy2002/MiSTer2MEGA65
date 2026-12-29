----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- The two joystick ports in both directions, in the clock domain of the core:
--
--    pins --> synchronizer, mask --> filter (optional) --> port switcher --> on/off --> core port 1, port 2
--    pins <-- open-drain drivers <-- pull_n <------------- port switcher <------------- lines the core pulls low
--
-- 1) Outputs: The core can pull a line low. pull_n is the output enable of the open-drain driver of the
--    board. It is released for a port of the core that is switched off (joy_1_on, joy_2_on) and while
--    reset_n is low. R3 has no drivers.
-- 2) Inputs: two flip-flops. The board reads back its own pull-down, so while we pull a line and for
--    C_GUARD clock cycles after the release (the pull-up needs up to 2 us) the core sees held_n, the
--    value from before.
-- 3) Filter: With G_FILTER, a line has to be stable for 1 ms before the core sees the change. This removes
--    the bouncing of old switches. Without it the core sees the lines at once, as a real machine does.
--    Mice and devices that answer to the core need that.
--
-- "Socket" is a connector of the MEGA65, "port" is a port of the core. "Flip joystick ports" exchanges them.
-- Bits 0 to 4 are up, down, left, right, fire (socket 2: bits 5 to 9).
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 - 2026 and licensed under GPL v3
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity debouncer is
generic (
   CLK_FREQ           : in integer;
   G_FILTER           : in boolean            -- true: 1 ms filter, false: raw lines
);
port (
   clk                : in std_logic;
   reset_n            : in std_logic;

   flip_joys_i        : in std_logic;
   joy_1_on           : in std_logic;
   joy_2_on           : in std_logic;

   joy_1_up_n         : in std_logic;
   joy_1_down_n       : in std_logic;
   joy_1_left_n       : in std_logic;
   joy_1_right_n      : in std_logic;
   joy_1_fire_n       : in std_logic;

   dbnce_joy1_up_n    : out std_logic;
   dbnce_joy1_down_n  : out std_logic;
   dbnce_joy1_left_n  : out std_logic;
   dbnce_joy1_right_n : out std_logic;
   dbnce_joy1_fire_n  : out std_logic;

   joy_2_up_n         : in std_logic;
   joy_2_down_n       : in std_logic;
   joy_2_left_n       : in std_logic;
   joy_2_right_n      : in std_logic;
   joy_2_fire_n       : in std_logic;

   dbnce_joy2_up_n    : out std_logic;
   dbnce_joy2_down_n  : out std_logic;
   dbnce_joy2_left_n  : out std_logic;
   dbnce_joy2_right_n : out std_logic;
   dbnce_joy2_fire_n  : out std_logic;

   -- lines that the core pulls low, per port of the core ('0': pull low); bit 0 up, 1 down, 2 left, 3 right, 4 fire
   core_pull_1_n_i    : in  std_logic_vector(4 downto 0);
   core_pull_2_n_i    : in  std_logic_vector(4 downto 0);

   -- output enables of the open-drain drivers, per socket ('0': the board pulls the line low); same bit order
   sock_pull_1_n_o    : out std_logic_vector(4 downto 0);
   sock_pull_2_n_o    : out std_logic_vector(4 downto 0)
);
end debouncer;

architecture beh of debouncer is

-- clock cycles for which a pin is not looked at after the board released it: 3 us and the two cycles of
-- the synchronizer
constant C_GUARD              : natural := CLK_FREQ / 100_000 * 3 / 10 + 2;

-- the lines of the two sockets, before the port switcher
signal s1_u, s1_d, s1_l, s1_r, s1_f : std_logic;
signal s2_u, s2_d, s2_l, s2_r, s2_f : std_logic;

-- The ten lines of both sockets (socket 1 at the bits 0 to 4, socket 2 at the bits 5 to 9)
signal pins_n                 : std_logic_vector(9 downto 0);                       -- the raw pins
signal pins_d                 : std_logic_vector(9 downto 0) := (others => '1');    -- synchronizer, first stage
signal live_n                 : std_logic_vector(9 downto 0) := (others => '1');    -- synchronizer, second stage

attribute async_reg           : string;
attribute async_reg of pins_d : signal is "true";
attribute async_reg of live_n : signal is "true";

signal core_pull_n            : std_logic_vector(9 downto 0);   -- the port of each socket: lines pulled by the core
signal port_on                : std_logic_vector(1 downto 0);   -- the port of each socket is on
signal pull_n                 : std_logic_vector(9 downto 0) := (others => '1');    -- '0': the board pulls the line low

-- the mask of the board's own pull-down: clock cycles left after a release, masked, last value from before
type guard_cnt_t is array (0 to 9) of natural range 0 to C_GUARD;
signal guard_cnt              : guard_cnt_t := (others => 0);
signal masked                 : std_logic_vector(9 downto 0);
signal held_n                 : std_logic_vector(9 downto 0) := (others => '1');
signal dev_n                  : std_logic_vector(9 downto 0);   -- what the device does
signal line_n                 : std_logic_vector(9 downto 0);   -- the same after the filter

begin

   -- Outputs: the port of each socket, its lines that the core pulls low and its on/off switch
   core_pull_n(4 downto 0) <= core_pull_1_n_i when flip_joys_i = '0' else core_pull_2_n_i;
   core_pull_n(9 downto 5) <= core_pull_2_n_i when flip_joys_i = '0' else core_pull_1_n_i;
   port_on(0)              <= joy_1_on        when flip_joys_i = '0' else joy_2_on;
   port_on(1)              <= joy_2_on        when flip_joys_i = '0' else joy_1_on;

   -- a socket is pulled low only while the framework is not in reset and the port is on; the register is
   -- the output enable of the drivers of the board
   handle_pull : process(clk)
   begin
      if rising_edge(clk) then
         pull_n <= (others => '1');
         if reset_n = '1' and port_on(0) = '1' then
            pull_n(4 downto 0) <= core_pull_n(4 downto 0);
         end if;
         if reset_n = '1' and port_on(1) = '1' then
            pull_n(9 downto 5) <= core_pull_n(9 downto 5);
         end if;
      end if;
   end process;

   sock_pull_1_n_o <= pull_n(4 downto 0);
   sock_pull_2_n_o <= pull_n(9 downto 5);

   -- Inputs: synchronizer; a line is masked while the board pulls it low and for C_GUARD clock cycles
   -- after the release, and held_n keeps the last value from before
   pins_n <= joy_2_fire_n & joy_2_right_n & joy_2_left_n & joy_2_down_n & joy_2_up_n &
             joy_1_fire_n & joy_1_right_n & joy_1_left_n & joy_1_down_n & joy_1_up_n;

   handle_inputs : process(clk)
   begin
      if rising_edge(clk) then
         pins_d <= pins_n;
         live_n <= pins_d;
         for i in 0 to 9 loop
            if pull_n(i) = '0' then
               guard_cnt(i) <= C_GUARD;
            elsif guard_cnt(i) /= 0 then
               guard_cnt(i) <= guard_cnt(i) - 1;
            end if;
            if masked(i) = '0' then
               held_n(i) <= live_n(i);
            end if;
         end loop;
      end if;
   end process;

   gen_lines : for i in 0 to 9 generate
      masked(i) <= '1' when pull_n(i) = '0' or guard_cnt(i) /= 0 else '0';
      dev_n(i)  <= held_n(i) when masked(i) = '1' else live_n(i);

      gen_filter : if G_FILTER generate
         do_dbnce : entity work.debounce
            generic map(initial => '1', clk_freq => CLK_FREQ, stable_time => 1)
            port map (clk => clk, reset_n => reset_n, button => dev_n(i), result => line_n(i));
      else generate
         line_n(i) <= dev_n(i);
      end generate gen_filter;
   end generate gen_lines;

   s1_u <= line_n(0);
   s1_d <= line_n(1);
   s1_l <= line_n(2);
   s1_r <= line_n(3);
   s1_f <= line_n(4);

   s2_u <= line_n(5);
   s2_d <= line_n(6);
   s2_l <= line_n(7);
   s2_r <= line_n(8);
   s2_f <= line_n(9);

   -- assign output signals and support the flip joystick ports feature and the on/off switches
   handle_outputs: process(all)
   begin
      dbnce_joy1_up_n      <= '1';
      dbnce_joy1_down_n    <= '1';
      dbnce_joy1_left_n    <= '1';
      dbnce_joy1_right_n   <= '1';
      dbnce_joy1_fire_n    <= '1';

      dbnce_joy2_up_n      <= '1';
      dbnce_joy2_down_n    <= '1';
      dbnce_joy2_left_n    <= '1';
      dbnce_joy2_right_n   <= '1';
      dbnce_joy2_fire_n    <= '1';

      if joy_1_on then
         dbnce_joy1_up_n      <= s1_u when flip_joys_i = '0' else s2_u;
         dbnce_joy1_down_n    <= s1_d when flip_joys_i = '0' else s2_d;
         dbnce_joy1_left_n    <= s1_l when flip_joys_i = '0' else s2_l;
         dbnce_joy1_right_n   <= s1_r when flip_joys_i = '0' else s2_r;
         dbnce_joy1_fire_n    <= s1_f when flip_joys_i = '0' else s2_f;
      end if;

      if joy_2_on then
         dbnce_joy2_up_n      <= s2_u when flip_joys_i = '0' else s1_u;
         dbnce_joy2_down_n    <= s2_d when flip_joys_i = '0' else s1_d;
         dbnce_joy2_left_n    <= s2_l when flip_joys_i = '0' else s1_l;
         dbnce_joy2_right_n   <= s2_r when flip_joys_i = '0' else s1_r;
         dbnce_joy2_fire_n    <= s2_f when flip_joys_i = '0' else s1_f;
      end if;
   end process;

end beh;
