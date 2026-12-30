# The core gets a reliable Caps Lock state

- Kind: feature
- Area: inputs
- Size: S

## What you get

A new input of `MEGA65_Core`: `main_kb_capslock_n_i` is `'0'` while the LED of the Caps Lock key is on. It stays valid while the menu is open. A disturbed frame on the line to the keyboard cannot flip it, because a new state counts only after 4 ms.

## Who needs it

Cores that use Caps Lock as a switch. In the C64 core it is the turbo key.

The normal key scan has the key as well: number 72 is the state of the LED, number 78 the key itself. This is enough for a core that ignores Caps Lock while the menu is open.

## Does your core have it?

Run this in the root of your core:

```
grep -n capslock_n_o M2M/vhdl/m2m_keyb.vhd
```

No result means that you do not have it.

## Files

- `M2M/vhdl/m2m_keyb.vhd`: the port `capslock_n_o` and the process `handle_capslock`
- `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`, `CORE/vhdl/mega65.vhd` (wiring)
- `M2M/vhdl/tests/keyboard/`

## How to take it over

Copy the additions of the files above. Nothing existing changes. The signal is in the clock domain of the core and needs no synchronizer.

## Test

`M2M/vhdl/tests/keyboard/run.sh` needs GHDL and takes about half a minute. It checks the delay, the filter, the state at power-on and the state while the menu is open with a model of the MEGA65 keyboard.

The folder also has the tests of `feature-osm-hotkey.md` and `feature-amiga-mouse.md`. If your `m2m_keyb.vhd` does not have these two, take `menu_key_test` and `mega_key_test` out of the list `tests` in `run.sh`, and the lines with `mega_key_n_o`, `osm_key_a_i`, `osm_key_b_i` and `osm_combo_i` out of `capslock_test.vhd`.

## Origin

C64MEGA65 (`ecb45619`, issue #261 of that core) by sy2002. The test comes from `CORE/vhdl/test/tb_capslock` of that core.
