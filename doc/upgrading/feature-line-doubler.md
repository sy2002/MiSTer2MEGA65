# A plain line doubler for VGA Standard

- Kind: feature
- Area: video
- Size: S

## What you get

In the mode VGA Standard the scandoubler shows every line of the core twice, so that a PC monitor with 31 kHz can display it. MiSTer's scandoubler does this with its filter Hq2x, which needs a video clock of at least four times the pixel rate. With fewer clocks it loses pixels: at two clocks per pixel every second column is missing. HDMI and the 15 kHz modes do not use the scandoubler and look right.

The plain line doubler needs only two clocks per pixel. It uses LUTs instead of the five to eight block RAMs of Hq2x, and the picture arrives half a line of the core earlier, that is one line on the connector (32 us).

The constant `VGA_LINEDOUBLER` in `globals.vhd` chooses. In the template it is `true`, the plain line doubler.

## Who needs it

Every core whose video clock is less than four times the pixel rate of `video_ce_o`, and every core that is short of block RAM.

A core with four or more clocks per pixel gets the same picture as with Hq2x, only this half line earlier: M2M never switched on the smoothing of Hq2x (`hq2x => '0'` in `analog_pipeline.vhd`). If you want this smoothing, set `VGA_LINEDOUBLER` to `false` and change that line as well.

## Does your core have it?

```
grep -n LINEDOUBLER M2M/vhdl/controllers/MiSTer/scandoubler.v CORE/vhdl/globals.vhd
```

No line: your core uses Hq2x.

## Files

- `M2M/vhdl/controllers/MiSTer/scandoubler.v`, `M2M/vhdl/controllers/MiSTer/video_mixer.sv`
- `M2M/vhdl/av_pipeline/analog_pipeline.vhd`, `M2M/vhdl/av_pipeline/av_pipeline.vhd`, `M2M/vhdl/framework.vhd` (the generic `G_VGA_LINEDOUBLER`)
- `CORE/vhdl/globals.vhd` (`VGA_LINEDOUBLER`)
- `M2M/vhdl/tests/scandoubler/`

## How to take it over

1. Copy the two files of `controllers/MiSTer`. The changes are marked with `M2M line doubler`.
2. Pass the generic from `framework.vhd` down to `video_mixer`, and add the constant to `globals.vhd`.
3. Check that your core fits the limits of the line doubler:
   - at least two video clocks per pixel,
   - `video_ce_o` is regular and does not stop during the vertical blanking,
   - at most 1023 visible pixels per line.
4. A core that does not fit the first two limits stays with `false`. Hq2x has limits, too: at least four video clocks per pixel and at most 768 visible pixels per line. With more pixels the right part of the picture is garbage.

## Test

`M2M/vhdl/tests/scandoubler/run.py` (Icarus Verilog, one to four minutes). It runs the real files with rasters of 2, 3, 4 and 10 clocks per pixel, interlaced, with a switch of the resolution, and with blanking edges that move. It checks that each line appears complete on two output lines, and that both scandoublers give the same picture wherever Hq2x is fast enough. `run.py full` adds rasters with the full height of a PAL frame.

## Origin

AExp (Amiga 500), commit `f4b5fdb`, AExp issues #35 and #36. Users confirmed it there on two CRT monitors.
