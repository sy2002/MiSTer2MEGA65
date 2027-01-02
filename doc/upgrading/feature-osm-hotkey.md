# The core chooses the key that opens the menu

- Kind: feature
- Area: inputs
- Size: M

## What you get

Three outputs of `MEGA65_Core` select the key that opens and closes the menu: `osm_key_a_o` and `osm_key_b_o` hold key numbers, `osm_combo_o` selects whether both keys are needed at the same time. A core can set constants or let the user choose in the menu, for example between Help, F11, F13 and MEGA together with Run/Stop. In the firmware only a text on the serial console changes.

## Who needs it

Every core of a computer that has a Help key of its own, and every core whose users want another key.

## Does your core have it?

Run this in the root of your core:

```
grep -n "osm_key_a_i\|osm_key_b_used" M2M/vhdl/m2m_keyb.vhd
```

No result means that the menu key is always Help. If only `osm_key_a_i` is found, you have the first version of the Amiga core. Its flaw is described below.

## Files

- `M2M/vhdl/m2m_keyb.vhd`
- `M2M/vhdl/framework.vhd` and `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd` (wiring)
- `CORE/vhdl/mega65.vhd`: three ports with a comment, and the values for Help
- `M2M/rom/strings.asm`: the text about the debug mode, `M2M/rom/sysdef.asm`: a comment
- `M2M/vhdl/tests/keyboard/`

## How to take it over

1. Take the changes of `m2m_keyb.vhd`, `framework.vhd` and the four tops. They only add lines, apart from the process `handle_qnice_keys`.
2. Add the three ports to your `mega65.vhd` and drive them: `67`, `67` and `'0'` mean Help. For a choice in the menu, add a radio group to `config.vhd` and decode it in the clock domain of the core:

```
osm_key_a_o <= 69 when main_osm_control_i(C_MENU_OSMKEY_F11)  = '1' else
               70 when main_osm_control_i(C_MENU_OSMKEY_F13)  = '1' else
               61 when main_osm_control_i(C_MENU_OSMKEY_PAIR) = '1' else
               67;
osm_key_b_o <= 63;
osm_combo_o <= main_osm_control_i(C_MENU_OSMKEY_PAIR);
```

3. Take the text of `LOG_M2M` in `strings.asm`: it no longer says that Help is the only menu key.

Things to know:

- If the user still holds the old menu key while he chooses a new one, the old key does not count any more.
- The chosen key still reaches the core while the menu is closed. The C64 core uses F9 to F14 for its keyboard shortcuts, so a core with both must not offer F11 and F13 twice.
- The debug mode of the Shell (hold Run/Stop and Cursor Up, then press the menu key) cannot be reached while a pair with Run/Stop is selected.
- The first version in the Amiga core closes the menu again if the user opens it with MEGA and Run/Stop and lets go of MEGA first. The template's version ignores Run/Stop until it is released.

## Test

`M2M/vhdl/tests/keyboard/run.sh` needs GHDL and takes about half a minute. It runs the real keyboard chain with a model of the MEGA65 keyboard and a model of the Shell, and it opens and closes the menu with one key and with a pair.

The folder also has the tests of `feature-capslock-to-core.md` and `feature-amiga-mouse.md`. If your `m2m_keyb.vhd` does not have these two, take `capslock_test` and `mega_key_test` out of the list `tests` in `run.sh`, and the lines with `capslock_n_o` and `mega_key_n_o` out of `menu_key_test.vhd`.

## Origin

The Amiga core AExp (`ded5614`, `fce9e7a`, issue #8 of that core) by sy2002. The handling of the release and the test are new.
