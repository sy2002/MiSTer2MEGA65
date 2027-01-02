# A text may end with a backslash

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

`SCR$PRINTSTR` prints a text on the screen of the menu. A backslash can be the beginning of `\n`, so the routine takes the next character along with it. If the backslash is the last character of the text, this next character is the zero that ends it. The routine does not see it and prints what follows in the memory until it finds another zero. A carriage return at the end of a text does the same.

A backslash inside of a text has a smaller defect: the routine prints it together with the next character and forgets to move the cursor. A second text that is printed right behind the first one overwrites its last two characters.

No text of the template ends like this. But a core can print a text that the user makes, for example the name of a folder with a backslash behind it.

## Who needs it

Every core that prints texts of its own with `SCR$PRINTSTR` or `SCR$PRINTSTRXY`.

## Does your core have it?

Run this in the root of your core:

```
grep -A 2 "^_PS_L2 " M2M/rom/screen.asm
```

If the second line reads `MOVE @R0++, R5`, you have both defects.

## Files

- `M2M/rom/screen.asm`: the lines from the label `_PS_L2` to `_PS_L3`
- `M2M/rom/tests/printstr_test.asm`, `printstr_test.py` and their entry in `suite.json` (the test)

## How to take it over

Read the next character without moving on (`MOVE @R0, R5`), jump to `_PS_L6` if it is zero, and only then add 1 to `R0`. At `_PS_L6` the routine prints the backslash like every other character and then finds the end of the text.

A few lines below, the routine prints the two original characters and calls `_PS_POST`. Behind this call add the line `ADD 2, @R1`: `R1` points to the column of the cursor.

## Test

`python3 run_tests.py printstr`. It needs `M2M/rom/tests/testbed.py` and `menu_model.py`, and the test program includes `M2M/rom/strrom.asm` of `feature-string-rom.md`. In a core without that card delete the line `#include "../strrom.asm"` in `printstr_test.asm`: there `SCR$PRINTSTR` calls nothing of this file. Behind each text stands another one that must not appear on the screen. A second call prints a word that has to stand right behind the text.

## Origin

Found by reading while the documents of the firmware were checked. The C64, the Amiga and the Game Boy Color core have the defect as well.
