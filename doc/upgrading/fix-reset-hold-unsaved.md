# A short reset no longer destroys unsaved disk data

- Kind: fix
- Area: drives
- Size: M

## What goes wrong without it

A core writes to a disk image in the HyperRAM, and the Shell saves the changes to the SD card about two seconds later. If the user presses the reset button in this time, the core restarts, and the HyperRAM side of the framework resets as well. The Shell then may not be able to read the image that it has to save.

A core can ignore the reset while `cache_dirty_o` of `vdrives.vhd` is set, but it cannot stop the reset of the HyperRAM side. Now it tells the reset manager through `main_prevent_reset_o`, and a short press that begins while a drive holds unsaved data does nothing at all. The user waits until the data is saved and presses again. A press of 1.5 seconds always resets everything.

## Who needs it

Every core that writes to disk images through `vdrives.vhd`.

## Does your core have it?

Run this in the root of your core:

```
grep -n hold_core_reset_i M2M/vhdl/reset_manager.vhd
```

No result means that you do not have it.

## Files

- `M2M/vhdl/reset_manager.vhd`: the input `hold_core_reset_i`
- `M2M/vhdl/framework.vhd`: the port `main_prevent_reset_i` and its way into the clock domain of the board, `i_main2sys`
- `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd` (wiring)
- `CORE/vhdl/mega65.vhd`: the output `main_prevent_reset_o`, and its connection to the drives of the demo core
- `M2M/vhdl/tests/resets/`, `M2M/vhdl/tests/input_path/`

## How to take it over

1. Copy `reset_manager.vhd` and take over the changes in `framework.vhd` and in the four tops.
2. Set `main_prevent_reset_o` in your `mega65.vhd` to `'1'` while any bit of `cache_dirty_o` is `'1'`. If your drives are in `main.vhd`, pass the signal out of there. A core without write access to disk images sets it to `'0'`, and then every press works as before, clock cycle by clock cycle.
3. The reset by the firmware (`M2M$CSR_RESET`) does not go through the reset manager. If a menu item of your core resets the machine, your core has to ignore or delay this reset itself while a drive holds unsaved data. The C64 core does so in its `main.vhd` with the signal `prevent_reset`.
4. Tell the user why the button does nothing, for example with another color of the drive LED while the data is unsaved.
5. Tell the user about the long press, too. If the Shell stops with a fatal error while it saves, for example because the SD card does not take the data, the drive stays dirty. The short press does nothing from then on, and only a press of 1.5 seconds restarts the machine.

## Test

`M2M/vhdl/tests/resets/run.sh` compares the reset manager in every clock cycle with a model that is built on the file of V2.0.1: short and long presses, bouncing contacts, an input that changes at any time, and the reset after power-on. `python3 M2M/vhdl/tests/input_path/run.py` presses the button in front of the real `framework.vhd`. Both need GHDL and Python 3 and take well under a minute.

`resets/run.sh` needs only `debounce.vhd` and `reset_manager.vhd` of your core. `input_path/run.py` tests the whole input path at once: it runs only in a core that has the changes of `fix-paddle-sync.md`, `feature-joy-lines.md`, `feature-atari-paddles.md` and `feature-amiga-mouse.md` as well, together with `M2M/tools/cut_entity.py` and `M2M/vhdl/tests/stubs/` of `tool-board-top-lint.md`. Without them leave it out.

## Origin

C64MEGA65 (`1e7fed8c`, `14da592`, issue #277 of that core) by sy2002.
