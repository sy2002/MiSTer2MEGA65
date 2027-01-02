# The core can use the internal floppy drive

- Kind: feature
- Area: boards
- Size: M

## What you get

The pins of the MEGA65's internal 3.5" drive reach `MEGA65_Core`: five inputs (`f_rdata_i`, `f_index_i`, `f_track0_i`, `f_writeprotect_i`, `f_diskchanged_i`) and eight outputs (`f_motora_o`, `f_selecta_o`, `f_side1_o`, `f_stepdir_o`, `f_step_o`, `f_density_o`, `f_wdata_o`, `f_wgate_o`). These are plain wires on all boards. The disk controller is the job of the core.

## Who needs it

Cores of computers that used 3.5" double density disks. The C64 core uses the drive as a 1581, the Amiga core as an Amiga drive.

## Does your core have it?

Run this in the root of your core:

```
grep -c "f_wgate_o *=> f_wgate_o" M2M/vhdl/top_mega65-r*.vhd
```

A 0 means that this board does not pass the pins on.

## Files

- `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`
- `CORE/vhdl/mega65.vhd`: 13 ports, and the block that keeps the drive off

## How to take it over

1. Add the 13 ports to the entity in your `mega65.vhd`, and right away the eight lines that set the outputs to `'1'`. All signals are low active. Synthesis may tie an output without a driver to `'0'`. Then the drive is selected with motor and write gate on, and it can erase the disk inside of it. So these lines leave your core only together with the arrival of a controller that drives every output, in reset as well.
2. In each of the four tops remove the eight lines that set the pins of drive A to `'1'`, keep `f_motorb_o` and `f_selectb_o`, and add the 13 lines to the port map of `CORE`.
3. Run the check of the board tops, see "Test". Do not leave it out: an output that you forget can erase a disk.

The constraint files have the pins already.

For your controller:

- The inputs are asynchronous. Take them through a synchronizer.
- Register `f_wgate_o` and `f_wdata_o`, so that a glitch cannot write. Open the write gate only for a disk that is not write protected.
- For double density disks `f_density_o` stays `'1'`.
- Two finished controllers to learn from: `CORE/vhdl/physical_1581/` in C64MEGA65 and `CORE/vhdl/physical_fdd/` in AExp.

## Test

`python3 M2M/vhdl/tests/board_tops/check.py` finds a forgotten pin and an output without a driver. It needs GHDL and Python 3. The check comes with the card `tool-board-top-lint.md`: take that card first.

## Origin

C64MEGA65 (`00f5bb8c`, `5d5b1d06`, issues #90 and #244 of that core) and AExp (`f0b251d`, `cb1823d`), by sy2002. The wiring is the same in both cores, and both read and write real disks with it.
