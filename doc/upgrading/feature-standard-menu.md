# The menu lines that every core should offer

- Kind: feature
- Area: menu
- Size: M

## What you get

The settings for picture and sound that a user of the MEGA65 knows from the other cores, with the same names, in the same order and with the same defaults: the display mode of HDMI, how the core and HDMI keep step, the filter, the zoom with its sizes, the three modes of VGA, the volume, the stereo mix, the audio improvements, DVI and the size of the menu. The template has the hardware and the firmware for all of them. This card is about the menu: which lines, in which submenu, and which wire belongs to which line.

The menu of the demo core has them all, as an example that a test walks through line by line.

## Who needs it

Every core. A machine with 60 Hz has other display modes, and a machine with 31 kHz leaves out the menu for VGA.

## Does your core have it?

Run this in the root of your core:

```
grep -nE '^ *" ?(HDMI|Filter|VGA|Volume|Stereo|OSM): ?%s' CORE/vhdl/config.vhd
grep -nE '^ *" ?(Sync|Zoom-in|Audio improvements|DVI|Size)' CORE/vhdl/config.vhd
```

Compare the output with the table below. The C64 core calls some of them "HDMI Frame Sync", and AExp and gbc4mega65 have two submenus with the name `HDMI: %s`.

## Files

- `CORE/vhdl/config.vhd`: `OPTM_ITEMS`, `OPTM_GROUPS`, the constants `OPTM_G_...`, `OPTM_SIZE`, `OPTM_DX`, `OPTM_DY`, `ASCAL_USAGE`, the help pages `HELP_2` and `HELP_3`
- `CORE/vhdl/mega65.vhd`: the constants and subtypes `C_MENU_...`, the lists `C_HDMI_...`, `C_ZOOM_LINES` and `C_VGA_...`, the table `C_ZOOM_FITS`, the processes `p_menu_qnice` and `p_menu_main`, the outputs `qnice_...`, the instance `i_audio_volume`
- `CORE/vhdl/globals.vhd`: `HDMI_VIEW`
- `CORE/m2m-rom/m2m-rom.asm`: `SUBMENU_SUMMARY`, `PREP_START`, `OSM_SEL_POST`, `HDMI_FILTERS`, `MENU_HEAP_SIZE`, `HEAP_SIZE`
- `CORE/m2m-rom/warning_windows.asm`: the window for "Sync: Raw"
- `CORE/m2m-rom/shortcut_keys.asm`: the keys for the volume
- `CORE/tests/demo_menu/`, `CORE/vhdl/tests/menu_wiring/`: the tests

## How to take it over

1. Take the features whose lines you want. Each has a card of its own:

| Lines | Default | Wire or firmware | Card |
| --- | --- | --- | --- |
| `HDMI: %s`, the display modes | 720p with the frequency of the machine | `qnice_video_mode_o` | `feature-ntsc-hdmi-modes.md`, `fix-video-mode-decoder.md` |
| `Sync: Off`, `Sync: Flicker-free` | Flicker-free | `qnice_flicker_free` for `p_core_speed` | `feature-flicker-free.md` |
| `Sync: Raw` | | `video_mode_raw` in front of `qnice_video_mode_o` | `feature-hdmi-genlock.md`, `feature-warning-windows.md` |
| `Filter: %s`, eight filters | Lanczos | firmware: `HDMI_FILTERS`, `ASCAL_USAGE` is 1 | `feature-hdmi-filters.md` |
| `Zoom-in` | off | `qnice_zoom_crop_o` | `feature-crop-window.md` |
| `Size: 100%`, `90%`, `80%` | 100% | `qnice_hdmi_view_size_o`, `HDMI_VIEW`, `C_ZOOM_FITS` (step 3) | `feature-hdmi-view.md` |
| `VGA: %s`, three modes | Standard | `qnice_scandoubler_o`, `qnice_retro15kHz_o`, `qnice_csync_o` | `feature-vga-modes-menu.md` |
| `Volume: %s`, 21 steps | 100% | `volume_menu_i` of `audio_volume.vhd` | `feature-volume-stereo.md` |
| `Full Stereo` to `Mono` | Full Stereo | `stereo_menu_i` of `audio_volume.vhd` | `feature-volume-stereo.md` |
| `Audio improvements` | off | `qnice_audio_filter_o` | |
| `DVI (no sound)` | off | `qnice_dvi_o` | |
| `OSM: %s`, nine sizes | 100% | `qnice_osm_cfg_scaling_o` | `feature-osm-scaling-menu.md` |

2. Copy the lines from `OPTM_ITEMS` and `OPTM_GROUPS` of the template, with their `OPTM_G_...` constants. Give the constants numbers that are free in your menu. Raise `OPTM_SIZE`, and make a new settings file with `M2M/tools/make_config.sh`. `OPTM_DX` has to be at least 25, because `HDMI: 720p 59.94 Hz 16:9` is the longest line of the main menu. In a narrower menu the Shell shortens it.
3. **The sizes of the zoom.** The scaler only makes pictures larger. A size that has fewer columns or rows than the window of "Zoom-in" cuts off the right or the lower part of the picture. In 576p and 480p the picture on HDMI is never wider than 720 columns, so the demo core has its smaller sizes only with 720p, and 90% with 800x600: the table `C_ZOOM_FITS` in `mega65.vhd` says which size is large enough in which mode, and `p_menu_qnice` sends the number 0, the full size, for all others. Take both, and write into the help page which modes have the sizes. The table is calculated from `HDMI_VIEW` and `HDMI_ZOOM_WINDOWS`.
4. **Two lists of display modes.** A machine that knows only one frequency has one list, and needs neither "50 Hz" and "60 Hz" nor a dependency. A machine with PAL and NTSC takes its own line for this choice as the mother: the demo core uses `OPTM_DEP(OPTM_G_HDMI_Rate, 0)` and `(OPTM_G_HDMI_Rate, 1)`, see `feature-osm-deps.md`. Each list is a group of its own, so each one remembers its choice.
5. **A hidden line keeps its bit.** So `p_menu_qnice` in `mega65.vhd` asks for "60 Hz" first, and only then for "Sync: Raw" and "Sync: Flicker-free". Without this order a core with 50 pictures per second would switch HDMI to a raw mode with 60 Hz. The hardware does not refuse it, and a display may lose the signal. Offer the two "Sync" lines only with the modes that have the frame rate of your machine.
6. **The text behind `HDMI:` in the main menu.** The Shell shows the first choice of the submenu, and in the demo core this is "50 Hz" or "60 Hz". `SUBMENU_SUMMARY` returns 0 in `R8` and a pointer to the line "60 Hz" in `R9`: then the Shell starts to look behind this line and finds the display mode. It skips hidden lines. If the display modes are the first choice of your submenu, you do not need this. For `Volume: %s` the routine returns the complete text ` Volume: Mute` while 0% is selected.
7. **Constants.** Write the constants `C_MENU_...` with the text of the line in the comment. `python3 M2M/tools/check_menu.py --strict` then finds each number that is wrong, and it calculates `OPTM_DY`, `MENU_HEAP_SIZE` and `HEAP_SIZE`. The submenu of the volume is the highest view: 30 lines with the stereo mix inside. With `VGA_DY` below 512 it does not fit, so take steps of 10% there.
8. Write the numbers of your machine into the texts: the frame rate in the window for "Sync: Raw", and the speed and the time between two tear lines in the help page for HDMI.
9. The keys for the volume, F13 and F14 (Shift and F13), are `SC_VOLUME` in `shortcut_keys.asm`. The routine needs the constants `C_MENU_VOLUME_100` and `C_MENU_VOLUME_0`, and the lines between them in steps of 5%. The machinery is in `feature-keyboard-shortcuts.md`.
10. Change the tables of the two tests to your lines, also the size and the shape of your picture.

## Test

- `python3 run_tests.py menu-wiring` (nvc, seconds) selects each line and compares the ports of `MEGA65_Core` with its text. For HDMI it tries all 90 combinations of the frequency, the two lists and "Sync", and it compares the size and the shape of the picture in each mode with and without the zoom.
- `python3 run_tests.py demo-menu` (QNICE emulator, GHDL and a C compiler, about a minute): the complete firmware runs, a user selects each line, closes the menu and starts the core again. Each picture of the menu, all bits and the settings file are compared with a model of the menu.
- `python3 run_tests.py menu-rules` for the numbers.

Not tested: hardware. The display modes, the filters, the volume and VGA have benches of their own, see their cards.

## Origin

The order and the names come from the C64 core (C64MEGA65) by MJoergen and sy2002, the filters, the volume and the size of the menu also from AExp and gbc4mega65 by sy2002. The three cores agree on 720p, flicker-free, the eight filters, the three modes of VGA, the size of the menu and the volume. The sizes of the zoom come from gbc4mega65.
