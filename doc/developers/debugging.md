# Debugging: the black screen and other first-day problems

The first bitstream of a new core usually shows a black screen. This chapter is for the agent that has to find out why, together with a user who sits in front of the MEGA65. It shows what can be known before the machine is switched on, which questions divide the design into a part that works and a part that does not, what the firmware tells over the serial line, what the log of Vivado has to say, and which file to open for each symptom.

The agent sees neither the screen nor the window of Vivado. Its user sees both, but may not know the code. So every step of this chapter says what to ask the user for, and what each answer means. Ask for things that he can see, hear or copy, and never for a judgment like "is the reset all right?".

## What can be known before the machine is switched on

A *bitstream* is the file that configures the FPGA, the chip in the MEGA65 in which the core lives. Building one often takes an hour, and a bad one can cost an evening in front of the machine. Check these five points first. None of them needs a MEGA65.

1. **The tests pass.** `python3 run_tests.py gate` runs all quick tests. This takes about three quarters of an hour, so start it in the background as [Testing](testing.md#the-short-answer) shows. It has to end with `0 failed`, and the number in front of `skipped` tells you what was not looked at.
2. **The firmware was built and fits.** The template contains a second small computer, QNICE, which runs the menu. Its program, the *firmware*, is a part of the bitstream. `grep "Shell ROM" CORE/build_all.out` prints a line like `Shell ROM: 22873/28672 words.` In a build with `build_all.sh`, no line means that no firmware was built.
3. **The `RESULT` line of the board says `OK`.** The build script ends with one such line per board. Vivado also leaves a bitstream behind after `TIMING-FAILED` and `SIGNOFF-FAILED`. Such a file can show a first picture, and it is worth a look on the first day. But every fault that you see with it may come from the timing: it works on one day and not on the next. Do not search for the reason of a fault with such a build. [Building](building.md) explains every form of the line.
4. **The log of Vivado has no surprise.** Vivado only warns when a Verilog source names a ROM file that is not there, or when a signal has no source. Both give a perfect bitstream with a dead machine in it. The section [What Vivado has written](#what-vivado-has-written) has the search commands.
5. **The bitstream belongs to the board.** The MEGA65 exists in the revisions R3, R3A, R4, R5, R6 and R6A, and most of them differ in their pins or in some of their chips. `mega65_r3.bit` is for R3 and R3A, `mega65_r4.bit` for R4, `mega65_r5.bit` for R5, and `mega65_r6.bit` for R6 and R6A.

One more thing saves days: **run the untouched template once on the machine of your user, before the first line of your core is written.** It contains a small demo game with picture, sound and menu. When it has worked with this board, this cable and this monitor, all of them are out of suspicion later.

## Questions that need no tools

Send your user this list as it is, and ask him to answer every point, also if the answer is "nothing". The rest of the chapter works with these answers.

```
1. Which board revision do you have, and what is the name of the file that you started?
2. Which color does the power LED have ten seconds after the start?
   And while you hold the reset button for three seconds?
3. What does the monitor on HDMI show? "No signal" (or it goes to sleep), a black
   picture, or something else? If you have a VGA monitor: the same question for it.
4. Press Space, wait a second, then press Help. Does a menu open?
   On HDMI, on VGA, or on both?
5. Do you hear anything?
6. Is there any text on the screen? Please send a photo.
7. What changes after a short press of the reset button, and after a press of three seconds?
8. Does the untouched template work on the same machine with the same cable and monitor?
```

**Why Space comes first.** The template and some cores begin with a *welcome screen*, a page of text that waits for Space or Run/Stop (`WELCOME_ACTIVE` in `CORE/vhdl/config.vhd`). As long as it waits, the menu key does nothing, and the machine is in reset. If the video chip of the machine stands still in the reset, there is no signal on VGA, and the welcome screen is visible on HDMI only. So a user who has only a VGA monitor, or whose monitor needs some seconds to wake up, may never see it, and then "Help does nothing" is no sign of a fault. A core for such a machine sets `RESET_KEEP` in the same file to `false` or has no welcome screen. If your core has chosen another menu key than Help, write that one into question 4.

**What a healthy start looks like.** The power LED is green almost at once. While the reset button is held, it turns blue after 1.5 seconds. The machine itself stays in reset until the firmware has read the saved settings and loaded the ROMs. With `SAVE_SETTINGS` in `CORE/vhdl/config.vhd` at `true`, as in the template, or with a ROM that is loaded at the start, this takes more than two seconds, because the firmware first gives the SD card time to wake up. With a welcome screen it stays in reset until your user has left this screen with Space. Then the firmware calls `PREP_START`, a function that the core can fill in `CORE/m2m-rom/m2m-rom.asm`, and starts the machine. So before Space, a dead VGA output and a silent machine are normal. This is the default, `RESET_KEEP` in `CORE/vhdl/config.vhd` is `true`. With `false` the core starts as soon as the settings and the ROMs are loaded, and the machine runs behind the welcome screen. [Clocks and resets](clocks-and-resets.md#from-power-on-to-the-first-picture) lists every step of the start. The demo game is an exception: only its game is held in reset, and its checkerboard is visible from the beginning.

## Why two outputs and one key tell so much

The answers are worth something because the parts of the design run on different clocks and fail separately. This is the way of the picture, and the clock on which each part runs:

```
clock of the core        your machine (main.vhd)
                           |
                           |  colors, sync, blanking, clock enables
                           |
                           +---> analog_pipeline.vhd, adds the menu ----------> VGA
                           |
                           +---> scaler (ascal.vhd), input side
                                   |
clock of the memory              frame buffer: the last picture of the core
                                   |
clock of HDMI                    scaler, output side, adds the menu ----------> HDMI

clock of the core        keyboard, power LED, drive LED (m2m_keyb.vhd)

clock of QNICE           the firmware: menu, SD card, serial console
```

Some words of this picture need an explanation. *Sync* is the pair of signals that tells a monitor where a line and where a picture begins. *Blanking* is a second pair, which is 1 while no visible pixel is sent. A *clock enable* is a signal that is 1 for one period of a fast clock and marks the periods that count, here one per pixel. The *scaler* stores each picture of the core in a memory, the *frame buffer*, and reads it again in the size and at the speed that an HDMI monitor accepts. [Video](video.md) explains the whole path.

Five facts follow from it, and the decision tree below rests on them:

- **HDMI has a signal without your machine.** The output side of the scaler makes its own sync from its own clock. If the core delivers nothing at all, an HDMI monitor still gets a correct signal with an empty picture, black or in one plain color, and the welcome screen and the menu still appear on it. If your machine has sent pictures and then stops, HDMI goes on showing the last one. So a menu on HDMI proves that the clock of the core, QNICE, the keyboard and the HDMI output work. It says nothing about the picture of your core.
- **There is one exception: the clock of the core.** The scaler is held in reset by `video_rst_o` of the core. In the demo core this is the reset that `CORE/vhdl/clk.vhd` makes, and it ends when the clock of the core is stable. If the clock never becomes stable, the scaler never starts, and the HDMI monitor reports that it has no signal.
- **VGA carries the sync of your machine.** "No signal" on VGA means that the core sends no usable sync. With the *scandoubler*, the block that sends every line twice for a PC monitor, it can also mean that the horizontal blanking never changes, see [E](#e-hdmi-is-black-vga-shows-the-machine). The menu on VGA is placed with the help of the sync and the blanking of the core. So a menu that opens at the right place on VGA proves that both arrive.
- **The keyboard and the two LEDs run on the clock of the core.** Without this clock no key reaches the firmware, and no new color reaches the power LED.
- **The firmware runs on a clock of its own.** The serial console answers even if the core is completely dead.

## The serial console

The firmware writes a log from its first instruction on, and it does not need a picture for that. So the serial console is the first tool for a dark screen, and most branches of the decision tree below are decided by it.

### How to connect it

Your user needs a *JTAG adapter*, a small board (TE0790-03 from Trenz Electronic) that sits on a connector inside the MEGA65 and has a USB cable to the computer. The same cable loads bitstreams and carries the serial port. The settings are 115,200 baud, 8 data bits, no parity, 1 stop bit and no flow control. On macOS and Linux this command is enough, with the name of the port that has appeared after plugging in the cable:

```
screen /dev/<name of the port> 115200
```

The log is printed once. Ask your user to open the terminal first and to start the core afterwards. If the core is running already, he holds the reset button for three seconds: this restarts the firmware, and the log begins again. Then ask for **everything** that has appeared after the start, copied as text, and ask how long he has waited and which keys he has pressed.

Without an adapter you still have the answers to the questions above, and fatal errors also appear on the screen.

### What the firmware writes at the start

This is the log of the demo core with an SD card that has no settings file. A line of spaces comes before it:

```
MiSTer2MEGA65 Firmware and Shell, done by sy2002 & MJoergen in 2022 & 2023
https://github.com/sy2002/MiSTer2MEGA65

Press 'Run/Stop' + 'Cursor Up' and then while holding these press the menu key (normally 'Help') to enter the debug mode.

Core: M2M DEMO CORE V1.0
Configuration: Remember settings: ON  Config file not found: /m2m/m2m-demo-V1.0.cfg  Using factory defaults.
Configuration: Smart dependencies (OPTM_DEP): ON
```

The *Shell* is the main program of the firmware. The name after `Core:` is `CORENAME` in `CORE/vhdl/config.vhd`, and the version in it is the constant `CORE_VERSION`. The line is the quickest proof that the right bitstream is running, so change `CORE_VERSION` with every version that you hand out. A core that loads ROMs at the start lists them before the line `Configuration:`, and writes one line per file after it, for example `LOADING ROM #0000: OK`.

The place where the log ends tells where the firmware stands:

| The log | What it means |
| --- | --- |
| stays empty | no connection to the terminal, or QNICE does not run. Test the terminal with the untouched template. If that one writes its log, your bitstream contains no working firmware: see point 2 of the list at the beginning of this chapter |
| shows unreadable characters | the terminal has another speed than 115,200 baud |
| begins with `Simple QNICE-monitor` | `QNICE_FIRMWARE` in `CORE/vhdl/globals.vhd` selects the Monitor and not the Shell |
| ends with `Remember settings: ON` | normal for two seconds, because the SD card needs time. If nothing follows, the firmware waits for the card. Try without a card, then with another one |
| ends with `LOADING ROM #0000` | the file is being copied into a memory of your core. If this never ends, the memory keeps `qnice_dev_wait_o` at 1, and this signal stops QNICE completely, or the SD card no longer answers |
| shows `FATAL ERROR:` and a text, and ends with `QMON>` | the firmware has found a mistake and has stopped, see [Fatal errors](#fatal-errors) |
| ends with the lines above, and nothing more comes | the welcome screen waits for Space. If Space changes nothing, no key arrives: the clock of the core is missing, see [B](#b-the-clock-of-the-core-is-missing) |
| goes on with `Core's visible area in pixels:` | the firmware has reached its main loop. It reacts to keys from now on |

### The report about the picture

About 2.5 seconds after the machine has started, the firmware writes what it has measured at the video outputs of your core. With an active welcome screen this is about 2.5 seconds after Space. If the core first mounts a [remembered file](menu.md#files-that-the-core-remembers), the report can come later. It comes once per start. For the demo core with "Sync: Off" in the HDMI menu it looks like this:

```
Core's visible area in pixels:
  ASCAL: DX=720  DY=288
  M2M:   DX=720  DY=288
Core's video timing parameters:
  Horizontal pulse:       63
  Horizontal front porch: 12
  Horizontal back porch:  69
  Vertical pulse:         3
  Vertical front porch:   3
  Vertical back porch:    19
  Horizontal frequency:   15.625 kHz
  Frame rate:             49.9 Hz
  Pixel rate:             13.500 MHz
```

With flicker-free, which is on by default, the machine runs a little faster for a part of the time. Then the last three numbers are up to 0.24 percent higher, at most 15.662 kHz, 50.0 Hz and 13.532 MHz.

The size is measured twice: `ASCAL` is the scaler, and `M2M` is a counter of its own (`M2M/vhdl/av_pipeline/video_counters.vhd`). A *porch* is the dark pause before or after a sync pulse. The last two lines are calculated from the others. Write down what you expect for your machine before you ask for the report. For a PAL C64, for example, that is about 15.6 kHz and 50.1 Hz.

Each of the usual mistakes has its own pattern:

| What the report shows | What is wrong |
| --- | --- |
| `M2M: DX=0  DY=0`, all lengths 0, and a frequency that is printed as `0.  0 kHz` | neither sync nor blanking arrives, or `video_ce_o`, the clock enable that marks the pixels of your core, never becomes 1. The core is in reset, it has no clock (see [B](#b-the-clock-of-the-core-is-missing)), or it has no clock enable |
| `M2M: DX=0  DY=0` as well, but `Horizontal pulse` and `Horizontal frequency` are good | the horizontal blanking never changes. With the scandoubler, VGA has no signal then, see [E](#e-hdmi-is-black-vga-shows-the-machine) |
| a good `DX` and `DY=0` | the vertical blanking never changes |
| a good `DX` and `DY` in the line `M2M`, but the horizontal pulse is 0 and the frequency is `0.  0 kHz`, or the vertical pulse is 0 and the vertical front porch is above 3000 | this sync signal never changes. HDMI does not need the horizontal sync, so it can show the picture while VGA has no signal, see [H](#h-hdmi-shows-the-machine-vga-does-not). Without the vertical sync, HDMI has no picture either |
| a horizontal pulse a little below 4096, here 4033, and a pixel rate that is far too high or printed as `<n/a>` | the horizontal sync is inverted |
| a vertical pulse a little below 4096, here 4093, and a frame rate that is far too low, here 3.5 Hz | the vertical sync is inverted |
| `DX` and `DY` as small as the pauses, here 144 and 25, and front porches near 4096 | both blanking signals are inverted |
| `Pixel rate` is a multiple or a fraction of the right one, and `DX` with it | `video_ce_o` comes too often or too rarely |
| good numbers, except that `DX` or `DY` is a little too large or too small | the blanking begins or ends at the wrong pixel |
| `Warning: ASCAL and M2M measurements diverge.` | the two sizes differ. This is normal while a zoom option of the core cuts the picture for the scaler. It can also come when one of the sync or blanking signals is missing. The firmware prints no warning while the line `M2M` says `DX=0  DY=0`: the scaler says `DX=1  DY=1` then, and this is no size. If both sizes look right, the size changes from picture to picture |
| good numbers everywhere | the timing is right. The colors are black, or the picture gets lost behind the core |

The numbers near 4096 come from the counter. It has 12 bits and calculates the length of the pulse as its end minus its beginning. If the signal is upside down, the end comes first, the result is -63, and in 12 bits this is 4096 - 63 = 4033.

### The report about the memory

When the menu opens for the first time after a start, the firmware writes how much memory it has left, in words of 16 bits. The lines `Free menu heap space:` and `Free OPTM heap space:` shrink when the menu grows. If one of them is close to zero, enlarge `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm` before you add more lines. The heap of the file browser, `HEAP_SIZE`, lies in the same RAM. So lower both lines `HEAP_SIZE` below it by the same number of words, together with the calculation in their comments. Otherwise the [menu checker](menu.md#the-menu-checker) reports a mistake, and if everything together is larger than the RAM, `make_rom.sh` stops, says how many words are missing and prints a new line for the second `HEAP_SIZE`. [The firmware](firmware.md#the-menu-heap) explains these memories.

### Fatal errors

When the firmware finds a mistake that it cannot work around, it opens a large window, writes `FATAL ERROR:` with a text and often an error code, and ends with `Core stopped. Please reset the machine.` The same text goes to the serial console, and the prompt `QMON>` follows it: the console is now in [the Monitor](#the-monitor-looking-into-the-running-machine), without any key on the MEGA65, and you can look at the memories of the core at once. If the error comes before the firmware has ended the reset, for example while it loads the ROMs, your machine never starts. A short press of the reset button does not help, because it resets only the core. The firmware starts again after a press of 1.5 seconds or more.

A fatal error is good news on the first day: the firmware runs and HDMI works. These are the ones that a new core meets:

| The text | The reason and the cure |
| --- | --- |
| begins with `config.vhd:` | the menu in `CORE/vhdl/config.vhd` contradicts itself. `python3 M2M/tools/check_menu.py` finds most of these mistakes without a MEGA65. The text names the constant. In many cases the error code is the index of the wrong menu line, counted from 0 and written as a hexadecimal number. See [The on-screen menu](menu.md) |
| begins with `menu.asm: OPTM_CHK_WIN:` or `menu.asm: OPTM_SHOW:` | the menu window is larger than the screen, or the menu has more lines than its window. The text names `OPTM_DX` or `OPTM_DY` |
| begins with `globals.vhd:` | an entry in the lists `C_CRTROMS_MAN` or `C_CRTROMS_AUTO` in `CORE/vhdl/globals.vhd` is wrong. With the text `C_CRTROMS_MAN_NUM too large` or `C_CRTROMS_AUTO_NUM too large` the firmware has room for fewer ROMs than the hardware announces: the two were built from different versions of `globals.vhd`. This can happen with a [firmware in RAM](firmware.md#firmware-in-ram). Build both again. `Illegal type or device id or 4k window` means that a value of an entry is wrong. Mostly it is the first one, which has to be `C_CRTROMTYPE_DEVICE`, `C_CRTROMTYPE_PLAIN` or `C_CRTROMTYPE_HYPERRAM`. The error code is then the value that the firmware has found, for example 2 for `C_CRTROMTYPE_SDRAM`. The code `EEEE` means that the list ends too early: the number of ROMs is too large (`C_CRTROMS_MAN_NUM` or `C_CRTROMS_AUTO_NUM`), or the last entry of `C_CRTROMS_AUTO` has only three of its four values. In `C_CRTROMS_AUTO` look at the third value of each entry as well: it has to be `C_CRTROMTYPE_MANDATORY` or `C_CRTROMTYPE_OPTIONAL`. If it is something else, there is no error code, or it is the 4k window of the entry |
| a file name, then `File not found or file read error.` | a ROM without which the machine cannot start is not on the SD card. The error code `EE20` means that the file or its folder is missing |
| `This core needs to load one or more mandatory ROMs from SD card. But no SD card can be mounted.` | there is no card, or it is not formatted as FAT32 |
| `Heap corruption: Hint: MENU_HEAP_SIZE` or `OPTM_HEAP_SIZE` | the menu needs more memory than it has. The error code is the number of missing words. Enlarge `MENU_HEAP_SIZE` in `CORE/m2m-rom/m2m-rom.asm`, and lower both lines `HEAP_SIZE` below it by the same number of words, together with the calculation in their comments, see [The menu heap](firmware.md#the-menu-heap). This error comes when the menu is opened for the first time, and not at the start. `python3 M2M/tools/check_menu.py` finds it without a MEGA65 |
| `Stack overflow: Hint: B_STACK_SIZE` | the file browser has used more stack than it has. See [The firmware](firmware.md) |
| `Not enough buffers for virtual drives.` | `C_VD_BUFFER` in `CORE/vhdl/globals.vhd` has fewer entries than `C_VDNUM` says. See [Drives and loading](drives.md) |
| `Too many virtual drives: Hint: VDRIVES_MAX` | the firmware was built for fewer drives than `C_VDNUM` in the hardware, see the row `globals.vhd:` above |
| `File selected in the browser not found.`, or `SD Card:` and `Unkown error while loading disk image` | the SD card has failed, was exchanged or was taken out, or a sector of the file cannot be read, while the firmware opened or copied a file that the user has picked. The next table has the code. What the drives have not saved yet is lost, and a disk image that another drive was saving at this moment is half new and half old: check it, and see [Drives and loading](drives.md#an-error-while-a-file-is-loaded) |
| begins with `SD Card:`, or an error code beside `Cannot mount SD card!` | see the next table. The second text stands in the file browser and does not stop the firmware: Return tries again |
| any other text | search for a few words of its first line in `M2M/rom/`, mostly in `strings.asm` and `menu.asm`. Then search the same folder for the label in front of it: the code that uses this label shows what has gone wrong |

Error codes of the SD card have four hexadecimal digits:

| Code | Meaning |
| --- | --- |
| `EE10`, `EE12`, `EE15` | the card has no partition table, no FAT32 partition, or a FAT32 partition in a form that the firmware cannot read. Format the card as FAT32 with a master boot record (MBR) |
| other codes from `EE11` to `EE21` | errors of the file system, listed in `M2M/QNICE/monitor/sysdef.asm` under "FAT32 ERROR CODES". `EE21` can also mean that a read and a write of the SD card got into each other's way |
| `EE40` | the card of the file is gone: somebody has exchanged it or taken it out, or the other slot is active, for example because there is a card in the slot at the back now. See [Drives and loading](drives.md#when-the-sd-card-changes). If the error comes while a file is loaded, a disk image of another drive can be damaged, see the table above. If your core opens a file through `CONFIG_DEVH`, the device handle of the settings file, the error mostly stays until the next start, also with the right card in the slot. Open the file through `HANDLE_DEV` |
| `EE41` | a sector was not written, because the card could not be checked before. The Shell writes such a sector again by itself. Code of your core that writes a file gets this error (`SDG_ERR_LATE`) and has to do the same: see [Drives and loading](drives.md#recipes) |
| `EEFF` | the card did not answer in time |
| any other code | an error of the SD card controller. The last two digits are the error, `07` means that no card answers, and the names of the others begin with `SD$ERR` in the same file |

Errors that come and go with the same card are often the card itself. Copy its content, format it again, and then try another card before you search in your core. On R3 and R3A the HDMI cable can be the reason as well, see [A](#a-nothing-reacts).

### The Monitor: looking into the running machine

The *Monitor* is a small command line inside the firmware. With it you read and change every address that QNICE can reach, while your machine goes on running. Your user holds Run/Stop and Cursor Up on the MEGA65 and then presses the menu key, which is Help unless the core has chosen another one. The console answers:

```
Entering MiSTer2MEGA65 debug mode.
Press H for help and press C R 1C1F to return to where you left off
and press C R 1957 to restart the Shell.

QMON>
```

The two addresses are different in every build. The firmware looks for the three keys only while no window is open. If the welcome screen, the menu, a help page or the file browser is open, the keys close it first: Run/Stop leaves a page or the browser and goes up one level in the menu, and the menu key closes the menu. So your user presses the keys one after the other and then holds all three for about a second. (Tried in the emulator with the complete firmware, not on hardware.) A message that waits for Space has to be closed with Space before.

Two situations make the keys useless. Without the clock of the core no key arrives at all. And if the menu key of the core is a pair with Run/Stop (`osm_combo_o` in `CORE/vhdl/mega65.vhd` is `'1'`), nobody can press this combination.

The user types only letters and hexadecimal digits in the terminal, without Return and without spaces, and the Monitor writes the rest. `M` `D` shows memory from one address to another, `M` `C` changes one word, `C` `R` goes to an address, and `H` shows the full list. While the Monitor is active, the menu does not open, and nobody serves the virtual drives. Go back with `C` `R` and the first address before you judge anything else. Do not use the commands that begin with `F` while a disk image is mounted. They read the SD card through the same buffer of 512 bytes that the firmware needs to write an image back, and a piece of another file or of a folder can end up in the image. Without a mounted image they are safe, but restart the Shell with the second address afterwards, because it does not know that the content of the buffer has changed.

Memories and devices of the core are not visible all at once. QNICE sees one part of 4,096 words at the addresses `7000` to `7FFF`. The word at `FFF4` selects the device, and the word at `FFF5` the part of it. [The firmware](firmware.md) explains this window. Three recipes for the first day:

**Has the ROM arrived?** Select the device into which the ROM is loaded, and compare the first words with the file on your computer. In the Amiga core the Kickstart ROM is device `0100` (`C_DEV_AMIGA_KICK` in `AExp: CORE/vhdl/globals.vhd`). Your user types `MCFFF40100`, `MCFFF50000` and `MD70007010`. Each byte of the file takes one address, so the dump has to show the first 17 bytes that `xxd <file> | head -n 2` shows, with two zeros in front of each. If every word is `EEEE`, no device has this number, and if every word is 0, nothing was loaded. A right dump proves the whole way from the SD card into the memory, and the fault is on the side of the machine.

**What does the machine have in its memory?** This works for every memory that `CORE/vhdl/mega65.vhd` lets QNICE read. In the C64 core, device `0100` is the RAM of the C64. `MD742C743C` shows the first line of its start screen:

```
742C: 002A 002A 002A 002A 0020 0003 000F 000D
7434: 000D 000F 0004 000F 0012 0005 0020 0036
743C: 0034
```

These are the screen codes of `**** COMMODORE 64`. With such a dump you know that the CPU, the ROMs and the RAM work, even if the screen is dark.

**What does the template measure now?** The report about the picture comes only once, but its numbers stay readable. Device `00FF` with the part `0030` holds them at the addresses `7000` to `700A`: width and height as the scaler sees them, width and height as the counter sees them, then the horizontal pulse, back porch and front porch, the vertical pulse, back porch and front porch, and the horizontal frequency in Hertz. The part `0011` has the pixel clock of HDMI in Hertz, with the lower half at `7003` and the upper half at `7004`: in 720p with 50 or 60 Hz (74.25 MHz) they are `F710` and `046C`, and in 720p with 59.94 Hz (74.1667 MHz) `B18B` and `046B`, give or take a few digits at the end. The two raw modes with 720p have 74.25 MHz as well, because the genlock changes the length of lines and not the clock.

## The black screen: a decision tree

Go through the tree from the top, with the answers of your user. Each leaf has a letter and a section below.

```
What does the user see?
|
+-- nothing reacts: no picture, no LED changes, the serial console is empty ........ A
|
+-- HDMI: "no signal"
|     +-- the power LED stays blue, or never turns green ........................... B
|     +-- the power LED is green ................................................... C
|
+-- HDMI: a signal, but the picture is black or has one plain color
|     +-- Space, then Help: the menu opens
|     |     +-- VGA shows no machine either, or there is no VGA monitor ............ D
|     |     +-- VGA shows the machine .............................................. E
|     +-- no menu, but a text with "FATAL ERROR" ................................... F
|     +-- no menu and no text ...................................................... G
|
+-- HDMI shows the machine, VGA does not ........................................... H
|
+-- a picture, but a wrong one ..................................................... I
|
+-- the machine starts, and then it hangs or does not react ........................ J
|
+-- all is well until somebody presses the reset button ............................ K
```

### A. Nothing reacts

The FPGA does not run your core. Your sources are the last place to look.

- **The wrong file.** Compare the name of the file with the board revision. A bitstream for R3 does nothing on an R6. If the core was written into the flash memory of the MEGA65, which has several places for cores, the *slots*, ask for the number of the slot and whether this slot was started. If it was loaded over JTAG, ask for the last line that the loading program has printed.
- **An old or a failed build.** A build that fails leaves the bitstream of the build before in its folder. Ask for the date of the file and for the `RESULT` line.
- **The HDMI cable on R3 and R3A.** These two boards have a hardware fault: a monitor that is already on feeds current through the HDMI cable into the MEGA65 while it is off. The machine then does not start, or it starts with SD card errors and crashes. Switch on the MEGA65 first and the monitor afterwards. If this changes anything, repeat all earlier tests in this order, because their results are worthless.

### B. The clock of the core is missing

The power LED is blue while the *hard reset* is active, the reset of power-on and of a press of 1.5 seconds or more. `CORE/vhdl/clk.vhd` holds this reset until the *MMCM*, the clock generator, reports with its output `LOCKED` that its clock is stable. If that never happens, everything that hangs on this clock is dead at once: the machine, the keyboard, the LEDs and the input side of the scaler. The scaler does not start, so HDMI has no signal. Only the serial console goes on. With a welcome screen its log ends before the report about the picture, because nobody can press Space. Without one the report comes and shows only zeros.

- Ask for the serial log. If it is empty, the reset button may be stuck: a button that is always pressed gives a blue LED as well, but it holds QNICE in reset, too.
- Check the three numbers of the MMCM in `clk.vhd`. The frequency before the last division has to be between 600 and 1440 MHz. [Clocks and resets](clocks-and-resets.md#the-clock-of-your-core) has the formula and a script that finds good numbers. `CLKIN1_PERIOD` is `10.0` for the 100 MHz of the board. If one MMCM feeds another, the second one gets the period of its own input.
- With more than one MMCM, look at the line that combines their `LOCKED` outputs. The template has two and waits for both. One that is not connected, or whose numbers are impossible, keeps the reset forever.
- Compare the clocks that the MMCMs make with `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd` and with `signoff_main_clk_period` in `CORE/signoff_gates.tcl`. `python3 run_tests.py build-tcl` does this in seconds and without Vivado. The [sign-off gates](timing-closure.md#the-sign-off-gates), checks that `build_all.sh` makes in the finished design, compare the period as well, and the `RESULT` line is `SIGNOFF-FAILED` if it differs. But if the `RESULT` line says `TIMING-FAILED` and has no `BUS-SKEW`, they have not run, and nothing was compared.

A related case: the LED is green and the picture is there, but keys react wrongly or not at all. The keyboard calculates its own speed from `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd`. Look whether the constant has the frequency that `i_clk_main` really makes.

### C. No signal, but the LED is green

The core runs, and the monitor does not accept what comes out of the HDMI connector.

- **The mode.** The demo core starts with 1280 x 720 at 50 Hz, and not every monitor takes 50 Hz. If there is a VGA monitor, open the menu there and select "60 Hz" in the submenu for HDMI. Without one, move `OPTM_G_STDSEL` in `CORE/vhdl/config.vhd` from the line "50 Hz" to the line "60 Hz" and build again. A settings file on the SD card wins over this default, so rename the file for the test.
- **Sound inside the HDMI signal.** Some old monitors stay dark when the signal contains sound. Set `qnice_dvi_o` in `CORE/vhdl/mega65.vhd` to `'1'` for a test: the signal is then plain DVI.
- **Cable and monitor.** Try the untouched template, another cable and a television. On R3 and R3A, switch on the MEGA65 first, see [A](#a-nothing-reacts).
- **The scaler is in reset.** This happens if your core drives `video_rst_o` with something else than the reset of `clk.vhd`. Connect it as the demo core does.

### D. The machine gives no picture

This is the most frequent case. The menu proves that QNICE, the keyboard, the clock of the core and the HDMI output work. The fault is in `CORE/`. The [report about the picture](#the-report-about-the-picture) divides the case again. Without a serial console, a VGA monitor gives nearly the same answer: "no signal" stands for the first half, and a black picture with a menu for the second. This holds only if the monitor accepts the line frequency of the machine, see [H](#h-hdmi-shows-the-machine-vga-does-not).

**No sync arrives** (`DX=0`, all lengths 0). The video chip of your machine does not run.

- The reset of the machine. The template delivers two of them: `reset_hard_i`, the hard reset from leaf B, and `reset_soft_i`, the *soft reset*, which comes from a short press of the button and from the firmware. Both are 1 while the reset is active. Many MiSTer cores want a reset that is 0 while it is active. An inversion too many holds the machine in reset forever.
- A condition of your own in the reset, such as "no cartridge is loaded" or "the ROM is not loaded yet". Is it ever fulfilled?
- The clock enables. A counter that is held in reset by the same reset that it should end, or an enable that is connected to `'0'`, stops the video chip.
- `video_ce_o`. If it never becomes 1, the template takes no pixel and measures no sync, even if the machine runs perfectly.

**Sync arrives and the numbers are good.** The video chip runs and sends black.

- The colors. Does the core have its colors at the outputs that you have connected? Look in the log of Vivado for a signal without a driver.
- The CPU. A home computer that does not run its start routine shows a black or a plain screen. In most cases its ROM is empty: check the log of Vivado for the file, or the memory with the Monitor. If the machine makes its usual sounds without a picture, the CPU and its ROM work: look at the colors and the blanking, and not at the ROM.
- The moment of loading. The firmware loads the ROMs that are listed in `C_CRTROMS_AUTO` first and ends the soft reset afterwards. A CPU that listens only to `reset_hard_i` starts before its ROM is there. `PREP_START` may still load a ROM or change a setting, because the core stays in reset until the user has left the welcome screen and `PREP_START` has run. With `RESET_KEEP` at `false` the machine is already running then, and what `PREP_START` loads comes too late, unless the machine is reset again. A ROM that the user loads from the menu needs a reset of the machine afterwards in both cases. See [From power-on to the first picture](clocks-and-resets.md#from-power-on-to-the-first-picture).
- The blanking. If the report shows a small `DX` and `DY` and front porches near 4096, the two signals are inverted, and both outputs show the dark border and hide the picture.

Then cut the problem in halves: put the picture of the demo core into the place of yours, see [A source that is known to work](#a-source-that-is-known-to-work).

### E. HDMI is black, VGA shows the machine

VGA needs the sync, and HDMI needs the blanking. The scaler does not use the horizontal sync at all: every pixel at which both blanking signals are 0 belongs to the picture for it. Many MiSTer cores of old computers have sync signals only, so the blanking is often the part that a porter has invented. With the scandoubler, VGA needs the horizontal blanking too, because the scandoubler begins its lines at the end of it. If this signal never changes in such a core, VGA has no signal, and you come to leaf D and not to this one.

- The report shows `ASCAL: DX=1  DY=1`, or a size that does not fit: a blanking signal is missing. Some cores need a small generator for it, see [Recipes](recipes.md#a-blanking-generator-for-a-core-that-has-only-sync).
- The report is right in both lines: the picture gets lost behind the input of the scaler, in the memory. On R3 the frame buffer is in the HyperRAM, a memory chip next to the FPGA, and your core may use the same chip. Tie its request lines `hr_core_write_o` and `hr_core_read_o` in `mega65.vhd` to `'0'` for a test. If HDMI is back, your core blocks the memory: see [Memory](memory.md). On R4, R5 and R6 the frame buffer is in the SDRAM, a second memory chip on these boards, which nobody else uses in the template.

### F. A text on the screen

The firmware has stopped, and the text says why. Ask for a photo and use the table in [Fatal errors](#fatal-errors).

### G. No menu and no text

HDMI works, so the clock of the core runs. The firmware does not come as far as the menu, or it does not see the key.

- Where does the serial log end? The table in [What the firmware writes at the start](#what-the-firmware-writes-at-the-start) has the reason for each place.
- If the log goes on as far as the report about the picture, the firmware is waiting for the key. Which key opens the menu? `osm_key_a_o` in `CORE/vhdl/mega65.vhd` has its number, and 67 is Help. Is `CORE_CLK_SPEED` right? The keyboard needs it, see [B](#b-the-clock-of-the-core-is-missing).
- A device of your core that keeps `qnice_dev_wait_o` at 1 stops QNICE in the middle of an instruction. The log ends without any message then. In the process `core_specific_devices` of `mega65.vhd` the signal has to be `'0'` unless the device is selected and busy.

### H. HDMI shows the machine, VGA does not

- **The frequency.** Machines for a television send about 15,600 lines per second. Most VGA monitors want 31,000 and more. The scandoubler doubles the lines: `qnice_scandoubler_o` has to be `'1'`, and `qnice_retro15kHz_o` and `qnice_csync_o` `'0'`. In the template this is the VGA mode "Standard". If the user has chosen one of the two modes with 15 kHz before, the settings file brings it back at every start, and a PC monitor stays dark. Select "Standard" in the menu on HDMI.
- **The horizontal sync.** HDMI does not use it. If the report shows a horizontal pulse of 0, `video_hs_o` never changes.
- **The second clock enable.** The stage that draws the menu on VGA passes picture and sync on only when `video_ce_ovl_o` is 1. If it never is, VGA has no signal, while HDMI does not care.
- **The first clock enable.** The plain line doubler of the template measures the length of a pixel with `video_ce_o`, also in the vertical blanking. If your core stops the enable there or sends it irregularly, this length can be wrong, and with it the picture on VGA. Set `VGA_LINEDOUBLER` in `CORE/vhdl/globals.vhd` to `false` for a test, see [The scandoubler](video.md#the-scandoubler).
- **The sync pulses.** Some PC monitors do not accept the short or long pulses of an old machine, although the line frequency is right. `VGA_STD_SYNC` in the same file gives them the width of a PC mode, see [the sync pulses](video.md#wrong-colors-on-a-pc-monitor-the-sync-pulses).
- **The rest of the monitor.** Some monitors refuse 50 Hz. The report about the picture has both frequencies, and the manual of the monitor has its limits.

### I. A wrong picture

A picture that is wrong on both outputs is wrong in the signals of the core. A picture that is wrong on one output is wrong on the way there. [Video](video.md#which-stage-made-the-picture-wrong) has a long table that leads from the look of a picture to its reason. These are the ones of the first day:

| What the user sees | Where to look |
| --- | --- |
| VGA rolls or is torn to the side, HDMI is steady | polarity and length of the sync. The report shows both |
| the picture on HDMI has a dark or a colored stripe at one side, or a side is cut off | the blanking begins or ends at the wrong pixel |
| the picture on HDMI is garbled, and the machine has more than 1,322 visible pixels per line | the scaler moves a line in at most 31 pieces of 128 bytes, with 3 bytes per pixel (`i_hburst` in `M2M/vhdl/av_pipeline/ascal.vhd`). Check first whether `video_ce_o` comes too often |
| the menu is too wide, too narrow, too small or in the wrong place, on VGA only | `video_ce_ovl_o`, and `VGA_DX` and `VGA_DY` in `CORE/vhdl/globals.vhd` |
| red and blue are exchanged, or everything is much too dark | the order of the colors, or a color with 4 bits that is connected to the lower half of the 8 bits. Repeat the 4 bits in both halves |
| a tear line wanders slowly through the picture on HDMI | the machine and the monitor have different frame rates. The menu does not say "Sync: Flicker-free", or the second clock in `clk.vhd` does not fit your machine, see [Video](video.md#a-frame-rate-that-does-not-fit) |

### J. The machine starts and hangs

The picture shows the start of the machine, and then nothing happens any more. Compare HDMI with VGA first: if VGA has lost its signal while HDMI shows a still picture, the video chip has stopped as well, and the reset or the clock enables are the first suspects. Ask whether it always stops at the same place, whether it does so after every start, and whether a second build of the same sources behaves in the same way.

**Always at the same place:** the logic is wrong.

- A ROM is only partly there, or its bytes are in the wrong order. Compare the beginning and the end of the memory with the file, see [The Monitor](#the-monitor-looking-into-the-running-machine).
- A memory answers one clock earlier or later than the machine expects. This happens when a RAM of the MiSTer core was replaced by another one, and no message tells you about it. [From Quartus to Vivado](quartus-to-vivado.md#memory) has the list of what to compare.
- A signal has no driver, because Vivado reads a source differently than the tool of the MiSTer. The log has a warning for it.
- The machine waits for something that nobody delivers: an interrupt, a disk drive, a key that is always pressed. Many machines have a test ROM that checks one part after the other. If it is loaded in the place of the system ROM, it finds the part that fails without a new bitstream.

**At different places, or only in some builds:** the timing is wrong, or a signal crosses between two clocks without protection. Check the `RESULT` line first. Then read [From one clock to another](clocks-and-resets.md#from-one-clock-to-another), and look for signals in your files that change their prefix without a crossing block.

### K. Dead after a reset

The core works after switching it on, and the picture or the menu is gone after a press of the reset button, perhaps only after every tenth press. Two parts talk to each other, and only one of them was reset. The table in [What is reset together, and why](clocks-and-resets.md#what-is-reset-together-and-why) names the five places where this can happen, with the symptom of each. Ask how many short and how many long presses it took, whether VGA is still fine, and whether the menu opens. A long press also restarts the firmware, so the welcome screen can come again, and the machine then waits in its reset for Space.

If a short press does nothing at all, look at `main_prevent_reset_o` in `mega65.vhd` before you search for a fault. The core uses it to block the button while a disk image has data that is not saved yet. After a fatal error the firmware saves nothing any more, so this state can last until the user holds the button for 1.5 seconds. A long press always works.

## What Vivado has written

Vivado writes thousands of lines per board, and a few of them explain a dead machine. For the leaves D and J, read them also if the build has ended with `OK`: the `RESULT` line is about the timing and the constraints, and not about an empty ROM or a signal without a source.

### Which file has the answer

`CORE/build_all.sh` puts the complete log of a board into one file, and the reports are in the folders of the project. The names are those of the board R6:

| File, seen from `CORE/` | What it answers |
| --- | --- |
| `build_all.out` | the summary with the `RESULT` lines, if the build was started as [Building](building.md) shows |
| `build_R6.log` | everything that Vivado has printed for this board |
| `CORE-R6.runs/synth_1/runme.log` | the *synthesis* alone, the step that turns the sources into logic. After a build in the window of Vivado this is the file to ask for |
| `CORE-R6.runs/impl_1/mega65_r6_utilization_placed.rpt` | how full the FPGA is |
| `CORE-R6.runs/impl_1/mega65_r6_timing_summary_postroute_physopted.rpt` | every path that is too slow, and the real frequency of every clock |

### The lines to ask for

Your user runs these commands in the folder `CORE` and sends you what they print. They only read:

```
grep "Shell ROM" build_all.out
sed -n '/^=== Summary/,$p' build_all.out
grep "CRITICAL WARNING" build_R6.log | sort | uniq -c | head -n 30
grep "does not have driver" build_R6.log | sort -u | head -n 60
grep "readmem" build_R6.log
grep "Synth 8-5835" build_R6.log
grep -E "Slice LUTs|Block RAM Tile" CORE-R6.runs/impl_1/mega65_r6_utilization_placed.rpt
```

| Finding | What it means for a dead machine |
| --- | --- |
| a ROM that a Verilog source loads with `$readmemh` or `$readmemb` has no line with `is read successfully` | the ROM is empty. Vivado looks for the file from the folder of the run, `CORE-R6.runs/synth_1`, and only warns when it is not there. The CPU then runs through a memory of zeros. This is the first suspect in leaf D |
| `Net ... does not have driver` | the signal reads as 0 forever. An address line, a reset or an enable among them explains nearly everything. Look at each one that belongs to your machine. A signal that only a part needs which you have left out on purpose is harmless |
| `CRITICAL WARNING` | there should be none that you cannot explain. A constraint that does not find its object is one of them: it does nothing, and the core fails now and then |
| `Resources of type BRAM have been overutilized` (`Synth 8-5835`) | the design wants more *block RAM*, the 365 memory blocks of the FPGA, than there is, and Vivado builds the rest from logic. The machine still works, but a build can miss its timing because of it |
| `Block RAM Tile` far away from the sum that you calculated | far above: a memory was built twice as wide or twice as often as you thought. Far below: a memory has disappeared, because nobody reads it or because nothing writes it. That is often a sign of a missing connection |

**A ROM that VHDL reads has no such line**, also when all is well. An example is every `dualport_2clk_ram` with a `ROM_FILE`. Look at its first words with the Monitor, if QNICE can read this memory, and check the path as [Did Vivado read the file?](quartus-to-vivado.md#did-vivado-read-the-file) shows.

[From Quartus to Vivado](quartus-to-vivado.md) lists more messages, each with its cure. It also says why a message can be missing in a long log: Vivado prints each message number only about 100 times.

**Has the timing passed?** The `RESULT` line answers this. For a build in the window of Vivado, look at *WNS* and *WHS* of the run `impl_1`: the time that the slowest and the fastest path have left. Neither may be negative. If one is, ask for the first failing path:

```
grep -n -m 3 -A 40 "Slack (VIOLATED)" CORE-R6.runs/impl_1/mega65_r6_timing_summary_postroute_physopted.rpt
```

[Porting](porting.md#phase-9-timing) has a table that leads from the failing path to the cure, and [Timing closure](timing-closure.md) explains the one path that can fail although the design is right. In the same report, the section "Clock Summary" lists each clock with its period. If your clock is missing there or has a strange period, you have found the reason for leaf B or for a machine that runs at the wrong speed.

## On the hardware

Sometimes the questions are not enough, and you have to look at a signal inside the running FPGA. Each of these ways costs a new bitstream, so think about what each result would mean before you start the build, and let one build answer two or three questions.

### A source that is known to work

The demo core makes a picture and a tone that are known to be right. Use it to cut your core into halves:

- **The whole demo.** Build the template without a change, or keep its bitstream. It answers questions about the machine, the cable, the monitor and the SD card.
- **Its picture in your core.** Keep your machine as it is, and add an instance of `democore` to `CORE/vhdl/main.vhd`. A port usually takes the demo core out of the four Vivado projects and out of `CORE/vhdl/tests/static/files.txt`, so first put the five VHDL files of `M2M/vhdl/democore/` back into both. [Porting](porting.md#phase-7-the-four-vivado-projects) has a script for the projects. Then copy the instance `i_democore` from the `main.vhd` of the template, which connects the `vga_...` outputs to the `video_...` outputs, together with the lines for the two clock enables below it, and leave the outputs of your machine `open` for the test. The inputs for the keys and the joystick are 0 while something is pressed, so an input that has no source in your core gets `'1'`. The ROM of the ball is not needed: `ball_rom_on_i` gets `'0'`, `ball_rom_data_i` gets zeros, and `ball_rom_addr_o` stays `open`. If the demo picture appears, the clock and the whole way behind `main.vhd` are right, and the fault is in the video chip of your machine or in its connection. The demo picture is made for a clock of 54 MHz. With another clock its frequencies are wrong, so look at HDMI, which accepts nearly every input, and not at VGA.
- **Its tone in your core.** `audio_left_o` and `audio_right_o` of the same instance carry a quiet, steady tone, also before the game starts. If it is heard and your machine is silent, look at the connection of the sound chip. [Audio](audio.md#the-demo-core-as-a-known-good-source) says how the tone has to sound.
- **A constant color in your core.** Connect the sync and the blanking of your machine as before, and a fixed color in the place of its colors. A screen in this color proves that the timing is right and that the colors are the problem.

### The LEDs as a probe

The keyboard has two LEDs that `CORE/vhdl/mega65.vhd` controls: the power LED with `main_power_led_o` and `main_power_led_col_o`, and the drive LED with `main_drive_led_o` and `main_drive_led_col_o`. The color has 24 bits, eight each for red, green and blue. During the first days the drive LED is free, so let it answer a question. This one asks whether the clock runs and whether the soft reset has ended. It takes the place of the line that drives `main_drive_led_o`:

```vhdl
signal heartbeat : unsigned(25 downto 0) := (others => '0');
...
p_heartbeat : process (main_clk)
begin
   if rising_edge(main_clk) then
      heartbeat <= heartbeat + 1;
      if main_reset_core_i = '1' then
         heartbeat <= (others => '0');
      end if;
   end if;
end process p_heartbeat;

main_drive_led_o <= heartbeat(25);
```

With 54 MHz the LED blinks once in 1.2 seconds. If it blinks, the clock runs and the reset is over. If it stays dark, press Space first: the reset may only be waiting for the welcome screen. If it is still dark, the reset has not ended, or the clock stands still. (The process needs `use ieee.numeric_std.all;`, which `mega65.vhd` has.)

Three rules make such a probe useful. The signal has to belong to `main_clk`, because the LEDs are sent to the keyboard with this clock. The eye does not see anything shorter than a few hundredths of a second, so do not show a pulse, but a register that the pulse sets and that stays set. And ask for the color as well as for on and off: a different color for each step of a start sequence shows how far it comes.

### The logic analyzer inside the FPGA

If you need to see many signals at the same clock, for example the address bus of the CPU after the reset, Vivado can build a logic analyzer into the bitstream, the *ILA* ("integrated logic analyzer"). It stores the chosen signals in block RAM, and the Hardware Manager of Vivado shows them as waveforms over the JTAG cable. [Recipes](recipes.md#a-build-with-logic-analyzers) describes how the C64 core makes such a build with one word on the command line, and its traps.

The user of the ILA needs one more hint. The JTAG clock has to be slower than a third of the clock whose signals are recorded. Otherwise the window stays empty, which looks like a dead design. So do not let the Hardware Manager connect by itself: open the target by hand and set the JTAG frequency to 5 MHz. Before you build an ILA, ask whether the Monitor can answer the question. It sees every memory and every register that is a device of QNICE, and it needs no new bitstream.

## After the first picture: from the symptom to the file

The machine runs, and something else is wrong. This table names the files to open first and the chapter that explains the part.

| Symptom | Look at | Chapter |
| --- | --- | --- |
| A menu line changes the wrong thing, or nothing | the constants `C_MENU_...` in `CORE/vhdl/mega65.vhd`. Each one is the number of a line in `OPTM_ITEMS` of `CORE/vhdl/config.vhd`, counted from 0, and moves when a line is inserted above it | [The on-screen menu](menu.md#one-line-one-index-one-bit-one-byte) |
| Settings are forgotten | the line `Configuration:` in the serial log. The settings file has to exist on the SD card, with exactly the size that follows from `config.vhd`. `M2M/tools/make_config.sh` calculates it | [The on-screen menu](menu.md#the-settings-file) |
| Keys do not reach the machine, or one is pressed all the time | is the menu open? Then no key arrives, unless `KEYBOARD_AT_OSD` in `config.vhd` is `true`. Otherwise look at `CORE/vhdl/keyboard.vhd`: is a pressed key a 0 or a 1 for your machine? | [Inputs](inputs.md) |
| The keyboard is dead after the menu was closed | read the word at `FFE0` in the Monitor, the control register `M2M$CSR`. Bit 3 connects the keyboard to the machine, bits 4 and 5 the joysticks. A routine of your own that writes the register with `MOVE` clears them | [The firmware](firmware.md) |
| Joystick port 2 does nothing on R5 and R6 | `cart_en_o` in `mega65.vhd` has to be `'1'`, also in a core without a cartridge port | [Inputs](inputs.md) |
| The core stops, or shows a window, at every start since it remembers a file | hold Run/Stop while the core starts, with a welcome screen until a moment after it has closed: the Shell then skips the remembered files and writes `Remembered files: Run/Stop held, no restore` to the serial log. Then switch the remembering of this file off in the menu. The drive is empty at this moment, so the core forgets the file | [The on-screen menu](menu.md#files-that-the-core-remembers) |
| The file browser shows an error, or no files | the error code, see [Fatal errors](#fatal-errors). For missing files: `FILTER_FILES` in `CORE/m2m-rom/m2m-rom.asm` | [Drives and loading](drives.md) |
| A disk image does not mount, or a save is lost | the lines after `Selected file:` in the serial log, `M2M/vhdl/vdrives.vhd` and its connection in your core | [Drives and loading](drives.md#when-a-mount-or-a-save-fails) |
| No sound, a rough sound, one side only | the volume, if your core has it in the menu (`volume_menu_i` of `i_audio_volume` in `mega65.vhd`), the format of the samples (`audio_left_o` and `audio_right_o` are signed, 16 bits), `qnice_audio_mute_o`, `qnice_dvi_o` | [Audio](audio.md#when-something-sounds-wrong) |
| A tear line on HDMI | flicker-free: the process `p_core_speed` in `mega65.vhd`, which follows `hr_high_i` and `hr_low_i`, the two clocks in `clk.vhd`, `M2M/vhdl/hdmi_flicker_free.vhd`. In a raw mode: does the mode fit the frame rate of the machine? | [Video](video.md#a-frame-rate-that-does-not-fit) |
| A zoom option cuts off the wrong part | `HDMI_ZOOM_WINDOWS` in `CORE/vhdl/globals.vhd`. The numbers of the template fit a C64 in PAL, so replace them by those of your machine | [Video](video.md#zoom-in-the-part-of-the-picture-that-is-shown) |
| The machine runs too fast or too slow, or its clock drifts | the clock enables, and `CORE_CLK_SPEED` in `CORE/vhdl/globals.vhd` | [Clocks and resets](clocks-and-resets.md#the-same-number-in-globalsvhd) |
| The core works on one board and not on another | the four files `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd` have to be changed together. On R3 the HDMI scaler shares the HyperRAM with your core | [Architecture](architecture.md), [Memory](memory.md) |
| A part of the MiSTer core is right in the simulation and dead on the machine | `does not have driver` in the log of Vivado | [From Quartus to Vivado](quartus-to-vivado.md) |
| The firmware works in the emulator and fails on the MEGA65 | the registers of QNICE exist in a limited number of copies, and the emulator has more of them. The stack is limited as well, and a small test does not fill it | [The firmware](firmware.md#memory-what-can-run-full) |
| The build misses its timing at `hr_d_io` by a little | nothing in your sources. `CORE/build_all.sh` builds such a board again with other settings | [Timing closure](timing-closure.md) |
| The build ends with `SIGNOFF-FAILED` | the `GATE` lines below the `RESULT` line. Each names a constraint that does not find its object, two numbers that differ, or a clock that is too fast for a part of the FPGA | [Timing closure](timing-closure.md#the-sign-off-gates) |

## Things that break easily

- Repair one thing per build. After two repairs you do not know which one has helped. Probes are different: several of them fit into one build.
- Never search for a fault with a bitstream whose `RESULT` line is not `OK`. Bad timing looks like every other fault.
- Look at the name after `Core:` in the serial log before you believe a result. An old bitstream in the flash memory is a common reason for "the change had no effect".
- Leave the Monitor before you judge the machine. While it is active, the menu and the drives do not answer, and this looks like a crash.
- Take probes out again: the instance of the demo core, the blinking LED, the marked signals of a logic analyzer. They cost room and timing, and somebody will take them for a part of the design.
- Write each result into the port record `PORT.md` of your core, also the ones that did not help. The next session does not know them.

## How to test a change

Many first-day problems can be found without a machine. These suites cover what this chapter is about. Run them from the root of the repository, for example with `python3 run_tests.py core-vhdl`:

| Suite | Which first-day problem it finds | Time |
| --- | --- | --- |
| `core-vhdl` | a VHDL file of the core that does not compile, a wrong width, a table `OPTM_GROUPS` that does not have `OPTM_SIZE` entries, an assertion that stops the build | a second |
| `menu-rules` | a menu whose parts do not fit together: a missing line, a constant `C_MENU_*` that points to the wrong line, if the text of its line stands in a comment behind it ([the menu checker](menu.md#the-menu-checker)), a window that is larger than the screen, or a menu that needs more memory than it has, which stops the core when the menu is opened for the first time | less than a second |
| `menu-wiring` | a line of the menu that does something else than its text says: a wrong `C_MENU_*` constant, a wrong HDMI or VGA mode, a wrong shape of the picture. It knows the lines in its tables | 10 seconds |
| `shell-session` | a Shell that stops at the start or when the menu is opened, for example because the menu has more lines than `OPTM_DY`. It starts the real firmware with your `config.vhd` in the emulator of QNICE, and the message of the Shell is in its output | 45 seconds |
| `sim-boot` | the same for the start alone, with the VHDL of QNICE in a simulation. It also sees whether the machine leaves its reset at the right moment | a minute |
| `project-vhdl`, `project-verilog` | a mistake in any other VHDL or Verilog file of the projects, ports that do not fit between the two languages, a Verilog signal that Vivado loses because it is [declared too late](quartus-to-vivado.md#a-name-used-in-an-instance-before-its-declaration) | seconds |
| `vivado-projects` | a source file that is missing in the project of one board | a second |
| `board-tops` | a port or a pin that is not connected on one board | 15 seconds |
| `build-tcl` | `clk.vhd` and `CORE_CLK_SPEED` with different frequencies, a second clock that does not belong to the first one, a wrong period for the sign-off gate, a constraint with a wrong name | seconds |
| `core-flicker-free` | a reset that does not end because a clock generator does not start, numbers that the MMCM does not allow, and two clocks that do not fit to HDMI | 45 seconds |
| `make-rom` | a firmware that does not assemble, that does not fit into its ROM or its RAM, or that has code in the RAM or a variable in the ROM | one to two minutes |

None of them knows your machine. They do not see an inverted reset, a blanking that is a pixel too long, or a ROM with the wrong content. For the part that you have written yourself, a small simulation is quicker than a second build: [Testing](testing.md) shows how to write one.

## Where to read next

- [Clocks and resets](clocks-and-resets.md): most dark screens end here. [Video](video.md): what the core has to deliver. [From Quartus to Vivado](quartus-to-vivado.md): MiSTer sources that Vivado builds in another way.
- [Porting](porting.md): the first run on the machine, and what a first picture proves. [The firmware](firmware.md): the Monitor, the callbacks, the limits of the memory.
- The files to open first: `CORE/vhdl/clk.vhd`, the connection of the machine in `CORE/vhdl/main.vhd`, and the outputs of `CORE/vhdl/mega65.vhd`.
