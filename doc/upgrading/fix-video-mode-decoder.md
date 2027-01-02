# The HDMI mode changes without a third mode in between

- Kind: fix
- Area: video
- Size: S

## What goes wrong without it

When the user selects another HDMI mode, the firmware writes the bits of the menu one after the other. If the user moves down in the list, the old bit goes away first, and for some microseconds no mode is selected. The usual decoder in `mega65.vhd` is a chain of `when ... else` that ends with 720p at 50 Hz, so it shows this mode for a moment. On the way from 576p to 480p, for example, `video_out_clock.vhd` then sees the pixel clock of 720p and starts to program the clock generator for it, although both modes have the same clock. The display loses the signal, and the picture comes back later than necessary.

Every other choice that a chain like this decodes shows a third value, too. Most of them do no harm. A volume clicks: see `feature-volume-stereo.md`.

## Who needs it

Every core with more than one HDMI mode in the menu.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'qnice_video_mode_o *<=' CORE/vhdl/mega65.vhd
```

- `qnice_video_mode`: this is a register, look at the process `p_menu_qnice`. If it takes the mode from a list like `C_HDMI_50_MODES`, and `selected_line` gives the position in this list, you have the fix of the template.
- `C_HDMI_MODES(qnice_hdmi_line)`: you have it, too. This is the form for a core with one list of modes.
- A name of a mode with `when qnice_osm_control_i(...)` behind it, or nothing behind `<=` because the chain starts in the next line: you do not have it, unless the chain is inside of a process with a clock that keeps the value.

## Files

- `CORE/vhdl/mega65.vhd`: the type `menu_lines_t`, the function `selected_line`, the constants `C_HDMI_50_LINES` and `C_HDMI_50_MODES` (and the same for 60 Hz), the signals `qnice_hdmi_50_line` and `qnice_hdmi_60_line`, and the process `p_menu_qnice`
- `CORE/vhdl/tests/menu_wiring/`, `CORE/vhdl/tests/core_box.py` and `CORE/vhdl/tests/clk_models.vhd`: the test

## How to take it over

1. Copy the type `menu_lines_t` and the function `selected_line` into the declarations of `mega65.vhd`. The function gives the position of the selected line in a list, but only while exactly one line is selected. Otherwise it returns the old value.
2. Make a list of your menu lines and a list of the modes in the same order, like `C_HDMI_50_LINES` and `C_HDMI_50_MODES`. The first mode is the one after power-on, so take the one that has `OPTM_G_STDSEL` in `config.vhd`.
3. Replace the chain by a signal like `qnice_hdmi_50_line`, which keeps the position in the list, and the process `p_menu_qnice` with the clock `qnice_clk_i`. It takes the mode from the second list.
4. A core with several lists, for example one for PAL and one for NTSC, needs one register for each list. The demo core has one for 50 Hz and one for 60 Hz. The line that decides between the lists can be read directly, because it is a single bit: there is no moment with a third value. The same holds for a line "Raw" that replaces the mode by another one.
5. Look at the other decoders of your `mega65.vhd` and `main.vhd`. The same function serves all of them, with one register for each group and clock domain.

## Test

`CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` (nvc, a few seconds) runs the complete `MEGA65_Core`. It goes from each line of a group to each other line, in both orders in which the firmware writes the bits, and it fails if the port shows a third value or if the mode does not fit to the text of the line. For your core write the texts of your menu lines into the tables `MEANING`, `WHILE`, `HDMI`, `SWITCHES` and `ACTIONS`: the test stops at a constant `C_MENU_*` whose line it does not know. A constant that only the firmware uses has `(firmware)` in its comment.

The tables and the bench know the whole menu of the demo core. A text that is in the menu twice has the label of its submenu in front: 100%, 75% and 50% are steps of the volume and also sizes of the menu, so `MEANING` has `Volume: %s > 100%` and `OSM: %s > 100%`. If your submenu has another name, change it there. For a menu that has fewer lines, take out what is missing in three places:

- The tables at the top of `test_menu_wiring.py`, and the two calls of `MEANING.update` between them. A line that is in `MEANING`, `SWITCHES` or `ACTIONS` and not in your menu stops the test with `config.vhd has no line "..."`.
- The functions `hdmi_modes` and `views` and the list `choices` in the same file. They combine the lines for the frequency, "Sync", "Zoom-in" and its sizes.
- The processes `p_watch` and `p_games` in `tb_menu_wiring.vhd`, and in `p_firmware` the alias `reset_drive` with the part behind the comment `"Unmount on reset"`, which resets the core. They look at signals inside of the core, for example `i_audio_volume.volume`, `ball_color`, and the port `unmount_on_reset_i` and the signal `reset_drive` of `i_vdrives`, and the bench does not start when it names a signal that does not exist. The port `qnice_hdmi_view_size_o`, and `HDMI_VIEW` with `make_hdmi_output_rect` in `p_firmware`, belong to `feature-hdmi-view.md`.

The test needs some tools: `M2M/tools/check_vhdl.py` and `CORE/vhdl/tests/static/files.txt` with the VHDL files of your core come with the card `tool-static-vhdl-chain.md`, `M2M/tools/cut_entity.py` and `M2M/vhdl/tests/stubs/` with `tool-test-runner.md`, `M2M/tools/vhdl_reader.py` with `tool-board-top-lint.md`, and `CORE/vhdl/tests/config/config_test.py` with `feature-osm-deps.md`.

The benches `tb_menu_wiring.vhd` and `tb_core_flicker_free.vhd` (`feature-flicker-free.md`) are written for a menu with 512 bits, see `feature-menu-512-items.md`. If `qnice_osm_control_i` and `main_osm_control_i` have 256 bits in your core, write `255 downto 0` in place of `511 downto 0` everywhere in the bench: in its own signals, and in the external names that begin with `<<signal`. Otherwise the external names do not fit to the ports, and the bench does not start.

## Origin

Found while the documents of the template were written. The three cores (C64MEGA65, AExp and gbc4mega65) have the chain. Simulated only.
