# The window of "Zoom-in" is a setting of the core

- Kind: feature
- Area: video
- Size: M

## What you get

"Zoom-in" shows only a part of the core's picture on HDMI, so that borders do not waste space on a wide display. Which part this is stands in `HDMI_ZOOM_WINDOWS` in `CORE/vhdl/globals.vhd`: how many pixels and lines are cut off, and how many are left.

There are two windows, and the core can switch between them with `qnice_zoom_window_o`. A machine needs this if its picture has another position in NTSC than in PAL. If both windows are equal, the switch disappears from the hardware.

Without it the window is a set of constants inside of `crop.vhd` that fits a PAL C64. Every other core shows the wrong part of its picture or has to change `crop.vhd`.

## Who needs it

Every core that offers "Zoom-in" and is not a PAL C64.

## Does your core have it?

```
grep -n -E "^constant HDMI_ZOOM_WINDOWS|=> *HDMI_ZOOM_WINDOWS" CORE/vhdl/globals.vhd M2M/vhdl/framework.vhd
grep -c -E "qnice_zoom_window_[io] *=>" M2M/vhdl/framework.vhd M2M/vhdl/top_mega65-r*.vhd
```

The first command is about the window. You have it if it prints one line for each of the two files. If it prints nothing, your core does not have it.

The second command is about the switch between the two windows. It counts the lines that lead the selector from your core to the picture. You have the switch if it prints 1 for `framework.vhd` and 2 for each board top. A smaller number means that a line is missing, and then HDMI always shows the first window.

## Files

- `M2M/vhdl/av_pipeline/crop.vhd`
- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd` (the types `zoom_window_t` and `zoom_windows_t`)
- `M2M/vhdl/av_pipeline/av_pipeline.vhd`, `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd` (the selector)
- `CORE/vhdl/globals.vhd`, `CORE/vhdl/mega65.vhd`
- `M2M/vhdl/tests/hdmi/`

## How to take it over

1. If your core changed the constants in `crop.vhd`, note them down first. The new numbers are `LEFT = LEFT_BORDER_IN - LEFT_BORDER_NEW`, `TOP = TOP_BORDER_IN - TOP_BORDER_NEW`, `WIDTH = LEFT_BORDER_NEW + IMAGE_SIZE_X + RIGHT_BORDER_NEW` and `HEIGHT = TOP_BORDER_NEW + IMAGE_SIZE_Y + BOTTOM_BORDER_NEW`.
2. Take the changes of the files above. This table has every line that is needed besides `crop.vhd` itself, the two types and the constant in `globals.vhd`:

```
mega65.vhd        port                              qnice_zoom_window_o
                  assignment                        qnice_zoom_window_o <= ...
board tops        signal                            qnice_zoom_window
                  port map of i_framework           qnice_zoom_window_i => qnice_zoom_window
                  port map of MEGA65_Core           qnice_zoom_window_o => qnice_zoom_window
framework.vhd     port                              qnice_zoom_window_i
                  generic map of i_av_pipeline      G_ZOOM_WINDOWS      => HDMI_ZOOM_WINDOWS
                  port map of i_av_pipeline         qnice_zoom_window_i => qnice_zoom_window_i
av_pipeline.vhd   generic                           G_ZOOM_WINDOWS
                  port                              qnice_zoom_window_i
                  signal                            video_zoom_window
                  two generate blocks               gen_zoom_window and gen_one_zoom_window
                  generic map of i_crop             G_WINDOWS           => G_ZOOM_WINDOWS
                  port map of i_crop                video_window_i      => video_zoom_window
```

The lines with `qnice_zoom_window_i =>` and `qnice_zoom_window_o =>`, the assignment and the two `generate` blocks fail without a message: if one of them is missing, the core builds, and HDMI always shows the first window. If another line is missing, the build stops. A core with one window leaves `qnice_zoom_window_o` at `'0'` and writes the same numbers twice.

3. Mind the line count at the top. `TOP` is the number of lines that are cut off, plus 1 if your core ends the vertical blanking before the horizontal blanking of the first visible line. Both orders exist: the demo core ends them together, the C64 and the Game Boy core end the vertical one first. If you are not sure, simulate your video output or compare the first line on the screen with the picture without zoom.
4. The numbers count the pixels of the core itself (`video_ce_o`), before the scandoubler.

Examples:

| Core | `LEFT` | `TOP` | `WIDTH` | `HEIGHT` |
| --- | --- | --- | --- | --- |
| C64, PAL | 19 | 31 | 348 | 208 |
| C64, NTSC | 30 | 22 | 348 | 208 |
| Game Boy Color, 160 x 144 in the middle of 256 x 224 | 48 | 41 | 160 | 144 |
| Demo core of the template, the lower part of 720 x 288 in the shape of 16:9 | 0 | 72 | 720 | 216 |

What HDMI makes of the window, the whole frame or a real picture shape, is the second value of `HDMI_VIEW`.

## Test

`python3 run_tests.py zoom-window` (nvc, seconds). It sends a picture into `framework.vhd` and checks which pixels arrive at the scaler, for your numbers in `globals.vhd` and for two different windows, in both orders of the blanking. It starts at the ports of `framework.vhd`, so it does not see a missing line in a board top. The command above and the suite `board-tops` (card `tool-board-top-lint.md`) do. The test also uses `M2M/tools/vhdl_reader.py` of that card.

## Origin

C64MEGA65 has two windows for PAL and NTSC (commit `a6ff7622`), gbc4mega65 has its own window for the Game Boy. Both had them as constants in `crop.vhd`.
