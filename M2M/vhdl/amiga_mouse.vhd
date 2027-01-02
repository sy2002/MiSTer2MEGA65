----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Amiga mouse as a Commodore 1351 in proportional mode
--
-- One instance per joystick socket, in the clock domain of the core, fed by the raw pins. The mouse puts
-- two quadrature signals per axis on the direction lines: X is (right, down), Y is (left, up). We count
-- the edges and deliver the position as the two POT values of a 1351, so that every program with a 1351
-- driver works with an Amiga mouse. A core with a mouse input of its own takes the result of quad_count,
-- which comes before the backlog and the rate limiter.
--
--    pins --> sync, filter 2 us --> decoder --> backlog --> one step per 400 us --> position --> POT
--
-- * A 1351 driver takes a difference of 64 or more between two readings as a movement in the other
--   direction. So the rate limiter moves the position by at most 50 counts per PAL frame.
-- * The POT value is 64 + position with bit 0 cleared ($40 to $BE), as on a real 1351. With odd values
--   the drivers would lose half units.
-- * Right and middle button are switches to ground on the paddle pins 9 and 5, so only a mouse with
--   pull-ups there can report them. Below 128 a pull-up exists and the button is released. From 192 on
--   nothing pulls the pin up: a pressed button, if we saw a pull-up before. Each change needs 4 ms, and
--   a press that lasts 5 s is released (a mouse with pull-ups was unplugged).
-- * While enable_i is '0' nothing is counted and the buttons are released.
--
-- All times are computed for G_CLK_FREQ. A core that changes its clock at runtime gets slightly different
-- times.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity amiga_mouse is
   generic (
      G_CLK_FREQ    : natural;             -- frequency of clk_i in Hz
      G_FILTER_NS   : natural := 2000;     -- a line needs to be stable for this time before a change counts
      G_STEP_US     : natural := 400;      -- shortest time between two steps of the reported position
      G_BACKLOG     : natural := 127;      -- counts that may wait for the rate limiter; further ones are dropped
      G_CONFIRM_US  : natural := 4000;     -- a button on a paddle pin needs to be stable for this time
      G_STUCK_MS    : natural := 5000      -- a button on a paddle pin that is pressed for longer is released
   );
   port (
      clk_i          : in  std_logic;
      enable_i       : in  std_logic;                      -- '1': this socket has an Amiga mouse

      -- the lines of the socket, low active, asynchronous
      up_n_i         : in  std_logic;                      -- pin 1: V
      down_n_i       : in  std_logic;                      -- pin 2: H
      left_n_i       : in  std_logic;                      -- pin 3: VQ
      right_n_i      : in  std_logic;                      -- pin 4: HQ

      -- measured values of the paddle pins of the socket (true values, clk_i domain)
      meas_x_i       : in  std_logic_vector(7 downto 0);   -- pin 9: right button
      meas_y_i       : in  std_logic_vector(7 downto 0);   -- pin 5: middle button

      -- what a 1351 in proportional mode would deliver
      pot_x_o        : out std_logic_vector(7 downto 0);
      pot_y_o        : out std_logic_vector(7 downto 0);
      right_btn_n_o  : out std_logic;                      -- low active
      middle_btn_n_o : out std_logic                       -- low active
   );
end entity amiga_mouse;

architecture synthesis of amiga_mouse is

   function at_least_one(n : integer) return positive is
   begin
      if n < 1 then
         return 1;
      end if;
      return n;
   end function at_least_one;

   -- Derived counts. The products (G_CLK_FREQ / 1000) * G_FILTER_NS and
   -- (G_CLK_FREQ / 1000) * G_STEP_US have to stay below 2**31: with the default
   -- generics up to a clock of 1.07 GHz (filter) and 5.3 GHz (step)
   constant C_STEP_US       : positive := at_least_one(G_STEP_US);
   constant C_FILTER_CYCLES : positive := at_least_one((G_CLK_FREQ / 1000) * G_FILTER_NS / 1_000_000);
   constant C_STEP_CYCLES   : positive := at_least_one((G_CLK_FREQ / 1000) * G_STEP_US / 1000);
   constant C_CONFIRM_TICKS : positive := at_least_one(G_CONFIRM_US / C_STEP_US);
   constant C_STUCK_TICKS   : positive := at_least_one((G_STUCK_MS / C_STEP_US) * 1000 +
                                                       (G_STUCK_MS mod C_STEP_US) * 1000 / C_STEP_US);

   -- index of the lines in the vectors below
   constant C_UP    : natural := 0;    -- pin 1: V
   constant C_DOWN  : natural := 1;    -- pin 2: H
   constant C_LEFT  : natural := 2;    -- pin 3: VQ
   constant C_RIGHT : natural := 3;    -- pin 4: HQ

   -- Count of a change of the pair (a, b) from (a_old, b_old): +1 for each step of
   -- the sequence 11, 10, 00, 01, 11 of (a, b), -1 for each step of the reverse
   -- sequence, 0 if nothing or both lines changed. X is (a, b) = (right, down);
   -- Y is (a, b) = (up, left), because its sequence 11, 01, 00, 10 of (left, up)
   -- is this sequence with the two lines exchanged.
   function quad_count(a_old, b_old, a, b : std_logic) return integer is
   begin
      if a = a_old and b /= b_old then       -- b changed: 11 -> 10 and 00 -> 01 count +1
         if b /= a then
            return 1;
         else
            return -1;
         end if;
      elsif a /= a_old and b = b_old then    -- a changed: 10 -> 00 and 01 -> 11 count +1
         if a = b then
            return 1;
         else
            return -1;
         end if;
      end if;
      return 0;
   end function quad_count;

   -- The POT value of a position: its full units, presented as 64 + position with bit 0 cleared
   function pot_of(p : unsigned(6 downto 0)) return std_logic_vector is
      variable r : std_logic_vector(7 downto 0);
   begin
      r(7)          := p(6);
      r(6)          := not p(6);
      r(5 downto 1) := std_logic_vector(p(5 downto 1));
      r(0)          := '0';
      return r;
   end function pot_of;

   -- synchronizer, filter and decoder state; the lines idle high
   signal lines_d     : std_logic_vector(3 downto 0) := (others => '1');
   signal lines_dd    : std_logic_vector(3 downto 0) := (others => '1');
   signal lines_flt   : std_logic_vector(3 downto 0) := (others => '1');
   signal lines_old   : std_logic_vector(3 downto 0) := (others => '1');

   attribute async_reg             : string;
   attribute async_reg of lines_d  : signal is "true";
   attribute async_reg of lines_dd : signal is "true";

   type filter_cnt_t is array (0 to 3) of natural range 0 to C_FILTER_CYCLES;
   signal filter_cnt  : filter_cnt_t := (others => 0);

   -- step tick of the rate limiter, also the time base of the button timers
   signal tick_cnt    : natural range 0 to C_STEP_CYCLES - 1 := 0;
   signal tick        : std_logic := '0';

   -- per axis: 0 is X, 1 is Y
   type backlog_t  is array (0 to 1) of integer range -G_BACKLOG to G_BACKLOG;
   type position_t is array (0 to 1) of unsigned(6 downto 0);
   type pot_t      is array (0 to 1) of std_logic_vector(7 downto 0);
   signal backlog     : backlog_t  := (others => 0);
   signal position    : position_t := (others => (others => '0'));
   signal pot         : pot_t      := (others => x"40");

   -- per button: 0 is the right button (meas_x_i), 1 is the middle button (meas_y_i)
   type meas_t is array (0 to 1) of std_logic_vector(7 downto 0);
   signal meas        : meas_t;
   signal btn_n       : std_logic_vector(1 downto 0) := "11";

begin

   pot_x_o        <= pot(0);
   pot_y_o        <= pot(1);
   right_btn_n_o  <= btn_n(0);
   middle_btn_n_o <= btn_n(1);

   meas(0)        <= meas_x_i;
   meas(1)        <= meas_y_i;

   filter_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         lines_d  <= right_n_i & left_n_i & down_n_i & up_n_i;
         lines_dd <= lines_d;

         for i in 0 to 3 loop
            if lines_dd(i) = lines_flt(i) then
               filter_cnt(i) <= 0;
            elsif filter_cnt(i) = C_FILTER_CYCLES then
               lines_flt(i)  <= lines_dd(i);
               filter_cnt(i) <= 0;
            else
               filter_cnt(i) <= filter_cnt(i) + 1;
            end if;
         end loop;

         lines_old <= lines_flt;
      end if;
   end process filter_proc;

   tick_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if tick_cnt = C_STEP_CYCLES - 1 then
            tick_cnt <= 0;
            tick     <= '1';
         else
            tick_cnt <= tick_cnt + 1;
            tick     <= '0';
         end if;
      end if;
   end process tick_proc;

   -- Decoder, backlog and rate limiter. A count of the decoder and a step of the
   -- rate limiter in the same clock cycle both take effect; the bound applies to
   -- the result of both.
   position_proc : process (clk_i)
      variable count   : integer range -1 to 1;
      variable step    : integer range -1 to 1;
      variable pending : integer range -G_BACKLOG - 2 to G_BACKLOG + 2;
      variable pos     : unsigned(6 downto 0);
   begin
      if rising_edge(clk_i) then
         for axis in 0 to 1 loop
            if axis = 0 then
               count := quad_count(lines_old(C_RIGHT), lines_old(C_DOWN), lines_flt(C_RIGHT), lines_flt(C_DOWN));
            else
               count := quad_count(lines_old(C_UP), lines_old(C_LEFT), lines_flt(C_UP), lines_flt(C_LEFT));
            end if;

            step := 0;
            if tick = '1' then
               if backlog(axis) > 0 then
                  step := 1;
               elsif backlog(axis) < 0 then
                  step := -1;
               end if;
            end if;

            pending := backlog(axis) - step + count;
            if pending > G_BACKLOG or pending < -G_BACKLOG then
               pending := backlog(axis) - step;                      -- the count is dropped
            end if;

            if enable_i = '0' then
               pending := 0;
               step    := 0;
            end if;

            pos := position(axis);
            if step > 0 then
               pos := pos + 1;
            elsif step < 0 then
               pos := pos - 1;
            end if;

            backlog(axis)  <= pending;
            position(axis) <= pos;
            pot(axis)      <= pot_of(pos);
         end loop;
      end if;
   end process position_proc;

   gen_buttons : for i in 0 to 1 generate
      signal pullup_seen : std_logic := '0';
      signal confirm_cnt : natural range 0 to C_CONFIRM_TICKS   := 0;
      signal stuck_cnt   : natural range 0 to C_STUCK_TICKS - 1 := 0;
   begin

      button_proc : process (clk_i)
         variable released : boolean;     -- below 128: a pull-up exists, the button is released
         variable open_pin : boolean;     -- 192 or more: nothing pulls the pin up
         variable change   : boolean;     -- the condition for a change of the state or of the flag
      begin
         if rising_edge(clk_i) then
            released := meas(i)(7) = '0';
            open_pin := meas(i)(7 downto 6) = "11";
            if btn_n(i) = '0' then
               change := released;                          -- pressed: release
            elsif pullup_seen = '1' then
               change := open_pin;                          -- released: press
            else
               change := released;                          -- no flag yet: a pull-up exists
            end if;

            -- a change of the state or of the flag needs its condition for C_CONFIRM_TICKS full ticks
            if not change then
               confirm_cnt <= 0;
            elsif tick = '1' then
               if confirm_cnt = C_CONFIRM_TICKS then
                  if btn_n(i) = '1' and pullup_seen = '0' then
                     pullup_seen <= '1';
                  else
                     btn_n(i)    <= not btn_n(i);
                  end if;
                  confirm_cnt <= 0;
               else
                  confirm_cnt <= confirm_cnt + 1;
               end if;
            end if;

            -- a press that lasts C_STUCK_TICKS ticks is released and the flag is cleared
            if btn_n(i) = '1' then
               stuck_cnt <= 0;
            elsif tick = '1' then
               if stuck_cnt = C_STUCK_TICKS - 1 then
                  btn_n(i)    <= '1';
                  pullup_seen <= '0';
                  confirm_cnt <= 0;
                  stuck_cnt   <= 0;
               else
                  stuck_cnt   <= stuck_cnt + 1;
               end if;
            end if;

            if enable_i = '0' then
               btn_n(i)    <= '1';
               pullup_seen <= '0';
               confirm_cnt <= 0;
               stuck_cnt   <= 0;
            end if;
         end if;
      end process button_proc;

   end generate gen_buttons;

end architecture synthesis;
