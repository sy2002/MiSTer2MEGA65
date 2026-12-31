# Sign-off gates: do the constraints still find their objects?

- Kind: tool
- Area: build
- Size: M

## What goes wrong without it

A timing constraint names a clock, a pin or a cell of the design. When somebody renames that object, the constraint finds nothing, and Vivado only writes a warning into a long log. The bitstream is built, it meets timing, and it fails on the hardware, maybe only now and then.

With the gates, `CORE/build_all.sh` looks up the important objects in the finished design. If one is missing, the board ends with `SIGNOFF-FAILED`, and a line names the problem:

```
RESULT R6 SIGNOFF-FAILED WNS=0.312 WHS=0.036
    GATE R6: clock hr_clk missing (common.xdc)
```

The gates also compare the period of `main_clk` with `CORE_CLK_SPEED` or with the number that you write down for it, and they read Vivado's bus skew report, because a violated bus skew constraint shows neither in WNS nor in WHS.

## Who needs it

Every core that uses `CORE/build_all.sh`. The more constraints `CORE/CORE.xdc` has, the more it helps.

## Does your core have it?

```
grep -n "signoff\|GATE" CORE/*.tcl
```

No output means no. AExp and gbc4mega65 have a short list inside `CORE/build_bitstream.tcl`, C64MEGA65 has its own `CORE/signoff_gates.tcl`.

If your core has `CORE/signoff_gates.tcl`, run this as well:

```
grep -c signoff_pulse_width CORE/signoff_gates.tcl
```

`0`: you have only the older part. It does not look at the pulse width, and a violated bus skew constraint ends the board without a re-roll. Take step 1 and the last two points of "How to take it over".

## Files

- `CORE/signoff_gates.tcl`
- `CORE/build_bitstream.tcl` and `CORE/build_all.sh`, which use it
- `CORE/tests/build_scripts/` (the test, with `design_names.py`, which reads the names of all instances, registers and ports and the sizes of the vectors from the VHDL files)
- `M2M/tools/cut_entity.py`, `M2M/tools/vhdl_reader.py` and `M2M/vhdl/tests/stubs/`, which `design_names.py` uses

## How to take it over

1. Copy `CORE/signoff_gates.tcl`, and take over the lines with `signoff` in `CORE/build_bitstream.tcl` and the line with `GATE` in `CORE/build_all.sh`. If your core has a `CORE/signoff_gates.tcl` of its own, as C64MEGA65 has, keep its gates and add four things to it from the file of the template: the line that sets `signoff_check_pulse_width`, and the procedures `signoff_pulse_width`, `signoff_pulse_width_parse` and `signoff_bus_skew_miss`. Do this in the same step as the build scripts, because `build_bitstream.tcl` and `reroll_bitstream.tcl` call them. With the older file the build of each board stops at its end with `invalid command name "signoff_pulse_width"`.
2. The clock of the core. The file has the numbers of the demo core, which has two clocks (see `feature-flicker-free.md`), so this step is necessary for every core:
   - **One clock:** write `""` into `signoff_main_clk_period`. The gate then takes the period from `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd`. And delete the gate of the pin `CORE/hr_core_speed_reg/Q`, because your core has no such register. If you forget one of the two, every build ends with `SIGNOFF-FAILED`.
   - **Two or more clocks,** for flicker-free or for PAL and NTSC: Vivado times the core at the fastest of them. Write the period of that one into `signoff_main_clk_period`: for C64MEGA65 this is 30.497, for AExp 35.165 and for gbc4mega65 29.644. In the gate write the name of the register that selects the clock in your core. If it is a vector, the name has an index: `CORE/hr_core_speed_reg[0]/Q` in AExp and gbc4mega65. C64MEGA65 has a second one with `[1]`.
3. Compare the other names of the list with your `M2M/common.xdc` and `M2M/MEGA65-R6.xdc`. C64MEGA65, for example, has two more clocks in `common.xdc`. Some parts of the list belong to other cards:
   - The block "SDRAM" belongs to `feature-sdram-framebuffer.md`. In a core without that change remove the block, or every build of R4, R5 and R6 ends with `SIGNOFF-FAILED`. It asks for the SDRAM controller on every board whose top has the port `sdram_clk_o`, and the tops of M2M V2.0.1 have this port, too, although nothing uses the SDRAM there.
   - The two loops with `scaler` belong to `fix-ascal-lutram-cdc.md`: take that fix as well. A core can also leave them out, but the case `gates_match_constraints` of the test below expects them.
   - The block about the date and time belongs to `fix-rtc-cdc.md`. Without that fix it finds nothing and reports nothing, but the cases `gate_date_and_time` and `names_match_sources` of the test below fail. Take the fix as well, or leave out the block and the first of these two cases.
   - The gate for the cell `i_framework/i_hyperram` works in every core that still has this instance. The test below knows the cell only from the placement block of `fix-hyperram-rx-timing.md`, so take that fix as well.
4. Add a gate for each constraint of your own in `CORE/CORE.xdc` whose loss would not show in the timing report: other clocks, `set_case_analysis`, `set_false_path`, `set_max_delay`, `set_bus_skew`. `CORE/signoff_gates.tcl` of C64MEGA65 has examples of each kind. If a gate counts the cells of a vector, the test takes the right number from the VHDL. It cannot do this for a vector in a Verilog module, or if the range needs a constant of a package: then write the number into `SIZES` in `test_build_tcl.py`.

A gate that names a wrong object fails every build. So build one board first.

Two results have a way of their own:

- **Bus skew:** the bits of a word that crosses between two clocks arrive too far apart. Another placement can repair this. So if nothing else is wrong, the board ends with `TIMING-FAILED` and `BUS-SKEW=<slack>`, and the re-roll of `tool-timing-reroll.md` takes care of it. Take the lines with `skew` in `build_bitstream.tcl`, `reroll_bitstream.tcl` and `build_all.sh` together.
- **Pulse width:** a clock is too fast for a part of the FPGA, for example for a block RAM. No other placement repairs it, so it is a gate (`signoff_pulse_width`). It reads the first table of `report_timing_summary`, and if it cannot read the table, the sentence `All user specified timing constraints are met.` below it. The re-roll asks this gate before its first attempt, too, with the lines behind `open_checkpoint $ckpt(routed)` in `reroll_bitstream.tcl`.

  This gate has never read a report of a real Vivado. If a board ends with `pulse width: cannot read the output of report_timing_summary`, open the timing summary of the board and look at the column `WPWS(ns)`. If the number is not negative, write 0 into `signoff_check_pulse_width` in `CORE/signoff_gates.tcl` and build again. From then on nobody checks the pulse width for you. Do not switch the gate off when it names a slack: then the clock is really too fast.

## Test

`CORE/tests/build_scripts/test_build_tcl.py` compares the gates with the constraint files of all four boards and with the clock in `CORE/vhdl/clk.vhd`. In a core with several clocks it follows the multiplexers in `clk.vhd`: `set_case_analysis` in `CORE.xdc` has to select the clock that is called `main_clk` there, this has to be the fastest one, and `CORE_CLK_SPEED` has to be the one that runs while all select signals are 0. If there are exactly two clocks, the second one is for flicker-free and may be at most 1 percent away from the first one. So the test finds it when you have changed the first clock and still have the second one of the demo core. If your core has two clocks for PAL and NTSC, write a larger number into `CLOCK_DISTANCE` in the test. The test can only follow a clock from the port `main_clk_o` through `BUFG`, `BUFGMUX_CTRL` and the clock generators that are connected directly. A signal assignment in between is a failure with a message, because otherwise nobody would check the value. Vivado does not warn about a wrong value of `set_case_analysis`, and no gate finds it. The test also removes one object after the other and expects one `GATE` line for it. It also looks for every name of a constraint and of a gate in the VHDL files of the Vivado projects, at its place in the hierarchy. So a renamed instance or register shows up in seconds and not after a build. A gate may ask with `get_ports` whether a board has a pin: this name has to be a port of at least one board top. The test needs `tclsh` and no Vivado. Run it after each change of a clock and after each renaming.

The test does not look into Verilog modules: a name behind one of them always counts as found, and a search with `-hierarchical` (or `-hier`) counts as found if a Verilog file has a word that fits. In a `-filter` the test looks only at the conditions about `NAME`. If a search has no name at all, for example `get_cells -hier -filter {REF_NAME == FDRE}`, or an option that the test does not know, the test fails. Look at such a search in Vivado, and then write it into `REVIEWED_SEARCHES` in `test_build_tcl.py`.

If `signoff_main_clk_period` is empty, the core has one clock, and the test compares the clock that `clk.vhd` makes with `CORE_CLK_SPEED` to the Hertz. The gate cannot be so strict, because Vivado rounds the period. But the core counts milliseconds and the time of day with this number.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `tool-synth-warning-filter.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the cases of this card, `gates_match_constraints` and `names_match_sources`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. They pass when your core has the fixes of step 3 and the list fits it.

## Origin

C64MEGA65 (`735841fd`, bus skew `669e75da`), with a new list of objects for the template.
