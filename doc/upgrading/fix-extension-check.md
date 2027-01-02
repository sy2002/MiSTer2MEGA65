# Files with the extension twice in their name are visible

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

A core uses `M2M$CHK_EXT` in its callback `FILTER_FILES` to show only files with a certain extension. The routine looks only at the first place where the extension occurs in the name. So `GAME.D64 COPY.D64` and `X.CRT.CRT` count as files without the extension, and the file browser hides them.

## Who needs it

Every core that calls `M2M$CHK_EXT`.

## Does your core have it?

Run this in the root of your core:

```
grep -n -A 25 '^M2M.CHK_EXT ' M2M/rom/tools.asm | grep strstr
```

If it finds a line, you do not have it. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/rom/tools.asm`: `M2M$CHK_EXT`
- `M2M/rom/tests/chk_ext_test.asm`, `chk_ext_test.py` and their entry in `M2M/rom/tests/suite.json`

## How to take it over

Replace the routine `M2M$CHK_EXT`. It has the same input and output as before. If your core has a copy of the routine with another name, repair it as well.

## Test

`python3 run_tests.py chk-ext`

## Origin

Found by reading in a review of the documentation. Repaired and tested in the template by sy2002.
