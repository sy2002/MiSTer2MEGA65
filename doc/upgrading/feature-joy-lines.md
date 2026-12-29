# Joystick ports in both directions, with raw or filtered lines

- Kind: feature
- Area: inputs
- Size: M

## What you get

- A core can pull the five lines of a joystick port low and so talk to a device in the port: a SNES pad on an adapter, a MultiJoy, a keypad. This needs a board with drivers: R4, R5 or R6.
- The core never reads its own pull-down back. While the board pulls a line, and for 3 µs after the release, the core sees the value from before.
- "Flip joystick ports" moves inputs and outputs together. Before, the outputs stayed at their connector.
- `JOY_FILTER` in `globals.vhd` selects how the core sees the lines: `true` keeps the filter of 1 ms, `false` delivers the lines at once.

## Who needs it

Every core that pulls joystick lines low, and every core whose users connect a mouse to a joystick port: the filter swallows the fast changes of a mouse. A core that only reads joysticks loses nothing without this change.

## Does your core have it?

Run this in the root of your core:

```
grep -n "sock_pull_1_n_o" M2M/vhdl/debouncer.vhd
```

No result means that you do not have it.

## Files

- `M2M/vhdl/debouncer.vhd`
- `M2M/vhdl/framework.vhd`: the instance `i_joy_debouncer`; the direct connections from the core to the pins are gone
- `CORE/vhdl/globals.vhd`: `JOY_FILTER`
- `M2M/vhdl/tests/joyports/`, `M2M/vhdl/tests/input_path/`

## How to take it over

1. Copy `debouncer.vhd`. If your core changed the file (the Amiga core removed the filters), the new file with `JOY_FILTER := false` replaces your change.

   The file also contains the Amiga mice. Either take over `feature-amiga-mouse.md` in the same step, or copy `M2M/vhdl/amiga_mouse.vhd` as well, add it to all four `CORE/CORE-R*.xpr`, and switch the mice off in step 2.
2. Change the instance in `framework.vhd`, and delete the ten lines below it that connect the core to the pins. Without the Amiga mice, connect `amiga_i` and `amiga_rclick_i` to `"00"`, `mega_key_n_i` to `'1'`, the inputs `pot1_x_i`, `pot1_y_i`, `pot2_x_i` and `pot2_y_i` to `x"FF"` and the outputs `pot1_x_o`, `pot1_y_o`, `pot2_x_o` and `pot2_y_o` to `open`. The paddles then keep the way that they have in your `framework.vhd`.
3. Add `JOY_FILTER` to your `globals.vhd`. `true` is what the template always did, with two clock cycles more delay.
4. If your core pulls lines: hold the ten outputs at `'1'` until your machine is out of its reset. A core that comes up with a `'0'` there pulls lines low that a device may drive high. The C64 core has an example, the process `joy_out_guard_proc` in its `keyboard.vhd`. If your core pulls no lines, drive all ten outputs with the constant `'1'`. Never connect the inputs to them: then a line that was pressed once stays low.

The guard time comes from `CORE_CLK_SPEED`: 3 µs and two clock cycles. A program that reads a line sooner after it has released it sees the old value.

## Test

- `M2M/vhdl/tests/joyports/run.sh` checks `debouncer.vhd` in every clock cycle against a model, and the filter against `debouncer.vhd` of V2.0.1. `run.sh long` does more of it.
- `python3 M2M/vhdl/tests/input_path/run.py` checks every line on its way through `framework.vhd`, with both settings of the filter. It tests the whole input path at once, so leave it out if your core does not have all the changes that the section "Test" of `feature-amiga-mouse.md` names.

Both need GHDL.

## Origin

C64MEGA65 (`39f58f69`, issue #98 of that core) by sy2002, where testers used it with a SNES pad on an R6. The raw lines are also in the Amiga core (AExp, `a0d92b7`, issue #4 of that core). The setting for the filter and the computed guard time are new.
