# The cursor keys repeat by the clock

- Kind: feature
- Area: firmware
- Size: M

## What you get

A held cursor up or cursor down key repeats at a fixed speed: the first repeat comes after 0.3 seconds, then there are 20 steps per second. In the file browser the speed doubles every 0.75 seconds after a while, up to 76 steps per second. The end of a folder with 1,000 entries is 15 seconds away.

Before this change, the Shell counts how often it asks the keyboard. So the speed depends on what else the Shell is doing, and it is slow: in a simulation of the C64 core the first repeat came after 1.4 seconds, followed by 5 to 6 steps per second.

## Who needs it

Every core.

## Does your core have it?

Run this in the root of your core:

```
grep -n '^KEYB_REP_ACC' M2M/rom/keyboard.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/keyboard.asm`, `M2M/rom/keyboard_vars.asm`: the scanner, its two tables of intervals and its variables
- `M2M/rom/selectfile.asm`: the file browser calls `KEYB$SCAN_ACC` instead of `KEYB$SCAN`
- `M2M/rom/sysdef.asm`: the constants `M2M$TYPEMATIC_DLY` and `M2M$TYPEMATIC_SPD` are gone
- `M2M/rom/tests/keyrepeat_test.py`

## How to take it over

1. Take over `keyboard.asm` and `keyboard_vars.asm` completely. The variables need the same four words as before.
2. In the input loop of `selectfile.asm` (`_S_INPUT_LOOP`), call `KEYB$SCAN_ACC`. All other places keep `KEYB$SCAN`.
3. Remove the two `M2M$TYPEMATIC` constants from `sysdef.asm`. If your core has changed them to get another speed, change the tables `KEYB_REP_STD` and `KEYB_REP_ACC` instead. One unit is 1.31 milliseconds.
4. If your own code has a list in which the user moves with the cursor keys, use `KEYB$SCAN_ACC` for a long list and `KEYB$SCAN` for a short one.
5. A test program with a stand-in for `KEYB$SCAN` that takes code of `selectfile.asm` needs one for `KEYB$SCAN_ACC` as well, as `next_disk_test.asm` has it.

The fast repeat looks best together with `feature-browser-scroll.md`.

## Test

`python3 run_tests.py key-repeat`

The test reads the constant `M2M$KEY_SHIFT` in `sysdef.asm`, which belongs to `feature-keyboard-shortcuts.md`. If your core does not have that card, copy the four lines from `M2M$KEY_F9` to `M2M$KEY_SHIFT`. The firmware does not change.

## Origin

C64MEGA65, issue #273, commits `17b982b0` and `97b608e7` by sy2002, 2026-12-13.
