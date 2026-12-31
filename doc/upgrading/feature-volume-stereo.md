# Volume and Stereo Mix in the menu

- Kind: feature
- Area: audio
- Size: M

## What you get

The MEGA65 has no volume knob. With this change the menu can offer a volume from 100% to 0% in steps of 5%, and a Stereo Mix with four settings: Full, Wide, Narrow and Mono. The mix helps with machines like the Amiga, whose strictly separate channels are tiring on headphones. Both work for HDMI and for the analog jack. The steps of the volume follow the ear: 50% sounds half as loud as 100%.

While the Shell moves the selection from one line to the next, the entity keeps the last volume. So no loud sample slips through when the user moves through a low volume, which would be a click.

## Who needs it

Every core with sound. A core with a mono machine leaves the Stereo Mix out.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'i_audio_volume *:|volume_decode_proc *:' CORE/vhdl/*.vhd
```

- No output: you do not have it.
- `i_audio_volume`: you have the version of the template. Look whether `volume_menu_i` is connected to `main_osm_control_i`, otherwise the volume is always 100%.
- `volume_decode_proc : process (main_osm_control_i)` or `(all)`: you have a volume that can click. The process returns 100% as long as no line of the menu is selected, and this happens for a moment when the user moves to another line. The Amiga core and the Game Boy core have this version. "How to take it over" ends with the repair.
- `volume_decode_proc : process (main_clk_o)` or another clock: you have the version of the C64 core, which does not click.

## Files

- `M2M/vhdl/audio_volume.vhd`, new, and its entry in `CORE/CORE-R3.xpr` to `CORE-R6.xpr`
- `CORE/vhdl/mega65.vhd`: the instance `i_audio_volume` and the signals `main_core_audio_left` and `main_core_audio_right`
- `M2M/vhdl/tests/audio_volume/`

## How to take it over

1. Add `audio_volume.vhd` to your four Vivado projects.
2. In `mega65.vhd` put the instance `i_audio_volume` between the sound outputs of your `main.vhd` and the ports `main_audio_left_o` and `main_audio_right_o`. Its clock is the one of your core. If you have a volume in `main.vhd` already, remove it there together with its decoder.
3. Add two submenus to `config.vhd`. The first line of the volume is 100% and the last one is 0%:

   ```
      " Volume: %s\n"          &    -- OPTM_G_SUBMENU
      " Volume\n"              &    -- OPTM_G_TEXT + OPTM_G_HEADLINE
      "\n"                     &    -- OPTM_G_LINE
      " 100%\n"                &    -- OPTM_G_VOLUME + OPTM_G_STDSEL
      " 95%\n"                 &    -- OPTM_G_VOLUME
      ...                           -- all steps of 5%
      " 0%\n"                  &    -- OPTM_G_VOLUME
      "\n"                     &    -- OPTM_G_LINE
      " Back to main menu\n"   &    -- OPTM_G_CLOSE + OPTM_G_SUBMENU

      " Stereo: %s\n"          &    -- OPTM_G_SUBMENU
      " Stereo Mix\n"          &    -- OPTM_G_TEXT + OPTM_G_HEADLINE
      "\n"                     &    -- OPTM_G_LINE
      " Full Stereo\n"         &    -- OPTM_G_STEREO_MIX + OPTM_G_STDSEL
      " Wide Stereo\n"         &    -- OPTM_G_STEREO_MIX
      " Narrow Stereo\n"       &    -- OPTM_G_STEREO_MIX
      " Mono\n"                &    -- OPTM_G_STEREO_MIX
      "\n"                     &    -- OPTM_G_LINE
      " Back to main menu\n"   &    -- OPTM_G_CLOSE + OPTM_G_SUBMENU
   ```

   `OPTM_DY` in `config.vhd` has to be at least as large as the largest view of the menu, which is the main menu or one of the submenus. The submenu of the volume shows 25 lines, and your main menu grows by one line for each of the two submenus. The demo core has the four lines of the stereo mix in the submenu of the volume, behind a separator: this saves a submenu, but the view has 30 lines then. If `OPTM_DY` is too small, the Shell of the template stops when it starts, or, in a menu with dependent lines (`feature-osm-deps.md`), when somebody opens the view that is too high. The picture of your core (`VGA_DY` in `globals.vhd`) has to be at least 16 x (`OPTM_DY` + 2) lines high: 432 for 25 lines, 512 for 30. With a lower picture take steps of 10%, and count your main menu as well. The lines end with a percent sign, which an old menu engine does not survive: see `fix-osm-percent-fix.md`. `OPTM_SIZE` grows, so make a new settings file with `M2M/tools/make_config.sh`. The menu also needs more memory, about 300 words for the volume and 160 for the stereo mix: raise `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` and lower both values of `HEAP_SIZE` by the same amount, also in the calculation in the comment behind each of them, see step 5 of `feature-menu-512-items.md`. If it is too small, the Shell stops when the user opens the menu for the first time. `python3 M2M/tools/check_menu.py` calculates `OPTM_DY` and `MENU_HEAP_SIZE`, see `tool-menu-checker.md`.
4. Connect the bits of the menu lines in `mega65.vhd`. The numbers are the lines of the menu, the lowest one is 100% or Full Stereo:

   ```
   subtype C_MENU_VOLUME is natural range 62 downto 42;       -- menu: "0%" .. "100%"
   subtype C_MENU_STEREO is natural range 71 downto 68;       -- menu: "Mono" .. "Full Stereo"

   volume_menu_i => main_osm_control_i(C_MENU_VOLUME),
   stereo_menu_i => main_osm_control_i(C_MENU_STEREO),
   ```

   `check_menu.py` compares the texts in the comments with the lines of the menu. If "100%" is there a second time, for example as a size of the menu (`feature-osm-scaling-menu.md`), write `menu: "Volume: %s" > "0%" .. "100%"`. With steps of 10%, connect the even bits of `volume_menu_i` to your eleven lines and the odd bits to `'0'`.
5. Take `main_osm_control_i` and not `qnice_osm_control_i`: the entity runs with the clock of the core.
6. If you check your VHDL with `M2M/tools/check_vhdl.py`, add `M2M/vhdl/audio_volume.vhd` to `CORE/vhdl/tests/static/files.txt`.

To repair only the click in the version of the Amiga or the Game Boy core, turn the process into a register: put its loop between `if rising_edge(main_clk) then` and `end if;`, change the sensitivity list to the clock, delete the line that sets 100% in front of the loop, and give the signal `main_volume` the start value 20. Do the same with `stereo_decode_proc` and the start value `"00"`.

Do not use `audio_att` and `audio_mix` in `globals.vhd` for this. They only work while "Audio improvements" is on.

## Test

`python3 run_tests.py audio-volume`

It computes the output for every clock cycle in a model that follows MiSTer's `aud_mix_top` and compares, also while the menu lines change.

## Origin

C64MEGA65, volume: issue #85, commit `f4a12d84`, with the decoder that keeps its value from `df2e6b11`; Stereo Mix: issue #247, commits `4f146dac` and `f14ee31a`, all by sy2002. The arithmetic of the mix is the one of MiSTer. New in the template: both are one entity, and the decoder of the menu is a part of it.
