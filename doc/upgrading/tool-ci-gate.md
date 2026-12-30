# GitHub runs the quick tests for every push

- Kind: tool
- Area: tests
- Size: S

## What you get

`.github/workflows/gate.yml` runs `python3 run_tests.py gate` on a computer of GitHub, for every push and for every pull request. A green or a red mark next to the commit shows the result, also for a change of somebody who has no simulator installed. It also shows a mistake that a Mac hides, for example a file name with a wrong capital letter, because the tests run on Linux there.

The workflow installs GHDL, nvc, Icarus Verilog and the QNICE tools itself, in fixed versions and with their checksums. It can only read the repository, and it needs no secrets. It does not build a bitstream, because there is no Vivado.

`run_tests.py` has a new option for it, `--no-skip`: a suite whose tool is missing counts as failed. Without the option such a suite is skipped, and a run in which GHDL was not installed would be green and prove little.

## Who needs it

Every core on GitHub that has the test runner (`tool-test-runner.md`) and its suites. For a private repository, look at the minutes first: GitHub counts them, and your account pays for what is above its free minutes.

## Does your core have it?

```
grep -rn "run_tests.py" .github
```

No output, or the message that there is no `.github`, means no.

## Files

- `.github/workflows/gate.yml`
- `run_tests.py`: the option `--no-skip`
- `M2M/tools/tests/run_tests_test.py`: the tests of the option, and a check that the workflow has every tool

## How to take it over

1. Take over the test runner first, and make sure that `python3 run_tests.py gate` passes on your computer.
2. Take over `--no-skip` and copy the workflow file. If no suite in the group `gate` of your core needs one of the tools (`python3 run_tests.py --list` shows the groups, and `needs` in the `suite.json` files the tools), you can delete the step that installs it.
3. If your suites need another tool, add a step that installs it, and a line in `INSTALLED` in `M2M/tools/tests/run_tests_test.py` that says how to recognize this step. Load the tool from its own project, with a fixed version and a checksum, and not with an action of somebody else.
4. Push it. GitHub starts the first run at once, on the branch that you have pushed. If nothing happens, Actions are switched off for the repository: the user has to allow them in its settings, under "Actions" and "General". This is the normal state of a fork.
5. Open the tab "Actions" of the repository and look at the run. The last line of the step "Run the gate" is the same as on your computer, and nothing may be skipped. If a suite fails, one more step shows its complete output.

A branch with an open pull request in the same repository runs twice for each push, once for the push and once for the pull request. If your core is private and that costs too much, delete one of the two entries below `on:`. A tag starts no run, because its commit has had one on its branch.

If you do not want the workflow, delete the file. Nothing else depends on it.

## Test

`python3 run_tests.py run-tests` tries the option `--no-skip`, and checks that the workflow gets every tool that a suite of the gate asks for, that every file has a checksum and every foreign action a fixed commit, and that the workflow can only read.

The commands of the workflow ran on a Mac, except the ones that install the tools. The complete workflow has never run on GitHub.

## Origin

New in the template.
