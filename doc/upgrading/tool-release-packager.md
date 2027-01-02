# One command packs a release of the core

- Kind: tool
- Area: build
- Size: S

## What you get

A release of a core consists of many small files, and each of them is easy to get wrong: a bitstream for every board, the same as a `.cor` file (the format that the MEGA65 writes into its flash memory), the empty file for the settings of the menu, and the notes. `make_release.py` collects and names them:

```
python3 make_release.py V1.1 ~/releases
python3 make_release.py WIP-V1-A6 ~/releases R3,R6
```

The first command makes the folder `~/releases/<name of the core>-V1.1` with the files for all boards. The second one packs an alpha version for two boards.

The script stops when the version on the command line is not the one in the source of the core, when a bitstream is missing, when the build of a board failed, or when the folder already has files in it. It reads the results of the builds from the logs of `CORE/build_all.sh`, see `fix-release-build-result.md`, and warns if there is no result for a bitstream. If you pack all boards, it also warns about bitstreams that were not built today. With `--force` it writes into a folder that already has files. It deletes the old files of the boards that it packs before it makes the new ones, so a run that ends with an error leaves no old core file next to a new bitstream. The bitstreams of boards that it does not pack this time stay there, and the summary names them, because a release must not mix two builds by accident.

## Who needs it

Every core that gives its bitstreams to other people.

## Does your core have it?

Run this in the root of your core:

```
ls make_release.py CORE/release.toml
```

You have it if both files exist. A `make_release.py` without `CORE/release.toml` is a script of your own. C64MEGA65, AExp and gbc4mega65 have it.

## Files

- `make_release.py`
- `CORE/release.toml`, the settings of your core
- `CORE/tests/build_scripts/test_make_release.py`, its test

## How to take it over

1. Copy `make_release.py` and `CORE/release.toml`. Do not change `make_release.py`: everything about your core belongs into `CORE/release.toml`, and you can replace the script with a newer one at any time.
2. In the section `[core]`, set `file_base` (the beginning of all file names), `display_name` (the name of the core inside the `.cor` file) and `boards`.
3. Define the version once, as a constant in `CORE/vhdl/config.vhd`, and use it in the other strings, as `feature-core-version-constant.md` describes it. The constant has to be a plain text on one line. In the section `[version]`, set `check` to `core_version_constant`, `file` to `CORE/vhdl/config.vhd` and `constant` to the name of the constant. This is how the Game Boy core does it:

```vhdl
constant CORE_VERSION : string := "WIP-V2-A2";
constant CFG_FILE          : string := "/gbc/gbc4mega65-" & CORE_VERSION & ".cfg";
constant CORENAME          : string := "Game Boy for MEGA65 " & CORE_VERSION;
```

4. In `[shell_config]`, set `filename` to the last part of `CFG_FILE`. In the example this is `gbc4mega65-{version}.cfg`. If the two names differ, the core does not find its settings, so the script compares them and stops. If your core does not save settings, set `enabled = false`.
5. In `[release_notes]` and `[alpha]`, say whether the release needs `VERSIONS.md`, and whether an alpha or beta version needs a line in the table of `doc/inofficial.md`. The values are `required`, `optional` and `skip`.
6. Checks and files that only your core has go into the file `CORE/release_hooks.py`. The script calls its function `validate(ctx)` before it writes anything, and `after_package(ctx)` at the end. AExp and gbc4mega65 use this to put their documents into the release, C64MEGA65 has checks there.

The script needs Python 3, `bash`, and `coretool` or `bit2core` from the mega65-tools. It takes the bitstreams from the folders in which Vivado and `CORE/build_all.sh` leave them, for example `CORE/CORE-R6.runs/impl_1/mega65_r6.bit`.

Versions are named `V1`, `V1.1`, `WIP-V1-A6` (alpha) or `WIP-V1-B1` (beta). The option `--ignore` allows any other name.

## Test

`python3 run_tests.py make-release` packs a release in a temporary folder, with small files as bitstreams and a fake `coretool`, and tries the builds that the script has to refuse. It uses your `release.toml` and your `config.vhd`, but not your `release_hooks.py`.

`python3 make_release.py --help` reads your `release.toml` as well and shows the name of your core. Then pack a real build and look at the summary that the script prints.

## Origin

C64MEGA65 (`8cfe5799`, 2026-05-05) by sy2002, also used by the Amiga and Game Boy cores. In the template since commit `c8404fb` (2026-07-21).
