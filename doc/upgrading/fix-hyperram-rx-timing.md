# The receive path of the HyperRAM stays close to its pins

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

The HyperRAM sends its data together with a clock of its own. The FPGA catches the data at the pins and hands it over to its own clock through a small buffer, a FIFO. `M2M/common.xdc` allows 2 ns for the way into this FIFO and out of it.

If nothing tells Vivado where to put the HyperRAM controller, the FIFO can end up too far away from the pins. Then the build misses the 2 ns. In a test with the Game Boy core on R3 it was 0.18 ns. This comes and goes with changes that have nothing to do with the HyperRAM. A bitstream that misses this limit can read wrong data, and the HyperRAM holds the picture for HDMI and in many cores also the disk images.

The fix is a placement area, which Vivado calls a pblock. It keeps the whole HyperRAM controller next to its pins.

## Who needs it

Every core that is based on M2M V2.0.0 or V2.0.1. These two versions do not have the area.

Issue #66 describes a core that locks up on some R3 boards as soon as it keeps disk images in the HyperRAM. The missing area is a possible reason. This is a guess: nobody has tested it.

## Does your core have it?

Run this in the root of your core:

```
grep -c "add_cells_to_pblock.*i_framework/i_hyperram" M2M/MEGA65-R[3-6].xdc
```

It prints a number for each board. A 1 means that the board has the area, a 0 that it does not. The name of the area does not matter. C64MEGA65, AExp and gbc4mega65 have it for all four boards.

## Files

`M2M/MEGA65-R3.xdc`, `M2M/MEGA65-R4.xdc`, `M2M/MEGA65-R5.xdc` and `M2M/MEGA65-R6.xdc`, in the section "PLACEMENT CONSTRAINTS"

## How to take it over

Add these lines to all four files. They are the same for each board:

```
# Place HyperRAM close to I/O pins
create_pblock pblock_i_hyperram
add_cells_to_pblock pblock_i_hyperram [get_cells [list i_framework/i_hyperram]]
resize_pblock pblock_i_hyperram -add {SLICE_X0Y200:SLICE_X7Y224}
```

If your core started from V2.0.0, take the card `fix-hyperram-jail-bars.md` first. It repairs the FIFO itself and adds the limit for the way out of it.

Do not raise the limit of 2 ns in `common.xdc` instead. It is that short on purpose.

If your core has renamed the instance `i_hyperram` in `framework.vhd`, change the name here as well. Otherwise the area stays empty, and you only find a warning in the log. The gates of `tool-signoff-gates.md` report a missing instance.

## Test

No simulation can show this. Build the bitstream and look at the paths from the clock `hr_rwds` to the clock `hr_clk` in the timing report. In the Game Boy core on R3, the slack of these paths, which is the time that is left, went from -0.180 ns to +0.430 ns. Before, the data came too late at six registers.

## Origin

MiSTer2MEGA65, commit `a005873` (2026-07-20) by sy2002. M2M V1.0.0 already had the area, written by MJoergen.
