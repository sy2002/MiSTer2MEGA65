# Full-system simulation of the Shell

The real firmware runs on the real QNICE system with the real `config.vhd` of the core, and a script presses the keys. You see every screen, every menu bit that the core gets and every block that is written to the SD card, without a synthesis and without a MEGA65. Two things are not real: the SD card controller with its card is a model, and time runs faster than on the MEGA65. For this, a few lines of `config.vhd` and of the firmware are changed in a copy; the head of `sim.py` lists them all.

```text
scenarios/menu.py ---- keys ---->  +-------------------------------+ ---> screens
                                   | qnice_wrapper.vhd             | ---> menu bits, control register
cards.py ---- SD card ---------->  |   QNICE CPU, firmware ROM,    | ---> blocks written to the card
                                   |   string ROM, config.vhd      | ---> serial line
drive_read, drive_write -------->  | vdrives.vhd                   | ---> stack and register banks
                                   +-------------------------------+
```

The tests in the folder above run single parts of the firmware in the emulator of QNICE. They are fast, but they know neither the menu of your core nor how the parts work together. This simulation is slow and sees all of it. Use it for the menu of a new core, after a change of the Shell or of the callbacks in `CORE/m2m-rom/m2m-rom.asm`, and always before a release that you cannot test on a MEGA65.

## Running a scenario

You need Python 3.9 or newer, a C compiler, the assembler of QNICE (`CORE/make_qasm.sh` builds it) and the simulator [nvc](https://github.com/nickg/nvc); version 1.21.0 is tested. GHDL cannot do it: the testbench looks into the CPU with external names, which GHDL 5.1.1 does not support.

```bash
cd M2M/rom/tests/fullsystem
python3 sim.py list                 # what there is
python3 sim.py run boot             # simulate and check
python3 results.py screens boot     # look at the result
python3 sim.py check boot           # check the same run again after you have changed the check
```

Each scenario is also a suite of `run_tests.py` in the root of the repository, with `sim-` in front of its name: `python3 run_tests.py sim-boot`. A scenario simulates up to 250 milliseconds, and this takes between half a minute and seven minutes. So only `boot` belongs to the group `gate`, the others to the group `long`.

Everything goes into a folder that `python3 sim.py folder` shows; set `QSYS_WORK` to use another one. A run changes nothing in the repository, and it fails if a file there is different afterwards.

These scenarios come with the template. They use the menu of the demo core, so they are examples for yours.

| Scenario | What it shows |
|---|---|
| `boot` | the welcome screen, and Space ends it. When the core leaves the reset and gets keys and joysticks (`RESET_KEEP` and the switches `..._AT_RESET`) |
| `menu` | items, switches and a submenu; every selection arrives in the menu bits |
| `browser` | folders, long names, pages and the way back in the file browser |
| `drive` | an image is mounted, the core reads and writes blocks, and they arrive on the SD card |
| `rom` | a ROM is loaded into its device, and Space unloads it |
| `new-disk` | the core writes while the Shell copies another image: the block arrives in the old file |
| `save-delay` | a virtual drive waits as long as `config.vhd` says before it saves |
| `unmount` | Space unmounts one drive, a reset of the core all of them, and the open menu follows |
| `settings` | closing the menu saves the settings, and the next start finds them. One of them has a warning window |
| `remembered` | the image of a drive with "Remember Drive X" comes back at the next start |
| `together` | settings and two drives use the SD card in turns |
| `long-names` | names of 255 characters, the deepest points of the stacks |
| `no-card` | the SD card is missing at first |
| `other-card` | the user inserts another SD card: the settings are not written to it, and the file browser reads it |
| `shortcuts` | the keys F9 to F11 while the menu is closed |
| `monitor` | the way into the QNICE Monitor and back |
| `fatal-lines`, `fatal-window` | two menus that do not fit, and the error message |

## Writing a scenario for your core

When you replace the menu of the demo core, the scenarios that name its lines fail. Change the texts in them. Delete the scenarios of features that your core does not have, here and in `suite.json`.

Then write your own. A scenario is one Python file in `scenarios/`. Start with the menu that you have just written, because this is where new cores go wrong. The file has a first sentence that says what the scenario proves, the script and the check:

```python
"""The user can switch to NTSC, and the core gets the bit."""

from results import menu_bit

SESSIONS = ["""
reset
ready 100
press SPACE
press HELP
goto NTSC
press RETURN
screen ntsc
"""]


def check(run):
    run.expect("NTSC" in run.screen("ntsc").selected(), "the menu shows the selection")
    run.expect(menu_bit("C_MENU_NTSC") in run.menu_bits("ntsc"), "mega65.vhd gets its bit")
```

The bit of a menu item is the number of its line. `mega65.vhd` has these numbers in its constants `C_MENU_...`, and when you add a line to the menu and forget the constants, the core reacts to the wrong items. This check finds it: the text comes from `config.vhd` and the number from `mega65.vhd`.

Run the scenario, look at the screens, and write the check from what the user should see, not from what you see. Then break something on purpose, for example swap two lines in `OPTM_ITEMS`, and look whether the check notices. At last add the scenario to `suite.json`.

### The script

| Command | What it does |
|---|---|
| `reset` | releases the reset. Every script starts with it, after the `sd` commands. A second `reset` is a long press of the reset button |
| `reset_core` | a short press of the reset button: the core and its virtual drives are reset, the Shell goes on |
| `ready 100` | waits until the firmware waits for a key, at most 100 ms |
| `press HELP` | presses a key and waits until the firmware has done its work. The names are the ones of `M2M$KEY_...` in `M2M/rom/sysdef.asm`: `UP`, `DOWN`, `LEFT`, `RIGHT`, `RETURN`, `SPACE`, `RUNSTOP`, `HELP`, `F1`, `F3`, `F9`, `F11`, `F13`, `SHIFT`. `press DOWN 3` presses it three times, `press SHIFT+F9` two keys together (this is F10) |
| `goto Drive X` | presses cursor down until the highlighted line contains this text, in the menu and in the file browser. `goto UP White ball` goes up |
| `screen name` | takes a picture of the screen for the check |
| `sd int 1` | inserts the SD card into the slot at the bottom, `sd ext 1` into the one at the back, with `0` the card is taken out |
| `drive_read 0 3 1` | the core reads from virtual drive 0, starting with block 3, one block of 512 bytes |
| `drive_write 0 7 2 100` | the core writes two blocks from block 7 on. The data is `pattern(100, 1024)` of `cards.py` |
| `wait_saved 200` | waits until all drives have saved their data |
| `keys RUNSTOP+UP`, `keys NONE` | holds keys down, releases them |
| `patience 2000` | `press`, `goto` and the `drive_` commands give up when the firmware is busy for more than 300 ms. For a large image they need more patience |
| `wait_ms 10`, `wait_osm 0 500`, `wait_uart 500 text` | waits for a time, for the menu to disappear (0) or to appear (1), for a text on the serial line |
| `send ME8000` | types into the serial line, for example commands for the QNICE Monitor |
| `mark text` | a note in the list of events |

Use `goto` instead of counting lines. Then the scenario still works when the menu gets a new line.

A command that waits in vain writes a line with `TIMEOUT` into the list of events, and the scenario fails. All times are simulated times, and the firmware waits 128 times shorter than on the MEGA65: a message that stays for one second is gone after 8 ms. The head of `sim.py` explains how this works. A scenario can choose another number, for example `SPEEDUP = 1024`.

`SESSIONS` can hold more than one script. Each one is a new start after the power was off, with the SD card as the one before has left it. This is how `settings` shows that the settings are found again.

### The SD card

A function `card()` returns the content of the card. Without it there is none.

```python
from cards import Card, pattern

def card():
    sd = Card()
    sd.add_file("/mycore/Test Disk.img", pattern(1, 4096))
    sd.add_settings()               # the file of CFG_FILE, as M2M/tools/make_config.sh makes it
    return sd
```

Keep the files small. The firmware needs about 10 ms of simulated time to load one kilobyte, and as much again to save it.

Does your core need a ROM from the SD card to start (`C_CRTROMTYPE_MANDATORY` in `globals.vhd`)? Then every scenario needs a `card()` with this file and `sd int 1` in front of `reset`. Without them the Shell stops with "File not found or file read error". A real ROM of 256 KB takes about an hour, so take a short file with the same name: the simulation has no core that looks at it.

Both slots show the same card. If the user changes the card, add a function `back_card()`: it returns the card in the slot at the back. `run.writes(back=True)` and `run.blocks_after(back=True)` belong to this one, and `other-card` is an example.

### The check

`check(run)` calls `run.expect(condition, "what should be")` for each thing that it wants to see. The head of the classes in `results.py` lists what a run knows. The most important ones:

| Expression | Meaning |
|---|---|
| `run.screen("name")` | a screen: `.rows` and `.text`, `.cursor` (the highlighted line), `.selected()` (lines with a selection mark), `.shown`. `"text" in screen` is true if the window is visible and has the text |
| `run.menu_bits("name")` | the menu lines whose bit was set when this screen was taken |
| `menu_bit("C_MENU_...")` | the bit that `mega65.vhd` reads for a menu item |
| `menu_line("text")` | the number of a line in `OPTM_ITEMS`: its bit, and its byte in the file with the settings |
| `run.csr("name")` | the control register: `reset`, `pause`, `osm`, `keyboard`, `joy1`, `joy2` |
| `run.drives()` | what the core saw of its virtual drives |
| `run.blocks_after()` | the SD card at the end. `card().read_file(blocks, path)` reads a file from it |
| `run.serial`, `run.fatal()` | the text on the serial line, and the fatal error in it |
| `run.times("sd.log", "write")` | when something happened: the times of all lines of a log that contain a text |
| `run.sessions[1]` | the second session: all of the above, too |

### A core with a mistake

`PATCHES` changes files of the repository in the copy that the simulation uses. It reaches all files below `CORE/vhdl`, `CORE/m2m-rom`, `M2M/rom`, `M2M/tools`, `M2M/vhdl` and `M2M/QNICE/vhdl`. `fatal-lines` uses it to see an error message. It also helps to try a change of `config.vhd`, or to give the firmware another callback:

```python
PATCHES = {"CORE/vhdl/config.vhd": [(r"(constant OPTM_DY\s*:\s*natural\s*:=\s*)\d+;", r"\g<1>5;")]}
```

If each session needs changes of its own, `PATCHES` is a list with one entry per session, as in `boot`.

### A defect that is known

If a scenario finds a defect that you cannot repair now, keep the scenario. Describe the defect in `KNOWN_DEFECT`. In `FAILS`, name each expectation that fails because of it, and what the defect looks like there. This is a regular expression for the detail, the third argument of `run.expect`:

```python
KNOWN_DEFECT = "What is wrong, and where"
FAILS = {"the drive starts to save after the time in config.vhd": r"began after about 2[4-9]\d\d ms$"}
```

The scenario passes as long as exactly these expectations fail in exactly this way. If one of them fails in another way, there is a second defect, and the scenario fails. It also fails when an expectation works again, so that nobody forgets to remove the mark. So make the pattern as narrow as you can: a number, a text of the serial line, not only "it failed".

## Looking at a run

```text
python3 results.py screens menu         every screen as text, ">" is the cursor
python3 results.py screens menu item    only the screen "item"
python3 results.py serial menu          the serial line, with times in microseconds
python3 results.py menu menu            every change of the menu bits, with the texts of the lines
python3 results.py drives drive         mounts and blocks of the virtual drives
python3 results.py card settings        the blocks that were written to the card, byte by byte
python3 results.py events menu          what the script did, and how long the firmware needed
python3 results.py stack menu           stack and register banks, with the call chains
```

`settings:2` is the second session of `settings`.

## Stack and register banks

A call chain of the firmware that needs more register banks than `qnice_globals.vhd` has overwrites registers, and a stack that grows too far overwrites other data. Both happen without a message, and the emulator does not show them. So every run checks it: the simulation looks at the CPU in every clock cycle and compares the deepest points of the run with the limits of the firmware: `SHADOW_REGFILE_SIZE`, the end of the heap (`MENU_HEAP_SIZE`, `HEAP_SIZE`) for the main stack and `B_STACK_SIZE` for the file browser. It also notices when the Shell starts by itself in the middle of a run, which is what happens after a return address was lost.

It only sees the paths that a scenario takes. `bankdepth_test.py` in the folder above computes the deepest chain of register banks from the sources.

## What the simulation cannot see

- **The core.** There is only its `config.vhd`, `globals.vhd` and firmware. Whether the core does the right thing with a menu bit is the business of `mega65.vhd` and of the core.
- **The picture.** The screens come from the video RAM. Fonts, colors on the screen, sync and scaling are not simulated.
- **The board.** `framework.vhd`, the tops of the boards, the reset manager and the clocks are not there. The testbench combines the resets itself, and a long press of the reset button is only a reset of the testbench. Everything that differs between the boards is missing; `--board` changes one text.
- **The keyboard.** The script writes into the register that the firmware reads. `m2m_keyb.vhd`, the repetition of a key that is held down, and the way from a key of the MEGA65 to its bit in `M2M$KEY_...` are not there.
- **Real SD cards.** The model of card and controller always answers at once and without errors. Slow cards, bad contacts and everything on the wires of the card is not there.
- **Wait states and the HyperRAM.** No device ever lets QNICE wait, and the HyperRAM is a memory that is never busy. None of the scenarios here uses it, because the demo core loads its ROM into a device of its own. So a pass says nothing about `qnice2hyperram.vhd` and the arbiter.
- **What no scenario does.** The scenarios of the template do not open help pages, and have no dependent menu lines, no live texts, no submenus inside of submenus and no filters of the scaler. No card is taken out while a drive has unsaved data. If your core uses one of these, write a scenario for it.
- **Real time.** The clocks of the firmware run 128 times faster than its work. So a scenario cannot show that the firmware is fast enough for the core, and not how a wait feels.
- **Clock domains.** Everything runs on the clock of QNICE. A crossing without a synchronizer does not show.
- **Your own devices.** Behind each device ID of the core (from `0x0100` on) is a memory that keeps what the firmware writes. Two drives with the same device in `C_VD_BUFFER` share it, as they would in the core. A device that checks a ROM or a cartridge says that every file is good, and it is idle while nothing is loaded. If the firmware talks to a device in another way, write a model of it: `core_devices` in `tb/qsys_tb.vhd` is the place.
- **Paddles, mouse, I2C and the clock chip** are silent.
