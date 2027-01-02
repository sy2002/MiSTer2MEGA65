# GitHub runs the quick tests for every push

- Kind: tool
- Area: tests
- Size: S

## What you get

`.github/workflows/gate.yml` runs `python3 run_tests.py gate` on a computer of GitHub, for every push and for every pull request. A green or a red mark next to the commit shows the result, also for a change of somebody who has no simulator installed. It also shows a mistake that a Mac hides, for example a file name with a wrong capital letter, because the tests run on Linux there.

The workflow gets its tools itself, in fixed versions: GHDL and nvc from their releases, with a checksum, Icarus Verilog from one commit of its source, and the QNICE tools from the submodule `M2M/QNICE`. It can only read the repository, and it needs no secrets. It does not build a bitstream, because there is no Vivado.

It starts the runner with the option `--no-skip`: a suite whose tool is missing counts as failed. Without the option such a suite is skipped, and a run in which GHDL was not installed would be green and prove little.

## Who needs it

Every core on GitHub that has the test runner (`tool-test-runner.md`) and its suites. For a private repository, look at the minutes first: GitHub counts them, and your account pays for what is above its free minutes. Plan maybe an hour for each run with all suites of the template, because GitHub installs the tools before it starts the gate. The first run shows the real time.

## Does your core have it?

```
grep -rn "run_tests.py" .github
```

No output, or the message that there is no `.github`, means no.

## Files

- `.github/workflows/gate.yml`
- `run_tests.py`, which needs the option `--no-skip`
- `M2M/tools/tests/run_tests_test.py`: the function `test_workflow`, a check that the workflow has every tool

## How to take it over

1. Take over the test runner first, and make sure that `python3 run_tests.py gate` passes on your computer. The workflow builds the QNICE tools with `CORE/make_qasm.sh`, which comes with `fix-qasm-bootstrap.md`.
2. Look whether your runner is new enough: `python3 run_tests.py --help` has to show `--no-skip`, and `grep -c "def test_workflow" M2M/tools/tests/run_tests_test.py` has to print 1. If not, copy both files again. Then copy the workflow file. If no suite in the group `gate` of your core needs one of the tools (`python3 run_tests.py --list` shows the groups, and `needs` in the `suite.json` files the tools), you can delete the step that installs it.
3. If your suites need another tool, `run_tests.py` has to know it (`NEEDS` and `find_tools`). Add a step to the workflow that installs it, and a line in `INSTALLED` in `M2M/tools/tests/run_tests_test.py` that says how to recognize this step. Load the tool from its own project, with a fixed version and a checksum, and not with an action of somebody else. Leave the step that builds Icarus Verilog as it is: the package of Ubuntu 24.04 is version 12.0, and with it `project-verilog` fails here (see `tool-source-check.md`).
4. Push it. GitHub starts the first run at once, on the branch that you have pushed. If nothing happens, Actions are switched off for the repository. This is the normal state of a fork: the user switches them on in its tab "Actions". In a repository that is no fork, he allows them in the settings, under "Actions" and "General".
5. Open the tab "Actions" of the repository and look at the run. The last line of the step "Run the gate" is the same as on your computer, and nothing may be skipped. If a suite fails, one more step shows its complete output. GitHub stops the run after 120 minutes: if your gate needs more, raise `timeout-minutes` in the workflow file.

A branch with an open pull request in the same repository runs twice for each push, once for the push and once for the pull request. If your core is private and that costs too much, delete one of the two entries below `on:`. A tag starts no run, because its commit has had one on its branch.

If you do not want the workflow, delete the file. Nothing else depends on it.

## Test

`python3 run_tests.py run-tests` tries the option `--no-skip`, and checks that the workflow gets every tool that a suite of the gate asks for, that every file that it loads from a release has a checksum and every foreign action a fixed commit, and that the workflow can only read.

The commands of the workflow ran on a Mac, except the ones that install the tools. The complete workflow has never run on GitHub.

## Origin

New in the template.
