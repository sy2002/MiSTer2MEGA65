# The user chooses the size of the menu

- Kind: feature
- Area: menu, video
- Size: S

## What you get

The submenu `OSM: %s` with nine sizes from 100% to 50%. The size matters most on a tube with 15 kHz, where the menu at 100% covers almost the whole picture. The line in the main menu shows the selected size.

## Who needs it

Every core with a menu.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'qnice_osm_cfg_scaling_o *<=' CORE/vhdl/mega65.vhd
```

`(others => '1')` or another constant: you do not have it, the menu always has 100%. `qnice_osm_control_i` with a range of menu lines: you have it.

## Files

- `CORE/vhdl/config.vhd`: the submenu and the group `OPTM_G_OSM`
- `CORE/vhdl/mega65.vhd`: `C_MENU_OSM_SCALING` and `qnice_osm_cfg_scaling_o`
- `CORE/m2m-rom/m2m-rom.asm`: `MENU_HEAP_SIZE` and both values of `HEAP_SIZE`
- `CORE/vhdl/tests/menu_wiring/`: the test

## How to take it over

1. Take `feature-osm-scale.md` first. It has the renderer that draws sharp letters in all nine sizes, and the names of the sizes belong to it: with the old renderer the same nine bits are 100, 89, 80, 73, 67, 62, 57, 53 and 50%. It also keeps the last size while no line is selected. The firmware clears the old bit before it sets the new one, and without the two processes `p_video_osm_size` and `p_hdmi_osm_size` in `av_pipeline.vhd` the renderer gets a size that does not exist for a moment.
2. `config.vhd`: copy the 14 lines from `OSM: %s` to its `Back to main menu` into `OPTM_ITEMS` and `OPTM_GROUPS`, and define the group `OPTM_G_OSM`. Add 14 to `OPTM_SIZE`. In the main menu the submenu is one line, so check `OPTM_DY`. The settings file on the SD card has to be made anew.
3. `mega65.vhd`: move the `C_MENU_*` constants of the lines behind the new ones. Then

```vhdl
subtype C_MENU_OSM_SCALING is natural range <line of 50%> downto <line of 100%>;
...
qnice_osm_cfg_scaling_o <= qnice_osm_control_i(C_MENU_OSM_SCALING);
```

   The range counts down. The first of the nine lines is 100%, and it has to become bit 0. With `to` instead of `downto` the design does not compile, and with exchanged numbers the range is empty.

4. The menu needs about 190 words more of the menu heap: the text of the 14 lines, four words for each line, and `OPTM_DX` + 2 words for the `%s`, which are 27 in the demo core. If `MENU_HEAP_SIZE` is too small, everything builds, and the Shell stops when the user opens the menu for the first time. Make it larger and take the same number of words away from both values of `HEAP_SIZE`. `python3 M2M/tools/check_menu.py` (card `tool-menu-checker.md`) calculates what your menu needs, and it wants the calculation in the comment behind each `HEAP_SIZE` corrected as well.
5. On a help page recommend 88, 75, 63 or 50% for a display with 15 kHz: `feature-osm-scale.md`, step 9, has the reason. `HELP_3` of the demo core has an example.

## Test

`CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` (nvc, seconds) selects each line and compares the port with the text of the line. The card `fix-video-mode-decoder.md` lists the tools that this test needs, and what you change in it for your menu.

The test also checks the change of that card. It goes through all lines of the HDMI modes, and in a core that still decodes them with a chain of `when ... else` it says FAIL (`from ... to ...: mode is ... in between`), although your nine sizes are right. So take `fix-video-mode-decoder.md` first. Or add `"mode"` to `IN_BETWEEN_IS_HARMLESS` in `test_menu_wiring.py`: then the test only looks at the mode after the firmware has written all bits of the group.

`M2M/vhdl/tests/hdmi/test_av_wiring.py` checks that both outputs get the size and keep it while no bit is set. It needs three more cards and stops without them: see the section "Test" of `feature-osm-scale.md`.

## Origin

C64MEGA65, AExp (Amiga 500) and gbc4mega65 (Game Boy Color). Issue #63, and issue #4 with the wish for smaller letters.
