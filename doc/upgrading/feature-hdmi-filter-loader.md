# The firmware can load any pair of HDMI filters

- Kind: feature
- Area: video
- Size: S

## What you get

The routine `M2M$LOAD_POLYPHASE` copies a pair of filters, one horizontal and one vertical, into the scaler. It works at any time while the core runs, so a menu can offer several filters: sharp, soft, with scanlines or with the look of a CRT. The Shell uses the same routine for the pair that it loads when it starts.

The routine is only the loader. The menu lines, the tables with the filters and the code that connects the two belong to the core.

## Who needs it

Every core that wants more than the one built-in filter.

## Does your core have it?

Run this in the root of your core:

```
grep -rn 'M2M.LOAD_POLYPHASE  *SYSCALL' M2M/rom CORE/m2m-rom
```

No output means that you do not have it. The Amiga core and the Game Boy core carry the same routine in their `CORE/m2m-rom/m2m-rom.asm`: delete it there when you take over the version of the template, because a name can exist only once.

## Files

- `M2M/rom/tools.asm`, the last routine
- `M2M/rom/filters.asm`
- `M2M/rom/tests/polyphase_test.asm` and `polyphase_test.exp`

## How to take it over

1. Copy the routine to the end of `tools.asm` and replace `LOAD_ASCAL_FLT` in `filters.asm`.
2. Add your filters. `M2M/video_filters/convert.py` makes a table for the firmware from a filter of MiSTer. Each table takes 256 words of the firmware ROM.
3. Call the routine from `PREP_START` for the saved selection and from `OSM_SEL_POST` when the user selects another filter: `R8` points to the horizontal table and `R9` to the vertical one.

The scaler uses the tables only in its polyphase mode. With `ASCAL_USAGE` at 2 in `config.vhd`, the mode is what `mega65.vhd` puts on `qnice_ascal_mode_o`. If your menu mixes these filters with the built-in modes of the scaler, it is easier to set `ASCAL_USAGE` to 1 and to let the firmware write the mode to `M2M$ASCAL_MODE` before it loads a pair.

## Test

`python3 run_tests.py polyphase`, or `python3 testbed.py polyphase_test` in `M2M/rom/tests`.

## Origin

C64MEGA65, issue #223, commits `7976c745` and `57c15c03` by sy2002.
