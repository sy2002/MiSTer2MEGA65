# Eight HDMI filters that a menu can offer

- Kind: feature
- Area: video
- Size: M

## What you get

The user can choose how HDMI shows the picture, while the core runs: No Filter, Sharp Bilinear, Bicubic, Smooth, Lanczos, Scanlines, CRT (S-Video) and CRT (Composite). Lanczos is the default. With a single "CRT emulation" switch there are only two choices, and "off" repeats pixels, so some columns and strokes of letters are wider than others.

`M2M$SET_FILTER` switches to one of the filters, and `M2M$SET_FLT_MENU` finds out which one is selected in the menu. `M2M/video_filters/README.md` describes the filters and their tables.

## Who needs it

Every core.

## Does your core have it?

Run this in the root of your core:

```
grep -rnE 'SET_FILTER +SYSCALL|LOAD_HDMI_FILTER +INCRB' M2M/rom CORE/m2m-rom
```

- No output: you do not have it.
- `M2M$SET_FILTER` in `M2M/rom/filters.asm`: you have the version of the template. A menu that uses it calls `M2M$SET_FLT_MENU` in `CORE/m2m-rom/m2m-rom.asm`.
- `LOAD_HDMI_FILTER` in `CORE/m2m-rom/m2m-rom.asm`: you have the version of the C64, Amiga or Game Boy core with the same eight filters. There is no need to change it.

## Files

- `M2M/rom/filters.asm`: the numbers of the filters, which tables they use, and the two routines
- `M2M/video_filters/`: the tables, `convert.py` and `README.md`
- `M2M/rom/tests/hdmi_filters_test.asm`, `hdmi_filters_test.py` and `hdmi_filters_tb.vhd`, with `menu_bits_test.py` and `testbed.py`, which they import
- `M2M/tools/tests/video_filters/`

## How to take it over

1. Take over the loader and the block RAM for the tables together with the filters, see `feature-hdmi-filter-loader.md` and `feature-filter-rom-device.md`. `filters.asm` needs both.
2. Take `M2M/rom/filters.asm` and the folder `M2M/video_filters`.
3. Let the firmware control the scaler: set `ASCAL_USAGE` to 1 in `CORE/vhdl/config.vhd`. With 2 the mode of the scaler comes from the core: `M2M$SET_FILTER` loads the tables, but it cannot change the mode.
4. Add a submenu to `config.vhd`, for example with these lines. (The demo core has it as the submenu `Filter: %s` inside of the submenu for HDMI, see `feature-standard-menu.md`.) All eight filters belong to one menu group, here `OPTM_G_FILTER`, and Lanczos gets `OPTM_G_STDSEL`. `OPTM_SIZE` grows, so make a new settings file with `M2M/tools/make_config.sh`. The menu also needs more memory, about 240 words for these lines: raise `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` and lower both values of `HEAP_SIZE` by the same amount, also in the calculation in the comment behind each of them, see step 5 of `feature-menu-512-items.md`.

   ```
      " HDMI Filter: %s\n"     &    -- OPTM_G_SUBMENU
      " HDMI Filter\n"         &    -- OPTM_G_TEXT + OPTM_G_HEADLINE
      "\n"                     &    -- OPTM_G_LINE
      " No Filter\n"           &    -- OPTM_G_FILTER
      " Sharp Bilinear\n"      &    -- OPTM_G_FILTER
      " Bicubic\n"             &    -- OPTM_G_FILTER
      " Smooth\n"              &    -- OPTM_G_FILTER
      " Lanczos\n"             &    -- OPTM_G_FILTER + OPTM_G_STDSEL
      " Scanlines\n"           &    -- OPTM_G_FILTER
      " CRT (S-Video)\n"       &    -- OPTM_G_FILTER
      " CRT (Composite)\n"     &    -- OPTM_G_FILTER
      "\n"                     &    -- OPTM_G_LINE
      " Back to main menu\n"   &    -- OPTM_G_CLOSE + OPTM_G_SUBMENU
   ```

5. In `mega65.vhd` add a constant `C_MENU_FLT_...` with the number of the menu line for each filter. The VHDL does not use them. `make_rom.sh` hands them to the firmware as `OSM_FLT_...`, see `tool-osm-const-export.md`. The filters do not need a wire: `qnice_ascal_mode_o` is `"00"` and `qnice_ascal_polyphase_o` is `'0'`. If you had a "CRT emulation" switch, remove its line and its constant.
6. In `CORE/m2m-rom/m2m-rom.asm` tell the firmware which line is which filter. The list belongs in front of `END_OF_ROM`:

   ```
   HDMI_FILTERS    .DW OSM_FLT_NONE,      M2M$FLT_NONE
                   .DW OSM_FLT_SHARP,     M2M$FLT_SHARP
                   .DW OSM_FLT_BICUBIC,   M2M$FLT_BICUBIC
                   .DW OSM_FLT_SMOOTH,    M2M$FLT_SMOOTH
                   .DW OSM_FLT_LANCZOS,   M2M$FLT_LANCZOS
                   .DW OSM_FLT_SCANLINES, M2M$FLT_SCANLINES
                   .DW OSM_FLT_SVIDEO,    M2M$FLT_SVIDEO
                   .DW OSM_FLT_COMPOSITE, M2M$FLT_COMPOSITE
                   .DW M2M$FLT_END
   ```

7. Use the list at two places. In `PREP_START`, for the filter from the settings file, in front of the lines that clear `R8` and `R9`:

   ```
                   MOVE    HDMI_FILTERS, R8
                   RSUB    M2M$SET_FLT_MENU, 1
   ```

   And in `OSM_SEL_POST`, for the moment when the user selects a filter. If your callback has other lines already, keep them. The call of `RMB_POST` is such a line: it belongs to `feature-remember-files.md`, and without this feature you leave it out.

   ```
   OSM_SEL_POST    INCRB
                   RSUB    RMB_POST, 1
                   CMP     OPTM_G_FILTER, R8
                   RBRA    _OSM_SP_RET, !Z
                   MOVE    HDMI_FILTERS, R8
                   RSUB    M2M$SET_FLT_MENU, 1
   _OSM_SP_RET     XOR     R8, R8
                   XOR     R9, R9
                   DECRB
                   RET
   ```

8. Take the two tests, and add `hdmi-filters` to `M2M/rom/tests/suite.json`. The program of this test selects the menu lines 300 and 511, so it needs the menu with 512 lines, see `feature-menu-512-items.md`. The two routines do not need it.

A trap: the QNICE assembler accepts a name behind `.EQU` without an error and takes `0xFFFF`. That is why `M2M$FLT_DEFAULT` is a number.

## Test

`python3 run_tests.py hdmi-filters video-filters`

`hdmi-filters` needs GHDL. It runs the routines on the real QNICE CPU in a simulation and compares what arrives at the scaler. No test looks at a filtered picture.

## Origin

C64MEGA65, issue #223, commits `7976c745`, `57c15c03` and `b6d61146` by sy2002. The Amiga core (AExp) and the Game Boy core (gbc4mega65) have the same filters. The tables come from MiSTer (https://github.com/MiSTer-devel/Filters_MiSTer), and KiDra chose the pair of the filter Scanlines. New in the template: the filters have numbers, and the list of menu lines belongs to the core.
