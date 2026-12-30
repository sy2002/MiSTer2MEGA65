# The file browser scrolls by one line without a redraw

- Kind: feature
- Area: firmware
- Size: S

## What you get

When the highlight is at the edge of the list and the user goes on, the file browser moves the lines on the screen and prints only the entry that appears. Without this change it clears the window and prints the whole page again for each step. That takes about 5 milliseconds in the C64 core, and the list flickers while a cursor key repeats quickly.

Page up and page down draw the page as before.

## Who needs it

Every core that uses the file browser, together with `feature-key-repeat-realtime.md`.

## Does your core have it?

Run this in the root of your core:

```
grep -n '^_SCROLL_1LN ' M2M/rom/selectfile.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/screen.asm`: the new routine `SCR$SCROLLINNER`
- `M2M/rom/selectfile.asm`: `_SCROLL_1LN` and the two branches to it at the end of `_SCROLL`
- `M2M/rom/tests/browser_scroll_test.asm`, `browser_scroll_test.py`, the function `screen` of `testbed.py`, and the entry in `suite.json`

## How to take it over

1. Take `SCR$SCROLLINNER`, `_SCROLL_1LN` and the two branches.
2. `SCR$SCROLLINNER` reads the video RAM of the menu, which the Shell only wrote until now. In the template QNICE can read it (`qnice_vram_data_i` of `qnice_wrapper.vhd`). If your core has changed this part of the hardware, check that a read still returns the character.

## Test

`python3 run_tests.py browser-scroll`

The test program contains the complete file browser. So it also needs `feature-key-repeat-realtime.md`, and of `feature-string-rom.md` the file `M2M/rom/strrom.asm` and the constant `M2M$STRROM` in `sysdef.asm`. Without them it does not assemble. Your core does not have to use the string ROM for it.

## Origin

C64MEGA65, issue #273, commit `17b982b0` by sy2002, 2026-12-13. The test is new and shorter than the one of the C64 core, which simulates the video RAM.
