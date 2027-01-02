# The HDMI frame buffer in the SDRAM: on R4 to R6 the HyperRAM belongs to the core

- Kind: feature
- Area: memory, video, boards
- Size: L

## What you get

The HDMI scaler writes each picture of the core into a frame buffer and reads it back. Without this change the frame buffer is in the HyperRAM on all boards, and the scaler takes a big part of its time: whenever the core wants a word, it may have to wait for a burst of the scaler, that is up to about a microsecond.

The boards R4, R5 and R6 have an SDRAM as well. With this change the scaler keeps its frame buffer there and leaves the HyperRAM alone. The core gets the whole HyperRAM on these boards, 8 MB, and shares it only with QNICE, which needs it now and then. HDMI no longer depends on what the core does with the HyperRAM.

R3 and R3A have no SDRAM. There everything stays as it is.

What you must not assume:

- **There is no SDRAM for the core.** Neither the core nor QNICE has a path to it. `hr_core_*` is still the only memory port of `MEGA65_Core`, and it leads to the HyperRAM on every board.
- **The region of the framework in the HyperRAM is only free on R4 to R6.** A core that also runs on R3 keeps its data above it there (`C_HMAP_M2M` in `CORE/vhdl/globals.vhd`). The simple way is the same memory map on all boards.
- **The HyperRAM is not faster than before.** The core waits less, that is all. If your core only just works on R6, try it on R3 as well.
- **The scaler is not faster either.** The SDRAM runs with the same 100 MHz. A core with 720 pixels per line and 31,000 lines per second asks for too much in 720p with 60 or 59.94 Hz, see below. With 15,625 lines per second, like the demo core, every HDMI mode is fine.

The limit in numbers: in 720p with 60 Hz an HDMI line lasts 2,222 clocks of the memory. In this time the scaler reads a line of the core (17 bursts for 720 pixels, 76 clocks each) and writes the new picture (up to 15 bursts, 73 clocks each). Together that can be more than there is. In the simulation about every fifth line comes too late, and up to 110 pixels at its right edge show what belongs four lines higher: 7,875 of the 691,200 pixels of a picture. With the frame buffer in the HyperRAM there are 10,047, so this is nothing new, and R3 keeps it. In 720p with 50 Hz, 576p and 800 x 600 no pixel is wrong. A core with 15,625 lines per second, such as the C64, the Amiga and the demo core, writes half as much, and no pixel is wrong in any mode. If your core sends 720 pixels per line at 31 kHz, do not offer 720p with 60 or 59.94 Hz, or accept the wrong pixels.

## Who needs it

Every core that uses the HyperRAM for something that cannot wait long: simulated cartridges, memory expansions, disk images. A core that does not use the HyperRAM notices nothing.

## Does your core have it?

```
grep -n "sdram_gen" M2M/vhdl/framework.vhd
```

One line or more: your core has it. No output: it does not. If it has it, look at the controller as well:

```
grep -n "WRITE_RECOVERY_ST" M2M/vhdl/controllers/SDRAM/sdram.vhd
```

No output: it closes a row too early after a write, as the one of C64MEGA65 does. Take over step 8 only.

## Files

- `M2M/vhdl/controllers/SDRAM/sdram.vhd` (new) and `M2M/vhdl/axi_fifo_small.vhd` (was there, but in no project)
- `M2M/vhdl/framework.vhd`: 11 ports for the pins, and the block `sdram_gen`
- `M2M/vhdl/memory/avm_arbit_general.vhd`: works for two masters, too
- `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`
- `M2M/MEGA65-R4.xdc` to `-R6.xdc`: the placement block `pblock_sdram`
- `CORE/CORE-R4.xpr` to `-R6.xpr`: the two source files
- `CORE/signoff_gates.tcl`: the build looks up the controller. Its test is in `CORE/tests/build_scripts/`
- `CORE/tests/projects/boards.txt`: the two source files belong to R4, R5 and R6 only
- `M2M/vhdl/tests/sdram/`. The test uses `M2M/tools/cut_entity.py`, `M2M/tools/vhdl_reader.py` and `M2M/vhdl/tests/stubs/`, which come with `tool-board-top-lint.md`

## How to take it over

1. Copy `sdram.vhd` and `avm_arbit_general.vhd`, and `axi_fifo_small.vhd` if your core does not have it.
2. `framework.vhd`: add the 11 ports `sdram_*` and the three signals `sdram_dq_*`. Replace the instance `i_avm_arbit_general` by the block `sdram_gen`, which contains it. Its branch for R3 also gives the ten outputs `sdram_*` a constant level.
3. Tops of R4, R5 and R6: remove the 11 lines that tie the SDRAM off, and connect the 11 ports. Forget none of the tie-offs, or the pin has two drivers. Top of R3: connect the ports to `open`.
4. Copy the block "Place SDRAM controller" into the constraint files of R4 to R6. The pins are there already. The name of the instance, `i_framework/sdram_gen.sdram_inst`, is part of the constraint and of the sign-off gate (step 6).
5. Add the two files to the projects of R4, R5 and R6, with the type VHDL 2008.
6. If your core has the sign-off gates (`tool-signoff-gates.md`): copy the block "SDRAM" of `CORE/signoff_gates.tcl`. It stops the build when the controller is missing in a design with the pins of the SDRAM. If your core has the check of the projects (`tool-xpr-sync-check.md`): copy the two lines for R4, R5 and R6 of `CORE/tests/projects/boards.txt`. Without these two nothing fails, and nothing tells you that the check is missing.
7. Do not change the reset: the scaler, the HyperRAM and the SDRAM controller are reset together by `hr_rst`.
8. If your core has `sdram.vhd` from C64MEGA65 already, replace it by this one. The only difference in the logic is the state `WRITE_RECOVERY_ST`: after the last word of a write the controller waits two clocks (20 ns) before it closes the row with PRECHARGE, where the C64 waits one (10 ns). The data sheet of the chip wants 12 ns and 2 clocks (t_DPL). It costs one clock per write burst, 73 instead of 72 for a burst of the scaler.

There is no new clock. The controller runs with the 100 MHz of the HyperRAM.

If you want to give the SDRAM to your core instead, read the rules in the header of `sdram.vhd` first. The controller is made for the scaler: a write burst must not have gaps, a burst must not leave its page of 1024 words, and nothing checks this.

## Test

`M2M/vhdl/tests/sdram/run.py quick` (nvc, about a minute) runs the controller, the real scaler with a picture, and the real board tops against a model of the chip. `README.md` in this folder says what the model checks and what it cannot know. `run.py full` sends the picture of the demo core through the scaler in seven HDMI modes, and a picture with 31 kHz in 720p with 60 Hz.

In the first build look for the SDRAM in the log: all its registers have to be in the I/O cells, because no timing constraint watches these pins.

On hardware: an HDMI picture without wrong pixels or lines on each of the boards, also after 20 short presses of the reset button.

## Origin

C64MEGA65, commits `6a33db8a`, `d1ca9380`, `54a72ba5` and `a5a12354` (May 2026), in every C64 alpha since then. Testers confirmed it on an R6, and the R3 with its frame buffer in the HyperRAM; there is no explicit report from an R4 or R5. The controller is made by MJoergen (`MJoergen/SDRAM`), and so is its place in the framework. Issue #31, C64MEGA65 issue #206. New here: the longer wait after a write (step 8), which is simulated and has not run on a board, and the tests.
