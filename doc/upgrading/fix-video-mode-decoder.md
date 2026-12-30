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

- `C_HDMI_MODES(qnice_hdmi_line)`: you have the fix of the template.
- A name of a mode with `when qnice_osm_control_i(...)` behind it, or nothing behind `<=` because the chain starts in the next line: you do not have it, unless the chain is inside of a process with a clock that keeps the value.

## Files

- `CORE/vhdl/mega65.vhd`: the type `menu_lines_t`, the function `selected_line`, the constants `C_HDMI_LINES` and `C_HDMI_MODES`, the signal `qnice_hdmi_line` and the process `p_menu_qnice`
- `CORE/vhdl/tests/menu_wiring/`, `CORE/vhdl/tests/core_box.py` and `CORE/vhdl/tests/clk_models.vhd`: the test

## How to take it over

1. Copy the type `menu_lines_t` and the function `selected_line` into the declarations of `mega65.vhd`. The function gives the position of the selected line in a list, but only while exactly one line is selected. Otherwise it returns the old value.
2. Make a list of your menu lines and a list of the modes in the same order: `C_HDMI_LINES` and `C_HDMI_MODES`. The first mode is the one after power-on, so take the one that has `OPTM_G_STDSEL` in `config.vhd`.
3. Replace the chain by the signal `qnice_hdmi_line`, the process `p_menu_qnice` with the clock `qnice_clk_i`, and the line `qnice_video_mode_o <= C_HDMI_MODES(qnice_hdmi_line);`.
4. A core with several lists, for example one for PAL and one for NTSC, needs one register for each list. The line that decides between the lists can be read directly, because it is a single bit. If it is a group of its own, it gets a register, too. The same holds for a frame sync "Raw" that replaces the mode by another one.
5. Look at the other decoders of your `mega65.vhd` and `main.vhd`. The same function serves all of them, with one register for each group and clock domain.

## Test

`CORE/vhdl/tests/menu_wiring/test_menu_wiring.py` (nvc, a few seconds) runs the complete `MEGA65_Core`. It goes from each line of a group to each other line, in both orders in which the firmware writes the bits, and it fails if the port shows a third value or if the mode does not fit to the text of the line. For your core write the texts of your menu lines into the tables `MEANING`, `SWITCHES` and `ELSEWHERE`: the test stops at a constant `C_MENU_*` whose line it does not know.

The test needs some tools: `M2M/tools/check_vhdl.py` and `CORE/vhdl/tests/static/files.txt` with the VHDL files of your core come with the card `tool-static-vhdl-chain.md`, `M2M/tools/cut_entity.py` and `M2M/vhdl/tests/stubs/` with `tool-test-runner.md`, `M2M/tools/vhdl_reader.py` with `tool-board-top-lint.md`, and `CORE/vhdl/tests/config/config_test.py` with `feature-osm-deps.md`.

## Origin

Found while the documents of the template were written. The three cores (C64MEGA65, AExp and gbc4mega65) have the chain. Simulated only.
