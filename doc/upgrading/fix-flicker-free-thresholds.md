# Flicker-free without a tear line at the bottom of the screen

- Kind: fix
- Area: video
- Size: S

## What goes wrong without it

Flicker-free keeps the core a few lines in front of HDMI. The measurement `hdmi_flicker_free.vhd` compares the two only at the first line of a frame. But the distance changes on the way down, because the two sides do not need the same time for the picture. In 576p for displays with 5:4 the picture takes 540 of 625 lines, that is 86.4 percent of a frame. A machine that shows 288 of its 313 lines needs 92.0 percent. So HDMI is faster and overtakes the core on its way down. From there on it shows the picture before: a tear line across the screen that never goes away.

With the fix the measurement looks for the smallest distance of the whole frame. The two thresholds stay as they are. In a mode where HDMI is not faster, the smallest distance is at the first lines, and the core is about one line further ahead than before. In the other modes the picture on HDMI comes a little later: 1.2 milliseconds in the example, just enough for the bottom of the screen.

## Who needs it

Every core with flicker-free that offers a mode in which HDMI needs a smaller part of a frame for the picture than the machine. Calculate it for each mode: the lines of the picture divided by all lines of the raster, for HDMI and for your machine.

| HDMI mode | Part of a frame |
| --- | --- |
| 720p | 96.0% |
| 800x600 | 95.5% |
| 576p for 4:3 | 92.2% |
| 480p for 4:3 | 91.4% |
| 576p for 5:4 | 86.4% |
| 480p for 5:4 | 85.7% |

The Amiga core in PAL with 576p for 5:4 is such a case. A core with a small size in `HDMI_VIEW` needs it, too: a picture that fills half of the height needs half of the time.

## Does your core have it?

Run this in the root of your core:

```
grep -c "smallest" M2M/vhdl/hdmi_flicker_free.vhd
```

0: you do not have it. Any other number: you have it.

## Files

- `M2M/vhdl/hdmi_flicker_free.vhd`
- `M2M/vhdl/av_pipeline/av_pipeline.vhd`: only the comment above `i_hdmi_flicker_free`
- `M2M/vhdl/tests/hdmi/`: `test_flicker_free.py`, `tb_flicker_free.vhd`, `scaler_accesses.vhd`, `tb_flicker_free_picture.vhd` and the entries in `suite.json`. The test imports `stage.py` of the same folder, which comes with `feature-hdmi-mode-table.md`

## How to take it over

1. Copy `hdmi_flicker_free.vhd`. Its ports and generics are the same, so nothing else has to change. If you raised the thresholds in `av_pipeline.vhd` because of this defect, take the original ones again: `X"0000_1000"` and `X"0000_2000"`.
2. If your core uses the debug signals in this file (`dbg_...`) with a logic analyzer: they show the smallest distance of a frame now, and it is a signed number. Negative means that HDMI has overtaken the core.
3. A core that crops the picture at the scaler itself needs no change either. The measurement sees only the addresses in the frame buffer.

How long a tear line stays after a change of the HDMI mode depends on the two clocks of the core, because the distance only grows by the difference to HDMI. With 0.08 percent, as in the demo core, it takes some seconds. If the faster clock of your core is less than about 0.05 percent above HDMI, it can take minutes. An example is the C64 in NTSC, whose faster clock is only 0.0003 percent above 480p: there the distance grows by 2.6 lines per minute.

The measurement counts on the order in which the scaler works: it writes and reads a picture from the lowest address to the highest one. A core with three frame buffers (`qnice_ascal_triplebuf_o`) cannot use flicker-free, with or without this change.

## Test

`M2M/vhdl/tests/hdmi/test_flicker_free.py` (nvc) closes the loop: a core with two clocks follows the two signals. It runs a PAL and an NTSC raster in each mode of their frame rate, a small picture and an interlaced one. No frame may have a tear line, and the core has to make exactly as many pictures as HDMI. The same loop with a measurement at the first line only has to show the tear line. The scaler in this test is a model. `test_flicker_free.py picture` (about two hours) compares the model with the real scaler. It also looks whether the HDMI modes of the demo menu show all lines and columns of the demo core, most of them with and without "Zoom-in".

The test needs more than this card:

- `feature-hdmi-mode-table.md` and `feature-hdmi-view.md`. The bench takes the timing of a mode from the table `C_VIDEO_MODES` and the place of the picture from `make_hdmi_output_rect`, so without them it does not compile.
- `feature-ntsc-hdmi-modes.md`. The table `LOOPS` in `test_flicker_free.py` names each mode by its position in `video_mode_type`, and 7 and 8 are the two modes of that card. In a core without them delete the rows `NTSC, 720p 59.94 Hz` and `NTSC, 480p 59.94 Hz for 5:4` from `LOOPS`. Otherwise the test takes another mode for them and says FAIL, or it stops, although your change is right.
- `M2M/tools/cut_entity.py`, `M2M/tools/vhdl_reader.py` and `M2M/vhdl/tests/stubs/`, which `stage.py` uses. They come with `tool-board-top-lint.md`.

If your `video_mode_type` has another order, as the one of C64MEGA65 has behind its first eight modes, write your positions into the third column of `LOOPS`. The lists `PICTURES` and `ZOOMED` of `picture` have the positions in their second column, and `ZOOMED` also has the numbers of the sizes in `HDMI_VIEW` of the demo core.

Not synthesized. The new logic is two subtractions and three comparisons of 22 bits in the clock domain of the HyperRAM (100 MHz), with a register between each step.

## Origin

New in the template. The rule for the bottom of the screen comes from the C64 core (`doc/developers/hdmi-frame-sync.md`, "Known limits").
