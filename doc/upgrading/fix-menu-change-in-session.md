# A menu line that the core changes is not switched back by the Shell

- Kind: fix
- Area: menu
- Size: S

## What goes wrong without it

A core may switch a menu line on or off by itself, for example in `HANDLE_CORE_IO`. While the menu is closed (`OPTM_STRUCT` is 0), `M2M$SET_SETTING` is enough for that. But when the Shell selects a line without showing the menu, for a remembered file, for "Next disk" or for a keyboard shortcut, it first makes a copy of the menu, and the selection writes the bits of all lines back from this copy. If the core changes a line between the two, the change is lost. The machine and the menu then have the old setting.

Most of the time this gap is short. But the window that says that a remembered file cannot be mounted lies in it, and it stays open until the user answers. If he chooses "Try again" or "Select another file", the selection takes the change back.

## Who needs it

Cores with keyboard shortcuts or remembered files (`feature-keyboard-shortcuts.md`, `feature-remember-files.md`) whose firmware changes menu lines in the background.

## Does your core have it?

Run this in the root of your core:

```
grep -c "OPTM_READ_BITS" M2M/rom/shortcuts.asm
```

`0`: your core does not have it. If the file does not exist, your core has no shortcuts and does not need it.

## Files

- `M2M/rom/options.asm`: the routine `OPTM_READ_BITS`, and its call in `HELP_MENU`
- `M2M/rom/shortcuts.asm`: its call in `SC$PRESS_IN`
- `M2M/rom/tests/remember_test.py` (the test) and `shortcuts_test.asm`

## How to take it over

1. In `HELP_MENU`, the loop that copies the bits from `M2M$CFM_DATA` to the heap (`_HLP_SSICA` to `_HLP_SSIC1`) becomes the routine `OPTM_READ_BITS`. Call it where the loop was, behind the line that stores the address of the copy in `OPTM_IR_STDSEL`.
2. Call it in `SC$PRESS_IN`, right in front of `OPTM_RUN`.

The firmware grows by 16 words.

## Test

`python3 run_tests.py remember shortcuts help-menu`

In `remember` the machine switches a line on while the window of a missing file is open, and then the user selects another file. The machine does this in the callback `HANDLE_CORE_IO`, so the suite needs `feature-core-io-hook.md`. Without that card nobody calls the callback, the line stays off, and the suite says FAIL although your change is right.

All three suites need more cards. Leave out a suite until your core has them:

- `remember`: see the section "Test" of `feature-remember-files.md`.
- `shortcuts`: see the section "Test" of `feature-keyboard-shortcuts.md`.
- `help-menu`: see the section "Test" of `feature-osm-deps.md`.

## Origin

Found by reading while the documents of the menu were checked. The C64 core has the same gap.
