# The firmware: QNICE and the Shell

Inside every core that is made from this template runs a second computer. Its CPU is called QNICE, and its program is called the *Shell*: it draws the menu, shows the files of the SD card, mounts disk images, loads ROMs and saves the settings. Read this chapter when your core needs something that the Shell does not do by itself, for example a check of a file before it is loaded, a text of your own in a menu line, or a job that runs in the background. It explains the CPU, the way from power-on to the main loop, the places where your core hooks in, the limits that a growing firmware runs into, and how to test and debug firmware without a MEGA65 and with one.

## Why there is a second CPU

On MiSTer, a core sits next to an ARM processor that runs Linux. Linux reads the SD card, shows the menu and feeds disk images to the core. The MEGA65 has an FPGA and no ARM. So the template puts a small 16-bit computer into the FPGA, next to the machine that you port, and gives it a firmware that does the work of Linux.

```
                      +-------------------------------------------+
  SD cards <--------->|  QNICE, 50 MHz                            |
  serial port <------>|  ROM: Monitor and Shell                   |
  MEGA65 keyboard --->|  RAM, registers, a window into one device |
                      +---------+-----------------------+---------+
                                |                       |
                                v                       v
             +--------------------------+  +---------------------------+
             | M2M/                     |  | your core (CORE/)         |
             |   the screen of the menu |  |   menu bits: the settings |
             |   config.vhd: the texts  |  |   ROMs, drive buffers     |
             |   HyperRAM, string ROM   |  |   reset, pause            |
             +--------------------------+  +---------------------------+
```

The machine in your core does not know that QNICE exists. It sees the results: a menu bit changes, a disk image appears in a buffer, the reset line goes low.

The firmware consists of three parts, and all of them end up in one ROM. The *Monitor* is the operating system of QNICE: it has the routines for strings, numbers, the serial port, the SD card and its FAT32 file system. The *Shell* is in `M2M/rom/` and is the same for every machine. The part of your core is in `CORE/m2m-rom/`, and it is short: in the demo core it is a list of small routines, most of them with one example.

## QNICE in ten minutes

The firmware is written in the assembler language of QNICE. If you know the 6502 or the 68000, most of it feels familiar. Bernd Ulmann designed the instruction set, and [QNICE-FPGA](https://github.com/sy2002/QNICE-FPGA) is the computer around it, which the template contains as the submodule `M2M/QNICE`. Its slides in `M2M/QNICE/doc/intro/qnice_intro.pdf` describe the CPU completely.

**Everything is 16 bits wide.** A memory cell is a word of 16 bits, and an address counts words. There are no bytes: a character of a string takes a whole word, and a file of 100 bytes takes 100 words in memory. The address space has 65,536 words:

```
 0x0000 +-----------------------------------+
        | Monitor and its libraries         |  ROM, 28,672 words,
        | Shell (M2M/rom)                   |  m2m-rom.rom,
        | part of the core (CORE/m2m-rom)   |  made by make_rom.sh
        | END_OF_ROM, then free             |
 0x7000 +-----------------------------------+
        | window into one device,           |  M2M$RAMROM_DATA
        | 4,096 words                       |
 0x8000 +-----------------------------------+
        | variables                         |  RAM
   HEAP | menu heap                         |
        | heap of the file browser          |
        | free                              |
        | general stack                     |  both stacks grow towards
        | stack of the file browser         |  lower addresses
 0xFEE0 | variables of the Monitor          |
 0xFF00 +-----------------------------------+
        | registers: serial port, SD card,  |
        | cycle counter, keyboard, menu     |
        | bits, M2M$CSR, device selection   |
 0xFFFF +-----------------------------------+
```

`M2M$CSR` in the last block is the control register of the template: its bits hold your machine in reset, pause it, show the menu and connect the keyboard.

**Registers.** There are 16 registers of 16 bits, and all of them can hold data or an address. The lower eight are special: they are a window into a larger set of registers.

```
 R0 to R7     a window into 64 banks of eight registers;
              INCRB moves the window to the next bank, DECRB moves it back
 R8 to R12    the same for everybody: parameters and results
 R13 = SP     stack pointer, the stack grows towards lower addresses
 R14 = SR     status register: the flags in the lower half,
              the number of the current bank in the upper half
 R15 = PC     program counter
```

**Register banks replace push and pop.** A routine starts with `INCRB` and gets eight registers of its own. They hold what the last routine on this bank has left in them, so write a register before you read it. The routine ends with `DECRB`, and the caller has its own R0 to R7 back. R8 to R12 are not part of a bank, so they carry the parameters in and the results out:

```
 caller, bank 5                                   ROUTINE, bank 6
 R0..R7: its own data     RSUB ROUTINE, 1 ------> INCRB
 R8 = parameter                                   R0..R7: free to use
                                                  R8 = result
 R0..R7: unchanged   <--------------------------- DECRB, RET
```

`SYSCALL(enter, 1)` does more: it saves R8 to R12 in one bank and moves on to a second one, and `SYSCALL(leave, 1)` brings them back. A routine between these two lines can change every register without disturbing its caller. It costs two banks instead of one, and the number of banks is limited ([Memory: what can run full](#memory-what-can-run-full)). A result that has to survive `leave` goes over the stack: push it before `leave`, pop it into R8 after it.

**Instructions** read from left to right: `MOVE R0, R1` copies R0 into R1. The others are `ADD`, `ADDC`, `SUB`, `SUBC`, `SHL`, `SHR`, `SWAP`, `NOT`, `AND`, `OR`, `XOR`, `CMP`, a few control instructions such as `INCRB` and `HALT`, and four jumps: `RBRA` (jump) and `RSUB` (call a subroutine) with a relative address, `ABRA` and `ASUB` with an absolute one. Every jump names a condition. `RBRA LOOP, !Z` jumps if the zero flag is not set, `RSUB ROUTINE, 1` always calls. The macro `RET` returns.

**Operands** come in four forms: `R1` is the register, `@R1` the memory cell whose address is in R1, `@R1++` the same with R1 incremented afterwards, and `@--R1` with R1 decremented before. So `MOVE R0, @--SP` pushes R0, and `MOVE @SP++, R0` pops it. A constant is written as it is: `MOVE 0x1234, R0`.

**The Monitor** offers its routines through a jump table at the start of the ROM. `SYSCALL(puts, 1)` prints the string at R8 on the serial port, `SYSCALL(strcpy, 1)` copies a string, `SYSCALL(f32_fopen, 1)` opens a file. The table is at the beginning of `M2M/rom/monitor/qmon_m2m.asm`. Behind it are libraries for strings (`strlen`, `strcmp`, `strstr`, `str2upper`), memory (`memcpy`, `memset`), numbers (`mulu`, `divu32`, `h2dstr` for a number as decimal text), the serial port (`puts`, `puthex`, `crlf`) and files (`f32_fopen`, `f32_fread`, `f32_fseek`, `f32_fwrite`). They are in `M2M/QNICE/monitor/`, one file each, and the comment above each routine names its registers. Only for the serial port the template has a version of its own, `M2M/rom/monitor/io_library_m2m.asm`: a change of `io_library.asm` in the submodule does not reach the firmware.

**The flags, and two traps for programmers of other CPUs.** Z says that the result was 0, C is the carry, N is bit 15 of the result, V is the overflow, and X says that the result was `0xFFFF`, or holds the bit that `SHR` has shifted out. The first trap: `CMP A, B` sets N if A is greater than B as unsigned numbers and V if A is greater than B as signed numbers. N does not mean "negative" there. The second trap: a shift does not fill with zeros: `SHL` fills with the X flag and `SHR` with the carry flag. This is why the source has `AND 0xFFFD, SR` (clear X) in front of many `SHL` and `AND 0xFFFB, SR` (clear the carry) in front of many `SHR`.

## Devices and windows

QNICE has 65,536 addresses, and the ROM and the RAM take most of them. The rest of the FPGA has much more to offer: the RAMs of your machine, the HyperRAM with its 8 MB, the screen of the menu, all texts of `config.vhd`. So QNICE looks at one of these *devices* at a time, through a window of 4,096 words at `0x7000`. Two registers choose what the window shows:

| Register | Address | Meaning |
| --- | --- | --- |
| `M2M$RAMROM_DEV` | `0xFFF4` | the number of the device |
| `M2M$RAMROM_4KWIN` | `0xFFF5` | which block of 4,096 words of this device |

After that, a read of `0x7000 + n` is a read of word `n` of this block, and a write is a write. `M2M$RAMROM_DATA` is the name of the address `0x7000`.

The numbers below `0x0100` belong to `M2M/`:

| Device | Name in the firmware | What it is |
| --- | --- | --- |
| `0x0000`, `0x0001` | `M2M$VRAM_DATA`, `M2M$VRAM_ATTR` | the characters and the colors of the menu screen |
| `0x0002` | `M2M$CONFIG` | the constants of `CORE/vhdl/config.vhd`; the window number says which one |
| `0x0003` | `M2M$ASCAL_PPHASE` | the filter coefficients of the HDMI scaler |
| `0x0004` | `M2M$HYPERRAM` | the whole HyperRAM |
| `0x0005` | `M2M$I2C` | the I2C bus of the board |
| `0x0006` | `M2M$RTC` | the real-time clock |
| `0x0007` | `M2M$STRROM` | the string ROM, see [below](#the-string-rom) |
| `0x0008` | `M2M$VFILTERS` | the tables of the HDMI filters, see [Video](video.md#the-filters) |
| `0x00FF` | `M2M$SYS_INFO` | facts about the hardware: the lists of drives and ROMs from `globals.vhd`, the size of the screen, the video timing of the core, the board |

**The numbers from `0x0100` on are yours.** Define a constant `C_DEV_<name>` in `CORE/vhdl/globals.vhd` and connect the device in the process `core_specific_devices` of `CORE/vhdl/mega65.vhd`. The firmware gets the number under the name `DEV_<name>`, because `make_rom.sh` reads the constants ([How the firmware is built](#how-the-firmware-is-built)). A device that does not exist answers `0xEEEE`.

The list of the numbers exists twice: for the firmware in `M2M/rom/sysdef.asm`, for the hardware in `M2M/vhdl/qnice_wrapper.vhd` (the devices) and `M2M/vhdl/QNICE/qnice.vhd` (the registers from `0xFFE0` on). If you change a number on one side, change it on the other side as well. The suite `qnice-devices` compares the names and the numbers of the devices: a constant `C_DEV_<name>` in `qnice_wrapper.vhd` needs a `M2M$<name>` with the same number in `sysdef.asm`. Only `0x0002` has two names, `C_DEV_OSM_CONFIG` and `M2M$CONFIG`. The suite also fails when a number changes on both sides, so that nobody does this by accident: its bench `M2M/vhdl/tests/qnice_devices/qnice_bus_test.vhd` has the numbers once more. So a new device of `M2M/` needs its number and its data in the bench as well ([Architecture](architecture.md#things-that-break-easily)). No tool compares the registers. But the suites that run the firmware on the simulated CPU, such as `menu-bits` and `sim-boot`, use the real `qnice.vhd`, so a different number of a register that they need shows there.

**A read.** These lines of the Shell print the name of the core on the serial port. The name is the constant `CORENAME` in `config.vhd`:

```
                MOVE    M2M$RAMROM_DEV, R8     ; R8: address of the device register
                MOVE    M2M$CONFIG, @R8        ; device 0x0002: config.vhd
                MOVE    M2M$RAMROM_4KWIN, R8   ; R8: address of the window register
                MOVE    M2M$CFG_CORENAME, @R8  ; window 0x0200: CORENAME
                MOVE    M2M$RAMROM_DATA, R8    ; R8: 0x7000, the first character
                SYSCALL(puts, 1)
```

`puts` does not know that the string comes from a device. It reads one address after the other, and the address decoder at the end of `config.vhd` answers each of them with a character.

**A device of a core.** The C64 core can use the floppy drive inside the MEGA65 as a 1581, and a line of its menu shows what the drive is doing: "8:Internal 1581 Reading". The state of the drive is in the hardware, the menu is in the firmware, so the core has a device for it, number `0x0108`. In `C64MEGA65: CORE/vhdl/mega65.vhd` it takes four lines:

```vhdl
when C_DEV_C64_PHYS1581 =>
   phys_diag_ce               <= qnice_dev_ce_i;
   phys_diag_we               <= qnice_dev_we_i;
   qnice_dev_data_o           <= phys_diag_data;
```

Behind these signals is a list of registers. Word 4 has a bit for "the motor runs", "a sector is being read" and so on. The firmware fetches it like this:

```
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    P1581_DIAG_DEV, @R0     ; 0x0108
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    0, @R0
                MOVE    M2M$RAMROM_DATA, R0
                ADD     P1581_RM_CTRL, R0       ; word 4
                MOVE    @R0, R8
```

This is the pattern for every exchange between your machine and the firmware: a small device with a few registers, and a routine that looks at it now and then ([`HANDLE_CORE_IO`](#handle_core_io-a-job-in-the-background)). [Memory](memory.md) shows a whole RAM as a device.

Three things to know:

- There is only one selection. If your routine selects a device and then calls something else that also selects one, the window shows something else afterwards. `SAVE_DEVSEL` and `RESTORE_DEVSEL` (`M2M/rom/tools.asm`) keep the selection in two words of memory whose address you give in R8. After a call of `HANDLE_IO`, the routine that serves the drives (see the next section), select your device again.
- A device answers on the falling edge of the QNICE clock. QNICE puts out an address on one rising edge and takes the answer on the next one, so the memory has to work in the middle. [Clocks and resets](clocks-and-resets.md#memories-that-qnice-shares-with-the-core) explains the generic of the RAM blocks that does it.
- A register that your machine reads is a clock domain crossing. QNICE runs at 50 MHz and your machine at its own speed. The same chapter names the block for each kind of signal.

## From power-on to the main loop

QNICE starts at address 0, where the jump table of the Monitor begins. Its first entry does not start the Monitor. It jumps to `INIT_FIRMWARE` in `M2M/rom/main.asm`, and from there the way goes on:

```
 INIT_FIRMWARE (main.asm)       register bank 0, stack pointer
   |
 START_FIRMWARE (m2m-rom.asm)   the first routine that belongs to your core
   |
 START_SHELL (shell.asm)
   |  log the name of the core, start the 2 s timer for the SD card
   |  prepare the file handles, the file browser and its stack
   |  SCR$INIT, FRAME_FULLSCR    the size of the screen, an empty frame
   |  VD_INIT, CRTROM_INIT       the lists of drives and ROMs of globals.vhd
   |  KEYB$INIT, SC$INIT, RMB$INIT   keyboard, shortcuts, remembered files
   |  HELP_MENU_INIT             check the menu, read the settings file,
   |                             write the menu bits
   |  CRTROM_AUTOLOAD            load the ROMs that the machine needs
   |  SDG$INSTALL                save the settings to this SD card only
   |  RP_SYSTEM_START            set up the scaler. If RESET_KEEP is false, the
   |                             reset ends here, and an input whose *_AT_RESET
   |                             is false is disconnected
   |  SHOW_WELCOME               the welcome screen, until Space or Run/Stop
   |  PREP_START                 callback: last preparations of your core
   |  START_CONNECT              wait 333 ms. If RESET_KEEP is true, the reset
   |                             ends here. If it is false, connect the inputs
   |                             that are still missing
   |  RMB$RESTORE                mount and load the remembered files
   v
 MAIN_LOOP  <-------------------------------------------------------+
   HANDLE_IO                     drives, SD card, HANDLE_CORE_IO    |
   SDG$MAIN                      a window, if a drive has unsaved   |
                                 data and its SD card is gone       |
   KEYB$SCAN, KEYB$GETKEY        the next new key                   |
   CHECK_DEBUG                   the key combination for debugging  |
   SC$MAIN                       keyboard shortcuts, messages       |
   HELP_MENU                     the menu key: run the menu         |
   LOG_COREINFO                  once, 2.5 s after the start        |
   -----------------------------------------------------------------+
```

**The order is a part of the design.** Your machine is in reset from power-on, because bit 0 of the control register `M2M$CSR` starts as 1. While it is, the Shell reads the settings and loads the ROMs. So the machine finds its ROM and the right settings when it takes its first step. A machine that started before would run without its ROM, or start with PAL and change to NTSC a moment later.

**When the reset ends** is a decision of your core. It is the constant `RESET_KEEP` in `CORE/vhdl/config.vhd`:

| `RESET_KEEP` | The machine starts | What this means for `PREP_START` |
| --- | --- | --- |
| `true`, as in the demo core | in `START_CONNECT`, when the user has left the welcome screen and `PREP_START` has run | the machine is still in reset, so the callback can prepare what the machine looks at when it starts |
| `false` | in `RP_SYSTEM_START`, after `RESET_COUNTER` rounds of a short loop | the machine is already running behind the welcome screen. What it reads only at its start comes too late here |

`RESET_COUNTER` in the same file is the length of that loop, and it decides something only when `RESET_KEEP` is false. With `true` the machine waits for the user and for `START_CONNECT`, whatever the counter says. The same holds for `KEYBOARD_AT_RESET`, `JOY_1_AT_RESET` and `JOY_2_AT_RESET`: with `true` the keyboard and the joysticks stay connected all the time, and with `false` these three constants decide which of them the machine sees before `START_CONNECT` ([Inputs](inputs.md#while-the-menu-is-open-and-after-the-start)). The C64 core and the Amiga core have no welcome screen, and their machines start in `RP_SYSTEM_START`. In the C64 core, `PREP_START` loads the filter for HDMI, which may change at any time. [Clocks and resets](clocks-and-resets.md) follows the reset line itself.

**There are no interrupts.** Whenever the Shell waits for a key, it calls `HANDLE_IO` again and again: in the main loop, in the menu, in the file browser, on a help page, in a window with a warning. `HANDLE_IO` is the heartbeat of the firmware. In each call it

1. looks whether the other SD card slot has become the active one. If so, the card of the drives and of the settings is gone,
2. calls `HANDLE_CORE_IO`, the time slice of your core,
3. gives each virtual drive the block that it asked for, or takes the block that it wants to write,
4. takes the disk out of each drive whose SD card is gone, if it has no unsaved data,
5. writes a small piece of changed data back to the SD card, for one drive at a time.

Because of this, a drive works while the user moves through the menu. It also means that **a routine that takes long stops every drive.** While the Shell copies a file into memory or reads a folder with a thousand entries, no drive gets an answer, and a machine that was loading from disk waits. If you write a loop that waits for something, call `HANDLE_IO` in it, except in three places where the call does harm:

- In `PREP_LOAD_IMAGE`, and from there on until the file is loaded and the disk is mounted. This callback looks at a file before it is loaded. For a disk image, the file handle of the drive points to the new file already when the callback runs for the second time, so a write-back would put the old disk into the new file, and a block that the machine writes to the old disk would land in the new image. A cartridge or ROM may reset the machine: `HANDLE_IO` would take a block from a drive and answer that it is stored, and the reset would then take it away.
- Between the question `VD_ANY_DIRTY` and a reset. The answer is out of date as soon as a drive has handed in another block, and the reset takes this block away.
- In `HANDLE_CORE_IO`. `HANDLE_IO` calls this callback, so the two would call each other without an end.

The same holds for the routines that call `HANDLE_IO` themselves, such as `WAIT333MS_IO` and the [warning windows](menu.md#warning-windows). [Drives and loading](drives.md#a-load-that-resets-the-machine) explains what happens to the data of a drive during a load and a reset.

Two kinds of waiting in the Shell do not call `HANDLE_IO`. Some fixed pauses only count (`WAIT1SEC`, `WAIT333MS` and `WAIT_FOR_SD` in `tools.asm`): one second when the file browser sees another card, a third of a second when an SD card cannot be mounted, a third of a second before the keyboard is connected at the start, and up to two seconds before the first access to the card after power-on. A machine that gives up on its drive after a shorter time notices them. And when the Shell has copied a ROM or cartridge from the menu into a device with the type `C_CRTROMTYPE_DEVICE`, it waits for the answer of the device, because the machine may be reset at this moment ([Drives and loading](drives.md#the-handshake-after-the-copy)). Unloading waits for the device in the same way, for at most 65,536 reads. For a pause of your own there is `WAIT333MS_IO`, which serves the drives for a third of a second. The Shell uses it when the user closes the menu, so that the machine does not see the last key.

**Measure time with the clock and not with a loop.** How long a round of the main loop takes depends on what the drives are doing. The registers `IO$CYC_LO`, `IO$CYC_MID` and `IO$CYC_HI` are a counter of the 50 MHz clock. The middle one counts 763 times per second, which fits most purposes:

```
                MOVE    IO$CYC_MID, R0
                MOVE    @R0, R1                 ; R1: now
                SUB     @R2, R1                 ; R2: address of the start time
                CMP     763, R1                 ; is 763 greater than R1?
                RBRA    NOT_YET, N              ; yes: less than one second
```

The subtraction is right even when the counter has started again at 0 in the meantime, as long as the time is shorter than 85 seconds.

### The modules of the Shell

All files are in `M2M/rom/`. The first four are the ones that you will open most.

| File | What is in it |
| --- | --- |
| `shell.asm` | `START_SHELL`, `MAIN_LOOP`, mounting and loading (`HANDLE_MOUNTING`, `LOAD_IMAGE`), `HANDLE_IO` with the reads, writes and the write-back of the drives, `FATAL` |
| `sysdef.asm` | the registers, bits, device numbers and constants of the template |
| `tools.asm` | routines for your core: read and change a setting, check a file extension, load filters, print to the log |
| `shell_vars.asm` | the variables of the Shell; it includes the files `*_vars.asm` that some of its modules have for their own variables |
| `options.asm` | the menu as the user knows it: opening it, the settings file, what happens when a line is selected |
| `menu.asm`, `menu_struct.asm`, `optm_deps.asm` | the menu engine: drawing, moving, submenus, lines that depend on others |
| `selectfile.asm`, `dirbrowse.asm`, `llist.asm` | the file browser: keys and drawing, reading a folder, the sorted list |
| `vdrives.asm` | the registers of the virtual drives, and mounting the next image of a folder |
| `crts-and-roms.asm` | loading ROMs and cartridges, at the start and from the menu, and unloading them |
| `shortcuts.asm` | the machinery behind the shortcut keys: menu actions without a visible menu, short messages |
| `warnings.asm`, `remember.asm` | warning windows; the files that the core mounts again after a restart |
| `sdguard.asm` | the guard of the SD card: a file is written only to the card that it came from, see [Drives and loading](drives.md#when-the-sd-card-changes) |
| `whs.asm` | welcome screen and help pages |
| `keyboard.asm`, `screen.asm` | the keys with their repeat; printing, frames, scrolling |
| `gencfg.asm`, `filters.asm` | the settings of `config.vhd` for reset, pause and the scaler; the eight HDMI filters, and the pair of tables that the scaler starts with |
| `coreinfo.asm`, `strings.asm`, `strrom.asm` | the routines that write the log; the texts of all messages, also those of the log; the string ROM |
| `main.asm`, `monitor/` | the way from reset to `START_FIRMWARE`; the files of the Monitor that the template changes |

## The callbacks of the core

The Shell does not know which machine it serves. Everything that is special about your machine reaches it in two ways: as data in `CORE/vhdl/config.vhd` and `CORE/vhdl/globals.vhd`, and through *callbacks*. A callback is a routine with a fixed name in `CORE/m2m-rom/m2m-rom.asm` that the Shell calls at a fixed moment. In the demo core only `FILTER_FILES` and `CUSTOM_MSG` say "nothing special", and most of the others have an example.

| Callback | The Shell calls it | Input | Output |
| --- | --- | --- | --- |
| `START_FIRMWARE` | once, right after the start of QNICE | | jumps to `START_SHELL` |
| `PREP_START` | once, after the welcome screen: right before the machine starts, or while it runs already (`RESET_KEEP`) | | `R8` 0, or a message; `R9` an error code |
| `HANDLE_CORE_IO` | in every call of `HANDLE_IO`, all the time | | |
| `OSM_SEL_PRE` | when the user selects a menu line, before the Shell acts | `R8` menu group, `R9` the item or the state, depending on [the kind of the line](menu.md#the-callbacks-around-a-selection), `R10` key | `R8` 0, `OSM_SEL_CANCEL`, or a message; `R9` an error code |
| `OSM_SEL_POST` | the same, after the Shell has acted | the same | `R8` 0, or a message; `R9` an error code |
| `SUBMENU_SUMMARY` | when the menu draws the line of a submenu that contains `%s` | `R8` the line, `R9` and `R10` its place in the list of groups | `R8` 0, or a new line; `R9` with 0 in `R8`: the line behind which the Shell looks for the choice |
| `FILTER_FILES` | for every entry of a folder | `R8` name in capital letters, `R9` 1 for a folder, `R10` context, `R11` menu group | `R8` 0 to show it, 1 to hide it. Return no other value |
| `PREP_LOAD_IMAGE` | before a file is loaded: when the user has picked it, for the next disk, and for a remembered file. It can run more than once for the same file | `R8` file handle, `R9` context, `R10` menu group | `R8` 0 and `R9` the image type, or `R8` an error code and `R9` a message |
| `UNLOAD_CRTROM` | Space on the line of a loaded ROM or cartridge | `R8` number of the ROM | carry flag 1 if you handled it |
| `CUSTOM_MSG` | when the Shell needs a text that fits your machine | `R8` situation, `R9` context | `R8` 0, or a message |
| `SC_KEY` | F9 to F14 while the menu is closed | `R8` 0 for F9 to 5 for F14 | carry flag 1 to repeat while the key is held |
| `RMB_SLOT` | whenever it works with a file that the core remembers over a restart, see [the on-screen menu](menu.md#files-that-the-core-remembers) | `R8` number of the slot | `R8` 0 for a virtual drive, 1 for a ROM or cartridge; `R9` its number; `R10` the menu line of its switch; `R11` 1 if the device is there now; `R12` 1, 2 or 3: when its turn comes at the start |
| `RMB_SLOT_TEXT` | when such a file cannot be mounted or loaded again | `R8` number of the slot; `R9` which text: 0 the title of the window, 1 the words for the file and for what the core does with it (`disk image and\n mounts`), 2 why `PREP_LOAD_IMAGE` refused it | none. Print the text with `SCR$PRINTSTR` |

"Context" is one of two constants of `sysdef.asm`: `CTX_MOUNT_DISKIMG` while the user looks for a disk image, `CTX_LOAD_ROM` while he looks for a ROM or a cartridge. The *menu group* is the number that a menu line has in `OPTM_GROUPS` of `config.vhd`. A *message* is the address of a string. The label of a text in [the string ROM](#the-string-rom) is such an address, too.

Four rules hold for all callbacks that return:

- **Leave every register as it was, except the ones in the column "Output".** The Shell keeps its own data in R0 to R7 of its bank and expects to find it. `INCRB` at the start and `DECRB` at the end protect R0 to R7 and nothing else. If you change one of R8 to R12 that is not an output, save it yourself, or use `SYSCALL(enter, 1)` and `SYSCALL(leave, 1)`, which protect all of them. A `FILTER_FILES` that loads R9 for `M2M$CHK_EXT` is such a case.
- **Leave through one exit.** A path that forgets its `DECRB` shifts the registers of everybody who is waiting for this call to return.
- **Return quickly.** No drive is served while your code runs.
- **Use names for menu lines and groups.** `OSM_<name>` is the number of a line, `OPTM_G_<name>` the number of a group, and both come from the VHDL ([How the firmware is built](#how-the-firmware-is-built)). A number that you type in is wrong as soon as somebody inserts a line.

The assembler reads the source several times, so the Shell can call a routine that is defined further down. The order of the `#include` lines does not matter for that.

### `START_FIRMWARE` and `PREP_START`: before the machine runs

`START_FIRMWARE` is the entry of your part of the firmware. In the demo core it has one line, `RBRA START_SHELL, 1`. If your core has variables, set them here, in front of the jump. Do not count on zeros: a long press of the reset button starts the firmware again, and the RAM keeps what was in it. The Amiga core calls four such routines here. `PREP_START` would be too late for a variable that `HANDLE_CORE_IO` uses, because the first `HANDLE_IO` already runs while the welcome screen is shown.

`PREP_START` comes when the settings and the ROMs are loaded. Use it for what depends on them. The demo core calls `M2M$SET_FLT_MENU` here, which switches to the HDMI filter that the user has saved. If something is missing without which the machine cannot run, return a message in R8. The Shell then shows it as a fatal error and stops.

### `HANDLE_CORE_IO`: a job in the background

This is the time slice of your core. The Shell calls it in every pass of its main loop and of its waiting loops, whether the menu is open or not. The exceptions are the two kinds of waiting that do not call `HANDLE_IO` ([From power-on to the main loop](#from-power-on-to-the-main-loop)). The demo core shows the time in the first line of its menu with it, in the routine `CLOCK_SHOW`. The C64 core keeps the status line of the internal floppy drive up to date. The Amiga core writes the tracks that the machine has changed back to the SD card.

The last two show how such a routine is built:

- Look at the clock first. The C64 core compares `IO$CYC_MID` with the value of its last visit and returns at once if it is too early. It looks at its device about 95 times per second.
- Do one small step per call. The Shell itself is the model: it writes back 100 bytes of a disk image per call (`VD_ITERATION_SIZE` in `config.vhd`) and leaves the rest for the next calls.
- Never write to a card that may be another one. The user can exchange the card, or choose the other slot with F1 or F3 in the file browser, and an old file handle still points to its place on the first card. So copy the variable `VD_SDGEN` when you open a file, and compare it in every call. **After one difference, give up the file handle for good.** In a call in which you write, ask `SDG$CHECK` first, and end with `f32_fflush`. An error `SDG_ERR_LATE` means that the sector was not written and that you have to write it again. It is no reason to stop. [Drives and loading](drives.md#recipes) has the complete rule under "When a file may still be written".

You may change the device selection. All registers have to stay as they are, so use `SYSCALL(enter, 1)` and `SYSCALL(leave, 1)`. Never call `HANDLE_IO` here, because it would call this routine again.

Your routine can also change the open menu. `OPTM_LIVE_TEXT` replaces a fixed number of characters inside a line, and `M2M$FORCE_MENU` selects another item. Check first that `OPTM_FOREGROUND` is 1, which means that the menu is on the screen and waits for a key. Otherwise remember the change and do it in a later call, because `M2M$FORCE_MENU` stops the Shell with a fatal error while the file browser is open. While the menu is closed, you do not have to wait: change the setting with `M2M$SET_SETTING`. The on-screen menu has the details of [the text](menu.md#text-that-changes-while-the-menu-is-open) and of [the item](menu.md#reading-and-changing-a-setting-in-the-firmware).

### `OSM_SEL_PRE` and `OSM_SEL_POST`: when the user selects a line

Most of the behavior that is special about a core is here. The Shell calls `OSM_SEL_PRE` before it acts on a selection, while the hardware still has the old setting, and `OSM_SEL_POST` afterwards, when your core sees the new one. [The on-screen menu](menu.md#the-callbacks-around-a-selection) shows the complete order, the values in R8 to R10, and the selections that call neither of the two. The line "Close Menu" calls both, with the group `OPTM_CLOSE`.

`OSM_SEL_POST` is the place for actions that need the new setting. The C64 core resets the machine here after a change of the Kernal; the template has the routine `M2M$RESET_CORE` for this. The demo core calls `M2M$SET_FLT_MENU` here, too, when the user has selected another filter. Your routine compares R8 with `OPTM_G_<name>` for each group that it cares about and leaves the others alone.

`OSM_SEL_PRE` is the place for everything that has to happen before, and for a "no", as described in [Refusing a selection](menu.md#refusing-a-selection). To refuse, return `OSM_SEL_CANCEL` in R8 and 0 in R9: the Shell restores the old selection and does nothing else. The demo core does this when the user leaves a [warning window](menu.md#warning-windows), and for the line "White ball" while a ROM is loaded. When the user of the C64 core loads a cartridge while the real expansion port is selected, the core switches to "Simulate cartridge" first, with `M2M$FORCE_MENU`.

Any other value in R8 is the address of a message, and the Shell stops with a fatal error. So clear R8 and R9 on every normal exit. A forgotten group number in R8 stops the Shell and prints whatever is in memory at this address.

A reset takes away what a virtual drive has not saved, so ask the drives before you call `M2M$RESET_CORE`. [Clocks and resets](clocks-and-resets.md#how-long-a-reset-has-to-be) has the lines for this, and it says when `OSM_SEL_POST` is the wrong place.

### `SUBMENU_SUMMARY`: the text of a submenu line

A line such as `VGA: %s` opens a submenu, and the menu replaces `%s` with the selected item of the first group inside: "VGA: Standard". If another group is the right one, return 0 in R8, and in R9 the address of the group entry of a line in front of this group. The demo core does this for `HDMI: %s`, because the first group there is the choice between 50 and 60 Hz, and the user wants to see the display mode: "HDMI: 720p 50 Hz 16:9".

If you want a text of your own, build the complete line in memory and return its address in R8. The demo core returns " Volume: Mute" at 0%. The C64 core shows three groups in one line, "Model: PAL C128 2x": the machine, the turbo mode and its speed. The menu draws the line right after the callback returns, so one buffer is enough for all submenus. For all other lines return 0 and leave R9 as it is. [The on-screen menu](menu.md#the-text-behind-s) says how you recognize the line and how long the text may be.

### `FILTER_FILES`, `PREP_LOAD_IMAGE`, `CUSTOM_MSG`: choosing a file

`FILTER_FILES` decides which files the user sees. Show the folders, or he cannot open them, and compare the end of the name with `M2M$CHK_EXT`. The Game Boy core shows files that end in `.GB`, and those that end in `.GBC` only while the Game Boy Color is selected. The Shell calls this routine once for each entry when it reads a folder, and it keeps the result. So when a setting changes what should be visible, the list has to go: the Game Boy core calls `FB_RE_INIT` in `OSM_SEL_POST` after a change of the machine, and the browser starts anew the next time.

`PREP_LOAD_IMAGE` looks at the file itself. The size is in the file handle:

```
                MOVE    R8, R0                  ; R0: file handle
                MOVE    R0, R1
                ADD     FAT32$FDH_SIZE_LO, R1
                MOVE    @R1, R1                 ; R1: file size, low word
                MOVE    R0, R2
                ADD     FAT32$FDH_SIZE_HI, R2
                MOVE    @R2, R2                 ; R2: file size, high word
```

To look into the file, move to a position with `SYSCALL(f32_fseek, 1)` and read bytes with `SYSCALL(f32_fread, 1)`. The Game Boy core reads the type of the cartridge from its header this way. Go back to the first byte before you return: the Shell copies the file from the position where you leave it. Do not call `HANDLE_IO` in this callback, also not in a loop that waits ([why](#from-power-on-to-the-main-loop)).

To refuse a file, return an error code in R8 and the address of a message in R9. Refuse a file that you cannot read as well ([Drives and loading](drives.md#prep_load_image-accept-or-refuse)). If the Shell finds the error itself, it stops the core, and [a disk that another drive is saving](drives.md#an-error-while-a-file-is-loaded) stays half new and half old. **The Shell writes the frame around your message, so the message must not repeat it.** The user sees `Error code: 0001`, then your message, then `Press SPACE to continue.`

Start the message with `\n\n` and end it with `\n`. Then two empty lines follow the error code, one empty line stands in front of the prompt, and the user reads "Press SPACE to continue." once and not twice. This is a message of the C64 core:

```
WRN_CRT_TOO_BIG .ASCII_P "\n\nThis .crt file is too large: it does not\n"
                .ASCII_W "fit into the simulated cartridge memory.\n"
```

`.ASCII_P` is a string without an end, `.ASCII_W` one with a zero word at its end, so the two lines are one text. A text that is only printed, like this one, belongs between the markers of [the string ROM](#the-string-rom). [Drives and loading](drives.md) explains what has to be checked for a disk image and why this callback runs twice there.

`CUSTOM_MSG` replaces texts of the Shell that are too general. There is one situation, `CMSG_BROWSENOTHING`: the folder has nothing to show after the filter. The C64 core says that it needs D64 or D81 files and where to put them. The Shell adds its line about Space here, too. End your text with `\n\n`.

### `UNLOAD_CRTROM` and `SC_KEY`

Space on the line of a loaded cartridge means "pull it out". Only your core knows what this does to the machine, so the Shell asks `UNLOAD_CRTROM`. If the callback clears the carry flag, Space opens the file browser like Return. In the demo core it unloads at once, because nothing depends on the picture of the ball or the colors of the paddle:

```
UNLOAD_CRTROM   RSUB    CRTROM_M_UNLD, 1        ; unload number R8
                OR      0x0004, SR              ; Carry=1: Space is handled
                RET
```

In a real core a cartridge would disappear while the machine runs. [Drives and loading](drives.md#unloading-with-space) shows what the callback has to look at there.

`SC_KEY` gets the keys F9 to F14 while the menu is closed, and lives in a file of its own, `CORE/m2m-rom/shortcut_keys.asm`. [Keyboard shortcuts](menu.md#keyboard-shortcuts) explains this file, what the keys do in the demo core, and how to write an action.

### What the Shell offers to your core

| Routine | Input, output | What it does |
| --- | --- | --- |
| `M2M$GET_SETTING` | `R8` menu line; returns `R9` | reads a menu bit |
| `M2M$SET_SETTING` | `R8` menu line, `R9` value | writes a menu bit. It changes one bit and nothing else: not the open menu, not the other items of the group, not the settings file |
| `M2M$FORCE_MENU` | `R8` menu line, `R9` value | the same for a callback while the menu is open: the menu on the screen follows, and the old item of the group is switched off |
| `OPTM_LIVE_TEXT` | `R8` menu line, `R9` first character, `R10` text, `R11` length | changes a part of a menu line while the menu is open |
| `M2M$CHK_EXT` | `R8` name, `R9` extension; returns the carry flag | does the name end like this? Both in capital letters |
| `M2M$RPL_S` | `R8` text with `%s`, `R9` target, `R10` replacement, `R11` maximum length | fills in `%s` and shortens the result with `...`. The text has to contain a `%s`, otherwise the Shell stops with a fatal error |
| `M2M$SET_FLT_MENU` | `R8` address of a list of menu lines and filters | switches to the HDMI filter whose menu line is selected, see [Video](video.md#the-filters) |
| `M2M$SET_FILTER` | `R8` number of a filter, `M2M$FLT_...` | switches to this HDMI filter: its tables and its mode |
| `M2M$LOAD_POLYPHASE` | `R8` horizontal table, `R9` vertical table: the number of a slot, `M2M$VF_...`, or an address | loads a pair of tables into the HDMI scaler and leaves its mode alone |
| `FB_RE_INIT` | | the file browser forgets its list and starts again in the folder `DIR_START`. It belongs in front of each `SDG$MOUNT`, and it deletes the context: call it only where you may mount |
| `CRTROM_CSR_R`, `CRTROM_CSR_W` | `R8` device, `R9` register, `R10` value | read and write the status registers of a ROM device. Only a device of the type `C_CRTROMTYPE_DEVICE` has them. In a plain memory a write would change the ROM |
| `CRTROM_HAS_CSR` | `R8` number of the ROM; returns the carry flag | 1 if the device of this ROM has these registers. The call selects another device |
| `CRTROM_M_UNLD` | `R8` number of the ROM | unloads a ROM or cartridge. Call it in [`UNLOAD_CRTROM`](drives.md#unloading-with-space) |
| `CRTROM_G_ID` | `R8` menu group; returns the carry flag and `R8` | the number of the ROM that belongs to a menu group, if the carry flag is 1 |
| `SC$PRESS` | `R8` menu group; returns `R8` 1 if it worked | selects a line of the main menu without showing the menu, with all callbacks |
| `SC$SESSION` | `R8` address of a routine, `R9` its input; returns `R8` | runs a routine that needs the data of the menu while the menu is closed |
| `VD_NEXT_DISK` | `R8` drive; returns `R8` 0 and `R9` the file name, or `R8` the reason why not | mounts the next disk image of the folder. Run it with `SC$SESSION`, see [Drives and loading](drives.md#next-disk-the-image-that-follows-with-one-key) |
| `SC$TOAST`, `SC$TOAST2` | `R8`, `R9` texts | shows one line for a second while the machine runs |
| `SC$SAVE_LATER` | | saves the settings about three seconds after the last change |
| `RMB$SWITCH` | `R8` slot, `R9` 1 for on, 0 for off | call it in `OSM_SEL_POST` when the user has used the switch of a [remembered file](menu.md#files-that-the-core-remembers) |
| `WARN$CONFIRM` | `R8` text, `R9` number of a flag, `R10` 1 if the setting resets the machine; returns the carry flag | shows a [warning window](menu.md#warning-windows). Call it in `OSM_SEL_PRE`. The carry flag is 1 if the user has left the window |
| `VD_ANY_DIRTY` | returns the carry flag | 1 while a virtual drive holds unsaved data, also in a block that it has handed in and that the Shell has not taken yet. Ask this as the last step before a reset, with nothing in between that takes time |
| `VD_DIRTY` | `R9` drive, or `VD_ALL`; returns the carry flag | the same question for one drive. With `VD_ALL` it is `VD_ANY_DIRTY` |
| `SDG$CHECK` | returns the carry flag | 1 if the SD card in the slot is still the one that is mounted in `HANDLE_DEV`. Ask it at the beginning of each call of `HANDLE_CORE_IO` in which you write to a file |
| `SDG$MOUNT` | returns `R8` `HANDLE_DEV`, `R9` 0 or an error code | mounts the SD card in the active slot, with its guard. Call it only in `PREP_START`, `OSM_SEL_PRE`, `OSM_SEL_POST` or `SC_KEY`, see [Drives and loading](drives.md#a-file-that-your-core-opens-itself). Never call `f32_mnt_sd` yourself, neither for `HANDLE_DEV` nor for `CONFIG_DEVH`, the handle of the settings file: it takes the guard out. Open your files through `HANDLE_DEV` |
| `SDG$TELL` | returns the carry flag | belongs into each loop that waits until the drives have saved: if a drive with unsaved data has lost its SD card, a window says so, and then the drive is empty. The carry flag is 1 if this has happened. If your loop has a window of its own, draw it again then, because this one has taken its place and has switched the overlay off |
| `SDG$BEGIN`, `SDG$WAS_RESET` | the second one returns the carry flag | belong around everything that you read from the SD card and that has to be right as a whole, for example a file that your firmware copies and writes back later. If the carry flag is 1 at the end, somebody has touched a card and some bytes are wrong: start again. But ask `SDG$CHECK` before you do. If it returns 0, the card is gone, and the file cannot be opened any more |
| `SDG$REFUSED` | returns the carry flag | call it right after a check of a file that ended with "no", as the Shell does behind `PREP_LOAD_IMAGE`. If the SD card was the reason, it mounts the card again, and the drives keep their disks |
| `M2M$RESET_CORE` | | resets the machine like a short press of the button. Read [the two rules](clocks-and-resets.md#how-long-a-reset-has-to-be) first |
| `WAIT_PULSE` | | waits 1.3 to 2.6 ms: long enough for a bit that QNICE has set to be seen in every clock above 10 kHz |
| `WAIT333MS_IO` | | waits a third of a second and serves the drives meanwhile |
| `LOG_STR`, `SYSCALL(puts, 1)`, `SYSCALL(puthex, 1)` | `R8` text or number | write to the serial port |
| `SAVE_DEVSEL`, `RESTORE_DEVSEL` | `R8` address of two words | keep and restore the device selection |
| `FATAL` | `R8` message, `R9` error code | shows the message and stops. It never returns |

`M2M$FORCE_MENU` needs care, because it works on the data of the open menu. While the file browser is open, the Shell stops with a fatal error. While the menu is closed, this data is out of date, and before the first opening, as in `PREP_START`, there is none. Use `M2M$SET_SETTING` while the menu is closed: in a choice, set the new item to 1 first and then the old one to 0. Follow the rule of [`HANDLE_CORE_IO`](#handle_core_io-a-job-in-the-background) in the background. And never use it to switch off an item of a group: the Shell stops here as well, because then nothing would be selected. Select another item instead.

## How the firmware is built

`CORE/m2m-rom/m2m-rom.asm` is the top file. It includes `M2M/rom/main.asm`, which brings the Monitor, and `M2M/rom/shell.asm`, which brings the Shell. Then come your callbacks, your constants and texts, the label `END_OF_ROM`, and behind it the variables. `CORE/m2m-rom/make_rom.sh` turns this into two files: `m2m-rom.rom`, which Vivado puts into the ROM of QNICE, and `m2m-strings.rom`, the messages, which have [a block RAM of their own](#the-string-rom). It also writes a third file for a block RAM, `video_filters.rom`, with the tables of the HDMI filters ([Video](video.md#the-filters)). The script takes a few seconds, and Vivado calls it before every synthesis. Run it yourself after each change, because it finds most mistakes long before Vivado does. [Building](building.md) has the commands, the files that it writes, and what stops it.

**Numbers come from the VHDL.** Before it assembles anything, the script reads the constants of your core and writes them into files that the firmware includes. So the numbers exist in one place only:

| In the VHDL | In the firmware | Example from the demo core |
| --- | --- | --- |
| `C_MENU_<name>` in `mega65.vhd`: the number of a menu line | `OSM_<name>` | `OSM_HDMI_ZOOM` |
| `OPTM_G_<name>` in `config.vhd`: a menu group | `OPTM_G_<name>` | `OPTM_G_Drive_X` |
| `C_DEV_<name>` in `globals.vhd`: a device | `DEV_<name>` | `DEV_DEMO_VD`, `DEV_DEMO_ROM` |
| `OPTM_FLAG_<name>` in `config.vhd`: a [setting without a menu line](menu.md#settings-without-a-menu-line) | `OPTM_FLAG_<name>` | `OPTM_FLAG_WARN_RAW` |
| `OPTM_FLAGS`, `RMB_FILES` and `RMB_PATH_SIZE` in `config.vhd`: how many such settings and [remembered files](menu.md#files-that-the-core-remembers) there are | the same names, and `RMB_CFG_BYTES` for the size of all remembered paths | |
| `C_VDNUM` and the numbers of ROMs in `globals.vhd` | `VDRIVES_MAX`, `CRTROM_MAN_MAX`, `CRTROM_AUT_MAX`, and one file handle for each | |

Write each of these constants on a line of its own with a plain number. The script does not calculate, so it stops at `2 + 1` or at the name of another constant, and says which constant it cannot read.

### Traps of the assembler

The assembler is small and trusts you. Before it sees a source, the preprocessor of the C compiler runs over it and handles `#include`, `#define` and `#ifdef`. Most of the traps come from these two facts.

- **No apostrophe and no single double quote in a comment.** The preprocessor takes it for the beginning of a text and prints a warning for the line. A hundred harmless warnings hide the one that matters. Write "the stack of the caller" and not "the caller's stack".
- **A carry does not survive an address calculation.** A 32-bit addition takes `ADD` for the low words and `ADDC` for the high words. If the address of the high word is calculated in between, that `ADD` overwrites the carry, and the result is wrong as soon as a number passes 65,535. A test with a small file does not notice. `python3 M2M/tools/check_firmware.py` finds such places.
- **Code and texts stand in front of `END_OF_ROM`, variables behind it.** The line `.ORG 0x8000` behind this label begins the RAM. `.BLOCK 1` reserves a word where it stands. In front of this line it is a word of ROM, and every write to it is lost. An instruction or a text behind this line is not in the ROM, and nobody writes it into the RAM. The assembler accepts both, but `make_rom.sh` stops and names the line in `m2m-rom.lis`. Write a variable with `.BLOCK` and not with `.DW 0`: that is a value like any other, and in the ROM nobody can tell that it was meant as a variable.
- **`\n` is two characters.** In a string of the assembler it becomes a carriage return and a line feed. In `config.vhd` it stays a backslash and the letter n. `SCR$PRINTSTR` and `LOG_STR` understand both. `SYSCALL(puts, 1)` understands only the first and writes a visible `\n` for the second, so print a text of `config.vhd` with `LOG_STR`. `strlen` counts two in both cases.
- **`<` and `>` look different on the screen.** `SCR$PRINTSTR` prints them as the arrows that the file browser puts around the names of folders.

## The string ROM

A character takes a whole word of the firmware ROM, and the messages of the Shell are long. So most of them are not in this ROM. They are in a block RAM of their own, the *string ROM*: device `M2M$STRROM`, 16,384 characters of 8 bits. That makes four block RAMs of 4 KB each. In the ROM of QNICE the same characters would need eight, because every word there has 16 bits.

In the source, two comment lines mark the strings that go there:

```
;STRROM_BEGIN
ERR_MOUNT       .ASCII_W "Error: Cannot mount SD card!\nError code: "
ERR_MOUNT_RET   .ASCII_W "\n\nPress Return to retry"
;STRROM_END
```

During the build, `make_rom.sh` calls `M2M/tools/asm_strrom.sh`. This script takes the lines between the markers out of the firmware and writes the strings into the file `m2m-strings.rom`, the content of the string ROM. For each label it leaves one word in the firmware: the position of the string. These words form a table. In a build of the demo core it looks like this:

```
 firmware ROM, the table                 string ROM, device 0x0007
 address  content                        position  characters
 0x15BE   0x1935   ERR_MOUNT      ---->  0x1935    Error: Cannot mount SD card!...
 0x15BF   0x1960   ERR_MOUNT_RET  ---->  0x1960    ...Press Return to retry
```

So `MOVE ERR_MOUNT, R8` loads `0x15BE`. This is the address of a word that holds a number, and not the address of the text. Such a label is called a *handle*. `STRROM$OPEN` turns a handle into a pointer: it reads the position `0x1935`, selects the string ROM with window 1, and returns `0x7935`. `STRROM$CLOSE` selects again what was selected before. The two belong together, because the old selection waits on the stack.

These routines do this by themselves and take handles as well as ordinary addresses: `SYSCALL(puts, 1)`, `LOG_STR`, `SCR$PRINTSTR`, `SCR$PRINTSTRXY`, `FATAL`, `FATAL_IDX`, `WARN$CONFIRM`, `WARN$WAIT` and `WARN$WAIT_FOR`. A callback may return a handle as its message.

Everything else needs the real characters: `strlen`, `strcpy`, `strcmp` and the other string routines, `M2M$CHK_EXT`, `M2M$RPL_S`, `OPTM_LIVE_TEXT`, `SC$TOAST`, and every loop that reads a text with `@R8`. The rule is short: **a text that is only printed goes between the markers. A text that is compared, copied, measured or changed stays outside.** File extensions such as `.D64` stay outside, and so do the texts of [keyboard shortcuts](menu.md#keyboard-shortcuts) and the ones that replace the `%s` of a menu line.

If you break the rule, the firmware assembles without a message and prints garbage or compares wrongly. The suite `strrom` follows every handle to the routine that gets it. Run it after each change of a text:

```
python3 run_tests.py strrom
python3 M2M/rom/tests/strrom_test.py --report
```

The second command also lists the strings that are still in the ROM of QNICE, the largest first, and says which of them could move.

**The suite knows only the simple case by itself:** the label goes into R8, and the next call is one of the routines above. For every other way of a handle it needs an entry in the list `ALLOWLIST` in `M2M/rom/tests/strrom_test.py`. A message that a callback returns is such a case, so the suite fails when your core gets its first one. Follow the handle through the code to the routine that prints it, and write the entry. The comment above the list `HANDLE_AWARE` has one for a message of `PREP_LOAD_IMAGE`.

Between the markers only labels, `.ASCII_W`, `.ASCII_P`, comments and empty lines are allowed, the last string has to end with `.ASCII_W`, a line has at most 200 characters, a string with its end at most 4,096, and a backslash may not stand in front of another backslash or of a double quote. The build stops if one of these is broken.

It also stops when the string ROM is full. Then add 1 to the constant `C_STRROM_ADDR_WIDTH` in `M2M/vhdl/qnice_wrapper.vhd`, which doubles the string ROM. `make_rom.sh` reads the constant there, so keep it on one line.

The string ROM exists only in a firmware that is built for the ROM. In a firmware that runs in RAM ([below](#firmware-in-ram)) and in the test programs, the markers are plain comments, and every string is an ordinary one.

## Memory: what can run full

A core grows: more menu lines, more texts, a callback that does more. The firmware has eight limits, and they fail in very different ways. Some stop the build. Some stop the machine with a message. Some only destroy data, and the symptom shows up minutes later in another place. So the third column of this table is the important one: it says who tells you.

| What | Size | Who notices when it is full |
| --- | --- | --- |
| Firmware ROM | 28,672 words | **the build**: `make_rom.sh` stops |
| String ROM | 16,384 characters | **the build**: `make_rom.sh` stops |
| Menu heap | `MENU_HEAP_SIZE` | **a test**: `menu-rules`. If nobody runs it, **the Shell**, when the menu opens for the first time: a fatal error |
| Heap of the file browser | `HEAP_SIZE` | **the Shell**: a warning, and the user sees only a part of the folder |
| Register banks | 64 | **a test**: `bank-depth`. The hardware says nothing |
| General stack | `STACK_SIZE - B_STACK_SIZE` | **a test**: `stack-room`. The hardware says nothing |
| Stack of the file browser | `B_STACK_SIZE` | **a test**, the same one. The Shell notices only one special case |
| The RAM as a whole | `0x8000` to `0xFEDF` | **the build**: `make_rom.sh` stops. For a firmware that [runs in RAM](#firmware-in-ram), **a test**, the same one |

The sizes with a name are constants at the end of `CORE/m2m-rom/m2m-rom.asm`. They are yours to change.

**Why the emulator does not show the silent ones.** The QNICE emulator has 256 register banks where the FPGA has 64. And most firmware tests run one part of the Shell alone, with a stack that is nearly empty. So a firmware can pass them all and still overflow on the MEGA65. The tests in the table work in another way: they read the sources or the listing, and calculate. `stack-room` also runs the deepest chains of calls and measures them. Tests that run the [complete firmware](#tests-without-a-mega65) measure as well: in the emulator they watch the banks and the general stack, in the full-system simulation the banks and both stacks. But they see only the paths that a test takes.

### The ROMs

The firmware ROM ends at `0x6FFF`, because at `0x7000` the window into the devices begins. A longer firmware would run into the window, and QNICE would execute what a device answers. `make_rom.sh` prints at its end how full both ROMs and the RAM are. For the demo core `( cd CORE/m2m-rom && ./make_rom.sh )` ends with these lines:

```
String ROM: 12109/16384 characters in 208 strings.
Shell ROM: 22873/28672 words.
Shell RAM: 103 words are free.
```

The last line is about the RAM, see [The layout of the RAM](#the-layout-of-the-ram).

When it gets tight, look for texts first. Move them between the markers of the string ROM: `strrom_test.py --report` names the ones that can go there. Large tables that the firmware only copies are the next candidates, because they can be in a block RAM that the firmware reads as a device. The tables of the HDMI filters, 256 words each, are in such a block RAM, the device `M2M$VFILTERS`. It has room for three tables of your core, so do not include them in the firmware ([Video](video.md#the-filters) shows how to add one).

### The menu heap

When the menu opens, the Shell copies the menu from `config.vhd` into the RAM: the text of all lines and four words per line. Behind that it reserves room for the texts that replace `%s`: one buffer for each submenu, each virtual drive and each line that loads a file, and a second one for each drive, which keeps the name of the image while the line shows `<Saving>`. A buffer has `OPTM_DX + 2` words. Both parts have to fit into `MENU_HEAP_SIZE`. In the demo core they take 2,035 of 2,176 words. The C64 core with its 339 lines has set 5,824, the Amiga core with 148 lines 2,336.

If the heap is too small, the Shell stops with `Heap corruption: Hint: MENU_HEAP_SIZE` or `Heap corruption: Hint: OPTM_HEAP_SIZE`. In both cases `MENU_HEAP_SIZE` is the constant to raise, because the second heap is what is left of the first. The error code is the number of missing words. Take the same number of words away from `HEAP_SIZE`, since both share the same RAM.

You do not have to wait for this error. [The menu checker](menu.md#the-menu-checker) calculates the need from `config.vhd` and `globals.vhd` in less than a second, and it reports a mistake when the menu does not fit, or when `HEAP_SIZE` was not made smaller. For the second check it compares `HEAP_SIZE` with the calculation in the comment behind it, so change that comment, too. These are the lines about the memory in its output for the demo core:

```
$ python3 M2M/tools/check_menu.py
...
 1684 words: the menu with 114 lines and 1206 characters
  351 words: 13 texts for the lines with %s
 2176 words: MENU_HEAP_SIZE, 141 are free
 4992 words: HEAP_SIZE, 7168 together with MENU_HEAP_SIZE
27008 words: HEAP_SIZE, 29184 together with MENU_HEAP_SIZE
...
RESULT: PASS
```

The 13 texts are two for each of the three drives, one for each of the two ROMs and one for each of the five submenus. `HEAP_SIZE` stands in `m2m-rom.asm` twice, the first time for a firmware that runs in RAM.

### Register banks

Each `INCRB` on a chain of calls takes one bank, each `SYSCALL(enter, 1)` two. Bank 63 is the last one. A chain that goes deeper starts again at bank 0, and there are the registers of the main loop and of the routines that it called first. They come back with wrong numbers in their registers, long after the call that did the damage. If a firmware behaves strangely on the MEGA65 and correctly in the emulator, look here first.

The chains are longer than one expects. This is the deepest one that the test finds in the demo core: a remembered file is mounted through an invisible menu, a warning window waits for the drives, another window says that the data of a drive is lost, and while it waits for a key, a second drive writes its data to the SD card, and the guard looks at the card first.

```
 main loop > SC$MAIN > _SC_REP_TICK > SC_KEY > SC$PRESS > SC$SESSION
   > HELP_MENU > SC$IN_SESSION > _RMB_SESSION > _RMB_TRY > _RMB_AUTO
   > SC$PRESS_IN > OPTM_RUN > OPTM_CB_SEL > OSM_SEL_PRE > WARN_PRE
   > WARN$CONFIRM > WARN$WAIT > SDG$TELL > HANDLE_IO > FLUSH_CACHE
   > FAT32$FILE_WB > ... > SDG_BLOCK > ... > SD$WAIT_BUSY  bank 53 of 63
```

The suite `bank-depth` calculates this from the sources, without running anything:

```
python3 run_tests.py bank-depth
python3 M2M/rom/tests/bankdepth_test.py --report
```

It fails when fewer than 8 banks are left. The second command shows the deepest chains call by call. Your callbacks are part of the calculation: a deep `HANDLE_CORE_IO` counts at every place where the Shell waits. In the chain above it starts with bank 36. A callback that takes two banks for itself and writes to a file ends at bank 53 as well, so it can go two banks deeper before the test fails. Two things to know when you extend the firmware:

- A routine that does not have to save R8 to R12 needs `INCRB` and `DECRB` only. This is one bank instead of two.
- A call through a register, for example with a table of routines, is invisible in the source. The test fails at such a call and asks you to add its targets to the table `INDIRECT` in `bankdepth_test.py`. It then counts every target at every place. So it can name a chain that never happens, like the one above: `SC$PRESS` never runs `_RMB_SESSION`, and there is no warning window while a remembered file is mounted. That is the safe side.

### The general stack

Most of the firmware uses one stack for return addresses and for data that does not fit into registers. It lies between the heap of the file browser and the stack of the file browser. If it grows too far, it runs over the end of the heap. Nothing happens at first, because the end of this heap is in use only while the user looks at a large folder. Then the list of this folder is broken, or the values on the stack are.

Two things need a lot of room. The menu takes one word per line, for as long as it is open. And the FAT32 library takes much more than one would think: when it opens a file, it puts a copy of the name, a directory entry and the parts of the long file name on the stack. For a name of 255 characters, the longest that FAT32 allows, two chains of calls matter:

- A file that is loaded from the menu takes 823 words, plus one word per menu line. In the demo core with its 114 lines this is the deepest chain, with 937 words. In the C64 core with its 339 lines it takes 1,162.
- At the start, the Shell goes to the folder of a [remembered file](menu.md#files-that-the-core-remembers). If this folder is as deep as a path of 255 characters allows, 126 levels, it takes 933 words, whatever the size of the menu. So for a menu of up to 110 lines this is the number that counts.

The general stack has `STACK_SIZE - B_STACK_SIZE` words, 1,024 in the template. The suite `stack-room` calculates both chains from the number of menu lines and the sizes in `m2m-rom.asm`, and it fails when fewer than 64 words are left. So a menu with more than 137 lines needs a larger `STACK_SIZE`. Take the same number of words off `HEAP_SIZE`, because `STACK_SIZE` reserves nothing by itself. The suite knows only the chains that exist in the Shell. If a callback of your own opens a file or puts a buffer on the stack, add its words to the function `chains` in `M2M/rom/tests/stack_room_test.py`, or use a variable instead of the stack.

### The stack of the file browser

The file browser has a stack of its own, because it has to remember something between two visits: the position of the cursor in every folder on the way down. When the user opens the browser again, he is where he was. At the end of each visit the Shell checks how many words these positions take and stops with `Stack overflow: Hint: B_STACK_SIZE` if there are too many. This is the special case of the table. How deep the stack was in between, the Shell does not know. The [full-system simulation](#tests-without-a-mega65) measures it, for the folders that a scenario opens.

The deepest moment is a folder whose name has 255 characters: 807 words. `B_STACK_SIZE` is 1,024, and `stack-room` wants at least 64 words to be left. Below this stack lies the beginning of the general stack with the return addresses of the main loop. If they are overwritten, the Shell starts again from the beginning when the menu closes.

### The layout of the RAM

The variables, both heaps and both stacks share the RAM up to `0xFEE0`, in the order of the memory map at the beginning of this chapter. Nothing in the assembler checks that this fits, because both heaps are only a label and a number. `make_rom.sh` does it after the build. It prints how many words are free, 103 for the demo core, and if the sum is too large it stops, leaves no ROM behind, says how many words are missing and prints a new line for `HEAP_SIZE`. The space is this tight because the heap of the file browser takes everything that nobody else needs.

A new variable moves both heaps up. The stacks stay where they are, because they begin at the fixed address `0xFEE0`. The words come out of the free part first, and when that is used up, the heap of the file browser would reach into the general stack. So if you add a buffer of 200 words, take 200 words off the second `HEAP_SIZE`, the one of the normal build, and correct the calculation in the comment behind it. Otherwise the suite `menu-rules` fails. One more virtual drive needs a file handle and a few words more, and each further remembered file needs 257. The file browser loses a few entries of a very large folder: an entry takes the length of its name and 7 words more, so the 27,008 words of the demo core are enough for 870 files whose names have 24 characters.

On the MEGA65 the Shell writes the numbers into the log when the menu opens for the first time. These are the ones of the demo core, in words, with their meaning behind them:

```
Maximum available QNICE memory: 31337       from HEAP to 0xFEDF
  Used as general heap:         27008       HEAP_SIZE
  Used as menu heap:            2176        MENU_HEAP_SIZE
  Used as stack:                2048        STACK_SIZE
    Used as general stack:      1024        STACK_SIZE - B_STACK_SIZE
    Used as browser stack:      1024        B_STACK_SIZE
  Free QNICE memory:            105         what is left
Free space in QNICE ROM:        5800        up to the window at 0x7000
```

`make_rom.sh` counts two words less as free, because `START_SHELL` puts two words on the stack before the general stack begins. In a firmware that runs in RAM, "Free QNICE memory" can be a number above 60,000. Then it is negative: the layout is too large by the rest to 65,536.

## The file browser

`SELECT_FILE` in `M2M/rom/selectfile.asm` runs the browser, and it runs only on behalf of a menu line that mounts a disk or loads a file. What a core has to know about it:

**It works with a copy of the folder.** `DIRBROWSE_READ` reads all entries of a folder into the heap and asks `FILTER_FILES` for each of them. `SLL$APPEND` in `M2M/rom/llist.asm` puts an entry at the end of the list. Hidden files and the entry `.` do not appear. Then `SLL$SORT` sorts the list once: folders first, then files, without regard to upper and lower case. Folders are stored with brackets around their names, as in `<GAMES>`, and `FILTER_FILES` gets them like this. If the heap is full, the user sees a warning and the part of the list that did fit.

**It starts where the user left it.** The browser keeps the folder and the cursor as long as the same menu line opens it. Another line starts again in the folder `DIR_START` of `config.vhd`, because its filter shows other files. If this folder does not exist on the card, the browser starts in the root folder.

**A name can have 255 characters.** The browser cuts it at the edge of its window. In your callbacks it has its full length, so do not copy a name into a buffer that is smaller. The stack of the browser is laid out for this length ([The stack of the file browser](#the-stack-of-the-file-browser)).

**Numbers are sorted as numbers only if the whole name is a number.** The folder `9` comes before the folder `10`. But `10.d64` comes before `9.d64`, because these names are compared character by character. Users who number their disks write `09.d64`.

**The cursor repeats by the clock.** Cursor up and Cursor down repeat while the user holds them: the first time after 0.3 seconds, and then 20 times per second. In the browser the repeat gets faster. After 1.5 seconds the speed begins to double every 0.75 seconds, up to 76 steps per second, so the end of a folder with 1,000 files is 15 seconds away. The intervals are two tables in `M2M/rom/keyboard.asm`, `KEYB_REP_STD` and `KEYB_REP_ACC`, in units of 1.31 milliseconds. The Shell measures them with the cycle counter, so the speed does not depend on what else it is doing. If your core has a list of its own, ask for the keys with `KEYB$SCAN` to get the constant speed, or with `KEYB$SCAN_ACC` for a long list.

**A step at the edge of the list moves the lines.** The browser moves the text that is on the screen by one line and prints only the entry that appears, so the list does not flicker while a key repeats. Only a jump by a whole page draws the page again.

## The SD card

The FAT32 library is a part of the Monitor, and its limits are the limits of your core:

- The card needs a partition table, and the Shell always takes the first partition. It has to be FAT32. exFAT, the format of most cards above 32 GB when you buy them, does not work.
- Many cards are not ready right after power-on. The Shell waits until two seconds have passed since its start before it touches the card (`WAIT_FOR_SD`).
- The library overwrites bytes of a file that exists and does nothing else: no new file, no other length. [Drives and loading](drives.md#what-the-fat32-library-can-do) shows what follows from this for disk images and settings.
- The user can exchange the card at any time. The Shell notices it and never writes to the wrong card, but one kind of change stays unnoticed: [When the SD card changes](drives.md#when-the-sd-card-changes).

## Debugging the firmware

### The serial log

With a JTAG adapter, the MEGA65 has a serial port on your computer: 115,200 baud, 8-N-1. The Shell writes a log to it from its first instruction on, also when there is no picture: the name of the core, what happens with the settings file, which ROMs were loaded, the memory numbers from above, each mount, the measured size and timing of the picture. Your own messages get there with `SYSCALL(puts, 1)` and `SYSCALL(puthex, 1)`. A message in `HANDLE_CORE_IO` that comes in every call floods the log, and the port is slow enough to stop the drives, so print only when something changes.

A fatal error appears on the screen and in the log, with an error code, and ends with "Core stopped. Please reset the machine." Only the Shell stops. If the error comes before the reset has ended (a mistake in the menu, a missing ROM, with `RESET_KEEP` true also a message of `PREP_START`), the machine has never started. If it comes later, the machine runs on, without its drives and its menu. What the drives have not saved yet is lost, and if one of them is in the middle of its write-back, its file on the SD card stays half new and half old.

Many messages begin with the file that has to be changed, for example `config.vhd: The submenus in OPTM_GROUPS are not balanced`. If the message ends with `Item index = error code.`, the code is the number of the menu line, counted from 0 and written in hexadecimal. In other messages it means something else: when the menu heap is too small, it is the number of missing words. [Debugging](debugging.md) says how to connect the terminal and what the lines of the log mean when a new core does not start.

### The Monitor

The Monitor is a small command line that shows and changes everything that QNICE can reach, while the machine runs on. Hold Run/Stop and Cursor Up and press the menu key, which is Help unless your core has chosen another one. If the welcome screen, the menu, a help page or the file browser is open, these keys close it first, so press them one after the other and then hold all three for about a second. The Shell stops, and so do the drives, because nobody serves them. [Debugging](debugging.md#the-monitor-looking-into-the-running-machine) shows the way back, the commands, and how to look into a device of your core.

To look at a variable of the firmware, find its address in the label list at the end of `CORE/m2m-rom/m2m-rom.lis`. To write a larger piece of memory, type `M` `L`, paste pairs of address and value into the terminal, and press CTRL-E. `M2M/tools/bin2qnice.py` turns a binary file into such pairs.

### Firmware in RAM

A new firmware normally needs a new bitstream, and that takes a long time. While you work on the firmware, load it into the RAM of a running MEGA65 instead:

1. In `CORE/vhdl/globals.vhd`, set `QNICE_FIRMWARE` to `QNICE_FIRMWARE_MONITOR` and build a bitstream once. QNICE now starts the plain Monitor and waits on the serial port.
2. In `CORE/m2m-rom/m2m-rom.asm`, comment out the line `#define RELEASE` and run `make_rom.sh`. The firmware is now made for the address `0x8000`, and the last line of the script begins with `Firmware for RAM:`.
3. In the Monitor, type `M` `L`, paste the content of `m2m-rom.out` into the terminal, press CTRL-E, and start it with `C` `R` and the address `8000`. Or copy the file to the SD card and use `F` `R`.

This firmware is not quite the real one. All strings are inside of it, the heap of the file browser is small, and it has neither [warning windows](menu.md#warning-windows) nor [remembered files](menu.md#files-that-the-core-remembers): every selection takes effect at once, and the paths in the settings file stay as they are. Put both lines back when you are done.

### Tests without a MEGA65

The QNICE emulator runs one part of the Shell on your computer, and a script checks what it prints. The tests are in `M2M/rom/tests/`, and [the README there](../../M2M/rom/tests/README.md) shows how to write one for your own routine. [Testing](testing.md#a-firmware-test-in-the-emulator) explains such a test with an example.

The same emulator can also run the *complete firmware*, from power-on on, with models of the devices of the template. The Python module `shell_emu.py` in the same folder builds it, presses keys and returns the screens as text. The suite `shell-session` starts your core in this way, and [Testing](testing.md#the-complete-firmware-in-the-emulator) shows how to write a session of your own. It answers in seconds. But the devices are models, so whatever goes wrong between the firmware and the real hardware stays invisible there.

The *full-system simulation* closes a large part of this gap. It runs the complete firmware with the menu of your core on the simulated VHDL of QNICE, together with the real `vdrives.vhd`. A script presses the keys, and a model takes the place of the SD card. A script with its check is a *scenario*. The scenarios are in `M2M/rom/tests/fullsystem/`, and [the README there](../../M2M/rom/tests/fullsystem/README.md) shows how to write one. Each run compares the register banks and both stacks with their limits, so an overflow that the emulator cannot show makes the test fail, if the scenario takes the path to it. The simulation is slow: `python3 run_tests.py sim-boot`, which only starts the Shell, takes a minute, and the longest scenario takes eight. Use it for your own callbacks together with the menu, and after a change of a long call chain, of the start or of the mount code. For everything else use the emulator. [Testing](testing.md#the-whole-shell-in-a-simulation) lists the scenarios of the template and says what each of them leaves out.

## Things that break easily

The rules for callbacks are in [The callbacks of the core](#the-callbacks-of-the-core), the rules for texts in [The string ROM](#the-string-rom), and the rules for variables in [Traps of the assembler](#traps-of-the-assembler) and [The layout of the RAM](#the-layout-of-the-ram). These come on top:

- After a call of `HANDLE_IO`, or of a routine that selects a device itself, select your device again. `SCR$CLR`, `FRAME_FULLSCR` and `CRTROM_CSR_R` are such routines. The ones that print a text put the old selection back. The window shows what was selected last, and the read from the wrong device gives a value without any error.
- R8 decides whether the machine lives. `PREP_START`, `OSM_SEL_PRE` and `OSM_SEL_POST` return 0 in R8 when all is well. `OSM_SEL_PRE` can also return `OSM_SEL_CANCEL`. Every other value is taken for a message.
- Use `OR` and `AND` for `M2M$CSR`. The register holds the reset, the pause, the menu overlay, the connection of keyboard and joysticks, and the choice of the SD card. A `MOVE` into it changes all of them.
- Do not edit the files that `make_rom.sh` writes. `osm_const.asm`, `globals.asm`, `shell_fhandles.asm`, `shell_fh_ptrs.asm`, `shell_switches.asm`, `m2m-strings.rom` and `video_filters.rom` are overwritten by the next build.
- `M2M/QNICE` is a submodule. A change in there is lost with the next clone unless its commit is pushed first: from the template to the branch `dev-V1.61` of QNICE-FPGA, from a core to a fork of its own, whose address then goes into `.gitmodules`. The template keeps its own versions of three files of the Monitor in `M2M/rom/monitor/` for this reason, and `M2M/vhdl/QNICE/` does the same for the VHDL.

## How to test a change

Everything here runs without a MEGA65. Most suites of the firmware take from less than a second to about ten seconds. `strrom`, `strrom-tool`, `strrom-sim`, `hdmi-filters` and `key-repeat` take 15 to 50 seconds each, and the ones of the gate that build the complete firmware, for example `demo-menu` and `shell-session`, 15 seconds to two minutes. `menu-bits` and `sim-boot` take about a minute each. Some suites of the group `long`, which `gate` leaves out, take much longer: `mount-wait` and `remember-full` about six minutes each, `sd-guard` about eleven, and a suite with `sim-` in front of its name about one to eight. Many tools stop a command after ten minutes, so start these in the background, as [Testing](testing.md#the-short-answer) shows.

Many of them need a simulator. The suites that run the complete firmware in the emulator need GHDL, which prints the contents of `config.vhd` and `globals.vhd` for them, and so do `strrom-sim`, `hdmi-filters` and `menu-bits`. The suites with `sim-` in front of their names need nvc. The runner skips a suite if its simulator is missing, so look at the number of skipped suites in the last line.

| You changed | Run | What it checks |
| --- | --- | --- |
| any `.asm` file | `( cd CORE/m2m-rom && ./make_rom.sh )`, then `python3 run_tests.py make-rom bank-depth firmware-carry shell-session` | it assembles and fits, the calls do not nest too deep, no carry is lost, and the complete firmware starts and opens your menu |
| a text, or where it is used | `python3 run_tests.py strrom` | every text has arrived in the string ROM, and every handle reaches a routine that understands it |
| `strrom.asm`, `M2M/tools/asm_strrom.sh` | `python3 run_tests.py strrom strrom-tool strrom-sim` | also what the script makes of good and of broken texts, and whether the real CPU prints texts from every window of the string ROM (`strrom-sim`) |
| a variable, a heap, a stack, the number of menu lines | `make_rom.sh` as above, then `python3 run_tests.py stack-room` | the layout of the RAM, also for a firmware that runs in RAM, and the room in both stacks for names of 255 characters |
| the menu in `config.vhd`, the number of drives, `MENU_HEAP_SIZE` | `python3 run_tests.py menu-rules demo-menu` | the parts of the menu fit together, the menu fits into its heap, and `HEAP_SIZE` got smaller by what the menu took. `demo-menu` selects each line of the demo core: write its walk again for your own menu |
| `START_SHELL`, `MAIN_LOOP`, `gencfg.asm` | `python3 run_tests.py system-start menu-start main-loop sim-boot` | the reset, keyboard and joysticks at the start, the checks of the menu, the order of the main loop. `sim-boot` starts the complete Shell with the `config.vhd` of your core |
| `HANDLE_IO`, `HANDLE_CORE_IO` | `python3 run_tests.py handle-io menu-close load-wait`, then `sd-guard` | the SD card, the call of the core, the requests of several drives, also while the menu closes. `sd-guard`, in the group `long`, has a core that writes a file of its own in every wrong and right way |
| `tools.asm`: `M2M$RESET_CORE`, `WAIT_PULSE`, `M2M$CHK_EXT` | `python3 run_tests.py reset-core menu-action chk-ext` | the length of the reset and of the pulse of an action, unsaved data, and the end of a file name |
| `coreinfo.asm` | `python3 run_tests.py core-info`, from the group `long`, which `gate` leaves out | the report about the picture warns only when two measurements differ |
| `PREP_LOAD_IMAGE`, `UNLOAD_CRTROM`, mounting, loading, unloading | `python3 run_tests.py load-image mounting load-wait next-disk crt-unload`, then `mount-wait sim-rom` | the file, the image type, all errors on the way, the wait for the drives before a load, the next disk of a folder, Space on a loaded ROM. The callbacks are stand-ins: your own ones need a test of their own. `sim-rom` runs the complete firmware with the `UNLOAD_CRTROM` of the core: it loads a file, looks at its name in the menu, and unloads it with Space |
| `shortcut_keys.asm` | `python3 run_tests.py shortcut-actions demo-menu` | what the keys do in the demo core. Change these tests together with your keys |
| `shortcuts.asm` | `python3 run_tests.py shortcuts` | the invisible menu, messages, saving a while later |
| `whs.asm` | `python3 run_tests.py shortcuts help-titles` | a help line of the menu shows its page, and the line is off again behind it; the pages of a topic, and the color of their titles. The text of your own pages has no test |
| the file browser | `python3 run_tests.py llist dirbrowse browser-scroll next-disk` | reading and sorting, the screen after every key, and where the cursor is after a mount |
| `screen.asm` | `python3 run_tests.py printstr browser-scroll help-menu help-titles strrom-sim` | line breaks, backslashes and the end of a text, the list of the file browser and the window of the menu after every key, the lines of a help page, and texts on the simulated CPU |
| `keyboard.asm` | `python3 run_tests.py key-repeat` | when a held cursor key repeats, measured with the clock |
| `OSM_SEL_PRE`, `OSM_SEL_POST`, `warnings.asm`, `warning_windows.asm` | `python3 run_tests.py select-cancel select-post warnings load-wait demo-menu` | refused selections, what the two callbacks get in R8 to R10, the warning windows, also the one that waits for the drives before a load, and whether your texts and your screen fit |
| `remember.asm`, `remembered_files.asm` | `python3 run_tests.py remember remember-full settings-file`, then `sim-remembered` | the files that the core brings back at its next start |
| `filters.asm`, `M2M$LOAD_POLYPHASE`, a filter table | `python3 run_tests.py hdmi-filters video-filters polyphase` | the mode and the tables that arrive at the scaler. `hdmi-filters` runs in a simulation, because the emulator does not have the block RAM with the tables |
| an error message | `python3 run_tests.py fatal` | complete messages, no line twice |
| the menu engine, `options.asm`, the settings file | see [the on-screen menu](menu.md#how-to-test-a-change) | |
| `vdrives.asm`, `crts-and-roms.asm`, `sdguard.asm`, `HANDLE_DRV_RD`, `HANDLE_DRV_WR`, `FLUSH_CACHE`, `SAVE_OLD_DISK` | see [Drives and loading](drives.md#how-to-test-a-change) | |
| a callback in `m2m-rom.asm`, or something that touches several parts of the Shell | `python3 run_tests.py shell-session demo-menu sim-boot`, then [the scenarios](testing.md#the-whole-shell-in-a-simulation) of these parts, for example `sim-menu` or `sim-drive` | how the parts work together, and the real depth of banks and stacks. A callback of your own needs a scenario of your own, or [a session in the emulator](testing.md#the-complete-firmware-in-the-emulator) |
| anything, before you hand work over | `python3 run_tests.py gate` | all suites that every change should pass |

`python3 run_tests.py --list` shows every suite with its folder. If your callback does more than compare a few numbers, write a test for it: a small program that calls it with the values that the Shell would give, and a script that checks R8 and R9.

What none of these tests shows: how the firmware works with a real SD card, how it looks on the screen, and whether it is fast enough for the drives of your machine. For that you need the MEGA65 and the serial log.

## Where to read next

- [The on-screen menu](menu.md): the menu as data, and what the menu engine can do.
- [Drives and loading](drives.md): what happens between a file and your machine.
- [Clocks and resets](clocks-and-resets.md): what the reset bit of the firmware reaches.
- [Memory](memory.md): block RAM and HyperRAM as devices of QNICE.
- [Building](building.md), [Testing](testing.md) and [Debugging](debugging.md).
- The files to open first are `CORE/m2m-rom/m2m-rom.asm` with the contract of each callback, the first 200 lines of `M2M/rom/shell.asm`, `M2M/rom/tools.asm` and `M2M/rom/sysdef.asm`.
