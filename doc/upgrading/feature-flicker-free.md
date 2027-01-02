# Flicker-free: the core keeps step with HDMI

- Kind: feature
- Area: video
- Size: M

## What you get

An HDMI mode has exactly 50 or 60 pictures per second (or 59.94), and hardly any old machine has. The demo core makes 49.92, for example. The two drift against each other, and every few seconds HDMI overtakes the core in the middle of a picture. Then the upper part of the screen shows one picture and the lower part another one: a *tear line*, which you see best while something scrolls.

With this change the core has two clocks. With one of them it is a little too slow for HDMI, with the other one a little too fast. M2M measures the distance (`hr_low_i`, `hr_high_i`), and the core switches between the clocks so that the average fits exactly. No tear line appears any more. The machine becomes a fraction of a percent faster or slower, which nobody notices. A menu line switches it off, for users who want the exact speed or who use VGA.

## Who needs it

Every core with a fixed frame rate. This is the feature that new cores forget most often, because the core works without it. A machine whose programs change the frame rate cannot use it.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'hr_(low|high)_i *=' CORE/vhdl/*.vhd
```

No output: you do not have it. M2M measures, and your core ignores the result.

## Files

- `CORE/vhdl/clk.vhd`: the second MMCM `i_clk_fast`, the multiplexer, the input `core_speed_i`, the reset
- `CORE/vhdl/mega65.vhd`: the process `p_core_speed`, `qnice_flicker_free`, the instance `i_cdc_flicker_free`, `C_MENU_SYNC_FLICKER_FREE`
- `CORE/CORE.xdc` and `CORE/signoff_gates.tcl`: the timing. The second file comes with `tool-signoff-gates.md`
- `CORE/vhdl/config.vhd`: the lines "Sync: Off" and "Sync: Flicker-free" and their group `OPTM_G_Sync`
- `CORE/vhdl/tests/flicker_free/`, and `CORE/vhdl/tests/core_box.py` and `clk_models.vhd`, which it uses
- `CORE/tests/build_scripts/test_build_tcl.py`: `clock_tree`, `clock_problems` and `case_several_clocks`, which compare `CORE.xdc`, `clk.vhd` and `CORE_CLK_SPEED`

## How to take it over

1. **Calculate the frame rate of your core:** the clock divided by the clock cycles of a picture. For the demo core this is 54,000,000 / (4 x 864 x 313) = 49.920. Take the numbers from the video chip of your machine and not from a book about television: the rate of PAL is 50, but a machine without interlace has 312 or 313 lines instead of 312.5.
2. **Find the second clock.** It has to bring the frame rate to the other side of the one of HDMI. The C64 core gets along with 0.002 percent, but with 0.05 percent and more the core finds its place in seconds instead of minutes. And it should not be more than about 0.5 percent away from the original clock, so that nobody notices it. The MMCM has three free numbers: 100 MHz / `DIVCLK_DIVIDE` x `CLKFBOUT_MULT_F` / `CLKOUT0_DIVIDE_F`. The first one is a whole number, the other two go in steps of 0.125. The head of `clk.vhd` has the limits. These are the pairs of the cores:

| Core | HDMI | Original clock | Pictures per second | Second clock | Pictures per second |
| --- | --- | --- | --- | --- | --- |
| Demo core | 50 Hz | 54.000000 MHz | 49.920 | 54.128440 MHz | 50.039 |
| Amiga 500, PAL | 50 Hz | 28.375000 MHz | 49.920 | 28.437500 MHz | 50.030 |
| Game Boy Color | 60 Hz | 33.556548 MHz | 59.731 | 33.733974 MHz | 60.047 |
| C64, PAL | 50 Hz | 31.527778 MHz | 50.124 | 31.448993 MHz | 49.999 |

   For 59.94 Hz calculate with the real rates of the HDMI modes: 59.933 in 720p and 59.940 in 480p.

3. **`clk.vhd`:** a second MMCM, and a `BUFGMUX_CTRL` that selects one of the two outputs. Never use a multiplexer made of logic: it creates short pulses. Both MMCMs always run, because the `BUFGMUX_CTRL` waits for an edge of both clocks. For the same reason the reset of the core ends only when both have locked. A core with several clocks, for example one for the video chip that is twice as fast, needs a multiplexer for each of them, with the same select signal.
4. **`mega65.vhd`:** the process `p_core_speed` in the clock domain `hr_clk_i`. "Too slow" (`hr_low_i`) selects the faster clock and "too fast" (`hr_high_i`) the slower one. In the demo core the original clock is the slower one. If the original clock of your core is the faster one, as in the C64 in PAL, exchange the two values. Switched off always means the original clock.
5. **Only in a mode with the right frame rate.** The two clocks of a machine with 50 Hz cannot reach 60 pictures per second. In such a mode the measurement means nothing, and the core would jump between its clocks. So `qnice_flicker_free` is only `'1'` in the modes with 50 Hz. A core for a machine with 60 Hz lists its own modes there.
6. **The timing.** Vivado has to check the core with the faster of the two clocks. This takes three places: in `CORE.xdc` the line `set_case_analysis 1` on the register `hr_core_speed` (0, if the faster clock is the original one) and `create_generated_clock` on the MMCM of the faster clock, and in `signoff_gates.tcl` of `tool-signoff-gates.md` the period of the faster clock in `signoff_main_clk_period` and the gate for the pin of `hr_core_speed`. If your core does not have that card, look into the timing report of a build yourself: `main_clk` has to have the period of the faster clock. A wrong name in `CORE.xdc` gives only a warning, and the design is then checked with a wrong clock.
7. **`CORE_CLK_SPEED` stays the original clock.** Everything that calculates with it, like a real-time clock inside of the machine, is then wrong by the same fraction of a percent as the machine itself. A second unit that has to keep step with the core, like a simulated disk drive, has to run on the same switched clock.
8. **The menu:** a choice with the lines "Sync: Off" and "Sync: Flicker-free", which is the default. If your core has the raw modes of `feature-hdmi-genlock.md`, "Sync: Raw" is the third line. If only some of your display modes have the right frame rate, show the lines only with them, see `feature-standard-menu.md`. Tell users of VGA to switch it off if their monitor flickers: the VGA output follows the clock of the core and changes its frame rate by the same fraction of a percent.
9. Take `fix-flicker-free-thresholds.md` as well if your menu has a mode for 5:4 displays.

## Test

`CORE/vhdl/tests/flicker_free/test_core_flicker_free.py` (nvc) runs `mega65.vhd` and `clk.vhd` with a clock generator that calculates its frequencies from the generics, and with a model of the scaler: the average is 50.000 pictures per second, no frame has a tear line, and the core keeps its original clock with "Sync: Off", with "Sync: Raw", and while HDMI has 60 Hz. For another core change the numbers at the top of `test_core_flicker_free.py`: the names of the two MMCMs, the clock cycles and the lines of a picture, `SLOWDOWN` (the clock cycles of a line divided by 8), the frame rate of HDMI, and the texts of the menu lines. In `tb_core_flicker_free.vhd` change `C_RASTER`, `C_PIXEL_CLKS` and `C_LINE_TIME`. The second clock may be the slower one.

The bench also looks at three signals inside of the core: `main_locked` and `fast_locked` in the instance `clk_gen`, and `hr_core_speed` in `mega65.vhd` as a single `std_logic`. Change the bench if they have other names or another type in your core. In the three cores of the table `hr_core_speed` is `unsigned(1 downto 0)`, and the C64 core has other names for the first two. The test only knows the output `CLKOUT0` of an MMCM: `clk_models.vhd` makes no other clock, and `test_core_flicker_free.py` reads only `CLKOUT0_DIVIDE_F`. The clock of the Game Boy Color core comes from `CLKOUT1`, so such a core has to add this output to both files first.

The test needs `M2M/vhdl/tests/hdmi/scaler_accesses.vhd` (card `fix-flicker-free-thresholds.md`) and the tools of `core_box.py`, which the card `fix-video-mode-decoder.md` lists. In `CORE/vhdl/tests/static/files.txt` it needs `M2M/vhdl/cdc_stable.vhd`, which `mega65.vhd` uses for the menu line. The bench takes the timing of HDMI and the place of the picture from the table `C_VIDEO_MODES`, so your core also needs `feature-hdmi-mode-table.md` and `feature-hdmi-view.md`. `C_RASTER` has the type `raster_t`: copy this type from `video_modes_pkg.vhd` of the template into yours, and write the raster of your machine as a constant of this type. If the menu of your core has 256 bits, change the bench as the section "Test" of `fix-video-mode-decoder.md` says.

The suite `build-tcl` compares `CORE.xdc`, `clk.vhd`, `signoff_gates.tcl` and `CORE_CLK_SPEED`: see `tool-signoff-gates.md`. It fails if `set_case_analysis` selects the wrong clock, and if a core with exactly two clocks has them more than 1 percent apart.

On hardware: let something move over the whole screen for a minute, with flicker-free on and off.

Not synthesized. Three released cores use the same circuit.

## Origin

C64MEGA65, AExp (Amiga 500, issue #12 there) and gbc4mega65 (Game Boy Color). Issue #63.
