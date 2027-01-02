# Stubs of the Xilinx libraries

Many files of M2M use parts of the Xilinx libraries `unisim` (clock generators, buffers, I/O registers) and `xpm` (clock domain crossings, FIFOs). Vivado brings these libraries, GHDL and nvc do not have them. The two files here take their place, so that a bench can compile the files of M2M without a change.

| File | Library | What it contains |
| --- | --- | --- |
| `unisim_vcomponents.vhd` | `unisim` | component declarations only: enough to analyze and to elaborate, but nothing comes out of these parts |
| `xpm_vcomponents.vhd` | `xpm` | component declarations, and models for `xpm_cdc_single`, `xpm_cdc_array_single`, `xpm_cdc_async_rst` and `xpm_fifo_axis` |

## How a bench compiles them

Each file goes into the library with its name, before the files that use it. The bench works in a temporary folder; here `$stubs` is this folder.

GHDL:

```
ghdl -a --std=08 --work=unisim "$stubs/unisim_vcomponents.vhd"
ghdl -a --std=08 --work=xpm    "$stubs/xpm_vcomponents.vhd"
ghdl -a --std=08 -P. <files of the bench>
ghdl -e --std=08 -P. <top unit>
ghdl -r --std=08 -P. <top unit>
```

nvc:

```
nvc --std=2008 --work=unisim -a "$stubs/unisim_vcomponents.vhd"
nvc --std=2008 --work=xpm    -a "$stubs/xpm_vcomponents.vhd"
nvc --std=2008 -L . -a <files of the bench>
nvc --std=2008 -L . -e <top unit>
nvc --std=2008 -L . -r <top unit>
```

`-P.` and `-L .` tell the simulators to look for libraries in the current folder.

## What the models do

- `xpm_cdc_single` and `xpm_cdc_array_single` are chains of `DEST_SYNC_FF` registers. They have no input register, whatever `SRC_INPUT_REG` says, and they never show metastability. A bus that crosses in them always arrives in one piece, which real hardware does not promise.
- `xpm_cdc_async_rst` asserts at once and releases after `DEST_SYNC_FF` clocks.
- `xpm_fifo_axis` has the clock cycles of the macro, see the next section. Its optional flags `almost_full`, `almost_empty`, `prog_full` and `prog_empty` are simplified: they compare the fill level of their side with the threshold.

## The FIFO `xpm_fifo_axis`

`n` stands for the generic `CDC_SYNC_STAGES`. The numbers are for two clocks; for `CLOCKING_MODE => "common_clock"` they are in parentheses.

- `FIFO_DEPTH + 1` words fit into it (`FIFO_DEPTH + 2`). Two of them are in registers behind the memory.
- A word appears on the reading side one writing clock and `n + 4` reading clocks after it was written (2 clocks). If other words wait there, the count of the reading side goes up after the same time (1 clock).
- When the FIFO is full and a word is read, `s_axis_tready` rises one reading clock and `n + 2` writing clocks later (at once).
- A count output that is too narrow shows the upper bits of the count, and an output that `USE_ADV_FEATURES` does not switch on is `'0'`.
- `m_axis_tdata` and the other data outputs are `'X'` while `m_axis_tvalid` is low. The macro shows an old word or zero there.

The macro has one reset, `s_aresetn` on the writing side. It passes a synchronizer before it does anything, and this has consequences that a design has to survive:

- **Words are lost.** In the first `n + 1` writing clocks with the reset (4 clocks) the FIFO does not know about it. `s_axis_tready` stays high, and the words that the FIFO takes in this window are lost. If the reset is shorter than the window, the FIFO even takes and loses words after the reset is over.
- **Old words still come out.** The reading side learns of the reset later than the writing side: when `s_axis_tready` has fallen, words from before the reset come out for another `n + 1` reading clocks (none). Even a word that was taken in the window can come out: the one of its first clock with a common clock, or if the reading clock is more than three times as fast as the writing clock.
- Then `s_axis_tready` is low until the reset has reached the reading side and has returned. The macro does this twice, so it takes some time: about 30 writing clocks if both clocks are equal and `n = 2`, and about 60 if the reading clock is three times slower (5 clocks).

So a module that sends a request through such a FIFO and waits for the answer can wait forever if it does not know about the reset. A bench for a reset has to try the reset at every clock around the request.

The model was compared with a translation of the Xilinx macro into VHDL ([fransschreuder/xpm_vhdl](https://github.com/fransschreuder/xpm_vhdl), Apache License 2.0). Both got the same random traffic and random resets, with one clock and with two, for several clock ratios, depths and values of `CDC_SYNC_STAGES`: `tready`, `tvalid`, the data and both counts were the same in every clock cycle. The translation is not part of this repository, and it is not Xilinx's own code, so a design should still not depend on a single clock cycle. `fifo_test.vhd` checks the numbers of this section.

A bench that needs a clock generator or another part of `unisim` compiles an entity with the name of the component into the library `unisim`, after the stub. The instances in the design then use it.

## When a part is missing

Add its component with the names, types and defaults of the Xilinx documentation: UG953 for `unisim`, UG974 for `xpm`. `./run.sh` checks both files with GHDL and nvc, tests the models and analyzes the files of M2M that use the libraries. `./run.sh nvc` uses only one of the simulators.
