----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- The two joystick ports in both directions, in the clock domain of the core:
--
--    pins --> synchronizer, mask, filter (optional) --+--> port switcher --> on/off --> core port 1, port 2
--             Amiga mode: amiga_mouse.vhd            --+
--    pins <-- open-drain drivers <-- pull_n <------------- port switcher <------------- lines the core pulls low
--
-- 1) Outputs: The core can pull a line low. pull_n is the output enable of the open-drain driver of the
--    board. It is released in Amiga mode, for a port of the core that is switched off (joy_1_on, joy_2_on)
--    and while reset_n is low. R3 has no drivers.
-- 2) Inputs: two flip-flops. The board reads back its own pull-down, so while we pull a line and for
--    C_GUARD clock cycles after the release (the pull-up needs up to 2 us) the core sees held_n, the
--    value from before.
-- 3) Filter: With G_FILTER, a line has to be stable for 1 ms before the core sees the change. This removes
--    the bouncing of old switches. Without it the core sees the lines at once, as a real machine does.
--    Mice and devices that answer to the core need that.
-- 4) Amiga mice: An Amiga mouse holds direction lines low, which a core takes for a joystick or for keys.
--    With amiga_i on, amiga_mouse.vhd counts the movement and delivers the position as a 1351 on the
--    paddle values. Up is the right button, down the middle button, fire the left one (always with the 1 ms
--    filter), left and right are released. With amiga_rclick_i on, a press of the left button that begins
--    while the MEGA key is held is a right click.
--
-- "Socket" is a connector of the MEGA65, "port" is a port of the core. "Flip joystick ports" exchanges them.
-- Vectors of two elements are indexed by socket (0 is the MEGA65's port 1). Bits 0 to 4 are up, down, left,
-- right, fire (socket 2: bits 5 to 9). The paddle values arrive switched to the ports of the core and
-- inverted.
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
   sock_pull_2_n_o    : out std_logic_vector(4 downto 0);

   -- Amiga mice
   amiga_i            : in  std_logic_vector(1 downto 0);   -- '1': the socket has an Amiga mouse

   -- right click with the left button of an Amiga mouse while the MEGA key is held
   amiga_rclick_i     : in  std_logic_vector(1 downto 0);   -- '1': the switch of the socket is on
   mega_key_n_i       : in  std_logic;                      -- low active: the MEGA key is pressed

   -- paddle values of the two ports as the core expects them (inverted), behind the port switcher
   pot1_x_i           : in  std_logic_vector(7 downto 0);   -- measured
   pot1_y_i           : in  std_logic_vector(7 downto 0);
   pot2_x_i           : in  std_logic_vector(7 downto 0);
   pot2_y_i           : in  std_logic_vector(7 downto 0);
   pot1_x_o           : out std_logic_vector(7 downto 0);   -- measured, or the position of an Amiga mouse
   pot1_y_o           : out std_logic_vector(7 downto 0);
   pot2_x_o           : out std_logic_vector(7 downto 0);
   pot2_y_o           : out std_logic_vector(7 downto 0)
);
end debouncer;

architecture beh of debouncer is

-- clock cycles for which a pin is not looked at after the board released it: 3 us and the two cycles of
-- the synchronizer
constant C_GUARD              : natural := CLK_FREQ / 100_000 * 3 / 10 + 2;

-- the debounced fire lines of the two sockets (the left button of an Amiga mouse)
signal j1_f, j2_f : std_logic;

-- the lines of the two sockets after the Amiga mice, before the port switcher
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

-- the two Amiga mice, indexed by socket
type pot_t is array (0 to 1) of std_logic_vector(7 downto 0);
signal meas_x, meas_y         : pot_t;    -- true measured values of the socket
signal mouse_x, mouse_y       : pot_t;    -- position as a 1351 delivers it
signal mouse_right_n          : std_logic_vector(1 downto 0);
signal mouse_middle_n         : std_logic_vector(1 downto 0);

-- right click with the MEGA key, indexed by socket
signal rclick_q               : std_logic_vector(1 downto 0) := "00";   -- decision for the current press
signal rclick                 : std_logic_vector(1 downto 0);           -- '1': the current press is a right click
signal mouse_up_n             : std_logic_vector(1 downto 0);           -- up line of a socket in Amiga mode

begin

   -- Outputs: the port of each socket, its lines that the core pulls low and its on/off switch
   core_pull_n(4 downto 0) <= core_pull_1_n_i when flip_joys_i = '0' else core_pull_2_n_i;
   core_pull_n(9 downto 5) <= core_pull_2_n_i when flip_joys_i = '0' else core_pull_1_n_i;
   port_on(0)              <= joy_1_on        when flip_joys_i = '0' else joy_2_on;
   port_on(1)              <= joy_2_on        when flip_joys_i = '0' else joy_1_on;

   -- a socket is pulled low only while the framework is not in reset, the socket is not in Amiga mode
   -- and its port is on; the register is the output enable of the drivers of the board
   handle_pull : process(clk)
   begin
      if rising_edge(clk) then
         pull_n <= (others => '1');
         if reset_n = '1' and amiga_i(0) = '0' and port_on(0) = '1' then
            pull_n(4 downto 0) <= core_pull_n(4 downto 0);
         end if;
         if reset_n = '1' and amiga_i(1) = '0' and port_on(1) = '1' then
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

   -- Right click with the MEGA key: while the debounced fire line (the left button) of a socket is
   -- released, rclick_q takes over whether a press would be a right click; while the line is pressed,
   -- rclick_q keeps the decision of the clock edge at which the press began
   handle_rclick : process(clk)
   begin
      if rising_edge(clk) then
         if j1_f = '1' then
            rclick_q(0) <= amiga_i(0) and amiga_rclick_i(0) and not mega_key_n_i;
         end if;
         if j2_f = '1' then
            rclick_q(1) <= amiga_i(1) and amiga_rclick_i(1) and not mega_key_n_i;
         end if;
      end if;
   end process;

   -- a press is a right click while the socket is still in Amiga mode with the switch on
   rclick(0)     <= rclick_q(0) and amiga_i(0) and amiga_rclick_i(0);
   rclick(1)     <= rclick_q(1) and amiga_i(1) and amiga_rclick_i(1);

   -- up is pressed by the right button of the mouse or by a press that is a right click
   mouse_up_n(0) <= mouse_right_n(0) and (j1_f or not rclick(0));
   mouse_up_n(1) <= mouse_right_n(1) and (j2_f or not rclick(1));

   -- Without an Amiga mouse: the lines of the device. Amiga mice: up is the right button, down is the
   -- middle button, left and right are released; fire is the left button, released during a right click
   s1_u <= mouse_up_n(0)       when amiga_i(0) = '1' else line_n(0);
   s1_d <= mouse_middle_n(0)   when amiga_i(0) = '1' else line_n(1);
   s1_l <= '1'                 when amiga_i(0) = '1' else line_n(2);
   s1_r <= '1'                 when amiga_i(0) = '1' else line_n(3);
   s1_f <= j1_f or rclick(0)   when amiga_i(0) = '1' else line_n(4);

   s2_u <= mouse_up_n(1)       when amiga_i(1) = '1' else line_n(5);
   s2_d <= mouse_middle_n(1)   when amiga_i(1) = '1' else line_n(6);
   s2_l <= '1'                 when amiga_i(1) = '1' else line_n(7);
   s2_r <= '1'                 when amiga_i(1) = '1' else line_n(8);
   s2_f <= j2_f or rclick(1)   when amiga_i(1) = '1' else line_n(9);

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

   -- The true measured values of each socket: the values of its port, inverted. After a change of
   -- "Flip joystick ports" a mouse sees the values of the other socket for a few clock cycles, because
   -- flip_joys_i and the paddle values take different crossings. This is harmless: amiga_mouse.vhd
   -- needs 4 ms before it changes a button.
   meas_x(0) <= not pot1_x_i when flip_joys_i = '0' else not pot2_x_i;
   meas_y(0) <= not pot1_y_i when flip_joys_i = '0' else not pot2_y_i;
   meas_x(1) <= not pot2_x_i when flip_joys_i = '0' else not pot1_x_i;
   meas_y(1) <= not pot2_y_i when flip_joys_i = '0' else not pot1_y_i;

   -- The paddle values of each port of the core: the inverted position of the mouse of the socket that is
   -- connected to the port if that socket is in Amiga mode, the measured values otherwise
   handle_paddles : process(all)
      variable s1, s2 : natural range 0 to 1;   -- the sockets connected to port 1 and 2
   begin
      if flip_joys_i = '0' then
         s1 := 0;
         s2 := 1;
      else
         s1 := 1;
         s2 := 0;
      end if;

      pot1_x_o <= pot1_x_i;
      pot1_y_o <= pot1_y_i;
      pot2_x_o <= pot2_x_i;
      pot2_y_o <= pot2_y_i;

      if amiga_i(s1) = '1' then
         pot1_x_o <= not mouse_x(s1);
         pot1_y_o <= not mouse_y(s1);
      end if;

      if amiga_i(s2) = '1' then
         pot2_x_o <= not mouse_x(s2);
         pot2_y_o <= not mouse_y(s2);
      end if;
   end process;

   i_amiga_mouse_1 : entity work.amiga_mouse
      generic map (
         G_CLK_FREQ     => CLK_FREQ
      )
      port map (
         clk_i          => clk,
         enable_i       => amiga_i(0),
         up_n_i         => joy_1_up_n,
         down_n_i       => joy_1_down_n,
         left_n_i       => joy_1_left_n,
         right_n_i      => joy_1_right_n,
         meas_x_i       => meas_x(0),
         meas_y_i       => meas_y(0),
         pot_x_o        => mouse_x(0),
         pot_y_o        => mouse_y(0),
         right_btn_n_o  => mouse_right_n(0),
         middle_btn_n_o => mouse_middle_n(0)
      ); -- i_amiga_mouse_1

   i_amiga_mouse_2 : entity work.amiga_mouse
      generic map (
         G_CLK_FREQ     => CLK_FREQ
      )
      port map (
         clk_i          => clk,
         enable_i       => amiga_i(1),
         up_n_i         => joy_2_up_n,
         down_n_i       => joy_2_down_n,
         left_n_i       => joy_2_left_n,
         right_n_i      => joy_2_right_n,
         meas_x_i       => meas_x(1),
         meas_y_i       => meas_y(1),
         pot_x_o        => mouse_x(1),
         pot_y_o        => mouse_y(1),
         right_btn_n_o  => mouse_right_n(1),
         middle_btn_n_o => mouse_middle_n(1)
      ); -- i_amiga_mouse_2

   -- debouncer of the fire lines for the left button of an Amiga mouse: 1 ms

   do_dbnce_joy1_fire : entity work.debounce
      generic map(initial => '1', clk_freq => CLK_FREQ, stable_time => 1)
      port map (clk => clk, reset_n => reset_n, button => joy_1_fire_n, result => j1_f);

   do_dbnce_joy2_fire : entity work.debounce
      generic map(initial => '1', clk_freq => CLK_FREQ, stable_time => 1)
      port map (clk => clk, reset_n => reset_n, button => joy_2_fire_n, result => j2_f);
end beh;
