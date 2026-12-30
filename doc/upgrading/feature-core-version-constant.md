# The version of the core stands in one place

- Kind: feature
- Area: build
- Size: S

## What you get

One constant in `CORE/vhdl/config.vhd` has the version of the core. The name on the serial console, the texts on the welcome screen and the help pages, and the name of the config file (the settings of the menu on the SD card) are built from it:

```vhdl
constant CORE_VERSION : string := "V1.0";
constant CFG_FILE          : string := "/m2m/m2m-demo-" & CORE_VERSION & ".cfg";
constant CORENAME          : string := "M2M DEMO CORE " & CORE_VERSION;
```

Each version of the core has a config file of its own. This matters because each byte of the file belongs to the line of the menu with the same number. A core with a new menu that reads the file of an old one gives the old settings to the wrong lines.

`make_release.py` compares the constant with the version on its command line. It also compares the name that `config.vhd` builds with the name of the file in the release, and stops if they differ: the core would not find the file, and it would not save the settings of anybody.

## Who needs it

Every core that has more than one version. A core that already has the constant needs only the check in `make_release.py`.

## Does your core have it?

Run this in the root of your core:

```
grep -n 'constant CORE_VERSION' CORE/vhdl/config.vhd
grep -n 'def check_config_file_name' make_release.py
```

The first command finds the constant, the second one the check of the two names. C64MEGA65, AExp and gbc4mega65 have the constant. C64MEGA65 also has a check in its `CORE/release_hooks.py`, but with fixed names.

## Files

- `CORE/vhdl/config.vhd`: `CORE_VERSION`, `CFG_FILE`, `CORENAME`, the welcome screen and the first help page
- `CORE/release.toml`: the sections `[version]` and `[shell_config]`
- `make_release.py`: `vhdl_string`, `check_config_file_name` and its call in `main`
- `M2M/tools/tests/release_names_test.py` and its entry in `M2M/tools/tests/suite.json`
- `M2M/rom/tests/testbed.py`: `settings_path`, and its callers in `shell_session_test.py` and `fullsystem/cards.py`

## How to take it over

1. Write `constant CORE_VERSION : string := "V1.0";` with your version in front of the welcome screen in `config.vhd`. It has to stand on one line and be a plain text, because `make_release.py` reads it. The version follows the rules of `make_release.py`: `V1`, `V1.1`, `WIP-V1-A6` or `WIP-V1-B1`.
2. Use the constant in `CFG_FILE`, in `CORENAME` and in every text that shows the version. A longer version makes these lines longer: they still have to fit into the window of the welcome screen and of the help pages.
3. In `CORE/release.toml`, set `check = "core_version_constant"`, `file = "CORE/vhdl/config.vhd"` and `constant = "CORE_VERSION"` in `[version]`, and in `[shell_config]` set `filename` to the last part of `CFG_FILE`, with `{version}` in the place of the version.
4. Take the function `vhdl_string`, the function `check_config_file_name` and the line that calls it in `main` from `make_release.py`, or the complete script. The function reads the texts and the constants behind `CFG_FILE`. If your `CFG_FILE` is built in another way, for example by a function, the script stops and says so. The config file of a core that sets `enabled = false` in `[shell_config]` is not checked.
5. If your `CORE/release_hooks.py` has a check of the same kind, as in C64MEGA65, remove it.
6. If your core has the suite `shell-session` or the full-system simulation, take `settings_path` and its two callers, too. An older version of these tests takes the first text behind `CFG_FILE` for the whole name, so it puts the settings into a file that the core does not open. The function needs `vhdl_string` of `make_release.py`.
7. The first version with a new file name does not find the settings of the user. Say so in the release notes, and put the new file on the SD card.

## Test

`python3 run_tests.py release-names`. It packs small releases with names that fit and with names that differ, and it compares the two names of your core.

## Origin

The constant: C64MEGA65, AExp and gbc4mega65 by sy2002. The check of the two names: C64MEGA65 (issue #239) by sy2002, made independent of the core for the template.
