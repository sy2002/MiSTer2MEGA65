# The reset button does not take away a block that waits for the Shell

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

When the machine writes to a disk image, the drive hands in a block and waits until the Shell has copied it into the image. `cache_dirty_o` of `vdrives.vhd`, which protects unsaved data against a short press of the reset button, went to `'1'` only when the Shell had taken the block. If the user pressed the button before that, the reset took the block away, and the image was not complete. Most of the time the Shell takes a block within a moment. But while it loads a file or shows a message, the drive can wait for seconds.

Now a drive counts as dirty from the moment in which it hands in the block.

## Who needs it

Every core that writes to disk images through `vdrives.vhd`.

## Does your core have it?

Run this in the root of your core:

```
grep -c "sd_wr_waits" M2M/vhdl/vdrives.vhd
```

`0`: your core does not have it.

## Files

- `M2M/vhdl/vdrives.vhd`
- `M2M/vhdl/tests/vdrives_reset_test.vhd`, `M2M/vhdl/tests/vdrives_transfer_test.vhd` and `M2M/vhdl/tests/run_vdrives_test.sh` (the test)

## How to take it over

1. In `vdrives.vhd`, take the signal `sd_wr_waits` with its start value, the process `handle_waiting_blocks`, and `sd_wr_waits` in the assignment of `cdc_q2m_in`. In an older file without `cdc_q2m_in`, put `cache_dirty_r_qnice or sd_wr_waits` at the place where `cache_dirty_r_qnice` goes into the clock domain crossing to the core. The ports stay the same.
2. Everything in your core that reads `cache_dirty_o` gets the change without a line of its own: the output `main_prevent_reset_o` (`fix-reset-hold-unsaved.md`), a gate for the soft resets of your core, or a drive LED with another color for unsaved data. If your core does not use `cache_dirty_o` for its resets yet, take `fix-reset-hold-unsaved.md` first, because this change alone protects nothing.
3. **Look at the reset at the end of a load.** A gate for soft resets that throws a reset away while `cache_dirty_o` is not zero now also throws this one away, if a drive hands in a block while the Shell copies the file. Then the machine runs on with the new cartridge or ROM and without a reset. So your core has to remember such a reset and to do it as soon as all bits of `cache_dirty_o` are `'0'`. Then nothing is lost: after the load the Shell takes the block and saves it, and the reset follows. The C64 core does this for the change between PAL and NTSC, see `mode_change_reset_proc` in its `CORE/vhdl/main.vhd`. The reset after a cartridge load needs the same there. A core without such a gate, or without a load that resets the machine, has nothing to do here.
4. A drive has to take back `sd_wr_i` when it is reset, as the drives of MiSTer do. If `sd_wr_i` stays `'1'` forever, only a long press of the button resets the core.
5. The register `0x000C` of a drive, which the Shell reads as "the cache is dirty", does not change its meaning. A firmware that wants to know about a waiting block reads the register `0x0009` as well.

What a drive holds in its own buffer and has not handed in yet is not protected. A simulated 1541, for example, collects the changes of a track and hands them in when its head moves on.

## Test

`M2M/vhdl/tests/run_vdrives_test.sh` (GHDL and nvc, whichever is installed; about 20 seconds with nvc and one and a half minutes with GHDL). `vdrives_reset_test.vhd` connects `vdrives.vhd` with `reset_manager.vhd` in the same way as `mega65.vhd` and `framework.vhd` do. It presses the button while a block waits, while it is in the cache, while a second block waits, when everything is saved, and while a drive waits for data to read. `vdrives_transfer_test.vhd` checks that the register `0x000C` keeps its meaning while a block waits. The first of the two needs the reset manager of `fix-reset-hold-unsaved.md` and `M2M/vhdl/tests/stubs/` of `tool-board-top-lint.md`.

The script also runs `vdrives_test.vhd` and `vdrives_keep_test.vhd`. The first one and `vdrives_transfer_test.vhd` need `fix-vdrives-blkcnt-7bit.md`, `fix-vdrives-reset-unmount-strobe.md` and `feature-vdrives-mount-toggle.md`, the transfer test also `fix-vdrives-delay.md`, and `vdrives_keep_test.vhd` needs `feature-vdrives-keep-mounted.md`. Commit `62008311` of the template has the script and `vdrives_transfer_test.vhd` without these last two cards. In a core that lacks one of the first three, delete the line `"run_${tool}"` in the script: then only `vdrives_reset_test.vhd` runs.

nvc cannot read the port maps that `vdrives.vhd` has in M2M V2.0.0 and V2.0.1 (`formal name must be locally static`). If your file still has them, start the script with the argument `ghdl`, or take over the port maps as step 5 of `tool-fullsystem-sim.md` says.

## Origin

Found by reading while the firmware got the same rule for its own resets. The C64 core has the same gap. The repair was written for the template.
