# Load a ROM into the HyperRAM at the start

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

`globals.vhd` offers the type `C_CRTROMTYPE_HYPERRAM` for the ROMs that the Shell loads before the core starts (`C_CRTROMS_AUTO`). A core that uses it never starts: it always stops with the fatal error "Illegal type". The code reads the type into one register and compares another one.

The same routine prints the message about the manual list (`C_CRTROMS_MAN_NUM`) when the automatic list is too long.

## Who needs it

Every core that wants to load a ROM into the HyperRAM at the start. For all others nothing changes.

## Does your core have it?

Run this in the root of your core:

```
grep -nE 'CMP +CRTROM_TYPE_HYPRAM, R8' M2M/rom/crts-and-roms.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/crts-and-roms.asm`: in `CRTROM_INIT`, the block at `_CRTRI_A2`, and `ERR_F_CR_A_CNT` above `_CRTRI_L2B`
- `M2M/rom/tests/rom_types_test.py`

## How to take it over

1. Compare `R8` and not `R2` in `_CRTRI_A2`, and take the jump to `_CRTRI_A5` at the end of this block. Without the jump the routine still runs into the fatal error.
2. Take `ERR_F_CR_A_CNT` above the label `_CRTRI_L2B`.
3. In `C_CRTROMS_AUTO` the second word of a HyperRAM entry is the first 4k window, counted in units of 4,096 words. The HyperRAM has 16 bits per word, and the Shell writes one byte of the file into each word. Choose a start address behind the frame buffer of the scaler (see the memory map in `globals.vhd`).

## Test

`python3 run_tests.py rom-types`

The suite also tests `feature-rom-without-csr.md`. In a core without that card, delete the entry with `PLAIN` in the list `roms` at the beginning of `auto()` in `rom_types_test.py`, and let `test()` return only `auto()`.

The test runs the complete firmware in the emulator. It needs `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd`, `make_rom_test.py`, `mkfat32.py` and `testbed.py` from the same folder. The HyperRAM is a plain memory there.

The firmware of the test also needs `feature-string-rom.md`, `feature-settings-flags.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them the test stops with a message like `config.vhd: the constant OPTM_FLAGS is there 0 times`. Then leave it out and look at the serial console when the core starts. The Shell prints one line for each ROM of `C_CRTROMS_AUTO`. The one for the HyperRAM has to say `device=0004` and your first 4k window behind `4k window=`.

## Origin

Issue #85, found and repaired by Samuel (sho3string). The test is new.
