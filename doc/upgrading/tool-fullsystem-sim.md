# Simulate the whole Shell with the menu of your core

- Kind: tool
- Area: tests
- Size: L

## What you get

The real firmware runs on the simulated QNICE system with the `config.vhd` of your core. A script presses keys and inserts an SD card, and a check looks at the screens, at the menu bits, at the virtual drives and at the blocks that arrive on the card. This finds mistakes in the menu and in the callbacks of the firmware before the first synthesis, and it finds out whether the stack and the register banks are large enough.

The template brings scenarios for its demo core. They cover the start, the menu, the file browser, the virtual drives, the loading of a ROM, the saved settings, the keyboard shortcuts and two error messages. They are the examples for the ones of your core.

## Who needs it

Every core that uses the Shell, most of all while it writes its menu and before a release.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/rom/tests/fullsystem/tb/qsys_tb.vhd M2M/rom/tests/fullsystem/sim.py
```

If the files are missing, you do not have it. The C64 core has an older version with the same names, which contains the cartridge device of the C64. If you want the generic one, look for `drive_write` in `qsys_tb.vhd`.

## Files

- `M2M/rom/tests/fullsystem/`: `sim.py` runs scenarios, `results.py` reads the results, `cards.py` makes SD cards, `tb/` has the testbench and the model of the SD card, `scenarios/` has the scenarios, `README.md` explains all of it
- `M2M/rom/tests/mkfat32.py`: builds the SD card
- `M2M/vhdl/tests/xpm_cdc_array_single_stub.vhd`: takes the place of a Xilinx part inside `vdrives.vhd`

## How to take it over

1. Copy the files. You need the simulator nvc; GHDL cannot run this testbench.
2. The testbench connects every port of `qnice_wrapper.vhd` and `vdrives.vhd` of the template. Compare the two port lists with yours and change the port maps in `tb/qsys_tb.vhd`. If your menu register has 256 bits, change the width of `control_m` as well.
3. `sim.py` changes a few lines in copies of the VHDL files. When a line looks different in your core, it stops and names it: adapt the function `changes()`. It also changes a number in the firmware that belongs to `fix-sd-slot-guard.md`. Without that card, delete the last four instructions of the function `change_waits()`, from the line with `_SDGF_LIMIT` on, because this label is not in your listing.
4. Take the repairs of `fix-sim-stoppers.md` and `fix-vdrives-blkcnt-7bit.md` first. Without them the simulation stops, because `qnice_wrapper.vhd` reads behind the end of a constant array and `vdrives.vhd` hands undefined bits to the CPU.
5. nvc does not accept `vdrives.vhd` of M2M V2.0.1: "formal name must be locally static". In the port maps of the two `xpm_cdc_array_single` with bits of all drives, the file has slices like `src_in((VDNUM * 1) - 1 downto (VDNUM * 0)) => ...`. Take over the four signals `cdc_q2m_in`, `cdc_q2m_out`, `cdc_m2q_in` and `cdc_m2q_out` of the template: each one collects the same bits in the same order outside of the port map. The function does not change.
6. If your core needs a ROM from the SD card to start (`C_CRTROMTYPE_MANDATORY` in `globals.vhd`), every scenario stops with "File not found or file read error" until its `card()` has this file. Give each one a `card()` and `sd int 1`, also `boot`. A real ROM of 256 KB takes about an hour, so take a short file with the same name.
7. Run `boot`. It sets `WELCOME_ACTIVE`, `RESET_KEEP` and the switches `..._AT_RESET` in a copy of your `config.vhd`, so take over `fix-gencfg-r7.md` first. Then write scenarios for your own menu, as `README.md` shows, and remove the ones of the demo core that do not fit. `fatal-lines`, `fatal-window` and `monitor` need only small changes.
8. If the firmware of your core talks to devices that do more than to keep data, write a model of them in the process `core_devices` of the testbench.

## Test

`python3 M2M/rom/tests/fullsystem/sim.py run boot`

If your core has `run_tests.py`, the scenarios are its suites with `sim-` in front of their names. `python3 run_tests.py gate` runs the short one.

## Origin

The C64 core (C64MEGA65), `M2M/rom/tests/fullsystem/`, written by sy2002. New in the template: the real `vdrives.vhd` with a model of the drives of a core, a script that waits for the firmware instead of a fixed time, scenarios with a check in one file, and one tool that shows the results.
