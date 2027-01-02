# The date and time reach the core as one word

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

The 65 bits of `main_rtc_i` come from the clock of QNICE. Each bit crossed to the clock of the core on its own, so some bits can arrive one clock later than the others. The cores from MiSTer load the whole vector in the clock in which bit 64 flips. A bit that arrives later is then loaded with its old value, and the machine has a wrong date or time: with two late bits, 2026-12 becomes 2006-02.

The Amiga core loads a new time after a minute. The C64 core keeps the wrong one until the next long press of the reset button. How often it happens depends on the routing of a build.

## Who needs it

Every core that uses `main_rtc_i`: the C64 core for the clock of GEOS and the Amiga core. The Game Boy core does not use it.

## Does your core have it?

```
grep -c "i_qnice2main_rtc" M2M/vhdl/framework.vhd
```

0 means that the fix is missing.

## Files

- `M2M/vhdl/framework.vhd`: the new instance `i_qnice2main_rtc`; `qnice_rtc` leaves `i_qnice2main`
- `CORE/signoff_gates.tcl`: the gate for the new crossing
- `CORE/vhdl/mega65.vhd` (only a comment at the port `main_rtc_i`)
- `M2M/vhdl/tests/rtc_crossing/` and `CORE/tests/build_scripts/test_build_tcl.py` (the tests)

## How to take it over

1. In `framework.vhd` remove `qnice_rtc` and `main_rtc_o` from the instance `i_qnice2main` and make its `WIDTH` smaller by 65. If other signals have higher numbers in this instance than `qnice_rtc` has, move them down by 65, in `src_in` and in `dest_out`.
2. Add the instance `i_qnice2main_rtc` of `cdc_stable`, with `G_REGISTER_SRC => true` and `G_DATA_SIZE => 65`. The file `M2M/vhdl/cdc_stable.vhd` is in your Vivado projects already, because the sound uses it. The format of the vector and the ports do not change.
3. Look into `M2M/common.xdc`: the two `set_max_delay` lines under "Generic CDC" limit the delay of every `cdc_stable`. They are the same as in V2.0.1.
4. Look into `CORE/CORE.xdc`. A `set_false_path` or `set_clock_groups` between the clock of QNICE and the clock of the core wins over this limit. The C64 core has such a line. Then add this one, with a number that is smaller than one period of the clock of your core:

```
set_bus_skew -from [get_cells {i_framework/i_qnice2main_rtc/input_reg_gen.src_data_reg[*]}] -to [get_cells {i_framework/i_qnice2main_rtc/cdc_stable_gen.dst_data_d_reg[*]}] 10.000
```

5. If your core has the sign-off gates (`tool-signoff-gates.md`), copy the block "The date and time for the core" into `signoff_gates` in `CORE/signoff_gates.tcl`, and from `test_build_tcl.py` the function `crossings`, its use in `design`, and `case_gate_date_and_time`.
6. Copy the comment at the port `main_rtc_i` in `CORE/vhdl/mega65.vhd`. If your core waits some clocks after a flip of bit 64 before it takes the other bits, it can keep doing that.

## Test

- `python3 M2M/vhdl/tests/rtc_crossing/run.py` (GHDL, less than a minute). It runs the real `framework.vhd`, gives each bit its own delay on the way to the clock of the core, and checks that the core sees only complete times, with four clocks from 28 to 100 MHz. It fails with the old file. It uses the reader of the sources in `M2M/vhdl/tests/board_tops/check.py` and the stubs in `M2M/vhdl/tests/stubs/`, so take these folders and `M2M/tools/cut_entity.py` and `M2M/tools/vhdl_reader.py` along.
- `python3 CORE/tests/build_scripts/test_build_tcl.py` (a few seconds) checks the gate without Vivado, for a core that has the sign-off gates.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-signoff-gates.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `tool-synth-warning-filter.md`, `fix-ascal-lutram-cdc.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the case of this card, `gate_date_and_time`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. This case also fails when another gate in your `CORE/signoff_gates.tcl` finds nothing, see step 3 of `tool-signoff-gates.md`.

## Origin

Found by reading the code during the work on V2.1.0. Nobody has reported it from a MEGA65. The C64 core has crossed the paddle values in this way since its issue #193.
