# Repeated messages exist only once

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

Several messages of the Shell end with the same line, and each of them has its own copy. The firmware ROM needs a 16-bit word per character, so the copies cost more than 200 words. For messages of the core there was no clear rule who prints the line "Press SPACE to continue.", so it appeared twice in some cores.

Now the Shell adds these lines itself:

- "Press SPACE to continue." after a warning. This is true for the messages of `PREP_LOAD_IMAGE` and also for the ones of `CUSTOM_MSG`.
- "Item index = error code." after an error in the menu of `config.vhd`. For this, the Shell calls `FATAL_IDX` instead of `FATAL`. It shows the index 0 as well.

## Who needs it

Every core, if only for the space. Other changes of V2.1.0 use `FATAL_IDX`.

## Does your core have it?

Run this in the root of your core:

```
grep -c '^FATAL_IDX' M2M/rom/shell.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/shell.asm`: `FATAL_IDX` and `FATAL`, and the use of `ERR_CODE` instead of `WRN_ERROR_CODE`
- `M2M/rom/strings.asm`, `M2M/rom/options.asm`, `M2M/rom/selectfile.asm`, `M2M/rom/monitor/qmon_m2m.asm`
- `CORE/m2m-rom/m2m-rom.asm`: the comment of `CUSTOM_MSG`
- `M2M/rom/tests/fatal_test.asm` and `fatal_test.py`

## How to take it over

1. Take the changes in the files of the Shell.
2. Look at the messages in your own `m2m-rom.asm`. Remove "Press SPACE to continue." from the ones that `PREP_LOAD_IMAGE` or `CUSTOM_MSG` return, otherwise the user sees it twice. End a message of `CUSTOM_MSG` with `\n\n`, so that there is an empty line in front of the prompt.
3. If your own code uses `WRN_ERROR_CODE`, replace it by `ERR_CODE`.

## Test

`python3 run_tests.py fatal`. It also looks for messages of your core that contain one of the shared lines.

## Origin

C64MEGA65, commits `0145262a` and `e29094e4` by sy2002. New in the template: `FATAL_IDX` shows the index 0, and the comment of `CUSTOM_MSG` explains the rule.
