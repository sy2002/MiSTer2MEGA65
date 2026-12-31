# Change the text of a menu line while the menu is open

- Kind: feature
- Area: menu
- Size: M

## What you get

The routine `OPTM_LIVE_TEXT` replaces some characters in a menu line and paints only these characters. There is no flicker, because the menu is not drawn again. The C64 core and the Amiga core show with it what a disk drive is doing right now.

The routine does not paint while something else is on the screen, for example the file browser or a help page. The new text then appears the next time the menu is drawn.

## Who needs it

Cores that want to show a status in the menu.

## Does your core have it?

Run this in the root of your core:

```
grep -n -e 'OPTM_LIVE_TEXT  SYSCALL' -e '_OPTM_CALL_SEL  MOVE' M2M/rom/menu.asm
```

Two lines mean that you have it. If only the first one is there, you have the version of the Amiga core. It does not know who owns the screen, so your code has to find that out.

## Files

- `M2M/rom/menu.asm`: `OPTM_LIVE_TEXT`, `_OPTM_LT_ISEND`, `_OPTM_CALL_SEL`, and all places that use `OPTM_FOREGROUND`
- `M2M/rom/menu_vars.asm`: `OPTM_FOREGROUND`
- `M2M/rom/tests/optm_live_test.asm` and `optm_live_test.exp`

## How to take it over

1. Take the pieces above. In `OPTM_RUN` both calls of the selection callback have to go through `_OPTM_CALL_SEL`.
2. Reserve the space in `OPTM_ITEMS` of `config.vhd`: the line needs as many characters as your longest status, filled with blanks. Your new text has to have exactly this length.
3. Call the routine from `HANDLE_CORE_IO`, see `feature-core-io-hook.md`. Check first whether `OPTM_FOREGROUND` is 1. Paint only when the status has changed.
4. Forget your last status while `OPTM_FOREGROUND` is 0. Every time the menu opens, the Shell copies the texts of `config.vhd` anew, so your line shows the text of `config.vhd` again. If you still remember the old status, you see no change and never paint it.

`CLOCK_SHOW` in `CORE/m2m-rom/m2m-rom.asm` of the template is an example for the steps 3 and 4: it shows the time in the first line of the demo menu. Step 2 is the text `00:00:00` in this line.

## Test

`python3 run_tests.py optm-live`

## Origin

C64MEGA65, commit `26c0178f` by sy2002.
