----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the reset of video_out_clock.vhd, the programmable clock generator of HDMI
--
-- It runs with the models of the Xilinx cells in unisim_models.vhd and the real cdc_stable.vhd.
--
-- Part 1, the long press: power-up (rsti high for 100 us; on hardware about 70 ms), 400 us in the
-- 74.25 MHz mode, a long press (rsti high for 200 us), the release, 300 us to settle. reset_na is
-- the reset of the scaler: low while rsti is high, high again 60 ns after the release, as the
-- reset of the HyperRAM in clk_m2m.vhd.
--
-- Part 2, the sweep: a pulse of 30 ns starts a reprogramming. A second pulse of 30 ns, 5 us or
-- 60 us follows 0 to 100 us later, so that it hits every state of the machine. Each case presses at
-- another phase of the pixel clock and of clki.
--
-- Part 3: a change to the 25.2 MHz mode, and the sweep again. A slow pixel clock takes longer to
-- leave the multiplexer, so this is the hard case for the wait before the reset of the MMCM.
--
-- Checks:
--    1. While the MMCM is not locked and the scaler is out of its reset, no edge of the MMCM
--       reaches the pixel clock.
--    2. The pixel clock never pauses for more than 100 ns. (The backup clock has a period of 20 ns
--       and a switch of the multiplexer costs two edges.)
--    3. rsto, the reset of the HDMI encoder, is high in the middle of the press.
--    4. After every reset the MMCM locks within 1 ms, the multiplexer passes its clock, rsto is
--       low, and the period is the one of the model.
--    5. The registers of the MMCM are written only while it is in reset.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
library unisim; use unisim.mmcm_model.all;

entity tb_video_out_clock_reset is
end entity;

architecture sim of tb_video_out_clock_reset is
  signal clki : std_logic := '0';
  signal rsti : std_logic := '1';
  signal sel  : std_logic_vector(3 downto 0) := "0010";  -- 74.25 MHz, 720p
  signal rsto, clko, clko_x5 : std_logic;
  signal reset_na : std_logic := '0';
  signal mon_clear : std_logic := '0';  -- toggles: the monitors start over
  signal hazard : natural := 0;         -- check 1 counter since the last mon_clear
  signal max_gap : time := 0 ns;        -- check 2 since the last mon_clear
begin
  clki <= not clki after 5 ns;

  dut : entity work.video_out_clock generic map (fref => 100.0)
    port map (rsti => rsti, clki => clki, sel => sel, rsto => rsto, clko => clko, clko_x5 => clko_x5);

  -- the scaler's reset: asynchronous assertion, release 60 ns after rsti
  reset_model : process (rsti) begin
    if rsti = '1' then reset_na <= '0'; else reset_na <= '1' after 60 ns; end if;
  end process;

  -- check 1: edges from the MMCM clock (the multiplexer's real selection, not
  -- its select input) while LOCKED is low and the scaler is out of reset
  hazard_mon : process (clko, mon_clear)
    alias mux_sel_q  is <<signal .tb_video_out_clock_reset.dut.U_BUFG_1.sel_q : std_logic>>;
    alias mux_en     is <<signal .tb_video_out_clock_reset.dut.U_BUFG_1.en    : std_logic>>;
    alias dut_locked is <<signal .tb_video_out_clock_reset.dut.locked         : std_logic>>;
  begin
    if mon_clear'event then
      hazard <= 0;
    elsif rising_edge(clko) and reset_na = '1' and mux_sel_q = '1' and mux_en = '1' and dut_locked = '0' then
      hazard <= hazard + 1;
    end if;
  end process;

  -- check 2: the longest pause between rising edges of clko
  gap_mon : process
    variable last : time := 0 ns;
  begin
    wait on clko, mon_clear for 1 ms;
    if mon_clear'event then
      max_gap <= 0 ns; last := now;
    else
      if now - last > max_gap then max_gap <= now - last; end if;
      if clko'event and clko = '1' then last := now; end if;
    end if;
  end process;

  main : process
    alias mux_sel_q  is <<signal .tb_video_out_clock_reset.dut.U_BUFG_1.sel_q : std_logic>>;
    alias mux_en     is <<signal .tb_video_out_clock_reset.dut.U_BUFG_1.en    : std_logic>>;
    alias dut_locked is <<signal .tb_video_out_clock_reset.dut.locked         : std_logic>>;
    alias bad_writes is <<signal .tb_video_out_clock_reset.dut.MMCM.bad_writes : natural>>;
    variable ok : boolean := true;
    variable t0, p : time;
    variable rsto_mid : std_logic;
    type time_vector is array (natural range <>) of time;
    constant OFFSETS : time_vector := (0 ns, 20 ns, 40 ns, 100 ns, 500 ns, 1 us, 2 us, 2500 ns, 3 us,
                                       20 us, 50 us, 52 us, 60 us, 100 us);
    constant LENGTHS : time_vector := (30 ns, 5 us, 60 us);
    procedure check(cond : boolean; msg : string) is
    begin
      if not cond then report "FAIL  " & msg severity error; ok := false; end if;
    end procedure;
    -- settle after a reset: lock within 1 ms, then 100 us; check the final state
    procedure settle_and_check(tag : string) is
    begin
      wait until dut_locked = '1' for 1 ms;
      check(dut_locked = '1', tag & ": the MMCM does not lock within 1 ms");
      wait for 100 us;
      check(hazard = 0, tag & ": an edge of the unlocked MMCM reaches the scaler");
      check(max_gap <= 100 ns, tag & ": clko pauses for more than 100 ns (" & time'image(max_gap) & ")");
      check(mux_sel_q = '1' and mux_en = '1', tag & ": the multiplexer is not on the MMCM clock");
      check(rsto = '0', tag & ": rsto does not go low");
      wait until rising_edge(clko); p := now; wait until rising_edge(clko); p := now - p;
      check(abs(p - pixel_period) <= 2 ps, tag & ": the period of clko is wrong (" & time'image(p) & ")");
      check(bad_writes = 0, tag & ": a write to the MMCM while its RST is low");
    end procedure;
    procedure sweep(mode : string; phase_step : time) is
      variable gap : time := 0 ns;
    begin
      for i in OFFSETS'range loop
        for j in LENGTHS'range loop
          mon_clear <= not mon_clear; wait for 1 ns;
          wait for ((i * LENGTHS'length + j) mod 14) * phase_step;
          rsti <= '1'; wait for 30 ns; rsti <= '0';        -- start a reprogramming
          wait for OFFSETS(i);
          rsti <= '1'; wait for LENGTHS(j); rsti <= '0';   -- the reset under test
          settle_and_check(mode & " sweep offset " & time'image(OFFSETS(i)) & " length " & time'image(LENGTHS(j)));
          if max_gap > gap then gap := max_gap; end if;
        end loop;
      end loop;
      report "sweep: " & integer'image(OFFSETS'length * LENGTHS'length) & " cases at " & mode
           & ", longest clko pause " & time'image(gap);
    end procedure;
  begin
    -- part 1: power-up
    rsti <= '1'; wait for 100 us; rsti <= '0';
    wait for 400 us;
    check(hazard = 0, "power-up: an edge of the unlocked MMCM reaches the scaler");
    -- the long press
    mon_clear <= not mon_clear; wait for 1 ns;
    rsti <= '1';
    wait for 100 us; rsto_mid := rsto;
    wait for 100 us;
    rsti <= '0'; t0 := now;
    wait until dut_locked = '1' for 1 ms;
    report "long press: unlocked edges so far " & integer'image(hazard)
         & ", longest clko pause " & time'image(max_gap)
         & ", rsto mid-press " & std_logic'image(rsto_mid)
         & ", LOCKED " & time'image(now - t0) & " after the release";
    wait for 200 us;
    check(max_gap <= 100 ns, "long press: clko pauses for more than 100 ns (" & time'image(max_gap) & ")");
    check(rsto_mid = '1', "long press: rsto is not high during the press");
    settle_and_check("long press");

    -- part 2: the sweep
    sweep("74.25 MHz", 1 ns);

    -- part 3: the slowest mode
    mon_clear <= not mon_clear; wait for 1 ns;
    pixel_period <= 39682 ps; sel <= "0000";
    wait until dut_locked = '0' for 1 us;
    settle_and_check("change to 25.2 MHz");
    sweep("25.2 MHz", 3 ns);

    if ok then report "TB PASSED"; else report "TB FAILED"; end if;
    std.env.finish;
  end process;
end architecture;
