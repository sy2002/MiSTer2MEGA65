# One command runs all tests

- Kind: tool
- Area: tests
- Size: M

## What you get

Three parts that the tests of the other cards stand on:

- The runner `run_tests.py`. The command `python3 run_tests.py gate` runs every test that takes up to about a minute, one after the other, and prints one line for each. In its messages a test is called a suite. It shows the end of the output of a test that fails, and it stops a test that hangs. Its exit status is 0 only if no test has failed, so a script or an agent can judge the result.
- The testbed for the firmware. `M2M/rom/tests/testbed.py` assembles a small QNICE program that calls a routine of the Shell, runs it in the QNICE emulator and compares what it prints with what is expected. You need no MEGA65 for this.
- Stand-ins for the Xilinx libraries. Many VHDL files of M2M use parts of `unisim` and `xpm`, which only Vivado has. `M2M/vhdl/tests/stubs/` replaces them, so that the free simulators GHDL and nvc can read these files. `M2M/tools/cut_entity.py` cuts the ports of an entity out of a file and gives it an empty body, for tests that only look at the connections.

## Who needs it

Every core that takes over a card together with its test, and every core on which an agent works alone. When a card says `python3 run_tests.py menu-size`, it means this runner.

## Does your core have it?

Run these two commands in the root of your core:

```
ls run_tests.py M2M/rom/tests/testbed.py M2M/vhdl/tests/stubs/README.md M2M/tools/cut_entity.py
git ls-files CORE M2M | grep -E '/(suites\.py|run_all\.sh)'
```

The first command names each part that is missing. The second one finds a runner of another kind. C64MEGA65 has `CORE/vhdl/test/suites.py`, and AExp has `CORE/sim/run_all.sh`.

A core with a runner of its own can keep it. The command of each test is the value `run` in its `suite.json`. It ends with the line `RESULT: PASS` or with `RESULT: FAIL` and a reason, and with the status 0 or 1, so every runner can call it. The two tests that need a new Icarus Verilog (`project-verilog` and `check-sources-verilog`) can also end with `RESULT: SKIP`, a reason and the status 2. The entries for the test `menu-size` look like this:

```
suites.py    "menu_size": ("M2M/rom/tests", ["python3", "testbed.py", "menu_test"], r"^RESULT: PASS$", 60),
run_all.sh   step menu_size python3 "$ROOT/M2M/rom/tests/testbed.py" menu_test
```

Both runners can also live side by side, because `run_tests.py` looks only at files with the name `suite.json`.

## Files

- `run_tests.py`, with its own test `M2M/tools/tests/run_tests_test.py`
- `M2M/rom/tests/testbed.py`, `M2M/rom/tests/README.md` and `M2M/rom/tests/.gitignore`
- `M2M/vhdl/tests/stubs/`
- `M2M/tools/cut_entity.py`
- the files `suite.json` in the folders of the tests

## How to take it over

1. The tests of the firmware need two other cards. If your core does not have them, take them first: `fix-qasm-bootstrap.md` brings `CORE/make_qasm.sh`, which builds the QNICE assembler, and `fix-qnice-fat32.md` brings a QNICE emulator with the option `-b`. The emulator of M2M V2.0.1 does not have this option.
2. Copy `run_tests.py` into the root of your core. It searches below `M2M/` and `CORE/` for files with the name `suite.json`. Each one describes the tests of its folder. The head of `run_tests.py` explains the format, and all six values of an entry are required.
3. Copy the other files of the list, but not the files `suite.json` of `M2M/tools/tests/` and `M2M/rom/tests/`. These two describe several tests. Write them new, with the entries of the tests that you have. An entry without its test fails. Every test that you take over later brings its entry with it.
4. If your core has files with the same names in `M2M/rom/tests/`, as C64MEGA65 has, compare them first. The old programs `dirbrowse_test.asm`, `llist_test.asm` and `keyboard_test.asm` in `M2M/rom/` have no checker. You can delete them.
5. Build the programs of QNICE. They are not in git:

```
CORE/make_qasm.sh
( cd M2M/QNICE/emulator && bash make.bash )
```

6. Install the simulators that you want to use. The runner looks for `ghdl` and `nvc` in the path. If they are somewhere else, put their full names into the environment variables `GHDL` and `NVC`.

What to look out for:

- A test whose tool is missing is skipped, and this is not a failure. The same happens with a test that finds out by itself that a tool is too old. So read the last line, for example `17 passed, 0 failed, 1 skipped`. If nothing could run at all, the status is 2. With the option `--no-skip` each of these tests counts as failed.
- The test `vhdl-stubs` reads 14 files, among them your `CORE/vhdl/globals.vhd`. If your core has renamed or removed one of them, or if your `globals.vhd` uses a package of your own, change the list `users` in `M2M/vhdl/tests/stubs/run.sh`.
- One of these 14 files is `M2M/vhdl/vdrives.vhd`. The version of M2M V2.0.0 and V2.0.1 has port maps that nvc cannot read: `vhdl-stubs` says FAIL, and the reason is `formal name must be locally static`. Take over the port maps of the template first, as step 5 of `tool-fullsystem-sim.md` says, or run only `vhdl-stubs-ghdl`.
- The scripts `run.sh` have to stay executable when you copy them.
- A test checks the template's version of a file. If your core has changed that file, take the test together with the change that it belongs to.
- You need Python 3.9 or newer and a C compiler. The runner does not work on Windows.

A test of your own needs only an entry in a `suite.json` next to it, and it has to print the `RESULT` line as its last line. `M2M/rom/tests/README.md` shows how to write a test for the firmware, and `M2M/vhdl/tests/stubs/README.md` how a VHDL test uses the stand-ins.

## Test

`python3 run_tests.py run-tests vhdl-stubs vhdl-stubs-ghdl` tests the runner with small tests that fail, hang or print no result, and the stand-ins with nvc and with GHDL. If `vhdl-stubs` fails, see the point about `vdrives.vhd` above. The testbed has no test of its own: `python3 run_tests.py menu-size` is a short test that uses it, if you have taken it over.

`python3 run_tests.py --list` shows all tests that the runner finds and the tools that are missing.

## Origin

New in the template (`c674c62`, `5a145e7`, `8f352da`, and `5ceaaf4` for `cut_entity.py`, 2026-12-29) by sy2002. The idea and the form of the output come from the runner of C64MEGA65, the group `gate` from the one of AExp, and most of the stand-ins from the tests of C64MEGA65.
