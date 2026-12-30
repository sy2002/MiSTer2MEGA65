# The menu stays sharp in every size

- Kind: feature
- Area: video, menu
- Size: M

## What you get

The On-Screen-Menu can be drawn in nine sizes. On HDMI and in VGA Standard the letters are complete and smooth in each of them. The size matters most on a 15 kHz screen, where the menu at 100% covers almost the whole picture. There, only 100, 88, 75, 63 and 50% show complete letters, see step 9.

The renderer before this one stored a font of 16x16 pixels and left out pixels to make the menu smaller, so letters lost strokes. The new one stores the letters with 8x8 pixels. At 100% it draws exactly the same picture as before. Below 100% a filter mixes neighboring pixels. On a 15 kHz picture, which shows only every second line of the menu, the filter also works across the lines of a letter.

The two font ROMs leave the block RAM. In exchange the renderer needs some LUTs and four DSP slices (estimated, see "Test").

## Who needs it

Every core that offers menu sizes below 100%, and every core that is short of block RAM.

## Does your core have it?

```
grep -c C_NATIVE_FONT_DX M2M/vhdl/av_pipeline/vga_osm.vhd
```

0: your core has the old renderer. Any other number: it has the new one.

## Files

- `M2M/vhdl/av_pipeline/vga_osm.vhd`, `M2M/vhdl/av_pipeline/video_overlay.vhd`
- `M2M/vhdl/tdp_ram.vhd`, `M2M/vhdl/2port2clk_ram.vhd` (the generic `RAM_STYLE_SELECT`)
- `M2M/font/Anikki-8x8-m2m.rom`, its generator `Anikki-8x8-m2m.c`, `Anikki-16x16-m2m.h`, `README.md`
- `M2M/vhdl/av_pipeline/av_pipeline.vhd` (the processes `p_video_osm_size` and `p_hdmi_osm_size`)
- `CORE/vhdl/globals.vhd` (`FONT_FILE`), `CORE/vhdl/mega65.vhd` (`qnice_osm_cfg_scaling_o`)
- `M2M/vhdl/tests/osm/`, and in `M2M/vhdl/tests/hdmi/` the files `test_av_wiring.py`, `tb_av_wiring.vhd` and `stage.py`

## How to take it over

1. Copy the two files of `av_pipeline`, the font folder and the test. The file `video_overlay.vhd` also contains the fix of the card `fix-osm-rows-fit.md`, and this fix needs one changed line in `digital_pipeline.vhd` (`hdmi_shift`). Do step 2 of that card now: without the line the menu stands 80 pixels too far to the left in HDMI 640x480.
2. Add the generic `RAM_STYLE_SELECT` to `tdp_ram.vhd` and `2port2clk_ram.vhd`. If your core has its own version of `tdp_ram.vhd`, add only the generic and the attribute `ram_style` and keep the rest. The renderer needs one clock from the address to the data.
3. In `globals.vhd` set `FONT_FILE` to `"../font/Anikki-8x8-m2m.rom"`. `FONT_DX` and `FONT_DY` stay 16.
4. Remove `ram_init.vhd` from the four projects and delete it if nothing else in your core uses it. Also delete `Anikki-16x16-m2m.c` and `Anikki-16x16-m2m.rom` in `M2M/font/`, the old generator and the old font file: copying the folder does not remove them.
5. In `av_pipeline.vhd` add the two processes `p_video_osm_size` and `p_hdmi_osm_size` with their signals `video_osm_size` and `hdmi_osm_size`, and connect these signals to the two pipelines instead of the function `first_nonzero_bit`. When the user selects another size, no bit is set for some microseconds. The function then gives the size 9, which does not exist, and a simulation stops there.
6. Check the names of the sizes in your menu. **They change:** size `s` (0 to 8) was `8/(8+s)` and is now `(16-s)/16`.

| Bit of `qnice_osm_cfg_scaling_o` | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Old renderer | 100% | 89% | 80% | 73% | 67% | 62% | 57% | 53% | 50% |
| New renderer | 100% | 94% | 88% | 81% | 75% | 69% | 63% | 56% | 50% |

7. A rule of your own that picks a size by its number (for example "at least size 1 with 500 lines") needs the next number now, because each step is smaller.
8. A font of your own has to consist of blocks of 2x2 equal pixels. The generator checks it.
9. If you offer sizes for a 15 kHz screen, recommend 88, 75, 63 and 50% there. At 94, 81, 69 and 56% a letter can lose its upper stroke: a `T` looks like an `I`, and `E`, `F`, `5` and `7` lose their upper bar. It depends on the height of the menu window. If the window has an odd number of rows with its frame, this happens in about half of its rows.

To let the user choose the size, give nine consecutive menu lines one group and connect them: `qnice_osm_cfg_scaling_o <= qnice_osm_control_i(85 downto 77);` with the numbers of your lines. The first line is 100%.

## Test

`M2M/vhdl/tests/osm/check_osm.py` (nvc and a C compiler, about a minute). It draws a menu with all 256 characters on a progressive and on a 15 kHz picture and compares every pixel with a picture computed from the 16x16 source font and the formulas of the filter. `check_osm.py full` does this in all nine sizes (about four minutes).

`M2M/vhdl/tests/hdmi/test_av_wiring.py` checks that the size arrives in both pipelines, and that the menu keeps its size while no bit is set. It also checks the settings of `feature-screen-center.md` and the signal of `feature-interlace.md`, and it uses `M2M/tools/vhdl_reader.py` of `tool-board-top-lint.md`. In a core without these three it stops: leave it out there.

Not covered: timing and resources. Look at both in your Vivado report. AExp and gbc4mega65 use the strategy of the card `tool-xpr-strategy.md` with it.

## Origin

AExp (Amiga 500), commits `f6c0861`, `01c168e`, `85bf6ae`, `8039663` and `3866b86`, and the same in gbc4mega65 (Game Boy Color), commit `5d167fc`. Both cores are released with it. The tag `WIP-V1-A11` of AExp is older than `3866b86` and lacks its changes. Issue #63.
