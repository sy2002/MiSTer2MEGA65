# The release script stops when the build of a board failed

- Kind: fix
- Area: build
- Size: S

## What goes wrong without it

`make_release.py` packages every bitstream that it finds, also one that missed timing or failed a sign-off gate, and it says nothing. The file alone does not show it: Vivado writes the bitstream before `CORE/build_bitstream.tcl` looks at the timing and at the gates. After a build that failed early, the bitstream of an older build is still in the folder.

With the fix, the script reads the result of each board from the logs of `CORE/build_all.sh`. If a build failed, it stops before it writes anything and shows why:

```
[FAIL] Failed build: R4. Nothing was written.
  RESULT R4 SIGNOFF-FAILED WNS=0.312 WHS=0.036
      GATE R4: clock hr_clk missing (common.xdc)
```

A bitstream from the Vivado IDE has no result. The script then packages it with a warning that names the board and says what to do. If the timing report of Vivado shows a violation, it stops as well.

## Who needs it

Every core that makes its releases with `make_release.py`.

## Does your core have it?

```
grep -n "allow-failed-build" make_release.py
```

No output means no.

## Files

- `make_release.py`: the section `Result of the build`, its call in `main`, the option `--allow-failed-build`, and `warn` and `print_summary`, which can show a warning with all of its lines
- `CORE/build_all.sh`: a comment, because both files use the same rule for the result of a board
- `CORE/tests/build_scripts/test_make_release.py` and `CORE/tests/build_scripts/suite.json`

## How to take it over

1. If you have not changed your `make_release.py`, replace it with the one of the template. Otherwise take over the parts named above.
2. Your core needs the build scripts, see `tool-build-one-command.md`. The script reads `CORE/build_R3_reroll.log`, or `CORE/build_R3.log` if there was no re-roll, and there the last line that starts with `RESULT R3`. `OK` passes, and every other word stops the release. If your scripts use other names or a word of their own, change `_result_of_log`.
3. Copy the test, and add its entry to `suite.json`.

Three things that you may meet:

- A result counts only if the log belongs to the bitstream. The script compares the times of the two files, and also the times inside of them: Vivado writes the start and the end of its session into the log, and the time of the bitstream into the first bytes of the `.bit` file. So a copy of the folder with new file times leads to a warning and not to a wrong OK. A log that ends in the middle comes from a build that was killed, and counts as failed.
- A re-roll that you have started by hand leaves no log, but the file `mega65_r3_reroll.txt` next to the bitstream. The script accepts it as a good result, because `CORE/reroll_bitstream.tcl` writes it only after timing and gates have passed.
- `--allow-failed-build` packages a failed build nevertheless, for example as a test build for one person. The summary then contains a warning. `--force` and `--ignore` do not do this.

## Test

`python3 run_tests.py make-release` runs the script in a temporary folder with small files as bitstreams, logs and reports. It needs neither Vivado nor `coretool`. The texts of Vivado in it come from public reports and logs of the versions 2015.4 to 2024.2. Nobody has run it with the files of a real build yet.

## Origin

Found by reading the code during the work on V2.1.0, and written for the template.
