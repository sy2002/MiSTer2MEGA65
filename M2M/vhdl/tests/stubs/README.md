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
- `xpm_fifo_axis` holds exactly `FIFO_DEPTH` words. A word appears on the reading side `CDC_SYNC_STAGES + 1` clocks after it was written. The next section describes its reset.

## The reset of `xpm_fifo_axis`

The macro has one reset, `s_aresetn` on the writing side. It passes a synchronizer before it does anything, and this has consequences that a design has to survive:

- **Words are lost.** For `CDC_SYNC_STAGES + 1` writing clocks the FIFO does not know about the reset. `s_axis_tready` stays high, and the words that the FIFO takes in this window are lost. If the reset is shorter than the window, the FIFO even takes and loses words after the reset is over.
- **Old words still come out.** The reading side learns of the reset another `CDC_SYNC_STAGES + 1` reading clocks later. Until then it delivers words from before the reset, and it can also deliver a word that was taken in the window.
- After the window `s_axis_tready` is low until the reset has reached the reading side and has returned.

So a module that sends a request through such a FIFO and waits for the answer can wait forever if it does not know about the reset. A bench for a reset has to try the reset at every clock around the request.

The model was written from the documentation and from reading a translation of the macro into VHDL. It was never compared with the Xilinx library in a simulation. The real macro has other latencies and holds a few words more, so a design must not depend on the numbers above.

A bench that needs a clock generator or another part of `unisim` compiles an entity with the name of the component into the library `unisim`, after the stub. The instances in the design then use it.

## When a part is missing

Add its component with the names, types and defaults of the Xilinx documentation: UG953 for `unisim`, UG974 for `xpm`. `./run.sh` checks both files with GHDL and nvc, tests the models and analyzes the files of M2M that use the libraries.
