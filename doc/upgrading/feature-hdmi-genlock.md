# Raw HDMI modes: HDMI follows the machine, and the machine keeps its exact speed

- Kind: feature
- Area: video
- Size: L

## What you get

A machine rarely makes exactly the 50.000 or 59.940 pictures per second of an HDMI mode. If nobody does anything about it, a tear line wanders through the picture every few seconds. "Flicker-free" bends the speed of the machine until it fits. The raw modes do it the other way round: the machine runs at its own speed, and the HDMI signal gets the frame rate of the machine. There is no tear line, and the HDMI picture is about 2 ms behind the machine.

The part that does this is the genlock. The scaler has one frame buffer, so the HDMI side has to read each line a little after the core has written it. Once per frame the genlock measures how far the HDMI picture is behind, and it makes 16 lines of the vertical back porch a little longer, as much as the picture has to fall back.

Two cases have their own solution, because the simple rule would fail there:

- **Interlace.** The two fields of an interlaced picture have different lengths, for example 312 and 313 lines. The genlock follows only every second field and spreads the correction over two HDMI frames. So all HDMI frames have the same length.
- **A picture that does not fill the HDMI frame**, for example the smaller sizes of `HDMI_VIEW`. The HDMI side reads it in less time than the core needs to write it, and would overtake the core on the way down. The genlock measures how long the core writes and starts the HDMI picture later, just as much as needed.

Not every display accepts a frame rate that is a little off. So a raw mode is an offer in the menu and never the default.

## Who needs it

Cores whose users want the exact speed of the original machine, or a VGA monitor next to HDMI: "flicker-free" changes the frame rate of VGA in jumps, and some monitors flicker when it does.

A core with only one clock can use the raw modes, too. "Flicker-free" needs two.

## Does your core have it?

```
ls M2M/vhdl/av_pipeline/hdmi_genlock_ref.vhd
```

No such file: your core does not have it. C64MEGA65 has the genlock without `hdmi_genlock_ref.vhd`: it does not know interlace and small pictures, and it holds the lock only if the two frame lengths differ by less than 1024 pixel clocks.

```
grep -n "htotal .*=> hdmi_ascal_htotal" M2M/vhdl/av_pipeline/digital_pipeline.vhd
```

No line, although the file above is there: the genlock is in your core, but the scaler does not listen to it.

## Files

- `M2M/vhdl/av_pipeline/hdmi_genlock_ref.vhd` (what the genlock has to know about the core)
- `M2M/vhdl/av_pipeline/hdmi_genlock.vhd` (the control loop)
- `M2M/vhdl/av_pipeline/digital_pipeline.vhd` (`p_video_from_core` to `hdmi_ascal_htotal`, the check `gen_assert_genlock`, `htotal` of the scaler)
- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd` (`GENLOCK` in the table of modes, the raw modes, `video_mode_raw`, `CLK_SEL` with 4 bits)
- `M2M/vhdl/controllers/HDMI/video_out_clock.vhd` (`sel` with 4 bits, a second table, the synchronized selector)
- `M2M/vhdl/framework.vhd` (`qnice_clk_sel` with 4 bits)
- `M2M/common.xdc` (clock uncertainty of `hdmi_clk`)
- `CORE/CORE-R3.xpr` to `CORE-R6.xpr` (the two new files)
- `M2M/tools/mmcm_tables.py`
- `M2M/vhdl/tests/hdmi/`, `M2M/vhdl/tests/hdmi_genlock/`, `M2M/vhdl/tests/video_out_clock/`

## How to take it over

1. Take the cards `feature-hdmi-mode-table.md`, `feature-ntsc-hdmi-modes.md` and `feature-interlace.md` first.
2. `video_out_clock.vhd`: `sel`, `sel_s` and `sel_prev` get one bit more, and so does the synchronizer `SYNC1`. Add the second table function `cfg_tbl_raw` with `tbl_sel`, and bit 8 of `cfg_tbl_addr` that selects it. The state machine compares and loads `sel_s`, not `sel` (see "Good to know"). In `framework.vhd`, `qnice_clk_sel` gets 4 bits.
3. `video_modes_pkg.vhd`: `CLK_SEL` gets a fourth bit in the record type and in every timing record. The old codes get a `0` in front. Every row of `C_VIDEO_MODES` gets the field `GENLOCK`: `false` for your modes. Add the names and rows of the raw modes and the function `video_mode_raw`.
4. Copy `hdmi_genlock.vhd` and `hdmi_genlock_ref.vhd` and add both to all Vivado projects.
5. `digital_pipeline.vhd`: take the block from the process `p_video_from_core` to the assignment of `hdmi_ascal_htotal`, the signals from `video_vs_d` to `hdmi_ascal_htotal`, the constants `C_PICTURE`, `C_DE` and `C_FIELD`, and the check `gen_assert_genlock`. The signal `hdmi_htotal` becomes a `natural range 0 to 4095`. Connect `hdmi_ascal_htotal` to `htotal` of the scaler.
6. If your core crops the picture on its way into the scaler and not in `crop.vhd` (AExp does it with `vimin` and `vimax` of the scaler), `p_video_from_core` has to see the cropped picture: `C_PICTURE` and `C_DE` may only become `'1'` for pixels that the scaler writes. Otherwise the HDMI side starts too early, and with more than about 30 lines cut off at the top, it overtakes the core there.
7. `common.xdc`: take the line with `set_clock_uncertainty`. It has to stand behind the line that creates `hdmi_clk`.
8. Choose the timing of your raw modes, see below.
9. The menu: an item "Raw" next to "Off" and "Flicker-free" in one group. In the demo core these are the three lines "Sync", with a warning window in front of "Sync: Raw" (`feature-standard-menu.md`, `feature-warning-windows.md`). In `CORE/vhdl/mega65.vhd`, select the display mode as before and send `qnice_video_mode_o <= video_mode_raw(mode)` while "Raw" is on. If your core has "flicker-free", "Raw" has to switch it off: the core must stay on its original clock. Use a raw mode only for a machine whose frame rate it fits. A machine with 50 pictures per second in a raw mode with 60 is not refused: the genlock would stretch every frame by another amount, and a display may lose the signal.

### The timing of your raw modes

Calculate the length of a frame of your core in pixel clocks of the HDMI mode: `pixel clock / frame rate of the core`. The HDMI frame, `H total x V total`, must not be longer than this, because the genlock can only make frames longer. It may be up to about 3000 pixel clocks shorter. The nearer, the better: the difference is what the genlock adds to every frame, and a display may dislike longer lines.

The six raw modes of the template use the standard timings (`C_HDMI_720p_5994_RAW` is 720p at 60 Hz with the sync polarity of `C_HDMI_720p_5994`). They fit cores with these frame rates:

| Raw mode | Timing | Frame rate of the core |
| --- | --- | --- |
| `C_VIDEO_HDMI_16_9_50_RAW` | `C_HDMI_720p_50` | 49.90 to 50.00 Hz |
| `C_VIDEO_HDMI_4_3_50_RAW`, `C_VIDEO_HDMI_5_4_50_RAW` | `C_HDMI_576p_50` | 49.73 to 50.00 Hz |
| `C_VIDEO_HDMI_16_9_5994_RAW` | `C_HDMI_720p_5994_RAW` | 59.86 to 60.00 Hz |
| `C_VIDEO_HDMI_720_5994_RAW`, `C_VIDEO_HDMI_5_4_5994_RAW` | `C_HDMI_720x480p_5994` | 59.55 to 59.94 Hz |

If your core is outside of a range, write a timing record of its own into the row:

- **576p and 480p:** add or remove a line of the vertical blanking. One line is 864 or 858 pixel clocks. Often this fits exactly, because a line of these modes is half as long as a line of a machine with 15 kHz.
- **720p:** take a pixel clock a little above `H total x V total x frame rate of the core`. `M2M/tools/mmcm_tables.py find <MHz>` shows what the clock generator can do, and `gen` writes the table. The selectors `1011` to `1111` are free. Write the exact clock into `CLK_KHZ`, `CTS_FRAC_N` and `CTS_FRAC_D`, otherwise the sound clicks.
- The vertical back porch needs at least 20 lines. The suite `hdmi-modes` checks it, and so does an assertion in `digital_pipeline.vhd`. Every simulation evaluates it. Vivado evaluates it and stops the build only if your projects have the option `-assert`, see `tool-synth-assertions.md`.
- Keep the clock at 74.444 MHz or below. Vivado times the design at 74.25 MHz, and the clock uncertainty covers no more than this.

An example, the C64 in PAL: 50.124 frames per second. In 576p, 864 x 624 pixel clocks at 27.0238 MHz (selector `1001`) are exactly one frame of the C64. In 720p, 1980 x 750 pixel clocks need 74.4346 MHz, which the clock generator cannot make. The next clock above is 74.4444 MHz (selector `1000`), and the genlock adds 197 pixel clocks per frame. In NTSC (59.826 Hz) the numbers are 858 x 526 at 27 MHz, and 1650 x 750 at 74.0625 MHz (selector `1010`) with 463 pixel clocks per frame.

If the machine switches between interlaced and progressive pictures, its frame rate changes by half a line. The raw mode has to fit both.

What fails without a message:

- The line `htotal => hdmi_ascal_htotal` at the scaler. Without it everything builds, and the raw modes tear like the others.
- `GENLOCK => true` in the row of a raw mode. With `false` it is the same as the normal mode.
- The fourth bit of `sel` in the port map of `SYNC1` in `video_out_clock.vhd`. If you raise `G_DATA_SIZE` and forget one of the two lines, a tool may only warn, and `sel_s(3)` never changes. `python3 run_tests.py pixel-clock-tables` finds it.
- The limit in `tbl_sel` of `video_out_clock.vhd` (`unsigned(s) > 10`). A new table needs a higher one: with `1011`, it is 11. Without this step the core builds, and the new selector loads 74.25 MHz. `python3 run_tests.py pixel-clock-tables` finds it.
- The two new files in the Vivado projects of all boards. The suite `vivado-projects` finds a board that you forgot.

Good to know:

- After a change (switching to raw, another display mode, a reset of the core) the HDMI picture has to find its place, and a tear line can wander through once. This takes less than `H total x V total / (4080 - difference)` frames. With a difference of 0 it is up to 6.5 seconds in 720p and 2.5 in 576p, with a difference of 2376 up to 15.5 seconds.
- The selector of the pixel clock comes from another clock domain, bit by bit. A state machine that looks at `sel` itself can catch a mixture of the old and the new code, for example `0011` on the way from `0001` to `0010`, and that is a clock of 148.5 MHz.
- The thresholds of "flicker-free" have nothing to do with the genlock.

## Test

`python3 run_tests.py genlock-picture hdmi-genlock pixel-clock-tables hdmi-modes` (nvc). `genlock-picture` sends pictures through `framework.vhd`, the real genlock and the real scaler in a small HDMI mode and checks that each HDMI frame shows exactly one picture of the core, also interlaced, cropped and in a small size. `hdmi-genlock` compares the genlock with a model of its control law. The suites of the group `long` do the same with all timings and in full size.

Besides the cards of step 1, `genlock-picture` needs `feature-crop-window.md`, because it puts windows of its own into `HDMI_ZOOM_WINDOWS`. `hdmi-modes` needs the assignment of `hdmi_shift` from step 2 of `fix-osm-rows-fit.md`.

On hardware: look at something that scrolls sideways for some minutes, listen for clicks in the sound, and try each raw mode on more than one display.

## Origin

C64MEGA65, issues #184 and #148 of that core, commits `7d6daee5`, `4eab4447`, `b9c23a00`, `17d61be3`, `3f2e96a2`, `70e6b26b` and `4297ea7f`. One tester confirmed the raw modes of the C64 on hardware. Interlace, small pictures and the synchronized selector are new in the template, and they have only been simulated.
