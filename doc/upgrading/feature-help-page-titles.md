# Help pages get a title in another color

- Kind: feature
- Area: menu
- Size: S

## What you get

The first line of a help page that contains two equals signs in a row is its title, for example ` Keys ============ 2 of 7`. The Shell shows it in the color of the headlines in the menu. This also works on the welcome screen. A page without such a line looks as before.

## Who needs it

Every core with help pages.

## Does your core have it?

Run this in the root of your core:

```
grep -n '^_WHS_TITLE' M2M/rom/whs.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/whs.asm`: `_WHS_TITLE`, and its call in `WHS_SHOW_PAGES`
- `M2M/rom/screen.asm`: a comment at `SCR$PRINTSTR`
- `CORE/vhdl/config.vhd`: the titles of the three help pages of the demo core
- `M2M/rom/tests/help_titles_test.py`. The tools that it uses come with `feature-settings-flags.md`

## How to take it over

1. Take `_WHS_TITLE` and its call. The call stands in front of the one that prints the page.
2. Look at your pages. If one of them already uses a line of equals signs, for example below a headline, that line is colored now. Put the signs behind the headline instead.
3. If your `SCR$PRINTSTR` starts a new line at other characters than the one of the template, change `_WHS_TITLE` in the same way.

## Test

`python3 run_tests.py help-titles`

The test builds the complete firmware and runs it in the QNICE emulator. So it also needs `feature-string-rom.md`, `feature-settings-flags.md`, and in `config.vhd` the constants `RMB_FILES` (0 is enough) and `RMB_PATH_SIZE` (256) of `feature-remember-files.md`. Without them it stops before it looks at a page. Then leave it out and open the welcome screen and each help page of your core.

## Origin

C64MEGA65, issue #251, commit `c45b9a69` by sy2002, 2026-12-18. The test is new.
