# The two buffers of the HDMI scaler get timing constraints

- Kind: fix
- Area: video, build
- Size: S

## What goes wrong without it

A build misses its timing by several nanoseconds, or it needs four block RAMs more than before, without a change that explains it.

The scaler `ascal.vhd` has two small buffers, `i_dpram` and `o_dpram`, that are written in one clock domain and read in another one. The false paths in `M2M/common.xdc` do not cover them if Vivado builds them from LUTRAM. Then Vivado tries to reach about 40 ps between two unrelated clocks, which is impossible, and spoils other paths on the way. In other builds Vivado puts the buffers into four block RAMs instead.

The fix has two halves: an attribute keeps the buffers in LUTRAM, and two lines `set_max_delay -datapath_only` give their paths one clock period of the reading side.

## Who needs it

Every core. It matters most in a core that is short of block RAM or close to its timing limit.

## Does your core have it?

```
grep -n "ram_style OF [io]_dpram" M2M/vhdl/av_pipeline/ascal.vhd
grep -rn "i_ascal/[io]_dpram_reg" M2M/common.xdc CORE/CORE.xdc
```

Two lines from each command: your core has both halves.

## Files

- `M2M/vhdl/av_pipeline/ascal.vhd`
- `M2M/common.xdc`
- `CORE/signoff_gates.tcl` with its test in `CORE/tests/build_scripts/`

## How to take it over

1. Copy the declaration `ATTRIBUTE ram_style : string;` and the two attributes for `i_dpram` and `o_dpram` into `ascal.vhd`.
2. Copy the two constraints from the section ASCAL of `M2M/common.xdc`. If your core already has them in `CORE/CORE.xdc`, as AExp and gbc4mega65 do, move them: they belong into one file only.
3. Never take only one half. In a block RAM the start points of the constraints do not exist.
4. The limits belong to the clocks: 10.000 ns to the HyperRAM clock of 100 MHz, 13.400 ns to the HDMI clock of 74.25 MHz. If you change one of these clocks, change its limit. The frame buffer in the SDRAM (`feature-sdram-framebuffer.md`) needs no other limit, because the SDRAM controller runs with the clock of the HyperRAM.
5. If your core has the sign-off gates (see `tool-signoff-gates.md`), copy the two loops with `scaler` from `CORE/signoff_gates.tcl`. A build then fails when a constraint matches nothing.

## Test

Whether Vivado obeys the attributes and the constraints shows only in a build. A constraint that matches nothing gives a warning in the log, and the build goes on. The sign-off gates of `CORE/build_all.sh` look up both ends of both constraints and end with `SIGNOFF-FAILED` if one is missing. `CORE/tests/build_scripts/test_build_tcl.py` (`tclsh`, a few seconds, no Vivado) compares these gates with `M2M/common.xdc` and with the attributes in `ascal.vhd`.

`test_build_tcl.py` looks at all build scripts, projects and constraint files together. It ends with `RESULT: PASS` only in a core that also has `tool-build-one-command.md`, `tool-signoff-gates.md`, `tool-timing-reroll.md`, `tool-xpr-strategy.md`, `tool-synth-assertions.md`, `tool-synth-warning-filter.md`, `fix-hyperram-rx-timing.md`, `fix-paddle-sync.md`, `fix-rtc-cdc.md`, `feature-avm-decrease-rewrite.md` and `feature-sdram-framebuffer.md`. Without one of them it says FAIL, although this change is right. Then look at the case of this card, `gates_match_constraints`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake. This case also needs the other fixes that step 3 of `tool-signoff-gates.md` names.

Without the gates, open the synthesized design and enter in the Tcl console:

```
llength [get_pins  -hierarchical -regexp {.*/i_ascal/i_dpram_reg.*/CLK}]
llength [get_cells -hierarchical -regexp {.*/i_ascal/avl_dr_reg\[[0-9]+\]}]
llength [get_pins  -hierarchical -regexp {.*/i_ascal/o_dpram_reg.*/CLK}]
llength [get_cells -hierarchical -regexp {.*/i_ascal/o_dr_reg\[[0-9]+\]}]
```

All four numbers have to be greater than 0; the second and the fourth are 128, one register for each bit of the buffer.

In both cases look once at one path of each buffer in the implemented design:

```
report_timing -from [get_pins -hierarchical -regexp {.*/i_ascal/i_dpram_reg.*/CLK}]
report_timing -from [get_pins -hierarchical -regexp {.*/i_ascal/o_dpram_reg.*/CLK}]
```

The line "Requirement" has to show 10.000 ns and 13.400 ns with the remark "MaxDelay Path" and "-datapath_only".

## Origin

AExp (Amiga 500), commits `fcf0a90` and `01c168e`, and the same in gbc4mega65 (Game Boy Color), commit `5d167fc`. Both cores run on hardware with it.
