# The outputs of the unused serial port have a defined level

- Kind: fix
- Area: boards
- Size: S

## What goes wrong without it

The demo core of the template left the eight outputs of the CBM serial port without a driver. Synthesis may tie such an output to `'0'`, and `iec_reset_n_o` is low active: a disk drive at the port of the MEGA65 is then held in reset for as long as the core runs.

`check.py` of the board tops now reports every output of `MEGA65_Core` that has neither a driver nor a default value.

## Who needs it

Every core that started from the template and does not use the serial port. The Amiga and the Game Boy core have the lines already.

## Does your core have it?

Run this in the root of your core:

```
grep -n "iec_reset_n_o *<=" CORE/vhdl/*.vhd
```

No result means that nothing drives the reset line, unless your core connects `iec_reset_n_o` in a port map.

## Files

- `CORE/vhdl/mega65.vhd`, the block "The CBM-488/IEC serial port is not used"
- `M2M/vhdl/tests/board_tops/check.py`, function `check_core_outputs`: the script comes with `tool-board-top-lint.md`

## How to take it over

Copy the eight lines into the architecture of your `mega65.vhd`. If your core uses the port, it drives the outputs itself and you need nothing.

## Test

`python3 M2M/vhdl/tests/board_tops/check.py` needs GHDL and Python 3 and takes about 15 seconds. It is the tool of `tool-board-top-lint.md`: take that card first. Without it, look at the eight lines.

## Origin

The levels are those of the Amiga core (AExp, `b7407a6`) and of the Game Boy core (gbc4mega65), by sy2002.
