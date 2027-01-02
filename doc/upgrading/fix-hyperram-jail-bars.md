# HDMI shows vertical bars because the HyperRAM hangs

- Kind: fix
- Area: memory
- Size: M

## What goes wrong without it

The picture on HDMI turns into a pattern of vertical bars. Users call them "jail bars" or "barcodes". The VGA picture stays right. It happens on some boards and not on others, most often on R6, but it was also seen on R3.

The bars come from the HyperRAM, which holds the picture for HDMI. If one word of a read gets lost, the HyperRAM controller waits for it forever, and HDMI gets no new picture. In M2M V2.0.0 the controller can lose a word in two places:

- The data comes with the clock of the HyperRAM and passes a small buffer, `hyperram_fifo.vhd`, to get to the clock of the FPGA. This buffer has only two words, and there is no time limit for the way through it. So the result depends on where Vivado has put the parts.
- When this buffer is empty for one clock in the middle of a read, `hyperram_rx.vhd` throws the next word away.

In the repaired controller the buffer has four words, `M2M/common.xdc` gives its paths a limit of 2 ns, and a pause of one clock does no harm.

The same files repair a second defect, which can be seen in the code. The byte mask says which of the two bytes of a word are written. In a long write burst, a word could get the mask of the word before it. This only matters if the words of one burst have different masks.

## Who needs it

Every core that is based on M2M V2.0.0. Cores that started from V2.0.1 have it.

## Does your core have it?

Run these four commands in the root of your core:

```
grep -c dst_gray_wr_meta M2M/vhdl/controllers/hyperram/hyperram_fifo.vhd
grep -c ctrl_dq_ie_d2 M2M/vhdl/controllers/hyperram/hyperram_rx.vhd
grep -c "set_max_delay.*hr_rwds.*hr_clk" M2M/common.xdc
grep -c "not avm_byteenable_i when state = WRITE_BURST_ST" M2M/vhdl/controllers/hyperram/hyperram_ctrl.vhd
```

The first number shows the new buffer, the second one the repair of the lost word, the third one the time limit, the fourth one the right byte mask. None of them may be 0. The buffer and its limit belong together: the one without the other is not safe.

A core that started from V2.0.0 and never took V2.0.1 has 0 in all four places.

If `hyperram_fifo.vhd` does not exist, your core has the controller of an older M2M, and this card is not about it.

## Files

- `M2M/vhdl/controllers/hyperram/`: `hyperram_config.vhd`, `hyperram_ctrl.vhd`, `hyperram_errata.vhd`, `hyperram_fifo.vhd` and `hyperram_rx.vhd`
- `M2M/common.xdc`

## How to take it over

1. Copy the five files. They have the same names and the same ports as before, so nothing else has to change, and the Vivado projects stay as they are. Take `hyperram_rx.vhd` as it is, also if your core has tried other settings in it against the bars. Two of them are different from V2.0.0 on purpose: `IDELAY_VALUE`, the number of steps by which the FPGA delays the clock of the HyperRAM, is 20 instead of 12, and the clock buffer `BUFR` behind this delay is gone.
2. Add this line to `M2M/common.xdc`, below the other constraints of the HyperRAM:

```
set_max_delay 2 -datapath_only -from [get_clocks hr_rwds] -to [get_clocks hr_clk]
```

3. Take the card `fix-hyperram-rx-timing.md` as well. It keeps the controller next to its pins. Without it, a build can miss the limit of 2 ns.

The new `hyperram_fifo.vhd` does not use the clock crossing of the Xilinx library `xpm`. This is on purpose: the one from the library switches off the time limit for its paths. Do not put it back.

## Test

There is no simulation that shows the bars. Build the bitstream, and look in the timing report whether the paths from `hr_rwds` to `hr_clk` meet their limit. Then let the core run with HDMI for some hours, best on an R6.

C64MEGA65 has the new buffer and its limit since V5.2, and its issue about the bars was closed with that release.

## Origin

MJoergen built the new buffer and its time limit, AnttiLukats found and repaired the lost word: C64MEGA65 issues #145 and #166. MiSTer2MEGA65 V2.0.1, commit `0cf3263` (2024-07-11).
