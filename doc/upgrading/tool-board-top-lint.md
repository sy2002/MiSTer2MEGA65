# Check of all four board tops without Vivado

- Kind: tool
- Area: boards
- Size: S

## What you get

A script that finds a forgotten, misspelled or wrongly typed port between `framework.vhd`, `mega65.vhd` and the four board tops in about 15 seconds. It also finds outputs that nothing drives, or of which some bits or one branch of a generate statement have no driver, signals with two drivers and a wrong `G_BOARD`, and it checks that every pin of every top is in the constraint files and that no pin is used twice. Vivado reports such a mistake after minutes, only for the board that is built, and not at all if the port is an output or has a default value.

## Who needs it

Every core that changes ports of the framework or of `MEGA65_Core`. Take it before you take over features that need new ports.

## Does your core have it?

```
ls M2M/vhdl/tests/board_tops/check.py
```

## Files

- `M2M/vhdl/tests/board_tops/` (script, its own test, manifest, README)
- `M2M/tools/cut_entity.py` and `M2M/tools/vhdl_reader.py`
- `M2M/vhdl/tests/stubs/` (stubs of the Xilinx libraries)

## How to take it over

Copy the files. Nothing else in the core changes. The script reads the sources of your core, so it needs no list of ports. The first run may report outputs that a top leaves out, for example the SDRAM ports of a framework with SDRAM in the top of R3, which has none. Write them into the port map with `=> open`.

If your core drives the JTAG pins of the keyboard, or if a board has other pins without a driver on purpose, change the lists at the beginning of `check.py`.

## Test

`python3 M2M/vhdl/tests/board_tops/check.py` needs GHDL and Python 3. `test_check.py` in the same folder tests the script.

## Origin

The idea and the first version are the part `wiring` of `CORE/vhdl/test/tb_capslock` in C64MEGA65 (sy2002).
