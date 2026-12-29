# Atari paddles can use their whole range

- Kind: feature
- Area: inputs
- Size: M

## What you get

A setting per joystick port for paddles with potentiometers of 1 MOhm, such as the Atari CX30. Without it only about 130 of their 300 degrees work, because the measurement is made for the 470 kOhm of Commodore paddles. With the setting it is about 260 degrees.

## Who needs it

Every core that reads paddles.

## Does your core have it?

Run this in the root of your core:

```
grep -c atari_paddles_a M2M/vhdl/controllers/M65/mouse_input.vhdl
```

A 0 means that you do not have it.

## Files

- `M2M/vhdl/controllers/M65/mouse_input.vhdl`
- `M2M/vhdl/qnice_wrapper.vhd`, `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd` (wiring)
- `CORE/vhdl/mega65.vhd`: the output `qnice_paddle_atari_o`
- `M2M/vhdl/tests/paddles/`, `M2M/vhdl/tests/input_path/`

## How to take it over

1. Copy `mouse_input.vhdl`. It has the synchronizer of the card `fix-paddle-sync.md` as well, so take both.
2. Add the port `qnice_paddle_atari_i` to `qnice_wrapper.vhd` and `framework.vhd`, and connect it in the four tops.
3. Drive `qnice_paddle_atari_o` in your `mega65.vhd`. `"00"` means Commodore paddles in both ports. For a choice in the menu, add one item per port to `config.vhd`:

```
qnice_paddle_atari_o(0) <= qnice_osm_control_i(C_MENU_PADDLES_P1_ATARI);
qnice_paddle_atari_o(1) <= qnice_osm_control_i(C_MENU_PADDLES_P2_ATARI);
```

Things to know:

- The setting belongs to the connector of the MEGA65 and does not move with "flip joystick ports".
- A 1351 mouse needs the setting `'0'`.
- While one port is in Atari mode, both ports are measured every 0.77 ms instead of every 0.51 ms. A 1351 mouse in the other port while one port is in Atari mode was simulated and never tried on hardware.

## Test

`M2M/vhdl/tests/paddles/run.sh` compares the Commodore mode with the measurement of M2M V2.0.1 and checks the first cycles of each mode. `run.sh long` also goes through all charge times and takes about seven minutes. Both need GHDL.

`python3 M2M/vhdl/tests/input_path/run.py` checks the way of the setting to `mouse_input.vhdl`. It tests the whole input path at once, so leave it out if your core does not have all the changes that the section "Test" of `feature-amiga-mouse.md` names.

## Origin

C64MEGA65 (`6a3e4742`, `fc16d4cc`, `269b5b4e`, issue #193 of that core) by sy2002. A tester used it with CX30 paddles.
