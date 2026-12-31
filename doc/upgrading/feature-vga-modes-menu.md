# A menu for the three modes of the VGA output

- Kind: feature
- Area: video, menu
- Size: S

## What you get

The submenu `VGA: %s` with `Standard` for PC monitors, `15 kHz with HS/VS` and `15 kHz with CSYNC` for old monitors and television sets, and a help page that explains which mode fits which display. The help page also warns: a tube display for 15 kHz can be damaged by the mode Standard, and by the first seconds after power-on, which always have 31 kHz.

## Who needs it

Every core of a machine with 15 kHz video. That is nearly every home computer and console up to the middle of the 1980s. A core whose picture has 31 kHz by itself has no use for it.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'qnice_(scandoubler|retro15kHz|csync)_o *<=' CORE/vhdl/mega65.vhd
```

A constant (`'0'` or `'1'`) behind all three: you do not have it. Expressions with a bit of the menu, or `C_VGA_MODES`: you have it.

## Files

- `CORE/vhdl/config.vhd`: the submenu, the group `OPTM_G_VGA`, the page `HELP_3` and the line `About & Help`
- `CORE/vhdl/mega65.vhd`: `C_MENU_VGA_...`, `C_VGA_LINES`, `C_VGA_MODES`, the registers `qnice_vga_line` and `main_vga_line`
- `CORE/vhdl/main.vhd`: the input `video_retro15khz_i` and the calculation of `video_ce_ovl_o`
- `CORE/vhdl/tests/menu_wiring/`: the test. `CORE/vhdl/tests/demo_vga/` tests the picture of the demo core

## How to take it over

1. `config.vhd`: copy the 11 lines of the submenu, from `VGA: %s` to its `Back to main menu`, into `OPTM_ITEMS` and `OPTM_GROUPS`. Define the group `OPTM_G_VGA` with a free number. Add 11 to `OPTM_SIZE`. In the main menu the submenu is one line, so check `OPTM_DY`. The settings file on the SD card has to be made anew, because its size is `OPTM_SIZE`.
2. `mega65.vhd`: move all `C_MENU_*` constants of the lines behind the new ones, and add the three new constants. Check `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm`: the menu got longer.
3. `mega65.vhd`: the three modes set three signals.

| Menu line | `qnice_scandoubler_o` | `qnice_retro15kHz_o` | `qnice_csync_o` | Pins of the VGA connector |
| --- | --- | --- | --- | --- |
| `Standard` (default) | `'1'` | `'0'` | `'0'` | 31 kHz, HSync on pin 13, VSync on pin 14 |
| `15 kHz with HS/VS` | `'0'` | `'1'` | `'0'` | 15 kHz, HSync on pin 13, VSync on pin 14 |
| `15 kHz with CSYNC` | `'0'` | `'1'` | `'1'` | 15 kHz, composite sync on pin 13, pin 14 always high |

   The template keeps them in the table `C_VGA_MODES` and selects the row with the function `selected_line` of `fix-video-mode-decoder.md`. Take that card first and completely, also for the HDMI modes: the first test below checks its change as well.

4. `main.vhd`: `video_ce_ovl_o` needs to know whether VGA gets 15 kHz, in the clock domain of the core. So `mega65.vhd` decodes the menu a second time with `main_osm_control_i`, and `main.vhd` gets the input `video_retro15khz_i`. A visible line has to contain at least `VGA_DX` pulses of `video_ce_ovl_o`. With 15 kHz a line lasts twice as long as in the mode Standard, so the distance of the pulses is twice as large. Calculate both distances with the clock of your core: the comment in `main.vhd` does it for 54 MHz and 720 pixels. If the pulses come too rarely, the menu gets smaller, and if they come too often, it covers only a part of the picture.
5. The scandoubler needs `VGA_LINEDOUBLER` in `globals.vhd` to fit to your clock: see `feature-line-doubler.md`.
6. Tell your users three things on a help page. A tube display for 15 kHz must never be connected in the mode Standard. After each power-on VGA sends 31 kHz until the firmware has read the settings from the SD card, whatever the user has saved: this takes at least two seconds (`SD_WAIT` in `M2M/rom/shell_vars.asm`), and without the SD card or with a settings file of another size it stays like this. So the tube display is switched on last. And a PC monitor stays black in the 15 kHz modes, so that the user has to go back with the menu on HDMI.

## Test

- `CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` (nvc, seconds): the three signals and the distance of the pulses for each line. It also goes through the lines of the HDMI modes. If your core still decodes them with a chain of `when ... else`, the test says FAIL (`from ... to ...: mode is ... in between`), although your three VGA modes are right.
- `CORE/vhdl/tests/demo_vga/check_demo_vga.py quick` (nvc and Icarus Verilog, a few minutes): the picture of the demo core through `main.vhd`, the scandoubler and the overlay to the pins, in all three modes and with a switch from one to the other while the picture runs. It compares each pixel, the pulses on the pins 13 and 14, and a menu that fills the whole picture. This is a test of the demo core only: it compiles its game and the `main.vhd` of the template, and it knows the colors of the ball and the paddle. In your core leave it out and use the first test.

The card `fix-video-mode-decoder.md` lists the tools that the first test needs, and what you change in it for your menu.

Not tested: a real monitor.

## Origin

C64MEGA65, AExp (Amiga 500) and gbc4mega65 (Game Boy Color) have the same three lines and the same three signals. Issue #63. The table, the registers and the tests are new.
