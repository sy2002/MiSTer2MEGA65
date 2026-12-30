# Ctrl-C ends the build together with everything that Vivado has started

- Kind: tool
- Area: build
- Size: S

## What goes wrong without it

Vivado starts processes of its own for the synthesis and the implementation. If you stop `CORE/build_all.sh` with Ctrl-C, they can go on for hours. They use the processor and the memory, they write into the folders of the next build, and you have to find and stop them by hand.

With this change, Ctrl-C ends all of them: first with a polite signal, and by force if something is still there after ten seconds. `kill` with the number of `build_all.sh` does the same for a build in the background. The script then starts no other board and no re-roll, and prints no summary that looks like a finished run. Its status is 130 after Ctrl-C and 143 after `kill`.

## Who needs it

Everybody who starts `CORE/build_all.sh` at a terminal, and everybody who has to stop a build that runs in the background.

## Does your core have it?

```
grep -n "stop_vivado\|terminate_child" CORE/build_all.sh
```

No output means no. `terminate_child` is the version of gbc4mega65, which has no re-roll and needs the program `setsid` for the full effect.

## Files

- `CORE/build_all.sh`: the functions `run_vivado`, `groups_below`, `stop_vivado`, `say` and `stopped`, the four `trap` lines behind them, and the two places that start Vivado
- `CORE/tests/build_scripts/test_build_all.py`

## How to take it over

If your core copies `build_all.sh` from the template, as `tool-build-one-command.md` says, it has this change already. In a script of your own:

1. Copy the five functions and the `trap` lines in front of the loop over the boards.
2. Start Vivado only through `run_vivado`, in the first pass and in the re-roll. The function adds `-mode batch -notrace`.
3. Take over the two parts of the comment at the head of the script: the one about Ctrl-C and the line `STOP_WAIT`, the number of seconds before the force.

What you should know before you change it:

- `set -m` gives a background job a process group of its own. This works in the bash 3.2 of macOS and in newer ones on Linux, and it needs no other program.
- A process in the background must not read from the terminal, so Vivado gets an empty input.
- Vivado is no longer in the group of the terminal. Without the `trap` for `HUP` it would go on when you close the window. With `nohup` in front of the script, the build goes on after a logout as before, because a script cannot switch a signal on again that `nohup` has switched off.
- Vivado does not get Ctrl-\\ from the terminal any more either, so there is a `trap` for `QUIT`, too.
- The messages after a signal come from a subshell (`say`). In `./build_all.sh 2>&1 | tee build.out`, Ctrl-C ends `tee` as well. A plain `echo` into this pipe can end the script before it has stopped Vivado.
- Do not switch the signal `PIPE` off in the script instead. The bash 3.2 of macOS keeps the text of an `echo` that has failed and prints it into every `$( .. )` that follows, so a number in this text would look like the number of a process. This can also happen when the terminal is gone or the disk is full. That is why `stop_vivado` looks so closely at the numbers that it gets.
- The script also ends processes below Vivado that have a process group of their own. It never looks for a process by its name.

## Test

`python3 run_tests.py build-all` runs the script with a program that acts like Vivado and starts two processes that sleep. It stops the script with both signals, during the first pass and during the re-roll, with Ctrl-C and Ctrl-\\ at a terminal, with a pipe whose reader is gone, and with a Vivado that ignores the first signal, and checks each time that nothing is left. Nobody has tried it with Vivado yet: look at `ps -A | grep -i vivado` after a Ctrl-C during the synthesis and once during the implementation.

The suite tests the complete `build_all.sh` of `tool-build-one-command.md`, also its re-roll and its summary. In a core with a script of its own it says FAIL, although this change is right. The cases of this card are `stopped`, `stopped_by_force`, `terminal`, `nobody_reads`, `logout` and `killed_by_the_system`. The output has the name of each case on a line of its own, and a line with `FAIL` below it for each mistake.

## Origin

gbc4mega65 (`5ca090c`) by sy2002. The template does it without `setsid` and also for the re-roll.
