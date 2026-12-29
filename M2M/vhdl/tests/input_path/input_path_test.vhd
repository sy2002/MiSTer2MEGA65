----------------------------------------------------------------------------------------------------
-- Test of the way of the inputs through framework.vhd to the core
--
-- The real framework.vhd and qnice_wrapper.vhd run with the real entities of the input path. The other
-- entities are empty or have a small body from input_path_stubs.vhd. The clock of the core has no
-- relation to that of QNICE.
--
--  * registers: every bit that crosses in i_qnice2main arrives at the right port of the core, and the
--    type of the paddles arrives at mouse_input
--  * paddles: the four values change with the clock of QNICE, and each bit has its own delay, as on
--    the way through an FPGA. The core must see every value, in the right order and never a mix of two.
--    The core gets 255 minus the measured value, and "flip joystick ports" exchanges the ports.
--  * joysticks: every line in both directions, with "flip joystick ports" and with the switches of the
--    Shell. The core never sees that it pulls a line low itself. With JOY_FILTER the lines are filtered.
--    During the reset of the core the board pulls nothing.
--  * Amiga mouse: a mouse at each connector moves the paddle values of the right port, its lines do not
--    look like a joystick, and its button is a right click while the MEGA key is held.
--  * reset button: a short press resets the core only, a long press both. While the core reports unsaved
--    data, a short press does nothing.
--
-- run.py completes the port map of framework: inputs that are not named here get '0'.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.input_path_pkg.all;
use work.video_modes_pkg.all;                               -- for the ports that run.py adds

entity input_path_test is
   generic (
      G_OSM_BITS   : natural;               -- width of the menu in framework.vhd
      G_JOY_FILTER : boolean                -- the setting in globals.vhd
   );
end entity input_path_test;

architecture sim of input_path_test is

   constant C_MAIN_HALF : time    := 25 ns;                             -- 20 MHz, see run.py
   constant C_CHANGES   : natural := 2_000;

   signal running       : boolean   := true;
   signal main_clk      : std_logic := '0';
   signal main_rst      : std_logic := '1';
   signal qnice_clk     : std_logic;

   signal board_clk     : std_logic := '0';
   signal button_active : boolean   := false;                                -- the clock runs only when needed
   signal button_n      : std_logic := '1';
   signal prevent       : std_logic := '0';
   signal resets        : std_logic_vector(1 downto 0);                       -- m2m, core
   signal main_reset    : std_logic;
   signal main_pause    : std_logic;
   signal main_osm      : std_logic_vector(G_OSM_BITS - 1 downto 0);
   signal main_gp_reg   : std_logic_vector(255 downto 0);
   signal main_rtc      : std_logic_vector(64 downto 0);
   signal main_paddles  : std_logic_vector(31 downto 0);

   -- joystick lines: bits 0 to 4 are up, down, left, right, fire of port 1, bits 5 to 9 those of port 2
   signal flip          : std_logic := '0';
   signal device_n      : std_logic_vector(9 downto 0) := (others => '1');    -- the devices pull
   signal board_n       : std_logic_vector(9 downto 0);                       -- the board pulls
   signal pins_n        : std_logic_vector(9 downto 0);
   signal core_n        : std_logic_vector(9 downto 0);                       -- what the core sees
   signal core_pull_n   : std_logic_vector(9 downto 0) := (others => '1');    -- what the core pulls

   signal paddles       : std_logic_vector(31 downto 0) := (others => '0');
   signal paddles_core  : std_logic_vector(31 downto 0);                      -- as the core should see it
   signal paddles_check : boolean := false;
   signal atari         : std_logic_vector(1 downto 0) := "00";

   signal amiga         : std_logic_vector(1 downto 0) := "00";
   signal rclick        : std_logic_vector(1 downto 0) := "00";

begin

   main_clk  <= not main_clk after C_MAIN_HALF when running;
   board_clk <= not board_clk after 5 ns when running and button_active else '0';

   i_framework : entity work.framework
      generic map (
         G_BOARD => "MEGA65_R6"
      )
      port map (
         clk_i                => board_clk,
         reset_n_i            => button_n,
         main_reset_m2m_o     => resets(1),
         main_reset_core_o    => resets(0),
         main_prevent_reset_i => prevent,
         qnice_clk_o          => qnice_clk,
         main_clk_i           => main_clk,
         main_rst_i           => main_rst,
         main_qnice_reset_o   => main_reset,
         main_qnice_pause_o   => main_pause,
         main_osm_control_m_o => main_osm,
         main_qnice_gp_reg_o  => main_gp_reg,
         main_rtc_o           => main_rtc,
         main_pot1_x_o        => main_paddles( 7 downto  0),
         main_pot1_y_o        => main_paddles(15 downto  8),
         main_pot2_x_o        => main_paddles(23 downto 16),
         main_pot2_y_o        => main_paddles(31 downto 24),
         qnice_flip_joyports_i => flip,
         qnice_paddle_atari_i => atari,
         main_mouse_amiga_i   => amiga,
         main_mouse_rclick_i  => rclick,
         joy_1_up_n_i         => pins_n(0),
         joy_1_down_n_i       => pins_n(1),
         joy_1_left_n_i       => pins_n(2),
         joy_1_right_n_i      => pins_n(3),
         joy_1_fire_n_i       => pins_n(4),
         joy_2_up_n_i         => pins_n(5),
         joy_2_down_n_i       => pins_n(6),
         joy_2_left_n_i       => pins_n(7),
         joy_2_right_n_i      => pins_n(8),
         joy_2_fire_n_i       => pins_n(9),
         joy_1_up_n_o         => board_n(0),
         joy_1_down_n_o       => board_n(1),
         joy_1_left_n_o       => board_n(2),
         joy_1_right_n_o      => board_n(3),
         joy_1_fire_n_o       => board_n(4),
         joy_2_up_n_o         => board_n(5),
         joy_2_down_n_o       => board_n(6),
         joy_2_left_n_o       => board_n(7),
         joy_2_right_n_o      => board_n(8),
         joy_2_fire_n_o       => board_n(9),
         main_joy1_up_n_o     => core_n(0),
         main_joy1_down_n_o   => core_n(1),
         main_joy1_left_n_o   => core_n(2),
         main_joy1_right_n_o  => core_n(3),
         main_joy1_fire_n_o   => core_n(4),
         main_joy2_up_n_o     => core_n(5),
         main_joy2_down_n_o   => core_n(6),
         main_joy2_left_n_o   => core_n(7),
         main_joy2_right_n_o  => core_n(8),
         main_joy2_fire_n_o   => core_n(9),
         main_joy1_up_n_i     => core_pull_n(0),
         main_joy1_down_n_i   => core_pull_n(1),
         main_joy1_left_n_i   => core_pull_n(2),
         main_joy1_right_n_i  => core_pull_n(3),
         main_joy1_fire_n_i   => core_pull_n(4),
         main_joy2_up_n_i     => core_pull_n(5),
         main_joy2_down_n_i   => core_pull_n(6),
         main_joy2_left_n_i   => core_pull_n(7),
         main_joy2_right_n_i  => core_pull_n(8),
         main_joy2_fire_n_i   => core_pull_n(9),
         @OTHER_PORTS@
      ); -- i_framework

   pins_n <= device_n and board_n;

   skew : for i in paddles'range generate
      paddle_pins(i) <= transport paddles(i) after ((i * 37 + 11) mod 31) * 100 ps;     -- 0 to 3 ns
   end generate skew;

   -- The core sees the current value or the next one
   paddles_core <= not paddles when flip = '0' else not (paddles(15 downto 0) & paddles(31 downto 16));

   check_paddles : process (main_clk)
      variable current : std_logic_vector(31 downto 0) := (others => '0');
   begin
      if falling_edge(main_clk) then
         assert main_paddles = current or main_paddles = paddles_core or not paddles_check
            report "paddles: the core sees " & to_hstring(main_paddles) & ", but the value changes from " &
                   to_hstring(current) & " to " & to_hstring(paddles_core) severity failure;
         current := main_paddles;
      end if;
   end process check_paddles;

   test : process
      variable seed1, seed2 : positive := 1;
      variable x            : real;

      procedure random(signal s : out std_logic_vector) is
      begin
         for i in s'range loop
            uniform(seed1, seed2, x);
            s(i) <= '1' when x < 0.5 else '0';
         end loop;
      end procedure random;

      function choose(condition : boolean; yes, no : integer) return integer is
      begin
         if condition then
            return yes;
         end if;
         return no;
      end function choose;

      procedure expect(signal lines : std_logic_vector(9 downto 0); low : integer; what : string) is
         variable expected : std_logic_vector(9 downto 0) := (others => '1');
      begin
         if low >= 0 then
            expected(low) := '0';
         end if;
         assert lines = expected
            report "joysticks: " & what & " is " & to_string(lines) & ", expected " & to_string(expected)
            severity failure;
      end procedure expect;

      -- One period of the two signals of the X axis: the mouse at the socket moves to the right
      procedure move(socket : natural) is
      begin
         device_n(5 * socket + 1) <= '0';
         wait for 25 us;
         device_n(5 * socket + 3) <= '0';
         wait for 25 us;
         device_n(5 * socket + 1) <= '1';
         wait for 25 us;
         device_n(5 * socket + 3) <= '1';
         wait for 25 us;
      end procedure move;

      variable before : std_logic_vector(31 downto 0);
      variable line : natural;
      variable is_on : boolean;

   begin
      wait for 100 ns;
      main_rst <= '0';

      report "registers";
      for i in 1 to 20 loop
         random(qnice_csr);
         random(qnice_osm);
         random(qnice_gp_reg);
         random(qnice_rtc);
         wait for 1 us;
         assert main_reset = qnice_csr(0)  report "reset"  severity failure;
         assert main_pause = qnice_csr(1)  report "pause"  severity failure;
         assert main_osm = qnice_osm(main_osm'range) report "menu bits" severity failure;
         assert main_gp_reg = qnice_gp_reg report "general purpose register" severity failure;
         assert main_rtc = qnice_rtc       report "clock"  severity failure;
         atari <= std_logic_vector(to_unsigned(i mod 4, 2));
         wait for 1 us;
         assert paddle_type = atari        report "type of the paddles" severity failure;
      end loop;

      report "paddles";
      for f in std_logic range '0' to '1' loop
         flip <= f;
         wait for 1 us;
         paddles_check <= true;
         for i in 1 to C_CHANGES loop
            uniform(seed1, seed2, x);
            wait for 300 ns + x * 300 ns;
            assert main_paddles = paddles_core report "paddles: a value does not arrive" severity failure;
            wait until rising_edge(qnice_clk);
            random(paddles);
         end loop;
         wait for 1 us;
         paddles_check <= false;
      end loop;

      report "joysticks";
      for f in std_logic range '0' to '1' loop
         flip <= f;
         for on_bits in 3 downto 0 loop
            qnice_csr(4 downto 3) <= std_logic_vector(to_unsigned(on_bits, 2));
            wait for 1 us;
            for i in 0 to 9 loop
               next when G_JOY_FILTER and i mod 5 /= 4;            -- 1 ms takes long: only the fire lines
               line  := choose(f = '0', i, (i + 5) mod 10);

               -- a device pulls pin i low
               is_on := qnice_csr(3 + line / 5) = '1';
               device_n(i) <= '0';
               if G_JOY_FILTER then
                  wait for 0.95 ms;
                  expect(core_n, -1, "with the filter, the core side after 0.95 ms");
                  wait for 0.1 ms;
               else
                  wait for 300 ns;
               end if;
               expect(core_n, choose(is_on, line, -1), "the core side of pin " & to_string(i));
               device_n(i) <= '1';
               wait for choose(G_JOY_FILTER, 1050, 1) * 1 us;
               expect(core_n, -1, "the core side after the release");

               -- the core pulls the line at the other end of pin i low
               core_pull_n(line) <= '0';
               wait for 1 us;
               expect(board_n, choose(is_on, i, -1), "the board side of line " & to_string(line));
               expect(core_n, -1, "the core side while the core pulls");
               core_pull_n(line) <= '1';
               wait for 300 ns;
               expect(board_n, -1, "the board side after the release");
               expect(core_n, -1, "the core side after the release");
               wait for 4 us;
            end loop;
            exit when G_JOY_FILTER;
         end loop;
      end loop;
      qnice_csr(4 downto 3) <= "11";
      core_pull_n           <= (others => '0');
      main_rst              <= '1';
      wait for 1 us;
      expect(board_n, -1, "the board side during the reset of the core");
      core_pull_n           <= (others => '1');
      main_rst              <= '0';
      wait for 5 us;

      if not G_JOY_FILTER then
         report "Amiga mouse";
         qnice_csr(4 downto 3) <= "11";
         for f in std_logic range '0' to '1' loop
            flip <= f;
            for socket in 0 to 1 loop
               amiga         <= (others => '0');
               amiga(socket) <= '1';
               wait for 2 us;
               line   := choose(f = '0', socket, 1 - socket);         -- the port of the core
               before := main_paddles;
               move(socket);
               expect(core_n, -1, "the core side while the mouse moves");
               wait for 2 ms;
               -- 4 counts to the right, and the core gets 255 minus the value
               for port_nr in 0 to 1 loop
                  assert unsigned(main_paddles(16 * port_nr + 7 downto 16 * port_nr)) =
                         unsigned(before(16 * port_nr + 7 downto 16 * port_nr)) - choose(port_nr = line, 4, 0) and
                         main_paddles(16 * port_nr + 15 downto 16 * port_nr + 8) = before(16 * port_nr + 15 downto 16 * port_nr + 8)
                     report "Amiga mouse: the paddles go from " & to_hstring(before) & " to " & to_hstring(main_paddles)
                     severity failure;
               end loop;

               -- the left button while the MEGA key is held, without and with the setting for the right click
               next when f = '1';                                  -- 1 ms takes long
               mega_key_n <= '0';
               for button in 4 downto 0 loop
                  next when button /= 4 and button /= 0;
                  rclick(socket) <= '0' when button = 4 else '1';
                  wait for 1 us;
                  device_n(5 * socket + 4) <= '0';
                  wait for 1.1 ms;
                  expect(core_n, 5 * line + button, "the core side with the left button and the MEGA key");
                  device_n(5 * socket + 4) <= '1';
                  wait for 1.1 ms;
                  expect(core_n, -1, "the core side without a button");
               end loop;
               mega_key_n <= '1';
               rclick     <= "00";
            end loop;
         end loop;
      end if;

      if not G_JOY_FILTER then
         report "reset button";
         button_active <= true;
         wait for 0.3 ms;                                          -- the reset after power-on
         for p in std_logic range '0' to '1' loop
            prevent <= p;
            wait for 1 us;
            assert resets = "00" report "reset button: a reset without a press" severity failure;
            button_n <= '0';
            wait for 1 ms;
            assert resets = std_logic_vector'('0' & (not p))
               report "reset button: a short press gives " & to_string(resets) & ", unsaved data " & to_string(p) severity failure;
            wait for 2.2 ms;
            assert resets = "11" report "reset button: a long press gives " & to_string(resets) severity failure;
            button_n <= '1';
            wait for 0.3 ms;
         end loop;
         button_active <= false;
      end if;

      report "input_path_test: done";
      running <= false;
      std.env.finish;
   end process test;

end architecture sim;
