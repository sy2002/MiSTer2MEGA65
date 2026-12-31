# The messages of the firmware move into a block RAM of their own

- Kind: feature
- Area: firmware
- Size: L

## What you get

The firmware ROM has 28,672 words, and QNICE needs a full 16-bit word for each character of a message. In the template the messages took 32 percent of the firmware.

With this change they are in a string ROM of 16,384 characters. The change alone makes the firmware of the template smaller, from 26,329 to 17,932 words, and the user sees no difference. The build says how full both ROMs are, for example:

```
String ROM: 8775/16384 characters in 182 strings.
Shell ROM: 17932/28672 words.
```

The string ROM is a block RAM of four RAMB36. The firmware ROM shrinks by about the same amount, so there is nearly no cost. This is an estimate.

## Who needs it

Every core that takes over the larger features of V2.1.0: the Shell of the C64 core would need far more than 28,672 words without it. If your firmware is nearly full, start here.

## Does your core have it?

Run this in the root of your core:

```
grep -c STRROM_BEGIN M2M/rom/strings.asm
```

A 0 means that you do not have it.

## Files

New:

- `M2M/rom/strrom.asm`: `STRROM$OPEN` and `STRROM$CLOSE`, the table of the strings, and the rules
- `M2M/tools/asm_strrom.sh`: assembles the firmware and moves the strings. It replaces the `asm` wrapper of QNICE
- `M2M/rom/tests/strrom_test.py`, `strrom_tool_test.py`, `strrom_sim_test.py`, `strrom_sim_test.asm`, `strrom_sim_tb.vhd`. `strrom_sim_test.py` imports `menu_bits_test.py` and `testbed.py`, so take them as well

Changed:

- `M2M/vhdl/qnice_wrapper.vhd`: the device `C_DEV_STRROM` and the block RAM `i_strrom`
- `M2M/rom/sysdef.asm`: the device id `M2M$STRROM`
- `M2M/rom/main.asm`: includes `strrom.asm`, once for a firmware in ROM and once for one in RAM
- `M2M/rom/monitor/io_library_m2m.asm` (`IO$PUTS`), `M2M/rom/tools.asm` (`LOG_STR`), `M2M/rom/screen.asm` (`SCR$PRINTSTR`): they accept the new strings
- `M2M/rom/strings.asm`, `M2M/rom/menu.asm`, `M2M/rom/monitor/qmon_m2m.asm`: the comment lines `;STRROM_BEGIN` and `;STRROM_END` around the messages. `ERR_F_ATRMLOAD` moves out of them
- `M2M/rom/shell.asm`: `HANDLE_MOUNTING` compares the address of a message with `CRTROM_CSR_ERR_STRT`
- `CORE/m2m-rom/make_rom.sh`: calls `asm_strrom.sh`
- `CORE/m2m-rom/m2m-rom.asm`: a comment that shows how a core stores its own messages. `shortcut_keys.asm`: a comment that says why its texts stay outside
- `M2M/rom/tests/make_rom_test.py`, `polyphase_test.asm`, `help_menu_test.asm`, and the entries of the three tests in `suite.json`

## How to take it over

The strings between the two comment lines do not become a part of the firmware ROM. One word per label stays behind: the position of the string in the string ROM. The label is the address of this word. It is called a handle, and it is not a pointer to characters any more. `SYSCALL(puts, 1)`, `LOG_STR`, `SCR$PRINTSTR`, `SCR$PRINTSTRXY`, `FATAL` and `FATAL_IDX` accept handles and pointers.

A handle that reaches other code, for example `strlen`, `strcpy` or `M2M$RPL_S`, assembles without an error and prints garbage on the machine. The suite `strrom` looks at every use of every handle.

1. Take `fix-rom-ceiling-guard.md` in the same step if you do not have it, and make one commit of both: the two cards share the end of `make_rom.sh`. Take the files and the changes above. In `qnice_wrapper.vhd` these are the device id, the two constants, the three signals, the line `when C_DEV_STRROM` and the instance `i_strrom`. Your core needs `ROM_FILE_HEX` in `dualport_2clk_ram`; every core that is based on V2.0.0 or newer has it.
2. If you do not have the `make_rom.sh` of the template, keep the parts of yours that generate files and take everything from the comment "Assemble and generate various output files" on, and also the line `export LC_ALL=C` from the top of the script. Without it, the `awk` in this part stops at a letter in Latin-1 in the firmware sources, with a misleading message about `END_OF_ROM`. The script reads the size of the string ROM from `C_STRROM_ADDR_WIDTH`, so that line has to stay on one line.
3. Build. The Vivado projects do not change: `synth_pre.tcl` calls `make_rom.sh`, which writes `CORE/m2m-rom/m2m-strings.rom`, and `.gitignore` ignores `CORE/m2m-rom/*.rom`. If you list the files one by one in your `.gitignore`, add this one, and also `m2m-strings.lis` and `m2m-strings.out`.
4. If the files of your Shell have messages that the ones of the template do not have, put them between the two comment lines as well.
5. Move the messages of your own `m2m-rom.asm`. A message that is only printed goes between the two comment lines. Everything that your code compares, copies, measures or changes stays outside: file extensions, texts for `OPTM_LIVE_TEXT` and `SC$TOAST`, texts for the `%s` of a menu line. `python3 M2M/rom/tests/strrom_test.py --report` lists the strings that are still in the firmware ROM and says which ones could move.
6. Run the suite `strrom`. When it does not know a use of a handle, follow the handle through your code and add an entry to `ALLOWLIST` in the test. The comment there has an example for a message of `PREP_LOAD_IMAGE`. If your Shell differs from the one of the template, some of the entries and pins have to follow your code.

On the machine with Vivado: look for `m2m-strings.rom` in the log of the synthesis, and make sure that `i_strrom` became block RAM and is not removed as unused logic. When the file is missing, Vivado stops. When its content is old, the Shell shows wrong messages.

If you have test programs of your own that include `tools.asm` or `screen.asm`, add `#include "../strrom.asm"` to them: `LOG_STR` and `SCR$PRINTSTR` call it.

A firmware for RAM (without `RELEASE`) and the test programs do not use the string ROM. The strings stay where they are, and all routines treat them as before.

## Test

`python3 run_tests.py strrom strrom-tool strrom-sim make-rom`

- `strrom` compares every string with a firmware that keeps the strings in place, and checks the uses of the handles. For the ways of a message through `shell.asm` and `warnings.asm` it has pins, the exact lines of the template. Some of them belong to `fix-mount-reject.md`, `fix-unsaved-data-while-browsing.md`, `fix-picked-file-read-error.md` and `fix-sd-slot-guard.md`. A core without the last three takes the test as it is in commit `62008311` of the template: `git -C ../MiSTer2MEGA65 archive 62008311 M2M/rom/tests/strrom_test.py | tar x`.
- `strrom-tool` gives `asm_strrom.sh` many small programs, good ones and broken ones.
- `strrom-sim` runs the real CPU with the real `qnice_wrapper.vhd` in GHDL and prints strings from all four 4k windows.
- `make-rom` checks the complete `make_rom.sh` of the template, so it needs `fix-qasm-bootstrap.md` and `fix-rom-ceiling-guard.md`.

Four functions of `make-rom` test other cards. Without such a card the suite says FAIL, although this change is right. Then remove the call of this function from `run` in `make_rom_test.py`:

- `ram_test` needs the constant `RMB_FILES` of `feature-remember-files.md` in `config.vhd` (0 is enough), and `tool-menu-checker.md` if it is not 0.
- `remembered_files_test` needs the lines with `REMEMBER_FILES` in `remembered_files.asm`, see `feature-remember-files.md`. Without that file it does nothing.
- `names_test` needs `tool-osm-const-export.md` and `feature-settings-flags.md`.
- `filters_test` needs `feature-filter-rom-device.md`.

## Origin

C64MEGA65, commit `622a0f49` by sy2002, 2026-11-12. The three messages of the size checks in `menu.asm` and two in `strings.asm` exist only in the template. The simulation test is a shorter one than the one of the C64 core.
