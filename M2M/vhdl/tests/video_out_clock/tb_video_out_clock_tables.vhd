----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: which table video_out_clock.vhd loads into the MMCM for the selector of the pixel clock
--
-- It runs with the models of the Xilinx cells in unisim_models.vhd and the real cdc_stable.vhd, and it
-- prints what test_tables.py checks:
--
--    REQ <code>      a new selector, or the last one that a step asks for
--    WR <aa> <dddd>  the state machine writes the register aa of the MMCM
--    END             the pixel clock runs again, and nothing happens for a while
--
-- 1. Every code from 0000 to 1111, and a few steps back.
-- 2. The selector changes a second time while the first table is loaded or the MMCM locks.
-- 3. The bits of the selector do not arrive at the same time. The selector comes from another clock
--    domain, and each bit has a path of its own. So a clock edge can see some new bits and some old
--    ones, for example 0011 on the way from 0001 to 0010. The change comes at every clock cycle after
--    a first change, so that it hits every state of the machine, and right at a clock edge.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
library std; use std.textio.all; use std.env.all;

entity tb_video_out_clock_tables is
end entity;

architecture sim of tb_video_out_clock_tables is
  signal clki : std_logic := '0';
  signal rsti : std_logic := '1';
  signal sel  : std_logic_vector(3 downto 0) := "0010";
  signal rsto, clko, clko_x5 : std_logic;
  signal waiting : boolean := false;     -- the step has asked for everything

  procedure log(s : string) is
    variable l : line;
  begin
    write(l, s);
    writeline(output, l);
  end procedure;

  function code(n : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(n, 4));
  end function;
begin
  clki <= not clki after 5 ns;

  dut : entity work.video_out_clock generic map (fref => 100.0)
    port map (rsti => rsti, clki => clki, sel => sel, rsto => rsto, clko => clko, clko_x5 => clko_x5);

  drp_mon : process (clki)
    alias den   is <<signal .tb_video_out_clock_tables.dut.cfg_den   : std_logic>>;
    alias dwe   is <<signal .tb_video_out_clock_tables.dut.cfg_dwe   : std_logic>>;
    alias daddr is <<signal .tb_video_out_clock_tables.dut.cfg_daddr : std_logic_vector(6 downto 0)>>;
    alias di    is <<signal .tb_video_out_clock_tables.dut.cfg_di    : std_logic_vector(15 downto 0)>>;
  begin
    if rising_edge(clki) and den = '1' and dwe = '1' then
      log("WR " & to_hstring('0' & daddr) & " " & to_hstring(di));
    end if;
  end process;

  main : process
    alias mux is <<signal .tb_video_out_clock_tables.dut.clk_mux : std_logic>>;

    -- wait until the pixel clock has been running for 200 ns without a new load
    procedure settle is
      variable since : time := now;
    begin
      loop
        wait until rising_edge(clki);
        if mux = '0' then since := now; end if;
        exit when now - since > 200 ns;
      end loop;
      log("END");
    end procedure;

    procedure request(n : natural) is
    begin
      wait until falling_edge(clki);
      sel <= code(n);
      log("REQ " & to_string(code(n)));
    end procedure;

    type naturals is array(natural range <>) of natural;
    constant FIRST  : naturals := (0, 6, 10, 13, 3, 8);
    constant SECOND : naturals := (5, 9, 12, 2, 8, 1);
    constant DELAY  : naturals := (1000, 1500, 800, 2000, 4500, 40000);        -- in ns
    constant SKEW_FROM : naturals := (1, 10, 6);
    constant SKEW_TO   : naturals := (2, 4, 1);
  begin
    wait for 1 us;
    log("REQ 0010");
    rsti <= '0';
    settle;

    for n in 0 to 15 loop
      request(n);
      settle;
    end loop;
    for i in FIRST'range loop
      request(FIRST(i));
      wait for DELAY(i) * 1 ns;
      request(SECOND(i));
      settle;
    end loop;

    for i in SKEW_FROM'range loop
      for cycles in 0 to 14 loop
        for order in 0 to 1 loop
          -- a first change starts the machine
          request(8);
          settle;
          wait until rising_edge(clki);
          sel <= code(SKEW_FROM(i)) after 3 ns;
          log("REQ " & to_string(code(SKEW_FROM(i))));
          for c in 1 to cycles + 1 loop
            wait until rising_edge(clki);
          end loop;
          -- the rising bits arrive before the clock edge and the falling ones after it, or the other way
          for b in 0 to 3 loop
            if (code(SKEW_TO(i))(b) = '1') = (order = 0) then
              sel(b) <= code(SKEW_TO(i))(b) after 8 ns;
            else
              sel(b) <= code(SKEW_TO(i))(b) after 12 ns;
            end if;
          end loop;
          log("REQ " & to_string(code(SKEW_TO(i))));
          wait for 20 ns;
          settle;
        end loop;
      end loop;
    end loop;
    log("DONE");
    finish;
  end process;
end architecture;
