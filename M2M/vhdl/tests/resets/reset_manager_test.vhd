----------------------------------------------------------------------------------
-- Test of reset_manager.vhd
--
-- dut is the reset manager, ref the one of M2M V2.0.1 (entity reset_manager_ref, without the input
-- hold_core_reset_i). Both get the same button. The checker knows
-- the rule independently of the code: the m2m rail of dut is the one of ref. Its core rail is the one of
-- ref, unless the input was not '0' at the last clock edge before the press at which ref was idle (both
-- rails up); then it is the m2m rail of ref. This runs in every part and every clock cycle.
--
-- The rules for hold_core_reset_i:
--   1. '1' when a press begins: a short press does nothing, whatever the input does during the press
--   2. the same, but the press gets long: at the trigger both rails fall together
--   3. '0' when a press begins: the press works as always, also if the input rises during it
--   4. always '0': everything is as in V2.0.1, clock cycle by clock cycle
--   5. stuck at '1': a long press still works
--
--   equiv    input tied to '0', random presses with bounces: both rails equal those of ref (rule 4)
--   random   random presses and a random input
--   rules    directed tests of rules 1, 2, 3 and 5 and of the corner cases
--   poweron  only with the FPGA start values (run.sh builds that copy): both rails start low and rise
--            together with those of ref, whatever the input is in the first cycles
--
-- It comes from tb_reset_manager of C64MEGA65.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity reset_manager_test is
   generic (
      G_PART         : string   := "rules";
      G_CLK_SPEED    : natural  := 2000;    -- BOARD_CLK_SPEED: 2 clock cycles per millisecond
      G_SEED         : positive := 1;
      G_PRESSES      : natural  := 300;     -- equiv and random
      G_HELD_INIT    : string   := "0";     -- start value of core_reset_held in the copy with FPGA start values
      G_POWERON_HOLD : string   := "0";     -- poweron: the input in the first G_POWERON_LEN cycles
      G_POWERON_LEN  : natural  := 3;
      G_MODEL        : boolean  := true     -- false: only the directed checks (to see what they catch alone)
   );
end entity reset_manager_test;

architecture sim of reset_manager_test is

   constant C_MS     : natural := G_CLK_SPEED / 1000;
   constant C_DEB    : natural := G_CLK_SPEED * 20 / 1000;   -- debouncer
   constant C_TAIL   : natural := C_MS * 50;                  -- RST_DURATION
   constant C_TRIG   : natural := C_MS * 1500;                -- M2M_RST_TRIGGER
   constant C_EDGES  : natural := 2_000_000;                  -- size of the trace

   function to_sl(s : string) return std_logic is
   begin
      case s(s'left) is
         when '0'    => return '0';
         when '1'    => return '1';
         when 'U'    => return 'U';
         when 'X'    => return 'X';
         when 'Z'    => return 'Z';
         when others => return 'W';
      end case;
   end function to_sl;

   -- error counter and the trace of all four rails after every clock edge
   type sl4_arr is array (natural range <>) of std_logic_vector(3 downto 0);
   type sl4_ptr is access sl4_arr;

   type trace_t is protected
      procedure put(n : natural; v : std_logic_vector(3 downto 0));
      impure function get(n : natural) return std_logic_vector;
      procedure error(msg : string);
      impure function errors return natural;
   end protected trace_t;

   type trace_t is protected body
      variable t   : sl4_ptr := new sl4_arr(0 to C_EDGES);
      variable cnt : natural := 0;
      procedure put(n : natural; v : std_logic_vector(3 downto 0)) is
      begin
         if n <= C_EDGES then
            t(n) := v;
         end if;
      end procedure put;
      impure function get(n : natural) return std_logic_vector is
      begin
         return t(n);
      end function get;
      procedure error(msg : string) is
      begin
         cnt := cnt + 1;
         if cnt <= 200 then
            report msg severity error;
         end if;
      end procedure error;
      impure function errors return natural is
      begin
         return cnt;
      end function errors;
   end protected body trace_t;

   shared variable tr : trace_t;

   -- columns of the trace
   constant DCORE : natural := 3;
   constant DM2M  : natural := 2;
   constant RCORE : natural := 1;
   constant RM2M  : natural := 0;

   signal clk       : std_logic := '0';
   signal running   : boolean   := true;
   signal cyc       : natural   := 0;      -- number of rising clock edges so far
   signal button    : std_logic := '1';
   signal hold      : std_logic;           -- the input of dut
   signal hold_dir  : std_logic := '0';    -- driven by p_stim
   signal hold_rnd  : std_logic := '0';    -- driven by p_hold_random
   signal hold_seen : std_logic := '0';    -- the input as dut sampled it at the last edge
   signal dut_m2m   : std_logic;
   signal dut_core  : std_logic;
   signal ref_m2m   : std_logic;
   signal ref_core  : std_logic;
   signal done      : boolean   := false;  -- the stimulus is over

   -- coverage of the model checker
   signal cov_dec0, cov_dec1, cov_held_trig, cov_held_change, cov_reset_rise : natural := 0;

begin

   clk  <= not clk after 5 ns when running else clk;
   hold <= hold_rnd when G_PART = "random" else hold_dir;

   dut : entity work.reset_manager
      generic map (
         BOARD_CLK_SPEED => G_CLK_SPEED
      )
      port map (
         CLK               => clk,
         RESET_N           => button,
         hold_core_reset_i => hold,
         reset_m2m_n_o     => dut_m2m,
         reset_core_n_o    => dut_core
      );

   ref : entity work.reset_manager_ref
      generic map (
         BOARD_CLK_SPEED => G_CLK_SPEED
      )
      port map (
         CLK            => clk,
         RESET_N        => button,
         reset_m2m_n_o  => ref_m2m,
         reset_core_n_o => ref_core
      );

   p_edge : process (clk)
   begin
      if rising_edge(clk) then
         cyc       <= cyc + 1;
         hold_seen <= hold;
      end if;
   end process p_edge;

   -- The model: in the middle of every cycle, the rails after the last edge. In "equiv" also the plain
   -- comparison with ref, and before the first edge, too.
   p_check : process
      variable dec       : std_logic := to_sl(G_HELD_INIT);
      variable prev_rc   : std_logic := '1';
      variable prev_rm   : std_logic := '1';
      variable in_ep     : boolean   := false;
      variable prev_hold : std_logic := '0';
      variable exp_core  : std_logic;
   begin
      wait for 1 ns;
      if dut_core /= ref_core or dut_m2m /= ref_m2m then
         tr.error("before the first edge: dut core/m2m " & std_logic'image(dut_core) & "/" &
                  std_logic'image(dut_m2m) & ", ref " & std_logic'image(ref_core) & "/" & std_logic'image(ref_m2m));
      end if;
      loop
         wait until falling_edge(clk);
         tr.put(cyc, dut_core & dut_m2m & ref_core & ref_m2m);

         -- ref is idle after this edge exactly when its core rail is up: then dut sampled the input
         if ref_core = '1' then
            dec := hold_seen;
         end if;
         if ref_core = '1' or dec = '0' then
            exp_core := ref_core;
         else
            exp_core := ref_m2m;
         end if;
         if G_MODEL and dut_m2m /= ref_m2m then
            tr.error("model: m2m rail at edge " & integer'image(cyc) & " is " & std_logic'image(dut_m2m) &
                     ", ref has " & std_logic'image(ref_m2m));
         end if;
         if G_MODEL and dut_core /= exp_core then
            tr.error("model: core rail at edge " & integer'image(cyc) & " is " & std_logic'image(dut_core) &
                     ", expected " & std_logic'image(exp_core) & " (decision " & std_logic'image(dec) & ")");
         end if;
         if G_PART = "equiv" and hold_seen /= '0' then
            tr.error("equiv: the input is not '0' at edge " & integer'image(cyc));
         end if;
         if G_PART = "equiv" and (dut_core /= ref_core or dut_m2m /= ref_m2m) then
            tr.error("rule 4: edge " & integer'image(cyc) & ": dut core/m2m " & std_logic'image(dut_core) & "/" &
                     std_logic'image(dut_m2m) & ", ref " & std_logic'image(ref_core) & "/" & std_logic'image(ref_m2m));
         end if;

         -- coverage
         if ref_core = '0' and prev_rc = '1' then
            in_ep := true;
            if dec = '0' then
               cov_dec0 <= cov_dec0 + 1;
            else
               cov_dec1 <= cov_dec1 + 1;
            end if;
         elsif ref_core = '1' then
            in_ep := false;
         end if;
         if in_ep and dec /= '0' and ref_m2m = '0' and prev_rm = '1' then
            cov_held_trig <= cov_held_trig + 1;
         end if;
         if in_ep and hold_seen /= prev_hold then
            if dec /= '0' then
               cov_held_change <= cov_held_change + 1;
            elsif hold_seen = '1' then
               cov_reset_rise <= cov_reset_rise + 1;
            end if;
         end if;
         prev_rc   := ref_core;
         prev_rm   := ref_m2m;
         prev_hold := hold_seen;
      end loop;
   end process p_check;

   p_stim : process
      variable s1, s2 : positive := G_SEED;
      variable seed2  : positive := 7919 * G_SEED + 13;

      -- the debounced press or release is first seen at edge c + lat if the button changed after edge c
      variable lat    : natural := 0;
      variable e, x   : natural;
      variable a      : natural;

      impure function rnd(lo, hi : natural) return natural is
         variable r : real;
      begin
         uniform(s1, s2, r);
         return lo + natural(floor(r * real(hi - lo + 1)));
      end function rnd;

      impure function chance(p : real) return boolean is
         variable r : real;
      begin
         uniform(s1, s2, r);
         return r < p;
      end function chance;

      -- return at the middle of the cycle after edge n
      procedure upto(n : natural) is
      begin
         while cyc < n loop
            wait until falling_edge(clk);
         end loop;
      end procedure upto;

      procedure cycles(n : natural) is
      begin
         for i in 1 to n loop
            wait until falling_edge(clk);
         end loop;
      end procedure cycles;

      -- a few changes of the button, each shorter than the debounce time; ends with the level v
      procedure bounce(v : std_logic) is
      begin
         for i in 1 to rnd(1, 4) loop
            button <= v;
            cycles(rnd(1, C_DEB / 2));
            button <= not v;
            cycles(rnd(1, C_DEB / 2));
         end loop;
         button <= v;
      end procedure bounce;

      -- events of a directed test: 'b' the debounced button is first seen at edge n, 'h' the input is
      -- first seen at edge n, 'r' the raw button changes after edge n
      type ev_t is record
         n : natural;
         k : character;
         v : std_logic;
      end record ev_t;
      type ev_arr is array (natural range <>) of ev_t;

      procedure run(evs : ev_arr) is
         variable at   : natural;
         variable done_v : std_logic_vector(evs'range) := (others => '0');
         variable best : integer;
      begin
         for k in evs'range loop
            -- the earliest event that is not done yet
            best := -1;
            for i in evs'range loop
               if done_v(i) = '0' then
                  case evs(i).k is
                     when 'b'    => at := evs(i).n - lat;
                     when 'h'    => at := evs(i).n - 1;
                     when others => at := evs(i).n;
                  end case;
                  if best < 0 or at < best then
                     best := at;
                  end if;
               end if;
            end loop;
            upto(best);
            for i in evs'range loop
               if done_v(i) = '0' then
                  case evs(i).k is
                     when 'b'    => at := evs(i).n - lat;
                     when 'h'    => at := evs(i).n - 1;
                     when others => at := evs(i).n;
                  end case;
                  if at = best then
                     done_v(i) := '1';
                     if evs(i).k = 'h' then
                        hold_dir <= evs(i).v;
                     else
                        button <= evs(i).v;
                     end if;
                  end if;
               end if;
            end loop;
         end loop;
      end procedure run;

      -- the rail col of the trace has the value v at the edges n0 to n1
      procedure expect(lbl : string; col : natural; n0, n1 : natural; v : std_logic) is
         variable g : std_logic_vector(3 downto 0);
         constant names : string(1 to 32) := "ref m2m ref coredut m2m dut core";
      begin
         upto(n1);
         wait for 1 ns;                           -- p_check has recorded edge n1
         for n in n0 to n1 loop
            g := tr.get(n);
            if g(col) /= v then
               tr.error(lbl & ": " & names(col * 8 + 1 to col * 8 + 8) & " at edge " & integer'image(n) &
                        " (press seen at " & integer'image(e) & ") is " & std_logic'image(g(col)) &
                        ", expected " & std_logic'image(v));
               return;
            end if;
         end loop;
      end procedure expect;

      -- ref has the episode [pe, px - 1]: core down at pe, up at px, up before pe
      procedure expect_ref(lbl : string; pe, px : natural) is
      begin
         expect(lbl & " (bench timing)", RCORE, pe - 1, pe - 1, '1');
         expect(lbl & " (bench timing)", RCORE, pe, px - 1, '0');
         expect(lbl & " (bench timing)", RCORE, px, px, '1');
      end procedure expect_ref;

      -- the next press is seen at this edge: ref is idle again, with a margin for the input
      impure function next_press return natural is
      begin
         return cyc + lat + 20;
      end function next_press;

      -- the rails go up at this edge after a release first seen at edge r
      function rise(r : natural) return natural is
      begin
         return r + C_TAIL + 1;
      end function rise;

   begin
      -- the debouncer of both settles at "not pressed"
      button <= '1';
      hold_dir <= '0';
      if G_PART = "poweron" then
         hold_dir <= to_sl(G_POWERON_HOLD);
         upto(G_POWERON_LEN);
         hold_dir <= '0';
      end if;
      cycles(4 * C_DEB + C_TAIL);
      if G_PART = "poweron" then
         -- the power-on reset: both rails low from the first edge until those of ref rise
         x := 1;
         while tr.get(x)(RCORE) = '0' and x < cyc loop
            x := x + 1;
         end loop;
         report "power-on reset (input " & G_POWERON_HOLD & " for " & integer'image(G_POWERON_LEN) &
                " cycles, core_reset_held starts at " & G_HELD_INIT & "): edges 1 to " & integer'image(x - 1);
         if x < C_DEB + C_TAIL then
            tr.error("power-on: ref rises at edge " & integer'image(x) & ", too early (bench needs FPGA start values)");
         end if;
         e := 1;
         expect("power-on", DCORE, 1, x - 1, '0');
         expect("power-on", DM2M, 1, x - 1, '0');
         expect("power-on", DCORE, x, cyc, '1');
         expect("power-on", DM2M, x, cyc, '1');
      end if;

      -- calibration: how many edges after the button change the press is seen
      a := cyc;
      button <= '0';
      loop
         wait until falling_edge(clk);
         exit when ref_core = '0';
      end loop;
      lat := cyc - a;
      e := cyc;
      cycles(100);
      a := cyc;
      button <= '1';
      loop
         wait until falling_edge(clk);
         exit when ref_core = '1';
      end loop;
      if cyc - C_TAIL - 1 - a /= lat then
         tr.error("calibration: release seen after " & integer'image(cyc - C_TAIL - 1 - a) &
                  " edges, press after " & integer'image(lat));
      end if;
      report "calibration: the debounced press is seen " & integer'image(lat) &
             " edges after the button changed (debounce count " & integer'image(C_DEB) & ")";
      cycles(10);

      -----------------------------------------------------------------------------------------------
      if G_PART = "equiv" or G_PART = "random" then
         for p in 1 to G_PRESSES loop
            -- a press: often with bounces at both ends, sometimes shorter than the debouncer
            if chance(0.4) then
               bounce('0');
            else
               button <= '0';
            end if;
            case rnd(0, 9) is
               when 0      => cycles(rnd(1, 2 * C_DEB));                     -- may not be seen
               when 1 to 4 => cycles(rnd(C_DEB, C_TRIG / 3));
               when 5 to 7 => cycles(rnd(C_TRIG - 3, C_TRIG + 3));           -- around the trigger
               when others => cycles(rnd(C_TRIG, C_TRIG + C_TRIG / 3));
            end case;
            if chance(0.4) then
               bounce('1');
            else
               button <= '1';
            end if;
            -- the gap: often shorter than the release plus RST_DURATION (the next press continues)
            case rnd(0, 9) is
               when 0 to 2 => cycles(rnd(1, 2 * C_DEB));
               when 3 to 5 => cycles(rnd(C_DEB, C_DEB + C_TAIL + 20));
               when 6 to 8 => cycles(rnd(C_TAIL, 3 * C_TAIL));
               when others => cycles(rnd(C_TRIG / 4, C_TRIG));
            end case;
         end loop;
         button <= '1';
         cycles(2 * C_DEB + C_TAIL + 10);
      end if;

      -----------------------------------------------------------------------------------------------
      if G_PART = "rules" then

         -- Rule 3: the input rises during a short press that began with '0': exactly as today
         e := next_press;
         x := rise(e + 300);
         run(((e, 'b', '0'), (e + 1, 'h', '1'), (e + 300, 'b', '1'), (x + 5, 'h', '0')));
         upto(x + 5);
         expect_ref("rule 3, short press", e, x);
         expect("rule 3, short press", DCORE, e - 1, e - 1, '1');
         expect("rule 3, short press", DCORE, e, x - 1, '0');
         expect("rule 3, short press", DCORE, x, x + 5, '1');
         expect("rule 3, short press", DM2M, e - 1, x + 5, '1');

         -- Rule 3: the same in a long press, the input rises later
         e := next_press;
         x := rise(e + C_TRIG + 100);
         run(((e, 'b', '0'), (e + 7, 'h', '1'), (e + C_TRIG + 100, 'b', '1'), (x + 5, 'h', '0')));
         upto(x + 5);
         expect_ref("rule 3, long press", e, x);
         expect("rule 3, long press", DCORE, e, x - 1, '0');
         expect("rule 3, long press", DM2M, e, e + C_TRIG - 1, '1');
         expect("rule 3, long press", DM2M, e + C_TRIG, x - 1, '0');
         expect("rule 3, long press", DCORE, x, x + 5, '1');
         expect("rule 3, long press", DM2M, x, x + 5, '1');

         -- Rule 1: the press begins with '1'; the input falls, rises and falls again while the button is
         -- held, and it is '0' during the tail: nothing happens
         e := next_press;
         x := rise(e + 400);
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (e + 3, 'h', '0'), (e + 10, 'h', '1'), (e + 20, 'h', '0'),
              (e + 400, 'b', '1')));
         upto(x + 5);
         expect_ref("rule 1, input toggles", e, x);
         expect("rule 1, input toggles", DCORE, e - 1, x + 5, '1');
         expect("rule 1, input toggles", DM2M, e - 1, x + 5, '1');

         -- Rule 1: the input falls in the first cycle of the press and stays '0'; released one edge
         -- before the trigger: nothing happens, and ref does not reach the trigger either
         e := next_press;
         x := rise(e + C_TRIG);
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (e + 1, 'h', '0'), (e + C_TRIG, 'b', '1')));
         upto(x + 5);
         expect_ref("rule 1, released before the trigger", e, x);
         expect("rule 1, released before the trigger", RM2M, e, x + 5, '1');
         expect("rule 1, released before the trigger", DCORE, e - 1, x + 5, '1');
         expect("rule 1, released before the trigger", DM2M, e - 1, x + 5, '1');

         -- Rule 2: the press begins with '1', the input falls; a long press: the core rail falls at the
         -- trigger together with the m2m rail, both rise together
         e := next_press;
         x := rise(e + C_TRIG + 200);
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (e + 5, 'h', '0'), (e + C_TRIG + 200, 'b', '1')));
         upto(x + 5);
         expect_ref("rule 2", e, x);
         expect("rule 2", RM2M, e + C_TRIG, e + C_TRIG, '0');
         expect("rule 2", DCORE, e - 1, e + C_TRIG - 1, '1');
         expect("rule 2", DM2M, e - 1, e + C_TRIG - 1, '1');
         expect("rule 2", DCORE, e + C_TRIG, x - 1, '0');
         expect("rule 2", DM2M, e + C_TRIG, x - 1, '0');
         expect("rule 2", DCORE, x, x + 5, '1');
         expect("rule 2", DM2M, x, x + 5, '1');

         -- Corner: a held-back press released exactly at the trigger: its last edge is the trigger edge
         e := next_press;
         x := rise(e + C_TRIG + 1);
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (e + C_TRIG + 1, 'b', '1')));
         upto(x + 5);
         expect_ref("released at the trigger", e, x);
         expect("released at the trigger", RM2M, e + C_TRIG, x - 1, '0');
         expect("released at the trigger", DCORE, e - 1, e + C_TRIG - 1, '1');
         expect("released at the trigger", DCORE, e + C_TRIG, x - 1, '0');
         expect("released at the trigger", DM2M, e + C_TRIG, x - 1, '0');
         expect("released at the trigger", DCORE, x, x + 5, '1');
         expect("released at the trigger", DM2M, x, x + 5, '1');

         -- Rule 5: the input stuck at '1': a short press does nothing, two long presses reset both
         e := next_press;
         x := rise(e + 500);
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (e + 500, 'b', '1')));
         upto(x + 5);
         expect_ref("rule 5, short press", e, x);
         expect("rule 5, short press", DCORE, e - 1, x + 5, '1');
         expect("rule 5, short press", DM2M, e - 1, x + 5, '1');
         for i in 1 to 2 loop
            e := next_press;
            x := rise(e + C_TRIG + 50);
            run(((e, 'b', '0'), (e + C_TRIG + 50, 'b', '1')));
            upto(x + 5);
            expect_ref("rule 5, long press", e, x);
            expect("rule 5, long press", DCORE, e - 1, e + C_TRIG - 1, '1');
            expect("rule 5, long press", DCORE, e + C_TRIG, x - 1, '0');
            expect("rule 5, long press", DM2M, e - 1, e + C_TRIG - 1, '1');
            expect("rule 5, long press", DM2M, e + C_TRIG, x - 1, '0');
            expect("rule 5, long press", DCORE, x, x + 5, '1');
            expect("rule 5, long press", DM2M, x, x + 5, '1');
         end loop;
         hold_dir <= '0';
         cycles(5);

         -- Corner: the input changes around the edge at which the press is first seen. The decision uses
         -- the input as sampled at the last edge before it (e - 1).
         -- 1 to 0, first seen at e: the old value '1' counts
         e := next_press;
         x := rise(e + 300);
         run(((e - 10, 'h', '1'), (e, 'h', '0'), (e, 'b', '0'), (e + 300, 'b', '1')));
         upto(x + 5);
         expect_ref("input falls at the press edge", e, x);
         expect("input falls at the press edge", DCORE, e - 1, x + 5, '1');
         -- 1 to 0, first seen at e - 1: the new value counts
         e := next_press;
         x := rise(e + 300);
         run(((e - 10, 'h', '1'), (e - 1, 'h', '0'), (e, 'b', '0'), (e + 300, 'b', '1')));
         upto(x + 5);
         expect_ref("input falls one edge before the press edge", e, x);
         expect("input falls one edge before the press edge", DCORE, e - 1, e - 1, '1');
         expect("input falls one edge before the press edge", DCORE, e, x - 1, '0');
         -- 0 to 1, first seen at e: the old value '0' counts
         e := next_press;
         x := rise(e + 300);
         run(((e, 'h', '1'), (e, 'b', '0'), (e + 300, 'b', '1'), (x + 5, 'h', '0')));
         upto(x + 5);
         expect_ref("input rises at the press edge", e, x);
         expect("input rises at the press edge", DCORE, e, x - 1, '0');
         -- 0 to 1, first seen at e - 1: the new value counts
         e := next_press;
         x := rise(e + 300);
         run(((e - 1, 'h', '1'), (e, 'b', '0'), (e + 300, 'b', '1'), (x + 5, 'h', '0')));
         upto(x + 5);
         expect_ref("input rises one edge before the press edge", e, x);
         expect("input rises one edge before the press edge", DCORE, e - 2, x + 5, '1');

         -- Simulation only: an input of 'X' or 'U' at the last edge before the press is not '0', so the
         -- press is held back (the code asks for core_reset_held = '0')
         for i in 0 to 1 loop
            e := next_press;
            x := rise(e + 300);
            if i = 0 then
               run(((e - 1, 'h', 'X'), (e, 'h', '0'), (e, 'b', '0'), (e + 300, 'b', '1')));
            else
               run(((e - 1, 'h', 'U'), (e, 'h', '0'), (e, 'b', '0'), (e + 300, 'b', '1')));
            end if;
            upto(x + 5);
            expect_ref("metavalue at the decision", e, x);
            expect("metavalue at the decision", DCORE, e - 2, x + 5, '1');
            expect("metavalue at the decision", DM2M, e - 2, x + 5, '1');
         end loop;

         -- Corner: bounces before the press. The input changes while the raw button is already low, but
         -- before the debounced press: the value at the debounced press counts.
         e := next_press;
         a := e - lat - 12;                       -- the bounce starts here and ends in the press
         x := rise(e + 300);
         run(((a, 'r', '0'), (a + 3, 'r', '1'), (a + 5, 'r', '0'), (a + 9, 'r', '1'),
              (e, 'b', '0'), (e - lat / 2, 'h', '1'), (e + 300, 'b', '1'), (x + 5, 'h', '0')));
         upto(x + 5);
         expect_ref("bounce, input rises before the debounced press", e, x);
         expect("bounce, input rises before the debounced press", DCORE, e - 1, x + 5, '1');
         e := next_press;
         a := e - lat - 12;
         x := rise(e + 300);
         run(((a - 5, 'h', '1'), (a, 'r', '0'), (a + 2, 'r', '1'), (a + 6, 'r', '0'), (a + 10, 'r', '1'),
              (e, 'b', '0'), (e - lat / 2, 'h', '0'), (e + 300, 'b', '1')));
         upto(x + 5);
         expect_ref("bounce, input falls before the debounced press", e, x);
         expect("bounce, input falls before the debounced press", DCORE, e, x - 1, '0');

         -- Corner: a press that begins during the RST_DURATION after a release continues the earlier one
         -- The earlier press was held back, the input is '0' from the release on: still held back
         e := next_press;
         a := e + 300;                            -- release first seen here
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (a, 'b', '1'), (a + 1, 'h', '0'), (a + C_TAIL / 2, 'b', '0'),
              (a + C_TAIL / 2 + 200, 'b', '1')));
         x := rise(a + C_TAIL / 2 + 200);
         upto(x + 5);
         expect_ref("press during the tail of a held-back press", e, x);
         expect("press during the tail of a held-back press", DCORE, e - 1, x + 5, '1');
         -- The earlier press reset the core, the input is '1' from the release on: the core stays down
         e := next_press;
         a := e + 300;
         run(((e, 'b', '0'), (a, 'b', '1'), (a + 1, 'h', '1'), (a + C_TAIL / 2, 'b', '0'),
              (a + C_TAIL / 2 + 200, 'b', '1')));
         x := rise(a + C_TAIL / 2 + 200);
         upto(x + 5);
         hold_dir <= '0';
         expect_ref("press during the tail of a reset", e, x);
         expect("press during the tail of a reset", DCORE, e, x - 1, '0');
         expect("press during the tail of a reset", DCORE, x, x + 5, '1');
         -- The boundary: the tail of a held-back press ends at edge a + C_TAIL (reset_pressed falls), the
         -- rails would rise at a + C_TAIL + 1. A press first seen at that very edge still continues.
         e := next_press;
         a := e + 300;
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (a, 'b', '1'), (a + 1, 'h', '0'), (a + C_TAIL + 1, 'b', '0'),
              (a + C_TAIL + 200, 'b', '1')));
         x := rise(a + C_TAIL + 200);
         upto(x + 5);
         expect_ref("press at the last edge of the tail", e, x);
         expect("press at the last edge of the tail", DCORE, e - 1, x + 5, '1');
         -- One edge later ref is idle for one edge, the input '0' is sampled, and the press is new
         e := next_press;
         a := e + 300;
         run(((e - 10, 'h', '1'), (e, 'b', '0'), (a, 'b', '1'), (a + 1, 'h', '0'), (a + C_TAIL + 2, 'b', '0'),
              (a + C_TAIL + 200, 'b', '1')));
         x := rise(a + C_TAIL + 200);
         upto(x + 5);
         expect("press one edge after the tail (bench timing)", RCORE, a + C_TAIL + 1, a + C_TAIL + 1, '1');
         expect("press one edge after the tail", DCORE, e - 1, a + C_TAIL + 1, '1');
         expect("press one edge after the tail", DCORE, a + C_TAIL + 2, x - 1, '0');
         expect("press one edge after the tail", DCORE, x, x + 5, '1');
      end if;

      cycles(10);
      done <= true;
      wait;
   end process p_stim;

   p_end : process
   begin
      wait until done;
      wait until falling_edge(clk);
      report "" & integer'image(cyc) & " edges; presses that began with the input '0': " &
             integer'image(cov_dec0) & ", with the input not '0': " & integer'image(cov_dec1) &
             "; held back and reaching the trigger: " & integer'image(cov_held_trig) &
             "; input changes during held-back presses: " & integer'image(cov_held_change) &
             "; input rising during presses that reset: " & integer'image(cov_reset_rise);
      if (G_PART = "rules" or G_PART = "poweron") and cyc > C_EDGES then
         tr.error("trace too short");
      end if;
      if G_PART = "random" and (cov_dec0 < 10 or cov_dec1 < 10 or cov_held_trig < 2 or
                                cov_held_change < 5 or cov_reset_rise < 5) then
         tr.error("coverage of the random part too low");
      end if;
      if tr.errors = 0 then
         report "reset_manager_test: done";
      else
         report "reset_manager_test: failed (" & integer'image(tr.errors) & " errors)";
      end if;
      running <= false;
      wait;
   end process p_end;

   -- the input in the part "random": long phases at '0' or '1' and phases of slow or fast changes
   p_hold_random : process
      variable s1, s2 : positive := G_SEED + 1000;
      variable r      : real;
      variable mode   : natural;
      variable len    : natural;
   begin
      if G_PART /= "random" then
         wait;
      end if;
      wait until cyc > 4 * C_DEB + C_TAIL;
      while not done loop
         uniform(s1, s2, r);
         mode := natural(floor(r * 4.0));
         uniform(s1, s2, r);
         len := 1 + natural(floor(r * real(2 * C_TRIG)));
         for i in 1 to len loop
            wait until falling_edge(clk);
            exit when done;
            uniform(s1, s2, r);
            case mode is
               when 0      => hold_rnd <= '0';
               when 1      => hold_rnd <= '1';
               when 2      => if r < 0.002 then hold_rnd <= not hold_rnd; end if;
               when others => if r < 0.2 then hold_rnd <= not hold_rnd; end if;
            end case;
         end loop;
      end loop;
      wait;
   end process p_hold_random;

end architecture sim;
