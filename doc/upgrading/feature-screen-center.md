# Move the analog VGA picture and its edges

- Kind: feature
- Area: video
- Size: M

## What you get

A CRT shows the picture where the sync pulses put it, and many cores are not centered there. Now the core can adjust its analog picture while it runs:

- **Position:** the whole picture moves, with the menu. This changes the time between the sync pulses and the picture.
- **Edges:** each of the four edges of the visible window moves. This hides or reveals something at the edge, the picture itself stays where it is, or moves by one pixel at most. The menu fits into the new window.

HDMI does not change. A flat panel that centers the picture by itself can undo the position.

The logic is only there if `VGA_ADJUST` in `globals.vhd` is `true`. The default is `false`.

## Who needs it

A core whose picture is not in the middle of a CRT, and every core that wants to offer the user an adjustment of the screen.

## Does your core have it?

```
ls M2M/vhdl/av_pipeline/analog_positioner.vhd M2M/vhdl/av_pipeline/analog_overscan.vhd
```

AExp has the first file and an older form of the second one inside of `av_pipeline.vhd` (`p_vga_softblank`).

## Files

- `M2M/vhdl/av_pipeline/analog_positioner.vhd`, `M2M/vhdl/av_pipeline/analog_overscan.vhd`, in all four projects
- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd` (the record `vga_adjust_t`)
- `M2M/vhdl/av_pipeline/analog_pipeline.vhd`, `M2M/vhdl/av_pipeline/av_pipeline.vhd`, `M2M/vhdl/framework.vhd`, the four files `M2M/vhdl/top_mega65-r*.vhd`
- `CORE/vhdl/globals.vhd` (`VGA_ADJUST`), `CORE/vhdl/mega65.vhd` (`qnice_vga_adjust_o`)
- `M2M/vhdl/tests/analog_adjust/`, and in `M2M/vhdl/tests/hdmi/` the files `test_av_wiring.py`, `tb_av_wiring.vhd` and `stage.py`

## How to take it over

1. Copy the two new files of `av_pipeline` and the folder of the test, add the two files to the four projects, and take the record `vga_adjust_t` with its constant `C_VGA_ADJUST_OFF` from `video_modes_pkg.vhd`.
2. Lead the values from the core to `analog_pipeline.vhd`. This table has every line:

```
globals.vhd           constant                          VGA_ADJUST
mega65.vhd            port and assignment               qnice_vga_adjust_o
board tops            signal                            qnice_vga_adjust
                      port map of i_framework           qnice_vga_adjust_i => qnice_vga_adjust
                      port map of MEGA65_Core           qnice_vga_adjust_o => qnice_vga_adjust
framework.vhd         port                              qnice_vga_adjust_i
                      generic map of i_av_pipeline      G_VGA_ADJUST       => VGA_ADJUST
                      port map of i_av_pipeline         qnice_vga_adjust_i => qnice_vga_adjust_i
av_pipeline.vhd       generic, port, signal             G_VGA_ADJUST, qnice_vga_adjust_i, video_vga_adjust
                      the clock domain crossing         gen_vga_adjust and gen_no_vga_adjust
                      generic map of i_analog_pipeline  G_VGA_ADJUST       => G_VGA_ADJUST
                      port map of i_analog_pipeline     video_pos_*, video_edge_*, and video_fl_i => video_fl_i
```

The values belong to the clock of QNICE, and `analog_pipeline.vhd` needs them in the clock of the picture. So do not leave out the block `gen_vga_adjust` with its `xpm_cdc_array_single`: a core without it builds, but the values can arrive damaged. The new inputs of `framework.vhd`, `av_pipeline.vhd` and `analog_pipeline.vhd` and the generic `G_VGA_ADJUST` have no default, so a forgotten line of a map stops the build.

3. In `analog_pipeline.vhd` take these places, in the order of the picture:
   - `gen_overscan` and `gen_no_overscan` in front of `i_video_mixer`. The overscan makes a new blanking. The block also has the process `p_pixel_length` and the signal `core_delay`: the scandoubler shows the picture a little later than HSYNC, and the overscan has to leave room for it.
   - `i_video_mixer` gets the new blanking (`video_hblank`, `video_vblank`). Nothing else gets it: HDMI and the measurement of the picture keep the one of the core.
   - `i_video_overlay` passes on `vga_de_o => vga_de_ps`, which was `open`. The positioner needs it to find the picture.
   - `gen_positioner` and `gen_no_positioner` behind it. `i_csync` and `i_vga_sync_reshaper` get the moved pulses `vga_hs_pos` and `vga_vs_pos`. A core without `feature-vga-sync-reshaper.md` has no `i_vga_sync_reshaper`: there the two lines that drive `vga_hs_o` and `vga_vs_o` take `vga_hs_pos` and `vga_vs_pos` in place of `vga_hs_ps` and `vga_vs_ps`.
   - The order is menu, positioner, then composite sync and `vga_sync_reshaper.vhd`. The positioner needs high-active syncs, and the reshaper can invert them.
   - The reshaper can also make the pulses longer. Both blocks have to know this, otherwise the pulse can run into the picture. `vga_hs_width` tells it to the positioner, `core_hs_width` and `core_vs_lines` tell it to the overscan. The signals are 0 while the reshaper is off, and the "+ 1" in them is the register of the reshaper. In a core without the reshaper assign 0 to all three.
4. Set `VGA_ADJUST` to `true` and drive the record. A core with one screen mode takes menu items, for example a group of five lines at the positions 60 to 64:

```
qnice_vga_adjust_o.POS_X       <= -16 when qnice_osm_control_i(60) = '1' else
                                   -8 when qnice_osm_control_i(61) = '1' else
                                    8 when qnice_osm_control_i(63) = '1' else
                                   16 when qnice_osm_control_i(64) = '1' else
                                    0;
qnice_vga_adjust_o.POS_Y       <= 0;
qnice_vga_adjust_o.EDGE_LEFT   <= 0;
qnice_vga_adjust_o.EDGE_RIGHT  <= 0;
qnice_vga_adjust_o.EDGE_TOP    <= 0;
qnice_vga_adjust_o.EDGE_BOTTOM <= 0;
```

A core with several screen modes needs values for each of them. AExp reads them from a file on the SD card: its firmware detects the mode and writes the values into the general-purpose register (`qnice_gp_reg_i`), and an editor in Python makes the file.

5. An interlaced core needs its field flag here, too. This is the signal `video_fl_o` of the card `feature-interlace.md`: take that card first. In `av_pipeline.vhd` the line `video_fl_i => video_fl_i` leads it to `i_analog_pipeline`. A core without the signal of that card writes `video_fl_i => '0'`. If an interlaced core does this, the upper and the lower edge are one line off in every second field.

| Field | Positive values | One step |
| --- | --- | --- |
| `POS_X` | picture to the right | two clocks of `video_clk_o` |
| `POS_Y` | picture down | one line of the core |
| `EDGE_LEFT`, `EDGE_RIGHT` | edge to the right | one clock of `video_clk_o` |
| `EDGE_TOP`, `EDGE_BOTTOM` | edge down | one line of the core |

In VGA Standard the scandoubler starts its lines at the left edge, and it works in whole pixels. So `EDGE_LEFT` is special there:

- Use whole pixels, for example 4, 8 or -12 for a core with four clocks per pixel. With other values the picture can move by one pixel.
- A new value moves HSYNC once. This lasts about two lines and happens inside of VSYNC, where nothing is visible. After a large step one of these pulses can be much longer than the others, and one can be missing.
- If a position is set, the picture jumps when `EDGE_LEFT` changes: for about seven pictures it is at its place without the position, then it goes back. This is over after a fifth of a second. With a vertical position two VSYNC pulses can follow each other within a few lines at this moment. A user who moves the edge step by step sees the jump with every step.

The other three edges do not do this, and neither does the left one at 15 kHz.

No value makes the screen black, because both blocks have limits. But a vertical position that is too large costs lines: if it is larger than the blanking beside VSYNC, the pulse lies on the first or last lines of the picture, and the monitor does not show them. The position stops where 8 clocks of black are left next to HSYNC, after an eighth of a line, or after 64 lines; a vertical position of more than a quarter of the picture counts as zero. An edge that moves outwards stops 8 clocks beside HSYNC, one line before VSYNC and two lines behind it. While the scandoubler is on, the right edge stops 3 pixels and 9 clocks earlier, because the scandoubler shows the picture a little later than HSYNC. At 15 kHz it stops one pixel earlier, because HSYNC and the picture reach the connector with the next pixel there. For the same reason the black between HSYNC and the left edge can be almost one pixel shorter than 8 clocks at 15 kHz. If the edges would hide more than half of the columns or lines, the edges of this direction do not move.

What the picture of the core has to be like:

- Every picture has the same number of lines as the one before, and in an interlaced picture each kind of field has its own number. The overscan makes the blanking of a picture from the measured values of the last one. In the moment in which a machine changes its video mode one picture can have wrong edges.
- The pixels of a line may have different lengths. The limit of the right edge is calculated from the longest one. But the plain line doubler needs a regular `video_ce_o`, with or without the edges: a core without one sets `VGA_LINEDOUBLER` to `false`, see `feature-line-doubler.md`.
- In VGA Standard every line has the same, even number of clocks. If the number is odd, or if the core leaves out a clock in some lines, the position has no effect, because the positioner waits for equal lines. The edges work.
- The edges need at most 4094 clocks of `video_clk_o` from the end of an HSYNC pulse to the start of the next one. The position needs lines of at most 4000 clocks at the connector, which is a clock of 62 MHz at 15 kHz. In VGA Standard, where the lines are half as long, another limit comes first: a picture can have at most 2,097,152 clocks (`2**(G_CNT_BITS-2)` in `analog_positioner.vhd`), which is a clock of 104 MHz at 50 Hz. With longer lines or pictures the settings have no effect.
- The horizontal blanking is there in every line, also between two pictures. Otherwise the edges have no effect.
- Pixels that an edge reveals count for the longest line that the scandoubler can store, see `feature-line-doubler.md`.

## Test

All of them are in `M2M/vhdl/tests/analog_adjust/`, except the last one. `analog-overscan` needs only this card. `analog-adjust` and `analog-pins` also need `feature-vga-sync-reshaper.md`, `feature-line-doubler.md` and `feature-osm-scale.md`. `av-wiring` needs `feature-interlace.md`, `feature-osm-scale.md` and `M2M/tools/vhdl_reader.py` of `tool-board-top-lint.md`. Without them the benches do not compile, or a check of the size of the menu fails.

- `python3 run_tests.py analog-adjust` (nvc, about a minute): both files alone, and `analog_pipeline.vhd` together with the sync reshaper. `analog-adjust-full` has more rasters, one of them with the real numbers of a 54 MHz core and PAL timing.
- `python3 run_tests.py analog-overscan` (nvc, less than a minute): the edges on the rasters of an interlaced Amiga and of a C64 and on random ones, every clock compared with a model. The offsets change in the middle of a picture. `analog-overscan-full` takes 600 random rasters.
- `python3 run_tests.py analog-pins` (nvc and Icarus Verilog, about a minute): the way through the real scandoubler to the VGA connector, also at 15 kHz and with pixels of different lengths. No color during a pulse, and the same distance between all HSYNC pulses. `analog-pins-full` adds other pixel rates, Hq2x and the position.
- `python3 run_tests.py av-wiring` (nvc, seconds, in `M2M/vhdl/tests/hdmi/`): the values and the field flag arrive in `analog_pipeline.vhd`.

On hardware: select 15 kHz on a CRT, move the picture in all four directions, then select VGA Standard. The picture has to move by the same distance, and its brightness must not change.

## Origin

AExp (Amiga 500), commits `3d4e6dc` and `2bbb36c`, AExp issue #5. The positioner is the one of AExp with two changes: the additional input `hs_width_i`, and `G_CNT_BITS` is 23 instead of 22, because the counters of AExp are too small for a 54 MHz core at 50 Hz. The overscan follows the same principle as in AExp, which took it from MiSTer's Minimig, but it is new code: in the bench the older form showed a part of a line too much, lost the last line, and went black when the upper edge was moved too far. It was simulated with several hundred rasters and with the real scandoubler behind it, but nobody has seen it on a monitor yet.
