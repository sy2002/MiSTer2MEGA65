# VGA sync pulses like those of a PC

- Kind: feature
- Area: video
- Size: M

## What you get

The scandoubler turns the 15 kHz picture of an old machine into a 31 kHz picture for a VGA monitor. Each line of it has a horizontal sync pulse (HS), and each picture has a vertical one (VS). The length of these pulses comes from the old machine and often fits no PC mode. Some monitors then take the signal for a television signal and show wrong colors.

`vga_sync_reshaper.vhd` gives the pulses the length and the polarity of a real PC mode. The start of each pulse, the length of the lines and frames, and the colors do not change. It works only in the VGA mode "Standard", which means with the scandoubler on. Both 15 kHz modes and HDMI keep the original pulses.

## Who needs it

A core whose picture has wrong colors on a monitor in VGA "Standard", or no picture, while the 15 kHz modes and HDMI are right.

The Game Boy core is the example. A BenQ GL2780 took its signal for `480p@60` and showed everything with a magenta cast. With the pulses of 640x480 at 60 Hz the monitor reports `640x480 at 60Hz`, and the colors are right. Issue #24 describes an arcade core that is "too pink" in the same mode. Nobody has tested whether this feature helps there.

## Does your core have it?

Run this in the root of your core:

```
grep -n -E "^constant VGA_STD_SYNC|G_VGA_STD_SYNC *=>" CORE/vhdl/globals.vhd M2M/vhdl/framework.vhd M2M/vhdl/av_pipeline/av_pipeline.vhd
grep -n -E "sync_reshape_en *<=" M2M/vhdl/av_pipeline/analog_pipeline.vhd
```

You have it if the first command prints one line for each of its three files and the second one prints a line too. If one of these lines is missing, the setting has no effect. If `globals.vhd` sets `C_VGA_SYNC_RESHAPER_OFF`, it is there but switched off. No output means that you do not have it. gbc4mega65 has it.

## Files

- `M2M/vhdl/av_pipeline/vga_sync_reshaper.vhd`, a new file
- `M2M/vhdl/av_pipeline/video_modes_pkg.vhd`, from the type `vga_sync_reshaper_cfg_t` to the function `make_vga_sync_reshaper_cfg`
- `M2M/vhdl/av_pipeline/analog_pipeline.vhd`, `M2M/vhdl/av_pipeline/av_pipeline.vhd` and `M2M/vhdl/framework.vhd`, the generic `G_VGA_STD_SYNC`
- `CORE/vhdl/globals.vhd`, the constant `VGA_STD_SYNC`
- `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`

## How to take it over

1. Copy `vga_sync_reshaper.vhd` and add it to all four Vivado projects, written like its neighbor `analog_pipeline.vhd`.
2. Take the types, the constants and the function in `video_modes_pkg.vhd`. The function has a declaration in the package and its code in the package body.
3. Lead the setting down to `analog_pipeline.vhd` with the lines of the table below. The board tops do not change. The generics have a default. So if a line with `=>` is missing, the core builds without an error and the reshaper stays off. If the declaration of a generic is missing, the build stops with an error at the line that uses it.

```
framework.vhd         generic map of i_av_pipeline      G_VGA_STD_SYNC => VGA_STD_SYNC
av_pipeline.vhd       generic                           G_VGA_STD_SYNC
                      generic map of i_analog_pipeline  G_VGA_STD_SYNC => G_VGA_STD_SYNC
analog_pipeline.vhd   generic                           G_VGA_STD_SYNC
```

4. In `analog_pipeline.vhd`, take the `use` line for `video_modes_pkg`, the signals `vga_hs_reshaped`, `vga_vs_reshaped` and `sync_reshape_en`, the instance `i_vga_sync_reshaper`, and the two lines that drive `vga_hs_o` and `vga_vs_o`. In the template the instance gets its pulses from the positioner of `feature-screen-center.md`, `vga_hs_pos` and `vga_vs_pos`. In a core without that card connect `hs_i` and `vs_i` to `vga_hs_ps` and `vga_vs_ps`, the outputs of the menu overlay. Also take the line that switches the reshaper on in the mode "Standard". Without it, the old pulses go through:

```vhdl
   sync_reshape_en <= video_scandoubler_i and not video_retro15kHz_i and not video_csync_i;
```

5. Switch it on in `globals.vhd`. This is the setting of the Game Boy core:

```vhdl
constant VGA_STD_SYNC : vga_sync_reshaper_cfg_t :=
   make_vga_sync_reshaper_cfg(C_VGA_SYNC_DMT_640X480_60, VIDEO_CLK_SPEED);
```

The second parameter is the frequency of your `video_clk_o` in Hz. This is not always `CORE_CLK_SPEED`: in the Game Boy core `VIDEO_CLK_SPEED` is twice as high. The function needs it to turn the length of the pulse into clock cycles. `C_VGA_SYNC_DMT_800X600_60` and `C_VGA_SYNC_DMT_1024X768_60` are two more presets.

The reshaper has to be the last stage for the sync signals. It can invert them, and the stages before it need pulses that are high while they are active. One of them makes the composite sync, which is HS and VS in one signal. If your core has a stage of its own behind the menu overlay, connect the reshaper to the output of that stage. `analog_positioner.vhd` of `feature-screen-center.md` is such a stage.

## Test

`python3 run_tests.py analog-adjust` (nvc, about a minute) checks at the VGA connector that the pulses have the length and the polarity that the reshaper is set to. It is the suite of `feature-screen-center.md`. It needs that card, `feature-line-doubler.md` and `feature-osm-scale.md`: without them it does not compile. A core that does not have them leaves it out.

The Game Boy core with the monitor above is the test on real hardware: a pulse of 256 clocks for HS, two lines for VS, both low while active. The other two presets have not been tested on hardware. Many monitors show the detected mode in their own menu, so look there first.

## Origin

MiSTer2MEGA65, commits `f702fd8` and `b5c185a` (2026-07-20) by sy2002, made for the Game Boy core (gbc4mega65, `bf70469`).
