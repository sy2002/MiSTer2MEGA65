# An Amiga mouse works in the joystick ports

- Kind: feature
- Area: inputs
- Size: L

## What you get

An Amiga mouse holds the direction lines of its port low, more or less at random. The core takes this for a joystick or, on a computer such as the C64, for held keys, and the keyboard seems to be dead. A setting per port solves this:

- `main_mouse_amiga_o`: the direction lines of the port are released, and the movement arrives on the paddle inputs of the core, as that of a Commodore 1351 mouse (inverted, like all paddle values of the template). The left button is "fire", the right one "up", the middle one "down".
- `main_mouse_rclick_o`: the MEGA key together with the left button is a right click. Most mice need it, because a right button that only connects its pin to ground is invisible to the MEGA65.

## Who needs it

Cores of computers with a 1351 mouse or with a joystick port that shares its lines with the keyboard. For an Amiga core the raw lines are enough: set `JOY_FILTER` to `false` and leave this off.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/vhdl/amiga_mouse.vhd
```

## Files

- `M2M/vhdl/amiga_mouse.vhd` (new, in all four `CORE/CORE-R*.xpr`)
- `M2M/vhdl/debouncer.vhd`: two mice, the right click, the paddle values
- `M2M/vhdl/m2m_keyb.vhd`: the output `mega_key_n_o`
- `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`, `CORE/vhdl/mega65.vhd` (wiring)
- `M2M/vhdl/tests/amiga_mouse/`, `joyports/`, `keyboard/` and `input_path/`

## How to take it over

1. Take the changes of the cards `feature-joy-lines.md` and `fix-paddle-sync.md` first. This one builds on both.
2. Copy `amiga_mouse.vhd` and `debouncer.vhd`, and add `amiga_mouse.vhd` to all four projects.
3. Take over `mega_key_n_o` in `m2m_keyb.vhd` and the wiring. In `framework.vhd` the paddle values now go from `i_qnice2main_paddles` through `i_joy_debouncer` to the core.
4. Drive the two outputs in your `mega65.vhd`. `"00"` switches everything off. For a choice in the menu, add two items per port to `config.vhd` and decode them in the clock domain of the core:

```
main_mouse_amiga_o(0)  <= main_osm_control_i(C_MENU_MOUSE_P1_AMIGA);
main_mouse_rclick_o(0) <= main_osm_control_i(C_MENU_MOUSE_P1_RCLICK);
```

Things to know:

- The settings belong to the connector of the MEGA65 and do not move with "flip joystick ports".
- There is no detection. A mouse needs the setting, and a joystick needs it off.
- A core with a mouse input of its own can take the counts out of `amiga_mouse.vhd` before the backlog and the rate limiter, which exist only for the 1351.
- With constants `"00"` synthesis should remove nearly all of it. This was not measured. A mouse has about 140 flip-flops.

## Test

- `M2M/vhdl/tests/amiga_mouse/run.sh`: the decoder with a model of a mouse; `run.sh long` lets it move for a long time.
- `M2M/vhdl/tests/joyports/run.sh`: the port in Amiga mode, against a model in every clock cycle.
- `M2M/vhdl/tests/keyboard/run.sh`: the state of the MEGA key.
- `python3 M2M/vhdl/tests/input_path/run.py`: the way through `framework.vhd`.

All of them need GHDL.

The last two test more than this card:

- `keyboard/` also has the tests of `feature-osm-hotkey.md` and `feature-capslock-to-core.md`. If your `m2m_keyb.vhd` does not have these two, take `menu_key_test` and `capslock_test` out of the list `tests` in `run.sh`, and the lines with `capslock_n_o`, `osm_key_a_i`, `osm_key_b_i` and `osm_combo_i` out of `mega_key_test.vhd`.
- `input_path/` tests the whole input path at once. It needs the changes of `fix-paddle-sync.md`, `feature-joy-lines.md`, `feature-atari-paddles.md` and `fix-reset-hold-unsaved.md`, and `M2M/tools/cut_entity.py` and `M2M/vhdl/tests/stubs/` of `tool-board-top-lint.md`. Leave it out if your core does not have all of them.

## Origin

C64MEGA65 (`9b9207b5`, `22072533`, `676f4829`, `60417f06`, `49e4db2f`, issue #190 of that core) by sy2002, used there with a real Amiga mouse and with a mouSTer adapter. It answers issue #48 of the template.
