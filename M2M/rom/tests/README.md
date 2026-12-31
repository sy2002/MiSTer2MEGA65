# Firmware tests

The tests in this folder check the Shell, the firmware of QNICE that draws the
menu and the file browser and talks to the SD card. They run the real assembly
code on your computer, in the QNICE emulator. You need no MEGA65 and no Vivado.

Most tests have two parts. A small program in QNICE assembly includes the code
under test, calls it with fixed data and prints what comes back. A checker on
your computer runs this program and compares the output with what it expects:
the program prints, the checker decides.

```text
   ../menu.asm  --included by-->  menu_test.asm  --assembler, emulator-->  output
                                                                             |
   menu_test.exp, or a small model in Python  ---------------------------  compare
```

## Setup

The programs of QNICE are not in git, so every clone builds its own. The tests
need a C compiler, Perl and Python 3.9 or newer. In the root of the repository:

```bash
CORE/make_qasm.sh
( cd M2M/QNICE/emulator && bash make.bash )
```

The first line builds the assembler and the Monitor of QNICE, the second one
the emulator, which needs a file of the Monitor. After you have copied a clone
to another computer, build again.

## Running the tests

```bash
python3 run_tests.py gate             # all quick tests of the repository
python3 run_tests.py menu-size llist  # single suites
python3 run_tests.py --list           # what there is
```

| Suite | Files | What it checks |
|---|---|---|
| `make-rom` | `make_rom_test.py` | `CORE/m2m-rom/make_rom.sh` stops when the firmware is too large for the ROM, when its variables, heaps and stacks do not fit into the RAM, when code stands behind the variables or a variable in the ROM, when it cannot read a constant of the VHDL or when it does not assemble, and it gives the firmware the names of the menu lines, menu groups and devices. The string ROM always has the size of its block RAM |
| `bank-depth` | `bankdepth_test.py` | the deepest call chain of the firmware needs fewer register banks than `qnice_globals.vhd` provides. This test reads the sources and runs nothing. When you add a jump table or a call through a register, add its targets to the table `INDIRECT` in there |
| `stack-room` | `stack_room_test.py` | the heaps and stacks at the end of `CORE/m2m-rom/m2m-rom.asm` fit into the RAM, and both stacks have room for the longest file and folder names. It calculates the deepest chains of calls and runs three of them. When a callback of yours needs much of the stack, add it in there |
| `strrom` | `strrom_test.py` | the string ROM (`../strrom.asm`): every string arrived there, and every use of a handle ends in a routine that accepts handles. When your code hands a message on in a new way, follow it and add an entry to `ALLOWLIST` in there. `--report` lists the strings that are still in the firmware ROM |
| `strrom-tool` | `strrom_tool_test.py` | `M2M/tools/asm_strrom.sh` builds the string ROM from good programs and rejects broken ones |
| `strrom-sim` | `strrom_sim_test.asm`, `strrom_sim_test.py`, `strrom_sim_tb.vhd` | the string ROM on the real CPU, in a simulation of `qnice_wrapper.vhd` with GHDL: `SYSCALL(puts, 1)`, `LOG_STR` and `SCR$PRINTSTR` print strings from all of its windows and leave no trace |
| `test-tools` | `tools_test.py` | the tools of these tests: a test that ends with a Python error fails, a session of `shell_emu.py` fails when the firmware writes into a read-only device, uses bank 64 or runs with its stack into the heap, and `key-repeat` lets a core call `KEYB$SCAN_ACC` for its own lists |
| `shell-session` | `shell_session_test.py`, `shell_emu.py`, `shell_emu.c`, `shell_devices.vhd` | the complete firmware runs from power-on on, first with the menu of this core and with the file that the demo core remembers, then with a small menu: submenu, help page, file browser, mount, and a block that the core writes. The test also prints how much of the stacks is in use |
| `menu-size` | `menu_test.asm`, `menu_test.exp` | `menu.asm` stops with an error when the menu is larger than its window or the window larger than the screen |
| `llist` | `llist_test.asm`, `llist_test.py` | the sorted linked list of `llist.asm`, with 500 strings |
| `dirbrowse` | `dirbrowse_test.asm`, `dirbrowse_test.py` | `dirbrowse.asm` reads and sorts the folders of an SD card. The card is an image that `mkfat32.py` builds |
| `browser-scroll` | `browser_scroll_test.asm`, `browser_scroll_test.py` | `SELECT_FILE` of `selectfile.asm` with `screen.asm`: the screen after every key, and that a scroll by one line does not clear the window |
| `printstr` | `printstr_test.asm`, `printstr_test.py` | `SCR$PRINTSTR` of `screen.asm`: line breaks, backslashes, and that nothing behind the end of a text appears on the screen |
| `polyphase` | `polyphase_test.asm`, `polyphase_test.exp` | `M2M$LOAD_POLYPHASE` of `tools.asm` copies a pair of filter tables from the memory of QNICE into the scaler |
| `hdmi-filters` | `hdmi_filters_test.asm`, `hdmi_filters_test.py`, `hdmi_filters_tb.vhd` | `M2M$SET_FILTER` and `M2M$SET_FLT_MENU` of `filters.asm`: each filter brings the right mode and the right tables to the scaler. The tables come from the block RAM in `qnice_wrapper.vhd`, whose file `M2M/tools/make_filter_rom.sh` makes. The emulator does not have it, so the program runs on the real CPU in a simulation with GHDL |
| `menu-struct` | `menu_struct_test.asm`, `menu_struct_test.py`, `menu_model.py` | `menu_struct.asm` finds broken submenus, knows what is visible in which submenu, and finds the line for the `%s` of a submenu |
| `menu-nav` | `menu_nav_test.asm`, `menu_nav_test.py`, `menu_model.py` | the navigation of `menu.asm`: scripts press keys and look where the cursor lands, which line is highlighted and what is selected |
| `menu-keys` | `menu_keys_test.asm`, `menu_keys_test.py` | `OPT_MENU_GETKEY` of `options.asm` translates the keys of the MEGA65 for the menu and ignores all others |
| `key-repeat` | `keyrepeat_test.py` | `KEYB$SCAN` and `KEYB$SCAN_ACC` of `keyboard.asm`: when a held cursor key repeats, measured with the clock, for single keys, several keys and random scripts. The script also makes mistakes in the scanner on purpose and looks whether it notices them. When you change the speed, change the numbers `SPEC_...` in there |
| `menu-bits` | `menu_bits_test.asm`, `menu_bits_test.py`, `menu_bits_tb.vhd` | the register with one bit per menu line and the routines that use it, for 512 lines, also loading and saving the settings file. The emulator does not have this register, so the program runs on the real CPU in a simulation with GHDL |
| `shortcuts` | `shortcuts_test.asm`, `shortcuts_test.py`, `menu_model.py` | `shortcuts.asm`: the keys F9 to F14, key repeat, messages, saving a while later, and menu lines that are selected while the menu is invisible |
| `shortcut-actions` | `shortcut_keys_test.asm`, `shortcut_keys_test.py` | what these keys do in the demo core (`CORE/m2m-rom/shortcut_keys.asm`). When you change the keys, change this test as well |
| `main-loop` | `main_loop_test.asm`, `main_loop_test.py` | the main loop of `shell.asm` offers each key to the shortcuts and then to the menu, and the variables of `HANDLE_MOUNTING` are zero at the start |
| `menu-update` | `menu_update_test.asm`, `menu_update_test.py` | the menu follows when the core unmounts a drive or loads a ROM, and it is only drawn when it is visible |
| `mounting` | `mounting_test.asm`, `mounting_test.py` | `HANDLE_MOUNTING` of `shell.asm`: what happens after the user has selected the line of a drive or of a ROM, with all errors on the way. A file that the core refuses does not change the menu line |
| `drive-lines` | `drive_lines_test.asm`, `drive_lines_test.py` | `OPTM_CB_SHOW` of `options.asm`: the text in the menu line of a drive or ROM, also while several drives save at the same time, and the memory that `HELP_MENU` reserves for it |
| `menu-action` | `menu_action_test.py`, `menu_action_tb.vhd` | menu lines that start an action (`OPTM_G_ACTION`): selected with both keys, by a keyboard shortcut and behind a warning window. The bit is a pulse that a slow clock still sees, and the settings file and the default settings cannot start an action |
| `menu-shared` | `menu_shared_test.py` | switches that share a menu group: each keeps its own mark, bit and byte in the settings file, also after the next start and when they are visible at different times |
| `select-post` | `select_post_test.py` | what `OSM_SEL_PRE` and `OSM_SEL_POST` get in `R8`, `R9` and `R10` for each kind of line, with both keys and by a keyboard shortcut |
| `chk-ext` | `chk_ext_test.asm`, `chk_ext_test.py` | `M2M$CHK_EXT` of `tools.asm`, which `FILTER_FILES` of a core uses, finds the extension at the end of a file name, also when the name contains it twice |
| `menu-close` | `menu_close_test.py` | the user closes the menu while the machine reads from a disk image: the blocks come at once, and the core does not see the key |
| `reset-core` | `reset_core_test.py`, `menu_action_test.py` | `M2M$RESET_CORE` of `tools.asm`: the length of the reset, the other bits of `M2M$CSR`, and a drive with unsaved data |
| `menu-key` | `menu_key_test.py` | a function key that also opens the menu: its keyboard shortcut runs neither when the menu opens nor when it closes. It is in the group `long`; `menu-close` in the gate closes the menu with F9 |
| `core-info` | `core_info_test.py` | the report about the picture that `coreinfo.asm` prints on the serial console: when it warns that the two measurements of the size differ. It is in the group `long`; `shell-session` in the gate has the case without a picture |
| `crt-unload` | `crt_unload_test.asm`, `crt_unload_test.py` | `CRTROM_M_UNLD` and `CRTROM_G_ID` of `crts-and-roms.asm`: unload a cartridge or ROM, also when its device has no parser, and find the one of a menu group |
| `next-disk` | `next_disk_test.asm`, `next_disk_test.py` | `VD_NEXT_DISK` of `vdrives.asm` together with the real file browser, mounting code, loader and file system: a user mounts images from an SD card and asks for the next one |
| `load-image` | `load_image_test.asm`, `load_image_test.py` | `LOAD_IMAGE` of `shell.asm` loads a file from an SD card and returns the image type of the core. A file that the core refuses does not touch the file handle of the drive or the ROM that is loaded |
| `handle-io` | `handle_io_test.asm`, `handle_io_test.py` | `HANDLE_IO` of `shell.asm` notices a new SD card, calls the core and serves no, three or fifteen virtual drives |
| `optm-deps` | `optm_deps_test.asm`, `optm_deps_test.py`, `menu_model.py` | `optm_deps.asm` finds wrong dependencies of menu lines and knows which lines are visible |
| `menu-start` | `menu_start_test.asm`, `menu_start_test.py`, `menu_model.py` | `HELP_MENU_INIT` of `options.asm` accepts good menus and stops with the right message for bad ones: number of lines, submenus, dependencies, height |
| `help-menu` | `help_menu_test.asm`, `help_menu_test.py`, `menu_model.py` | `HELP_MENU` of `options.asm` with the complete menu engine: the window as text after every key, changes by the core and by a drive while the menu is open, and the message when the window is larger than the screen |
| `optm-live` | `optm_live_test.asm`, `optm_live_test.exp` | `OPTM_LIVE_TEXT` of `menu.asm` changes a part of a menu line while the menu is open, and paints it only when the menu owns the screen |
| `drive-block` | `drive_block_test.asm`, `drive_block_test.py` | `HANDLE_DRV_RD` and `HANDLE_DRV_WR` of `shell.asm` move a block to a virtual drive and back without damage |
| `rom-types` | `rom_types_test.py` | the types of ROMs in `globals.vhd`, for the start and for the menu: the files arrive in the device, in a plain memory or in the HyperRAM, the menu shows their names, and nobody touches the window with the registers of a memory that has none. Wrong lists stop the core with the right message |
| `keep-mounted` | `keep_mounted_test.py` | a drive whose "Unmount on reset" is off keeps its disk image when the core resets itself, and what the machine has written arrives in the right file |
| `mount-wait` | `mount_wait_test.py` | the machine writes to a drive while the user looks for another disk image: the Shell first saves the data, then it mounts the new image. It writes while the Shell copies the new image: the block arrives in the old file. The same for the next disk and for the remembered files. And when the slot changes for a moment while the core looks at the new image, a good file is not refused, and when the card fails at this moment, the drive keeps its old disk and its old file |
| `sd-guard` | `sd_guard_test.py` | the guard of `sdguard.asm`: the user exchanges the SD card in every way, before a drive saves and in the middle of it. The other card stays as it is, byte for byte, a window tells the user what is lost, and the drives without a card are empty. All data arrives although the Shell is busy with something else for a while, or slow all the time. When the slot changes for a moment, the SD card controller gets a reset, and what the Shell has read is wrong: it reads it again. The files that a core writes itself follow the rules of `HANDLE_CORE_IO`. A core that reads a file through `CONFIG_DEVH` gets an error when the card is gone, and goes on. The suite `load-wait` in the gate has a few of the sessions. Run this one, and `mount-wait`, when you change `sdguard.asm`, `HANDLE_IO`, `HANDLE_MOUNTING`, `LOAD_IMAGE`, `FLUSH_CACHE` or `ROSM_SAVE` |
| `system-start` | `system_start_test.asm`, `system_start_test.py` | `START_SHELL` of `shell.asm` with `RP_SYSTEM_START` of `gencfg.asm`: when the core leaves the reset and when it sees keyboard and joysticks, as `config.vhd` says |
| `fatal` | `fatal_test.asm`, `fatal_test.py` | `FATAL` and `FATAL_IDX` of `shell.asm` print a complete error message, and no message of the Shell or the core repeats a line that the Shell adds itself |
| `select-cancel` | `select_cancel_test.py` | the core refuses selections with `OSM_SEL_CANCEL`: in the main menu, in a submenu, for a line that others depend on, and for a keyboard shortcut |
| `warnings` | `warnings_test.py` | the windows of `warnings.asm`: the complete picture, the four keys, the box "Do not show this warning again", waiting for the drives before a reset, also when one of them hands in a block in the last moment, and a keyboard shortcut. It also checks whether the texts of this core fit into the window and the window onto the screen |
| `remember`, `remember-full` | `remember_test.py` | the remembered files of `remember.asm`. The quick suite: a core brings two disks and a ROM back in the right order, it remembers a new disk although another drive is saving or the user was in another folder before, it forgets what Space takes out, it reads its settings again when the slot changes for a moment at the start, and it goes on after an error of the SD card without losing data of the other drive, also when the user picks a file that cannot be read. The full one also plays several lives of a core, with the window for a file that is gone, refused or unreadable, with another SD card and with paths of 255 and 256 characters. Run it when you change `remember.asm` or one of its hooks |
| `load-wait` | `load_wait_test.py` | a load that resets the machine waits until the drives have saved their data, or the user leaves the window; also when the data or a new SD card comes in the last moment. And Space does not take the disk out of a drive that waits with a block |
| `help-titles` | `help_titles_test.py` | the pages of the welcome screen and of a help topic: their text, and the color of the title line |
| `settings-file` | `settings_file_test.py` | the complete firmware loads and saves its settings on an SD card, also the ones without a menu line (`OPTM_FLAGS`). Files with a wrong size stay as they are |
| `rosm-save` | `rosm_save_test.asm`, `rosm_save_test.py` | `ROSM_SAVE` of `options.asm` does not save the settings while one of up to 15 virtual drives has unsaved data, and it always comes to an end. A keyboard shortcut can force it to save |

`dirbrowse` and `next-disk` do not test every order. The browser compares two names that are
numbers by their length and all other names by their characters, and these rules
do not fit together: a folder `1990` lands behind a file `7`, and the order of
`9`, `10` and `10 small` depends on their order on the card. `dirbrowse`
keeps names that are numbers in folders of their own, and `next-disk` has none.

## The whole Shell in a simulation

The tests above run parts of the Shell. In the folder `fullsystem/` the complete firmware runs with the menu of the core on the simulated QNICE system, a script presses the keys, and a check looks at the screens, the menu bits and the SD card. This takes a minute or more per scenario. `fullsystem/README.md` explains it and shows how to write a scenario for your own menu.

## Running a test program by hand

This is useful while you write one:

```bash
( cd M2M/rom/tests && ../../QNICE/assembler/asm llist_test.asm )
M2M/QNICE/emulator/qnice -b 0x8000 \
    M2M/QNICE/monitor/monitor.out M2M/rom/tests/llist_test.out < /dev/null
```

Do this with one program at a time. `asm` writes a temporary file with a fixed
name into the current folder. The suites do not use `asm` and work in temporary
folders.

`-b` loads the `.out` files, starts at the given address and runs until `HALT`,
an error, CTRL-C or the end of the input. A program that uses `SYSCALL` needs
`monitor.out`. The option `-a` with the name of an image in front of `-b`
attaches an SD card.

## Writing a new test

A test program starts at `0x8000`, prints its results with `SYSCALL(puts, 1)`
or `SYSCALL(puthex, 1)` and ends with `SYSCALL(exit, 1)`. This one checks the
function `M2M$CHK_EXT`, which looks for the extension of a file name:

```text
#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    NAME, R8
                MOVE    EXT, R9
                RSUB    M2M$CHK_EXT, 1          ; the code under test
                MOVE    SR, R8                  ; print the Carry flag (bit 2)
                AND     0x0004, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)                ; back to the Monitor

NAME            .ASCII_W "GAME.D64"
EXT             .ASCII_W ".D64"
```

The code under test comes in with an `#include` at the end. If its file needs
half of the Shell, as `tools.asm` does, define stand-ins for the missing labels
in the test program, or let the checker cut the function out of the file with
`routine()` of `testbed.py`, as `load_image_test.py` does.

The checker is one of these:

- A file with the expected output, `<name>.exp`. Then
  `python3 testbed.py <name>` is the complete test. Write the expected lines
  from what the code should do. A copy of today's output proves nothing.
- A Python script that computes the expected output, when there is too much of
  it to write it down. `llist_test.py` is a short example. It uses `run()`,
  `compare()` and `report()` of `testbed.py`. A script can also generate the
  data for the test program: see `menu_struct_test.py`. The tests of the menu
  share the file `menu_model.py`, which knows how the menu has to behave. When
  you change the menu engine, change the model as well.

- A session with the complete firmware, when several parts have to work together
  or when it matters what the user sees. `shell_emu.py` builds the firmware with
  a small core that the test describes, plays the devices of the MEGA65 and an SD
  card, presses keys and returns the screens as text. A session takes less than a
  second, building the firmware some seconds. `shell_session_test.py` is an
  example. The full-system simulation does the same with the real VHDL of QNICE,
  but it needs minutes for each second.

Add the test to `suite.json`. The head of `run_tests.py` explains the format.

Break the code under test once on purpose and look whether the test notices.

Some rules that save time:

- A test program has no string ROM. The labels of all strings are ordinary
  pointers there, also the ones between `;STRROM_BEGIN` and `;STRROM_END`. So a
  wrong use of a handle does not show up in the emulator. The suite `strrom`
  finds it. `LOG_STR` and `SCR$PRINTSTR` need `../strrom.asm` all the same.
- No apostrophe and no single double quote in a comment of an `.asm` file. The
  sources go through the C preprocessor, which takes them for the beginning of
  a text.
- The emulator has no menu, no keyboard and no screen of the MEGA65. Give the
  code under test stand-ins for the functions that use them, as `menu_test.asm`
  does.
- `sysdef()` and `screen()` of `testbed.py` turn the registers and the video RAM
  into plain RAM, and `variables()` returns the variables of the Shell. So a
  test program can run larger pieces of the Shell and print the screen as text.
  `browser_scroll_test.asm` shows how.
- `INCRB` and `SYSCALL(enter, 1)` switch to other registers `R0` to `R7`. So a
  routine of your test program gets its arguments in `R8` to `R12`.
- The emulator has 256 register banks, the hardware 64. So a test program cannot
  show that the firmware nests too deep. The suite `bank-depth` does, and a
  session of `shell_emu.py` fails when it uses bank 64 or when the stack runs
  into the heap.
- A program that runs away never ends. `testbed.py` stops it after a minute.
