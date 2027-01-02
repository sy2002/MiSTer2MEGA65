# The build stops when the HDMI frame buffer grows into the memory of the core

- Kind: feature
- Area: memory, video
- Size: S

## What goes wrong without it

The HDMI scaler keeps the picture of the core in a frame buffer. It needs `VGA_DX` times `VGA_DY` times 3 bytes, rounded up to a power of two: 2 MB for 720 x 576 pixels, but 4 MB already for 1024 x 768. On R3 the frame buffer is at the start of the HyperRAM, and the data of the core follows. If you make the picture a little bigger, or move your data down, the scaler overwrites the data of the core. Nothing tells you, and what you see is a crashing cartridge or a broken disk image, on R3 only.

With this change the build stops with a message that names the constant to change. **Vivado only does this with the option `-assert` of `synth_design`:** without it the synthesis ignores every assertion in VHDL and goes on, see `tool-synth-assertions.md`.

## Who needs it

Every core that keeps data in the HyperRAM and also runs on R3. A core for R4 to R6 only does not need it when its frame buffer is in the SDRAM (`feature-sdram-framebuffer.md`); without that change it needs it as well.

## Does your core have it?

```
grep -n -A 2 "assert.*f_log2(VGA_DX" CORE/vhdl/mega65.vhd
```

No output: your core does not have it. C64MEGA65 has it with its own region `C_HMAP_CRT`. AExp has a check with a fixed number (`C_HMAP_ADF_DF0`), which does not follow the size of the picture.

## Files

- `CORE/vhdl/mega65.vhd`: two assertions at the beginning of the architecture
- `CORE/vhdl/globals.vhd`: comments only
- `CORE/vhdl/tests/framebuffer_budget/`

## How to take it over

1. Copy the two assertions into your `mega65.vhd` and add `use work.qnice_tools.all;`, which has the function `f_log2`.
2. Write the first HyperRAM region of your core into the first assertion in the place of `C_HMAP_DEMO`. It counts in windows of 8 kB.
3. If the frame buffer of your core is in the HyperRAM on all boards, remove the part `G_BOARD /= "MEGA65_R3" or`.
4. The size is that of one frame buffer. Triple buffering (`qnice_ascal_triplebuf_o`) needs three of them. The template has it switched off; if your core uses it, multiply the size by 3.
5. Take over the option `-assert` for your projects and your build script, see `tool-synth-assertions.md`. Then try it once: set `VGA_DX` to 1400 and `VGA_DY` to 1050. The synthesis for R3 has to stop with the message.

The HDMI mode does not matter. The size of the frame buffer comes from `VGA_DX` and `VGA_DY` alone, the scaler never writes beyond it, and all modes, those with 59.94 Hz included, read from the same buffer. For an interlaced picture `VGA_DY` counts the lines of both fields (`feature-interlace.md`).

On R4 to R6 the frame buffer has the SDRAM for itself, so there is no core that it can hurt. The second assertion holds on all boards: the scaler can address 8 MB, and a bigger frame buffer would overwrite its own beginning.

## Test

`CORE/vhdl/tests/framebuffer_budget/framebuffer_budget.py` (nvc, some seconds). It checks your `globals.vhd` as it is for R3 and R6, and then pictures and memory maps at the edge of what fits. If the region of your core has another name, change `REGION` at the beginning of the script, too.

The test runs the assertions in a simulator, so it finds the mistake also when the option `-assert` is missing in your project.

It elaborates `MEGA65_Core` with the list `CORE/vhdl/tests/static/files.txt` and the script `check_vhdl.py`. Both come with `tool-static-vhdl-chain.md`: take that card first and write the list for your core. The other file that it uses, `M2M/tools/cut_entity.py`, comes with `tool-test-runner.md`.

The table `CASES` in the script has two answers in each row, one for R3 and one for R6, and it takes for granted that the frame buffer of R6 is in the SDRAM (`feature-sdram-framebuffer.md`). If you have removed the part `G_BOARD /= "MEGA65_R3" or` in step 3, the build stops on R6 in the same cases as on R3. The test then says FAIL although your change is right, until the second answer of each row is the same as the first one.

## Origin

C64MEGA65, commit `ba886b45` (July 2026), issue #63. New here: the board decides which limit counts, the limit of 8 MB, and the test.
