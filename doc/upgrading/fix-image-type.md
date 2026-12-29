# The image type of the core reaches the drive

- Kind: fix
- Area: drives
- Size: S

## What goes wrong without it

`PREP_LOAD_IMAGE` can tell the Shell which kind of disk image the user has selected, for example D64 or D81. The Shell loses this number while it loads the file and always hands a 0 to the drive. A core with more than one image format treats every image as the first one.

## Who needs it

Every core whose `PREP_LOAD_IMAGE` returns an image type other than 0.

## Does your core have it?

Run this in the root of your core:

```
grep -c LOAD_IMAGE_TYPE M2M/rom/shell.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/shell.asm`, two places in `LOAD_IMAGE`
- `M2M/rom/shell_vars.asm`, the variable `LOAD_IMAGE_TYPE`
- `M2M/rom/tests/load_image_test.asm` and `load_image_test.py`

## How to take it over

1. Add the variable.
2. Store `R9` in it behind the call of `PREP_LOAD_IMAGE`, when the core has accepted the file.
3. Load it back into `R7` behind `_LI_FREAD_EOF`, in the branch for disk images.

The type arrives in the core at the port `img_type_o` of `vdrives.vhd`. Connect it to your drive.

## Test

`python3 run_tests.py load-image`

## Origin

C64MEGA65, issue #91, commit `f3e0ec23` by sy2002.
