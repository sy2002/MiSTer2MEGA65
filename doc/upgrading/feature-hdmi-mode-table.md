# One table describes all HDMI modes

- Kind: feature
- Area: video
- Size: M

## What you get

An HDMI mode is one row in the table `C_VIDEO_MODES` of `video_modes_pkg.vhd`: its timing, and the shape of the display that it is made for. The clock selection, the timing of the scaler, the audio clock, the position of the menu and the rectangle of the picture follow from the row. A new mode is a name and a row. If the row is missing, the design does not compile. If it stands at the wrong place, the suite `hdmi-modes` fails.

Without the table one mode is spread over nine places in three files, and a place that you forget shows up as a wrong picture and not as an error.

It also repairs a defect. If your core asks for a real picture shape in `HDMI_VIEW` (for example `C_HDMI_FIT_4_3`), the modes "576p 4:3" and "576p 5:4" gave the same picture, so everything looked too tall on a 5:4 monitor. Now a circle is round on both.

## Who needs it

Every core that adds HDMI modes, and every core that sets `HDMI_VIEW` to something else than `C_HDMI_VIEW_LEGACY` and offers "576p 5:4". With `C_HDMI_VIEW_LEGACY` the picture stays the same in all modes.

## Does your core have it?

```
grep -n "C_VIDEO_MODES" M2M/vhdl/av_pipeline/video_modes_pkg.vhd
```

No line: your core does not have it.

## Files

- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`
- `M2M/vhdl/av_pipeline/digital_pipeline.vhd`
- `M2M/vhdl/av_pipeline/av_pipeline.vhd`
- `M2M/vhdl/framework.vhd`
- `M2M/vhdl/tests/hdmi/`

## How to take it over

If your core has no `HDMI_VIEW` yet (C64MEGA65 and AExp do not have it), take the card `feature-hdmi-view.md` together with this one, in one commit. Each of the two uses types and functions of the other.

1. In `video_modes_pkg.vhd`:
   - Take the part "The table of the HDMI modes" and the line `use ieee.numeric_std.all` at the top. Your own timing records stay as they are.
   - Take `make_hdmi_output_rect`, declaration and body, and the bodies of `video_mode_to_index`, `video_mode_to_slv` and `slv_to_video_mode`.
   - Take the new `C_HDMI_FIT_LEGACY`, which is now the shape 4:3, and delete `HDMI_FIT_MODE_LEGACY` from `hdmi_fit_mode_t`. If you keep the old two, everything compiles, but the new function does not know this value, and the normal view fills the whole frame: in 720p the picture is stretched.
   - Delete what the part replaces: the type `video_modes_vector`, and the old places of `video_mode_type`, `hdmi_aspect_value_t` and the declarations of the two conversion functions.
2. Give every mode of your core a row, in the order of `video_mode_type`. The display is `C_DISPLAY_16_9`, `C_DISPLAY_4_3` or `C_DISPLAY_5_4`. It is the monitor that the mode is made for, not the field `ASPECT` of the timing: HDMI cannot announce 5:4, so a 5:4 mode says 4:3 there.
3. In `framework.vhd`, delete `VIDEO_MODE_VECTOR`, the signal `video_mode` and its chain. `qnice_clk_sel` comes from the table.
4. In `av_pipeline.vhd` and `digital_pipeline.vhd`, delete the generic `G_VIDEO_MODE_VECTOR`. In `digital_pipeline.vhd`, take the type `hdmi_output_rect_table_t`, the function `make_hdmi_output_rect_table`, the five constants with the rectangles and the signal `hdmi_video_mode` with its new assignment. Delete the functions `video_mode_from_index`, `video_mode_to_index` and `make_hdmi_output_rect_vector` there: `video_mode_to_index` is in the package now, and a copy in this file would be used instead of it.
5. A core without `HDMI_VIEW` still has chains with one line per mode for `hdmi_hmin`, `hdmi_hmax`, `hdmi_vmin` and `hdmi_vmax`. Step 2 of `feature-hdmi-view.md` replaces them. In "576p 5:4" the picture is then 540 rows high instead of 541, which is what the calculation always wanted.
6. The code of a mode has 4 bits (`video_mode_code_t`), so 16 modes are possible, and the template uses 15 of them. More modes need a wider code there and in the clock domain crossing `i_qnice2hdmi` of `av_pipeline.vhd`.
7. The files of the template also carry the raw modes, see `feature-hdmi-genlock.md`. If you do not want them, leave out the rows and names that end in `_RAW`, the field `GENLOCK` and the function `video_mode_raw`, and keep `CLK_SEL` at 3 bits.

## Test

`python3 run_tests.py hdmi-modes` (nvc, seconds). It selects every mode at the port of `framework.vhd` and compares what arrives at the scaler, at the menu and at the HDMI encoder with two lists, `modes_default.txt` and `modes_aspect.txt`. It also checks rules that do not come from the VHDL code: the frame rate and the audio clock with the pixel clock that is really made, and the shape of the picture on the screen.

If you add a mode, add its display and its frame rate to `MODES` in `test_modes.py`. The test then prints the lines for the lists.

The bench needs `M2M/vhdl/tests/stubs/`, and `cut_entity.py`, `vhdl_reader.py` and `mmcm_tables.py` in `M2M/tools/`. They come with the cards `tool-static-vhdl-chain.md`, `tool-board-top-lint.md` and `tool-mmcm-tables.md`.

## Origin

New in V2.1.0, asked for in issue #60. The formula for the picture shape comes from the Game Boy Color core (gbc4mega65); C64MEGA65 showed with nine more modes what the old way costs.
