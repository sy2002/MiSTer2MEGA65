# make_config.sh works from every folder and reports wrong arguments

- Kind: fix
- Area: build
- Size: S

## What goes wrong without it

`make_config.sh` makes the empty config file for the settings of the menu. With the wrong number of arguments it prints its help, makes no file, and ends with status 0, so a script that calls it goes on as if everything was right. On macOS, `auto` finds no size if `config.vhd` contains a letter in Latin-1, for example in the name of an author. It also works only in the folder `M2M/tools`, and there it leaves the new file, which git then shows as untracked.

## Who needs it

Every core that makes its config file by hand or in a script of its own. `make_release.py` checks the file itself.

## Does your core have it?

Run this in the root of your core:

```
bash M2M/tools/make_config.sh > /dev/null && echo old
```

If it prints `old`, you do not have it. The C64, Amiga and Game Boy cores do not have it.

## Files

- `M2M/tools/make_config.sh`
- `.gitignore`: `/*.cfg` and `/M2M/tools/*.cfg`
- `M2M/tools/tests/make_config_test.py` and its entry in `M2M/tools/tests/suite.json`

## How to take it over

1. Replace the script. If your `config.vhd` has no `OPTM_FLAGS`, `RMB_FILES` or `RMB_PATH_SIZE`, keep your own sum in the branch for `auto`, and take the line `export LC_ALL=C`, the function `usage`, the `exit 1` behind it and the variable `config_vhd`.
2. Add the two lines to `.gitignore`. They cover the two folders in which the script is usually started. Do not write `*.cfg` without a folder: this would also hide files that belong into git, for example the linker files `ld.cfg` in the test benches of the C64 core. If the name of your config file does not end with `.cfg`, write its name there, or always write the file to the SD card.

## Test

`python3 run_tests.py make-config`

The test uses `M2M/tools/check_menu.py` of `tool-menu-checker.md`, and it reads `OPTM_FLAGS`, `RMB_FILES` and `RMB_PATH_SIZE` from your `config.vhd`. In a core without them it stops. Then try the script by hand: the command above has to print nothing, and `bash M2M/tools/make_config.sh test.cfg auto` has to make a file with one byte for each line of your menu.

## Origin

Found while the chapter about the menu was written. Repaired and tested in the template by sy2002.
