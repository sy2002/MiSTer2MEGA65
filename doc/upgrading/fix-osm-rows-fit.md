# The menu stays complete on outputs with fewer lines

- Kind: fix
- Area: menu, video
- Size: S

## What goes wrong without it

The firmware draws the menu on a canvas of `VGA_DX` x `VGA_DY` pixels, for example 720x576. In the HDMI modes 640x480 and 720x480 the picture has only 480 lines, and everything below them is missing. The file browser and the help pages use the whole canvas, so their last six lines cannot be seen. In 640x480 five columns are missing as well. The same happens on VGA when a core switches to a mode with fewer lines, for example from PAL to NTSC.

With the fix the menu measures the picture. If the canvas does not fit, the menu takes the largest of its nine sizes that fits (81% in the example), and it moves so far that every window is complete. The user can still select a smaller size. Where the canvas fits, nothing changes.

The fix also keeps the VGA connector black outside of the picture. Without it a menu that touches the right edge of a picture with too few columns is also drawn during HSYNC, where a monitor takes its black level.

## Who needs it

Every core that offers an HDMI mode with fewer lines or columns than its canvas, and every core whose own picture gets smaller than the canvas.

## Does your core have it?

```
grep -c fitting_size M2M/vhdl/av_pipeline/video_overlay.vhd
grep -n "hdmi_shift *<=" M2M/vhdl/av_pipeline/digital_pipeline.vhd
```

You have it if the first command prints a number above 0 and the line of the second one ends with `else 0;`. A 0 means that your core does not have it. With a number above 0 and a line without `else 0;` your core has only one half: in HDMI 640x480 the menu stands too far to the left, and its first letters are missing. C64MEGA65 has a fix of its own that knows its canvas of 540 lines (`osm_scaling` in `av_pipeline.vhd`).

## Files

- `M2M/vhdl/av_pipeline/video_overlay.vhd`
- `M2M/vhdl/av_pipeline/digital_pipeline.vhd` (one line: `hdmi_shift` is never negative)
- `M2M/vhdl/tests/osm/`, `M2M/vhdl/tests/hdmi/modes_default.txt`, `M2M/vhdl/tests/hdmi/modes_aspect.txt`

## How to take it over

1. Take over the renderer first (`feature-osm-scale.md`). The rule belongs to its sizes; the old renderer has other ones.
2. Copy `video_overlay.vhd`. In the same step change the assignment of `hdmi_shift` in `digital_pipeline.vhd`, so that it is never negative:

```
hdmi_shift <= hdmi_video_mode.H_PIXELS - integer(G_VGA_DX) when hdmi_video_mode.H_PIXELS > integer(G_VGA_DX) else 0;
```

3. Remove a fix of your own that picks a minimum size or moves the menu. In C64MEGA65 this is the function `osm_scaling` with its flags in `av_pipeline.vhd`, and `hdmi_osm_vshift` with the port `vga_cfg_vshift_i`.
4. If your core switches between several sizes of its picture, set `VGA_DX` and `VGA_DY` to the largest one.
5. The menu keeps its size as long as not more than 4 lines or columns are missing. This is the constant `C_TOLERANCE`. The Amiga core for example shows 574 of 576 lines.
6. On VGA the columns are counted with `video_ce_ovl_o`. If the menu suddenly gets smaller there, this clock enable does not deliver `VGA_DX` pixels per line.

## Test

`M2M/vhdl/tests/osm/check_osm.py` (nvc and a C compiler, about a minute). It draws menu windows on pictures that are smaller than the canvas and checks that the first and the last row and column of each window can be seen, and that the blanking stays black. Without the fix it reports missing rows and columns. `check_osm.py full` also does it for 640x480 and 720x480 (about four minutes). The rule itself is computed for all window positions.

`M2M/vhdl/tests/hdmi/test_modes.py` checks the assignment of `hdmi_shift`: it is the value `menu` in the files `modes_*.txt`, and it has to be 0 for 640x480. It looks at every HDMI mode of the template, so it needs `feature-hdmi-mode-table.md` with its rows that end in `_RAW`, `feature-hdmi-view.md`, `feature-ntsc-hdmi-modes.md`, and the selector of the pixel clock with 4 bits from `feature-hdmi-genlock.md`. Without them leave it out, and compare the assignment with step 2.

On hardware: select HDMI 640x480 and open the file browser. The frame has to be complete on all four sides.

## Origin

Found by reading the code of the template. C64MEGA65 had the same problem in its NTSC modes (issue #181, commits `e55fac75` and `a6ff7622`); the fix here does the same for every canvas and every mode.
