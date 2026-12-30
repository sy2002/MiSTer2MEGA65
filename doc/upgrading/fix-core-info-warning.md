# No warning about two measurements when there is no picture

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

About 2.5 seconds after the start the Shell prints the size of the picture on the serial console, once as the scaler sees it and once as M2M has counted it, and warns when the two differ. For a core that sends no picture at all, the scaler shows 1 x 1 and M2M shows 0 x 0, and the Shell prints `Warning: ASCAL and M2M measurements diverge.` This leads the reader away from the real problem: no sync, no blanking or no clock enable arrives.

## Who needs it

Every core. The report is the first thing to look at when a new core shows no picture.

## Does your core have it?

Run this in the root of your core:

```
grep -n -A 12 'Warning in case ASCAL' M2M/rom/coreinfo.asm | grep 'OR '
```

If it finds nothing, you do not have it. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/rom/coreinfo.asm`: `LOG_COREINFO`
- `M2M/rom/tests/core_info_test.py` and its entry in `M2M/rom/tests/suite.json`, and the case without a picture in `shell_session_test.py`. Both use `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd`, `make_rom_test.py` and `mkfat32.py` in the same folder

## How to take it over

Take the five instructions in front of the comparison, with their comment. They skip it when both counters of M2M are 0.

## Test

`python3 run_tests.py core-info` runs the complete firmware with several pairs of sizes and reads the serial console. It is in the group `long`. The gate has the case without a picture in `shell-session`.

Both suites need more than this card: `feature-string-rom.md`, `feature-settings-flags.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them they stop with a message like `config.vhd: the constant OPTM_FLAGS is there 0 times`. Then leave them out and try the change by hand.

## Origin

Found by reading in a review of the documentation. Repaired and tested in the template by sy2002.
