# The core sets the shape and the size of the HDMI picture

- Kind: feature
- Area: video
- Size: L

## What you get

M2M has two views for HDMI. The normal view shows the whole picture of the core. The cropped view, which many cores call "Zoom-in", cuts the border away. Without this feature the shapes are fixed. In the 16:9 modes the normal view is a 4:3 picture, and the cropped view always fills the screen, so a picture with another shape gets distorted.

With `HDMI_VIEW` in `globals.vhd` a core sets the shape of each view, for example 4:3 or 10:9. The shape is the one that you see on the screen: modes with pixels that are not square, like 720x480 and 720x576, are taken into account.

For the cropped view the core can also offer up to four sizes in its menu. The Game Boy core shows its cropped picture in the shape of the original display, 10:9. In a mode with 1280x720 pixels its sizes are:

```
Handheld LCD Small    9/14    514x463
Handheld LCD Medium   4/5     640x576
Handheld LCD Full     1/1     800x720
```

The rectangles are calculated when the bitstream is built. The FPGA only selects one of them.

## Who needs it

Every core whose picture does not have the shape 4:3, for example a handheld, and every core with a cropped view that must not be stretched to the full screen.

## Does your core have it?

Run this in the root of your core:

```
grep -n -E "^constant HDMI_VIEW|G_HDMI_VIEW *=>" CORE/vhdl/globals.vhd M2M/vhdl/framework.vhd M2M/vhdl/av_pipeline/av_pipeline.vhd
grep -n -E "qnice_hdmi_view_size_o.*: out" CORE/vhdl/mega65.vhd
grep -c -E "hdmi_view_size_[io] *=>" M2M/vhdl/framework.vhd M2M/vhdl/av_pipeline/av_pipeline.vhd M2M/vhdl/top_mega65-r*.vhd
```

The first command is about the shapes. You have them if it prints one line for each of the three files. If the line of `framework.vhd` or `av_pipeline.vhd` is missing, the setting does not reach the scaler. If it prints nothing, you do not have them.

The other two commands are about the sizes. You can switch them if the second command prints a line and the third one prints the number 1 for `framework.vhd`, 1 for `av_pipeline.vhd` and 2 for each of the four board tops. These are the lines that lead the size from your core to the scaler. A smaller number means that one of them is missing, and then the size has no effect. gbc4mega65 has the shapes and the sizes.

## Files

- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`, from the type `hdmi_fit_mode_t` to the function `make_hdmi_output_rect`, and `divide_rounded` in the package body. The types `zoom_window_t` and `zoom_windows_t` in between belong to the card `feature-crop-window.md`. They do no harm if you take them along
- `M2M/vhdl/av_pipeline/digital_pipeline.vhd`
- `M2M/vhdl/av_pipeline/av_pipeline.vhd` and `M2M/vhdl/framework.vhd`
- `CORE/vhdl/globals.vhd`, the constant `HDMI_VIEW`
- only for the sizes: `CORE/vhdl/mega65.vhd` and `M2M/vhdl/top_mega65-r3.vhd` to `M2M/vhdl/top_mega65-r6.vhd`

## How to take it over

The template calculates the rectangles from its table of the HDMI modes. So take the card `feature-hdmi-mode-table.md` together with this one, in one commit.

1. Take the types, constants and functions in `video_modes_pkg.vhd`.
2. In `digital_pipeline.vhd`, take the generic `G_HDMI_VIEW`, the port `hdmi_view_size_i`, everything from the type `hdmi_output_rect_table_t` to the constant `C_HDMI_CROPPED_RECTS_3`, and the signals `hdmi_cropped_rect` and `hdmi_output_rect`. Then replace the assertions and the four long assignments of `hdmi_hmin`, `hdmi_hmax`, `hdmi_vmin` and `hdmi_vmax` by the block that begins with the two `generate` parts for `hdmi_cropped_rect` and ends with the new, short assignments.
3. Lead the setting through `framework.vhd` and `av_pipeline.vhd` with the lines of the table below. All generics and input ports here have defaults. So if a line with `=>` is missing, or the two `generate` blocks, the core builds without an error and ignores `HDMI_VIEW` or the size. The same is true for the `=>` lines of the board tops in step 4. If the declaration of a generic, a port or the signal is missing, the build stops with an error at the line that uses it.

```
framework.vhd     port                              qnice_hdmi_view_size_i
                  generic map of i_av_pipeline      G_HDMI_VIEW            => HDMI_VIEW
                  port map of i_av_pipeline         qnice_hdmi_view_size_i => qnice_hdmi_view_size_i
av_pipeline.vhd   generic                           G_HDMI_VIEW
                  port                              qnice_hdmi_view_size_i
                  signal                            hdmi_view_size
                  two generate blocks               gen_hdmi_view_size and gen_legacy_view_size
                  generic map of i_digital_pipeline G_HDMI_VIEW            => G_HDMI_VIEW
                  port map of i_digital_pipeline    hdmi_view_size_i       => hdmi_view_size
```

4. If you want the sizes, add the port `qnice_hdmi_view_size_o` to `mega65.vhd`. Then each of the four board tops needs three lines: the signal `qnice_hdmi_view_size`, `qnice_hdmi_view_size_i => qnice_hdmi_view_size` in the port map of `i_framework`, and `qnice_hdmi_view_size_o => qnice_hdmi_view_size` in the port map of `MEGA65_Core`. If you do not want the sizes, leave the board tops alone.
5. Set `HDMI_VIEW`. The first shape is the one of the normal view, the second one belongs to the cropped view, and the list has the sizes. This is the setting of the Game Boy core:

```vhdl
constant HDMI_VIEW            : hdmi_view_cfg_t :=
   make_hdmi_view_cfg(
      C_HDMI_FIT_4_3,
      C_HDMI_FIT_10_9,
      (0 => C_HDMI_SCALE_FULL,
       1 => make_hdmi_scale(9, 14),
       2 => make_hdmi_scale(4, 5),
       3 => C_HDMI_SCALE_FULL));
```

6. Drive `qnice_zoom_crop_o` and `qnice_hdmi_view_size_o` from the lines of your menu. The value of the second one is the number of the size in the list. No size may be larger than 1/1. And no size may be smaller than the window of the cropped view, neither in columns nor in rows: the scaler only makes pictures larger, so HDMI would show the left upper part of the window and drop the rest. This depends on the HDMI mode. A window of 720 columns, for example, has no smaller size in 720x576 and 720x480. The function `make_zoom_fits` in `mega65.vhd` of the template calculates which size is large enough in which mode, and the process `p_menu_qnice` sends 0 for the others.

What to look out for:

- `C_HDMI_VIEW_LEGACY` keeps the shapes that the seven HDMI modes of M2M V2.0.1 have. The only difference is that the normal view in the mode 576p 5:4 has 540 rows instead of 541.
- `HDMI_ZOOM_WINDOWS` in `globals.vhd` decides which part of the picture the cropped view shows, see the card `feature-crop-window.md`. In a core without it, `crop.vhd` has the borders of a C64 as constants.
- If your core has HDMI modes of its own, as C64MEGA65 has, each of them needs a name in `video_mode_type` and a row in `C_VIDEO_MODES`. The row says for which display the mode is made: 16:9, 4:3 or 5:4. The rectangles of both views follow from it.
- This feature sets the rectangle on the screen that the scaler fills, `hmin` to `vmax` in `digital_pipeline.vhd`. If your core moves that rectangle, add the movement behind its selection. If it moves the picture inside of the rectangle, there is nothing to do. AExp does it that way: it changes the part of the input that the scaler reads, `himin` to `vimax`.

## Test

`python3 run_tests.py hdmi-modes` (nvc, seconds). It checks the rectangle of both views and of all four sizes in every HDMI mode, once with `C_HDMI_VIEW_LEGACY` and once with a view of 4:3 and 10:9. It puts these two settings in the place of yours. So after the build, look at each view in each HDMI mode.

This is the suite of `feature-hdmi-mode-table.md`, and it compares your core with the fifteen modes of the template. The section "Test" of that card says what your core needs for it. With less the bench does not compile, or the suite says FAIL although your change is right.

## Origin

MiSTer2MEGA65, commits `627446d` and `ff1f248` (2026-07-20) by sy2002, made for the Game Boy core.
