# Load a plain ROM or the HyperRAM from the menu

- Kind: feature
- Area: drives
- Size: M

## What you get

A menu line can load a file into a memory that has no logic of its own: into a block RAM (new type `C_CRTROMTYPE_PLAIN`) or into the HyperRAM (`C_CRTROMTYPE_HYPERRAM`).

Without this change, every device in `C_CRTROMS_MAN` needs a register window (4k window `0xFFFF`, the CSR of `qnice_csr.vhd`). A device without it breaks in three ways. At every start the Shell writes the status "idle" into the window, and in a plain ROM this write lands in the memory. After a load the Shell waits forever for the answer of the device. And the menu line shows `<Load>` instead of the name of the file. In the HyperRAM the window belongs to the registers of the chip.

## Who needs it

Cores that load a ROM or a program from the menu and do not have to check it in hardware. A core whose devices all have the registers does not need it, and nothing changes for it.

## Does your core have it?

Run this in the root of your core:

```
grep -n '^CRTROM_HAS_CSR' M2M/rom/crts-and-roms.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/crts-and-roms.asm`: `CRTROM_HAS_CSR`, and its calls in `CRTROM_INIT`, `CRTROM_MLST_GET`, `HANDLE_CRTROM_M` and `CRTROM_M_UNLD`
- `M2M/rom/shell.asm`: in `LOAD_IMAGE` the subroutine `_LI_CSR_STATUS` and its two calls
- `M2M/rom/remember.asm`: `_RMB_FILLED`
- `M2M/rom/sysdef.asm`: `CRTROM_TYPE_PLAIN`
- `CORE/vhdl/globals.vhd`: `C_CRTROMTYPE_PLAIN` and the comment above it
- An example in the demo core, the colors of the paddle: the line "Paddle" in `config.vhd`, the second entry of `C_CRTROMS_MAN` in `globals.vhd`, `i_demo_paddle` in `mega65.vhd`, `PREP_LOAD_IMAGE` in `CORE/m2m-rom/m2m-rom.asm`
- `M2M/rom/tests/rom_types_test.py`, `crt_unload_test.asm`, `crt_unload_test.py`, `load_image_test.asm`, `load_image_test.py`, `next_disk_test.asm`, and the event `@WINDOW` in `shell_emu.c`

## How to take it over

1. Take `fix-autoload-hyperram.md` first: it changes the same routine, and the test is the same.
2. Take `CRTROM_HAS_CSR`. It reads the type of a ROM from the table in `globals.vhd`, so there is no new variable. It selects another device: call it before you select yours.
3. In `CRTROM_INIT` the type `CRTROM_TYPE_PLAIN` is a device like `CRTROM_TYPE_DEVICE`, in both lists. The loop at `_CRTRI_L9` goes through the numbers of the ROMs now and leaves out the ones without the registers.
4. **Every access to the window `CRTROM_CSR_4KWIN` needs the question first.** Search your core for `CRTROM_CSR_W`, `CRTROM_CSR_R` and `CRTROM_CSR_4KWIN`, also in your callbacks. In the template these are the two writes in `LOAD_IMAGE`, `HANDLE_CRTROM_M`, `CRTROM_M_UNLD`, `CRTROM_MLST_GET` (without the registers only the flag "loaded" counts, otherwise the menu line shows `<Load>` for ever; step over its flag as well, `ADD 1, R1`, or each ROM behind it is compared with the flag of its neighbor), and `_RMB_FILLED` if your core has the remembered files. The search also finds one place in `HANDLE_MOUNTING`, which reads the error message of the device. It needs no question, because only a device with the registers can have such a message.
5. In `HANDLE_CRTROM_M` the flag "loaded" is set first, and a ROM without the registers returns without an error.
6. Add the constant to `globals.vhd` and use it in `C_CRTROMS_MAN`. The numbers 3 and 4 belong to the words "mandatory" and "optional".
7. **Check the size of the file in `PREP_LOAD_IMAGE`.** A plain memory cannot refuse a file that is too large. The end of such a file overwrites the beginning of the ROM, and in the HyperRAM whatever lies behind it. The size is in the file handle: `FAT32$FDH_SIZE_LO` and `FAT32$FDH_SIZE_HI`. `PREP_LOAD_IMAGE` of the demo core does this for the menu group `OPTM_G_Paddle`.
8. Without the registers the device does not know when a load begins and ends. The bit of the menu line is 1 while a file is loaded: the demo core uses it to switch between the built-in color and the file. If your machine has to start again with the new ROM, hold it in reset (`M2M$CSR_RESET` in `M2M$CSR`) from `PREP_LOAD_IMAGE` on, when you accept the file, and release it in `OSM_SEL_POST`. The test does this with its plain ROM. Step 3 of `fix-load-wait.md` says why the reset must not come later.

## Test

`python3 run_tests.py rom-types crt-unload load-image next-disk`. In the template, `demo-menu` loads the file of the demo core, a wrong one first, and `demo-rom` looks at its colors in the picture.

These suites also test other cards. In a core without them leave the suite out, because it stops or says FAIL although your change is right:

- `rom-types` unloads ROMs with Space, remembers one, and shows the message of a device: `feature-unload-crtrom.md`, `feature-remember-files.md` and `fix-mount-reject.md`.
- `crt-unload`: `feature-unload-crtrom.md`.
- `load-image`: `fix-image-type.md`, `fix-mount-reject.md` and `feature-unload-crtrom.md`.
- The suite of `feature-next-disk.md`: that card, and what its section "Test" names.

## Origin

Issue #56 by Rhialto, who also asked for a type of its own. Written for the template.
