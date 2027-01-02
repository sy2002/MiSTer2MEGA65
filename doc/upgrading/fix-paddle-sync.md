# Paddle and mouse values reach the core without errors

- Kind: fix
- Area: inputs
- Size: S

## What goes wrong without it

The four paddle values are measured in the clock domain of QNICE and used in the clock domain of the core. Each bit crossed on its own, so the core could see some new and some old bits of one value. A 1351 mouse then jumps by up to 32 steps.

The four signals from the paddle circuit of the board also went directly to the counters of the measurement. They change at any time, so a counter could take a wrong step.

## Who needs it

Every core that uses `main_pot1_x_i`, `main_pot1_y_i`, `main_pot2_x_i` or `main_pot2_y_i`: paddles, a 1351 mouse, or fire buttons on the paddle pins.

## Does your core have it?

Run this in the root of your core:

```
grep -c "i_qnice2main_paddles" M2M/vhdl/framework.vhd
grep -c "pot_pins_dd" M2M/vhdl/controllers/M65/mouse_input.vhdl
```

A 0 means that this half of the fix is missing.

## Files

- `M2M/vhdl/framework.vhd`: the new instance `i_qnice2main_paddles`; the paddles leave `i_qnice2main`
- `M2M/vhdl/controllers/M65/mouse_input.vhdl`: the synchronizer `pot_pins_d`, `pot_pins_dd`
- `M2M/vhdl/tests/input_path/`, `M2M/vhdl/tests/cdc_stable/`, `M2M/vhdl/tests/paddles/`

## How to take it over

1. Copy the synchronizer into `mouse_input.vhdl` and use `pot_pins_dd` in the four conditions of the counters.
2. In `framework.vhd` remove the four paddle values from `i_qnice2main`. The clock (`qnice_rtc`, `main_rtc_o`) moves down by 32 bits, unless your core has the fix of `fix-rtc-cdc.md`, which takes it out of this instance. `WIDTH` becomes smaller by 32. If your core has a wider menu, its numbers are different ones. Then add `i_qnice2main_paddles`.
3. Look into `CORE/CORE.xdc`. `M2M/common.xdc` limits the delay of the new crossing, but a `set_false_path` or `set_clock_groups` between the clocks of QNICE and the core wins over this limit. The C64 core has such a line and therefore adds this one:

```
set_bus_skew -from [get_cells {i_framework/i_qnice2main_paddles/input_reg_gen.src_data_reg[*]}] -to [get_cells {i_framework/i_qnice2main_paddles/cdc_stable_gen.dst_data_d_reg[*]}] 10.000
```

If you add this line, also add a gate to `CORE/signoff_gates.tcl` that expects 32 cells for each of the two `get_cells` (see `tool-signoff-gates.md`; the C64 core has it). Otherwise nobody notices when a name no longer finds its cells.

## Test

All of them need GHDL:

- `python3 M2M/vhdl/tests/input_path/run.py` runs the real `framework.vhd` and changes the values all the time. It fails with the old file. It tests the whole input path at once, so leave it out if your core does not have all the changes that the section "Test" of `feature-amiga-mouse.md` names.
- `M2M/vhdl/tests/cdc_stable/run.sh` shows that `cdc_stable` never delivers a mix of two values.
- `M2M/vhdl/tests/paddles/run.sh` compares the measurement with that of M2M V2.0.1. The bench of the template connects two ports of `feature-atari-paddles.md`. In a core without that card take the bench as it is in commit `e3b2925f` of the template, which tests this card only. Run this in the root of your core:

```
git -C ../MiSTer2MEGA65 archive e3b2925f M2M/vhdl/tests/paddles | tar x
```

## Origin

C64MEGA65 (`60417f06`, `fc16d4cc`, issue #193 of that core) by sy2002.
