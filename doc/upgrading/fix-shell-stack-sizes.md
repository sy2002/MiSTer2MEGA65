# The stacks survive file and folder names of 255 characters

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

The FAT32 library copies a file name or a path onto the stack and collects long names there. A folder whose name has 255 characters takes 807 words of the stack of the file browser, which had 768. The rest ran over the return addresses of the main loop: the Shell started again when the user closed the menu. The general stack, with 768 words as well, had the same problem with long file names. It ran over the end of the heap with the list of the folder.

Nothing tells the user or the developer. The hardware does not know where a stack ends.

## Who needs it

Every core with the file browser. It is urgent for a core with a large menu, because the menu takes one word of the general stack per line.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'STACK_SIZE  *.EQU' CORE/m2m-rom/m2m-rom.asm
```

`B_STACK_SIZE` has to be 1024, and `STACK_SIZE` at least 2048. The test below calculates what your menu needs.

## Files

- `CORE/m2m-rom/m2m-rom.asm`: `STACK_SIZE`, `B_STACK_SIZE` and `HEAP_SIZE`
- `M2M/rom/tests/stack_room_test.py`, and what it uses: `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd`, `make_rom_test.py` and `mkfat32.py` in the same folder

## How to take it over

1. Set `B_STACK_SIZE` to 1024. The general stack is `STACK_SIZE - B_STACK_SIZE`: give it 1,024 words, or more if your menu has more than 137 lines (887 words plus one per line, and never less than 997).
2. Take the same number of words off `HEAP_SIZE`, so that everything still fits below `0xFEE0`, and correct the calculation in the comment behind it. An example: the 28,672 words of M2M V2.0.1 (`; 29696 - 1024 = 28672`) become 28,160 (`; 29184 - 1024 = 28160`), because `STACK_SIZE` grows by 512. The script of `tool-menu-checker.md` compares this comment. The file browser then shows a few files less of a very large folder.
3. The firmware in RAM (`#ifndef RELEASE`) has a `HEAP_SIZE` of its own. It uses the same stacks, so look whether everything still fits.
4. Run the test, if your core has what it needs (see below). It reads the listing that `make_rom.sh` writes, calculates the free words, and measures the deepest chains of calls with the complete firmware.
5. If a callback of your core opens files or keeps a buffer on the stack, add its words to `chains()` in the test.

## Test

`python3 run_tests.py stack-room`, and `sim-long-names` if you have the full-system simulation (`tool-fullsystem-sim.md`)

`stack-room` runs the complete firmware with a remembered file and a keyboard shortcut. So it needs `feature-remember-files.md` with everything that this card names, `feature-keyboard-shortcuts.md`, `feature-string-rom.md` and `feature-settings-flags.md`. In a core without them leave it out: the numbers of step 1 are its result, with the 64 words that it wants to have free.

## Origin

C64MEGA65, commits `e4cebbd1`, `60125202` and `3f574630` by sy2002, 2026-12-20, found in a simulation of the complete Shell with names of 255 characters. New in the template: the test measures the chains itself.
