# The key that closes the menu does not run its shortcut

- Kind: fix
- Area: inputs
- Size: S

## What goes wrong without it

A core can let the user open and close the menu with F9, F11 or F13. If this key also has a keyboard shortcut, alone or with Shift, then the shortcut runs each time the user closes the menu with the key. The press arrives twice, as the menu key and as the function key, and the second one is still marked as new when the menu is closed.

## Who needs it

Every core that has keyboard shortcuts and offers F9, F11 or F13 as the menu key.

## Does your core have it?

Run this in the root of your core:

```
grep -n KEYB_NEWKEYS M2M/rom/options.asm
```

If it finds nothing, you do not have it. A core without `M2M/rom/shortcuts.asm` does not need it.

## Files

- `M2M/rom/options.asm`: behind the label `_HLP_RET` in `HELP_MENU`
- `M2M/rom/tests/menu_key_test.py` and its entry in `M2M/rom/tests/suite.json`, `shortcuts_test.asm`, and the callback in `menu_close_test.py`

## How to take it over

1. Behind the wait at `_HLP_RET`, set `KEYB_NEWKEYS` to 0. The wait is `WAIT333MS_IO` or, without `fix-menu-close-drive-service.md`, `WAIT333MS`.
2. If your core has the test `shortcuts`, add the variable `KEYB_NEWKEYS` to its program.

It is still a good idea to give the menu key no shortcut: while the menu is closed, the key opens the menu, so the user can never reach the shortcut.

## Test

`python3 run_tests.py menu-key` opens and closes the menu with F9, F11 and F13, with and without Shift, in the complete firmware. It is in the group `long`. The gate has one case in `menu-close`: the menu closes with F9.

## Origin

Found by reading in a review of the documentation. Repaired and tested in the template by sy2002.
