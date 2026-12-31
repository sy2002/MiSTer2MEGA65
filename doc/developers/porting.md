# Porting a MiSTer core: the walkthrough

This chapter is for you if the decisions of [Starting a new core](../starting-a-core.md) are taken and the work on the files begins. That guide says what to decide, in which order to reach the milestones, and what proves each one. This chapter explains how each piece of the work is done: what a MiSTer core consists of, what takes the place of each part of it on the MEGA65, and then the phases of a port one after the other, each with its files, its order, the check that ends it, and the mistakes that real ports made there, if there were any.

The examples come from three finished ports: the C64 core, the Amiga core (an Amiga 500) and the Game Boy core. Paths that begin with `C64MEGA65:`, `AExp:` or `gbc4mega65:` are in the repositories of these cores ([C64MEGA65](https://github.com/MJoergen/C64MEGA65), [AExp](https://github.com/sy2002/AExp), [gbc4mega65](https://github.com/sy2002/gbc4mega65)). Read them at the commits that [Recipes](recipes.md#how-to-use-a-recipe) names, because the default branch of the C64 core is older and does not have all of the examples. All other paths are in your copy of the template.

## The idea of a port

An FPGA is a chip whose logic is configured by a file, the *bitstream*. A *core* is a machine that is described in such a file: a C64, an Amiga, a Game Boy. MiSTer is a project with many such cores, all for one board, the DE10-Nano. This board has an FPGA of Intel, and next to it, in the same chip, an ARM processor on which Linux runs. The MEGA65 has an FPGA of Xilinx and no second processor.

A port therefore keeps the machine and replaces everything around it:

```
 MiSTer                                    MEGA65
+----------------------------------+      +---------------------------------------------+
| sys_top.v                        |      | M2M/vhdl/top_mega65-r6.vhd (R3 to R6)       |
|   hps_io.sv   menu, files, disks |      |   QNICE with the Shell   menu, files, disks |
|   scaler, scandoubler, sound     |      |   scaler, scandoubler, sound                |
+----------------------------------+      +---------------------------------------------+
| <core>.sv, the module emu        |      | CORE/vhdl/mega65.vhd, main.vhd              |
|   PLL                            |      |   clk.vhd                                   |
|   glue logic                     |      |   glue logic, written new                   |
+----------------------------------+      +---------------------------------------------+
| rtl/                             |      | rtl/ of the same core                       |
|   the machine                    |      |   the machine, almost unchanged             |
+----------------------------------+      +---------------------------------------------+
```

The upper box exists already: the template brings it. *QNICE* is a small 16-bit processor inside the FPGA that does the work of the ARM processor, and the *Shell* is its program. The *scaler* makes an HDMI picture out of the picture of the machine. The *scandoubler* shows each line twice for VGA, because a VGA monitor wants about twice as many lines per second as an old computer sends. The lower box is copied from the MiSTer core. **The middle box is the port.** It is a few files of *glue logic*, the code that connects the machine with everything around it, and most of what you write into them is an answer to one question, asked for each signal of the machine: what did MiSTer connect here, and what do I connect instead?

## What a MiSTer core is made of

### Three layers

Every repository of a MiSTer core has the same three parts:

- **`rtl/` is the machine**: the processor, the video chip, the sound chip, often the disk drives and the ROMs. RTL stands for *register transfer level*, the usual word for hardware that is written in Verilog, SystemVerilog or VHDL. This folder comes into your port, except for the clock generator, which is called PLL (`rtl/pll/`), and the controllers for the memory chips of the MiSTer.
- **`sys/` is MiSTer's own part**, the same in all cores: the connection to Linux (`hps_io.sv`), the picture (`video_mixer.sv`, `scandoubler.v`, `ascal.vhd`), the sound output (`audio_out.v`), and `sys_top.v`, which knows the pins of the board. Nothing from this folder goes into the port. The template has replacements for all of it, and some of them are the same files, already changed for *Vivado*, the tool that builds bitstreams for the FPGAs of Xilinx, in `M2M/vhdl/controllers/MiSTer/` and `M2M/vhdl/av_pipeline/`. You read `sys/` only to look up what a service does.
- **The file with the name of the core** (`c64.sv`, `Minimig.sv`, `Gameboy.sv`) contains the module `emu`. It connects the machine with `sys/`. It does not go into the port either, but it is the document that you need most, because it shows in code that is known to work what each input of the machine gets.

A few cores have more files next to `emu` that talk to Linux. The Amiga core has `hps_ext.v`, for the keyboard, the mouse and the hard disks. Such a file belongs to the second group: you replace what it does.

### The module `emu`

The port list of `emu` is the contract between a core and MiSTer. It is nearly the same in every core, so you learn it once. In newer cores the top file takes it over from `sys/emu_ports.vh` with an `include` line. This is a part of it, from `c64.sv`:

```verilog
	input         CLK_50M,
	inout  [45:0] HPS_BUS,
	output        CLK_VIDEO,
	output        CE_PIXEL,
	output [12:0] VIDEO_ARX,
	output  [7:0] VGA_R,
	output        VGA_HS,
	output        VGA_VS,
	output        VGA_DE,    // = ~(VBlank | HBlank)
	output [15:0] AUDIO_L,
	output        AUDIO_S,   // 1 - signed audio samples, 0 - unsigned
```

`HPS_BUS` leads to Linux, and nobody looks into it: it goes straight into the module `hps_io`. The clock of the pixels is a pair, a clock and an enable. Two groups of ports are for memory: `SDRAM_*`, the pins of a memory module that MiSTer users plug in, and `DDRAM_*`, a slower and larger memory that Linux shares with the core. The rest are LEDs, a serial port (`UART_*`) and a connector with seven free pins (`USER_IN`, `USER_OUT`).

The first lines after the port list are worth a look. A core that does not need a group ties it to a constant there, as the C64 core does with the large memory:

```verilog
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = 0;
```

A group that is tied off is work that you do not have. A group that is used needs an answer from you.

### `CONF_STR`: the list of requirements

MiSTer draws the menu of a core from a text in `emu`. This text says which settings the core has, which files it loads and which disks it mounts, so it is the best list of what your port needs. One thing is missing in it: the ROMs that MiSTer loads at the start without a menu line, see `ioctl_index` [below](#what-the-linux-side-does-for-the-core). This is a selection of lines from `c64.sv`:

```verilog
localparam CONF_STR = {
	"C64;UART9600:2400;",
	"H7S0,D64G64T64D81,Mount #8;",
	"F1,PRGCRTREUTAP;",
	"P1O2,Video Standard,PAL,NTSC;",
	"P1OD,Left SID,6581,8580;",
	"P2FC8,ROM,System ROM C64+C1541 ;",
	"oEF,Turbo mode,Off,C128,Smart;",
	"R0,Reset;",
	"J,Fire 1,Fire 2,Fire 3,Paddle Btn,Mod1,Mod2;",
	"V,v",`BUILD_DATE
};
```

The first letters of a line tell what it is:

| Begins with | Meaning | Example |
| --- | --- | --- |
| `S` | a disk that can be mounted: number of the drive, file types of three letters each, text | `S0,D64G64T64D81` is drive 0 with four types |
| `F` | a file that is loaded: number, file types, text. `FC` also remembers the file and loads it at the next start (here a menu line of its own [switches this on](menu.md#files-that-the-core-remembers)), `FS` also mounts a file in which the core saves. A line without a number gets its position among the lines that can be selected, counted from 1 | `F1,PRGCRTREUTAP` |
| `O` | a setting. The letter or digit behind it is the number of a bit in the vector `status`, two of them are the lowest and the highest bit of a field. Digits go from 0 to 9, then `A` is 10, up to `V`, which is 31. Newer cores write the numbers in brackets | `OD` is `status[13]`, `O45` is `status[5:4]`, `O[50:48]` is `status[50:48]` |
| `o` | the same for the upper half, so add 32, but not to a number in brackets | `oEF` is `status[47:46]` |
| `R`, `r` | a command: the bit is 1 for a moment | `R0` pulses `status[0]` |
| `P1`, `P2` in front of a line | the line is on this page of the menu | `P1O2` |
| `H`, `h`, `D`, `d` with a number in front of a line | the line is hidden or disabled, depending on a bit of `status_menumask` | `H7S0` |
| `J`, `jn`, `jp` | names of the joystick buttons, and where they are on a gamepad | |
| `C`, `SS`, `I` | cheat codes, the place of the save states in the memory, and short messages that the core shows. The template has no counterpart | `C,Cheats`, `SS3E000000:40000` |

The text gives the names of the choices, but not what they do. For that, follow the bit through `emu`. `P1O2` is `status[2]`, and further down the wire `ntsc` gets `status[2]` and goes into the video chip. Write down for each bit where it ends and what the machine gets when it is 0, because 0 is the setting with which the MiSTer core starts.

If `CONF_STR` is nearly empty, the settings of the machine are somewhere else. The Amiga core has little more than its joystick buttons there. Its menu is a part of MiSTer's Linux program, which sends the configuration to the core in commands. [Phase 6](#phase-6-replace-the-services-one-by-one) shows what to do then.

### What the Linux side does for the core

MiSTer calls the ARM processor HPS, for *hard processor system*. All its services reach the core through one module, `hps_io`, which `emu` instantiates once. In `c64.sv` its parameters are `.CONF_STR(CONF_STR), .VDNUM(2), .BLKSZ(1)`. Every port that is connected there is one service that your core uses, and one task for you:

| Ports | Service |
| --- | --- |
| `status` | the settings of the menu, 64 bits, in newer cores 128 |
| `ioctl_*` | loading a file: Linux sends it byte by byte with an address. `ioctl_index` says which file it is |
| `sd_*`, `img_*` | disks: the drive asks for a block by its number, and Linux delivers it from the image file. `VDNUM` is the number of drives, and a block has 128 bytes shifted left by `BLKSZ`, here 256 |
| `ps2_key`, `ps2_mouse` | keyboard and mouse as a PC would send them |
| `joystick_0` and so on, `paddle_0` and so on | joysticks and paddles |
| `RTC` | date and time |

`ioctl_index` holds two numbers. Its lower six bits are the number of the `F` line, and the two bits above them are the position of the file type in that line, counted from 0. A few files have no `F` line at all: when a core starts, MiSTer looks into its folder for `boot.rom` and sends it with index 0, or for `boot0.rom` to `boot3.rom`, which get the indexes `'h00`, `'h40`, `'h80` and `'hC0`. For many machines this is the system ROM, without which they do not start. Look in `emu` for `ioctl_index == 0`, or for a loader that does not ask for the index.

### A walk through a real top file

This is the way to read an `emu` module that you have never seen. The example is `c64.sv` of the C64 core, a file of about 1,600 lines, and the walk takes a quarter of an hour.

**1. Find the machine.** Look for the instance with the most ports that is not called `hps_io`, `pll` or `video_mixer`. An instance with `.*` hides its ports, because this short form connects every port to the signal with the same name. If `emu` uses it, open the file of each module that it instantiates, and take the one with the memory, the video and the sound. In `c64.sv` it is this one:

```verilog
fpga64_sid_iec fpga64
(
	.clk32(clk_sys),
	.reset_n(reset_n),
	.pause(freeze),
	.pause_out(c64_pause),
	.bios(status[15:14]),
```

Its other ports are memory (`ramAddr`, `ramDin`, `ramDout`), video (`hsync`, `vsync`, `r`, `g`, `b`), joysticks and sound, so this is the C64. This module goes into your `main.vhd`, and not `emu`. Some machines are split over several instances. In `Minimig.sv` the processor (`cpu_wrapper`), the clock enables (`amiga_clk`) and the chipset (`minimig`) stand side by side, and `main.vhd` of the Amiga core contains all three.

**2. Find the clocks.** The instance `pll` gives three: `clk48`, `clk64` and `clk_sys`. The frequencies are not here but in `rtl/pll/pll_0002.v`, for example `.output_clock_frequency2("31.527954 MHz")` for the third one.

The machine runs on `clk_sys`, 31.5 MHz. `clk64` is exactly twice that and serves the picture and the SDRAM, and `clk48` is for a sound expansion. The port needs only the first one. Right behind the PLL there is a second module, `pll_cfg`: MiSTer changes the frequency while the core runs when the user switches from PAL to NTSC. A port does not do that, see [Phase 3](#phase-3-the-clock).

**3. List the services.** Go through the instance of `hps_io`, as above, and look where each signal ends. The index of the files is decoded right below it, in seven lines like these. They show how many kinds of files there are and what each one is:

```verilog
wire load_prg   = ioctl_index == 'h01;
wire load_crt   = ioctl_index == 'h41 || ioctl_index == 5;
wire load_rom   = ioctl_index == 8;
```

`'h01` is the line `F1` with its first type, `PRG`, and `'h41` is the same line with its second type, `CRT`. 8 is the line `FC8`.

**4. Follow the picture.** The signals `hsync`, `vsync`, `r`, `g` and `b` leave the machine and go into an instance of `video_sync`, which shortens the sync pulses (they mark the beginning of a line and of a picture) and makes the blanking signals `hblank` and `vblank` (they are 1 while nothing visible is sent). Then everything goes into `video_mixer`, which belongs to `sys/`. The place between the two is where your port takes the picture: color, sync and blanking are complete, and nothing of MiSTer's picture processing has happened yet. The pixel clock is made next to it, in the lines with `ce_pix`.

**5. Follow the sound.** Search for `AUDIO_L` and go backwards. In `c64.sv` it is a sum of the two sound chips and the expansions, with a limit against overflow, and `AUDIO_S` is 1: the numbers are signed.

**6. Find the memory.** Search for `SDRAM_` and `DDRAM_` in this file, and for the RAMs and ROMs in `rtl/`. In `c64.sv` the main memory of the C64, the cartridges and the memory expansion share the SDRAM.

You are ready to write `main.vhd` when you can say for each input of the machine what drives it and why. The most expensive mistake of a port is to start before that: a wrong constant at one input gives a core that builds and stays black.

## The replacement map

This table has one row for each service of the MiSTer. Go through the instance of `hps_io` and the ports of `emu` in your core, and tick off every connected signal against it. The sections below explain the rows, and the linked chapters explain the side of the template.

| MiSTer | MEGA65 | What you write |
| --- | --- | --- |
| `CONF_STR`, `status` | the on-screen menu, one bit for each line | the menu in `CORE/vhdl/config.vhd`, the decoding of its bits in `CORE/vhdl/mega65.vhd` |
| `ioctl_*`, files of the `F` lines and `boot.rom` | the Shell copies the file into a memory of the core | a list in `CORE/vhdl/globals.vhd`, the memory in `mega65.vhd` |
| `sd_*`, `img_*`, disks of the `S` lines | `M2M/vhdl/vdrives.vhd` with the same signals | the instance next to the drive, a buffer for each disk, a menu line for each drive |
| `ps2_key` | the keys of the MEGA65, one after the other | `CORE/vhdl/keyboard.vhd` |
| `joystick_*`, `paddle_*`, `ps2_mouse` | the two joystick ports | wires in `CORE/vhdl/main.vhd` |
| `video_mixer`, `video_freak`, `ascal`, `scandoubler` | the video path of `M2M/`, for HDMI and VGA at the same time | color, sync, blanking and two clock enables in `main.vhd` |
| `AUDIO_L`, `AUDIO_R`, the filter in `sys_top.v` | HDMI and the audio jack, with the same filter | two signed samples in `main.vhd`, the numbers of the filter in `globals.vhd` |
| `AUDIO_MIX` | `M2M/vhdl/audio_volume.vhd`, a stereo mix with the same four steps, and a volume | the bits of the menu lines at the instance `i_audio_volume` in `mega65.vhd` |
| `pll`, `pll_cfg` | the clock generator of Xilinx, called MMCM | `CORE/vhdl/clk.vhd` |
| `sys_top.sdc`, `<core>.sdc` | `M2M/common.xdc` and `M2M/MEGA65-R3.xdc` to `MEGA65-R6.xdc` | `CORE/CORE.xdc` |
| `SDRAM_*`, `DDRAM_*` | block RAM, which is inside the FPGA, and HyperRAM, a chip of 8 MB next to it | instances in `mega65.vhd`, a map in `globals.vhd` |
| `RTC` | `main_rtc_i` in the same format | one wire, and for some machines a routine in the firmware, see [Date and time](#date-and-time) |
| `RESET`, the command `R0` | the reset button, and a bit of the firmware | the reset logic in `main.vhd` |
| `OSD_STATUS` (the menu is open) | `main_pause_core_i`, if `OPTM_PAUSE` in `config.vhd` is true | the input `pause_i` of `main.vhd` |
| `LED_USER` | the drive LED, with a color | `main_drive_led_o`, `main_drive_led_col_o` in `mega65.vhd` |

### Settings: from status bits to menu lines

A setting of MiSTer is a field of bits. `P2OEF,System ROM,Loadable C64,Standard C64,C64GS,Japanese` is `status[15:14]`, a number from 0 to 3. The template has no fields. **Each line of its menu is one bit**, and the position of the line in the list is the number of the bit. A setting with four choices is a group of four lines, of which exactly one is selected. So you turn the line back into the number that the machine expects. The C64 core does it like this in its `mega65.vhd`:

```vhdl
   -- Select C64's ROM: 0=Custom, 1=Standard, 2=GS, 3=Japan
   c64_rom <= "00" when main_osm_control_i(C_MENU_KERNAL_JIFFY)   else
              "10" when main_osm_control_i(C_MENU_KERNAL_GS)      else
              "11" when main_osm_control_i(C_MENU_KERNAL_JAPAN)   else
              "01";   -- Use standard ROM as default
```

The constants `C_MENU_*` are the numbers of the lines, counted from 0 and with all headlines and empty lines. The last branch is not only the default. When the user moves from one line of a group to another, there is [a moment](menu.md#the-moment-without-a-bit) in which no bit or two bits of the group are set, and the machine has to get a sensible value then as well.

The bits exist twice. Use `main_osm_control_i` for everything that goes into the machine, and `qnice_osm_control_i` for the outputs of `mega65.vhd` whose names begin with `qnice_`. Each belongs to the clock that its name says.

What `H` and `D` do in `CONF_STR`, hiding a line that makes no sense at the moment, is possible as well, and the settings are saved on the SD card. A command, the letter `R`, becomes [a line that starts an action](menu.md#lines-that-start-an-action): its bit is 1 for a moment, too, and is never saved. [The on-screen menu](menu.md) explains all this, and the format of the lists.

### Files: from `ioctl` to a memory that the Shell fills

MiSTer sends all files over one bus and tells the core with `ioctl_index` what kind of file it is. In the template each kind of file gets a memory of its own, which is called a *device* and has a number. The Shell reads the file from the SD card and writes it into the device, byte by byte. The machine reads the other side of the same memory.

There are two lists in `globals.vhd`. The files in `C_CRTROMS_AUTO` are loaded when the core starts, before the machine leaves its reset, as MiSTer does with `boot.rom`. This is the place for a system ROM that you must not distribute: the Amiga core loads `/amiga/kick.rom` this way, and stops with a message if the file is missing. The files in `C_CRTROMS_MAN` belong to menu lines, and the user picks them, like the cartridges of the Game Boy core.

One difference costs time if you do not expect it. In many cores `emu` reads the file while it arrives: `c64.sv` counts the bytes of a cartridge file and takes the numbers of the memory banks out of its header. This code is a part of `emu` and does not come along. You write it again, either for the firmware (the Game Boy core reads the header of a cartridge in `PREP_LOAD_IMAGE`) or in hardware behind the memory (the C64 core has `C64MEGA65: CORE/vhdl/crt_parser.vhd`). [Drives and loading](drives.md) has the details of both lists.

A program that belongs into the main memory of the machine, the normal case for a home computer, needs a small device of your own. It resets the machine, takes the bytes from QNICE, writes them into the RAM and starts the program. `emu` contains the model for it: in the core of the Jupiter Ace, `Jupiter.sv` unpacks an `.ace` file and writes it over the bus of the machine. The C64 core loads `.prg` files with such a device, `C64MEGA65: CORE/vhdl/prg_loader.vhd`.

### Disks: the drive of the MiSTer core stays as it is

`M2M/vhdl/vdrives.vhd` has the same signals as the disk part of `hps_io.sv`: `sd_lba`, `sd_rd`, `sd_wr`, `sd_ack`, `sd_buff_*`, `img_mounted` and the others. So a simulated disk drive, usually the most delicate part of a machine, comes over almost unchanged. You connect it to `vdrives.vhd` as `emu` connects it to `hps_io`.

Four things are not the same, and [Drives and loading](drives.md) explains them. The most important one: the `sd_*` signals run on the clock of QNICE, 50 MHz, and not on the clock of the machine. The others are the length of `sd_buff_wr`, the moment of the acknowledge when the drive writes, and the longer time until an answer. A drive that counts bytes needs a small change because of them.

A machine whose drive does not ask for blocks cannot use this way. The floppy controller of the Amiga wants the raw signal of a track, and the Amiga core has an engine of its own for it.

### The keyboard: from PS/2 codes to keys

MiSTer delivers the codes of a PC keyboard. The template delivers the keys of the MEGA65: `kb_key_num_i` counts through the 80 keys, about 900 times per second, and `kb_key_pressed_n_i` says for each number whether this key is down. There is no PS/2 signal, and you should not build one. Somewhere in the MiSTer core the PS/2 code is translated into what the original machine expects: a matrix of rows and columns, or a key code. Look for this translation, leave it out, and let your `keyboard.vhd` deliver its result.

The C64 core removed MiSTer's `fpga64_keyboard.vhd` and leads the two ports of the chip that reads the keyboard out of the machine instead. The Amiga core sends key codes into the input at which MiSTer's Linux program would send them. [Inputs](inputs.md) shows both files and that of the Game Boy.

### Joysticks, paddles, mice

A joystick is five wires that are low while a direction or the button is pressed. MiSTer's `joystick_0` is a vector in which 1 means pressed. So look at the instance of the machine and not at `hps_io`: `Minimig.sv` connects `._joy1(~JOY0)`, which means that the Amiga wants the lines low active, and the port needs no inversion.

There is no `ps2_mouse`. A mouse in a joystick port of the MEGA65 arrives on the joystick lines (Amiga) or on the paddle values (Commodore 1351). If your machine counts the changes of the joystick lines itself, as the Amiga does, `JOY_FILTER` in `globals.vhd` has to be `false`. If it knows only the 1351, let the template count: with `main_mouse_amiga_o` in `mega65.vhd` an Amiga mouse arrives on the paddle values as well, whatever `JOY_FILTER` says. Additional buttons, as in `J,Fire 1,Fire 2,Fire 3`, need a joystick that has them, or keys. [Inputs](inputs.md) explains the mice, and [Recipes](recipes.md) a second and a third button.

### The picture

On MiSTer, `emu` hands its picture to `video_mixer`, which doubles the lines, and `sys_top.v` scales it for HDMI. In the template both happen behind your core: you deliver the picture as the machine makes it, and the template makes an HDMI and a VGA picture out of it at the same time. So everything in `emu` from `video_mixer` on is left out, also `video_freak` with its cropping, and `VIDEO_ARX` and `VIDEO_ARY`. What the user can choose on MiSTer with these parts has its place in `globals.vhd` and `mega65.vhd`:

| MiSTer | Template |
| --- | --- |
| `scandoubler`, `forced_scandoubler` | `qnice_scandoubler_o` |
| `VIDEO_ARX`, `VIDEO_ARY` | `HDMI_VIEW` in `globals.vhd`, with `qnice_zoom_crop_o` |
| `CROP_SIZE` of `video_freak` | `HDMI_ZOOM_WINDOWS` in `globals.vhd` |
| the resolution in `MiSTer.ini` | `qnice_video_mode_o`, chosen in the menu. The table `C_VIDEO_MODES` in `M2M/vhdl/av_pipeline/video_modes_pkg.vhd` has all modes |
| the filters of the scaler | eight HDMI filters, chosen in the menu, see [The filters](video.md#the-filters) |
| Scandoubler Fx, `VGA_SL` (scanlines) | a filter for HDMI. On VGA a plain line doubler shows each line twice without an effect. `VGA_LINEDOUBLER` in `globals.vhd` at `false` selects MiSTer's Hq2x, whose smoothing filter is switched off until the core changes one more line, see [The scandoubler](video.md#the-scandoubler) |

Three differences touch your code. The template wants the two blanking signals separately and not `VGA_DE`. It wants the pixel rate as a clock enable, and a second enable for the menu on VGA; [Phase 4](#phase-4-wire-mainvhd) explains both. And it expects that the picture and the machine use the same clock, or that you bring the picture onto its own clock yourself, as the Game Boy core does. [Video](video.md) explains what happens to the picture afterwards.

### The sound

`audio_left_o` and `audio_right_o` are signed numbers with 16 bits, on the clock of the machine. If `AUDIO_S` in `emu` is 0, the core has unsigned samples and you convert them. The filter that MiSTer applies in `sys_top.v` exists in the template, and its numbers are in `globals.vhd` (`audio_flt_rate`, `audio_cx` and the lines after them). They are MiSTer's defaults. If the `sys_top.v` of your core has other ones, take those. `AUDIO_MIX` is no port of `main.vhd`: the stereo mix comes behind it, in `mega65.vhd`, together with a volume. [Audio](audio.md) explains the conversion, the filter and the mix.

### The clock

The PLL is a part of Intel's FPGA and cannot be taken over. Its counterpart in the FPGA of Xilinx is called MMCM, and `CORE/vhdl/clk.vhd` contains two: one for the clock of the machine, and one that is a little faster and keeps the machine in step with HDMI. You take the frequency from `rtl/pll/pll_0002.v` and calculate new numbers, because the MiSTer starts from 50 MHz and the MEGA65 from 100 MHz. [Phase 3](#phase-3-the-clock) and [Clocks and resets](clocks-and-resets.md) show how.

### The constraints

*Constraints* tell the tool that builds the FPGA how fast each clock is and which paths between two clocks need special treatment. MiSTer has them in `.sdc` files, Vivado reads `.xdc` files. Do not translate the files line by line, because the names in them are those of the MiSTer design. Read `<core>.sdc`, if there is one, for what it says about the machine. `Minimig.sdc` is a warning: its first lines allow the paths between the processor and the SDRAM controller to take two clocks, and the Amiga core has no SDRAM controller on the MEGA65. At its end, above the lines for the scandoubler and the scaler, stands the comment "these constraints aren't really correct, but help fitting". The Amiga core took over nothing from it. Your `CORE/CORE.xdc` begins with two lines, which belong to the clock, and gets a few more when the first timing report is there.

### Date and time

`main_rtc_i` has the 65 bits of MiSTer's `RTC` in the same format, already on the clock of the machine. One wire is enough for a machine whose clock runs on by itself after it was set, like the clock chip PCF8583 that the C64 core simulates. The clock of the Amiga core counts only the seconds and waits for the signal that a new time has come. The template gives this signal once, at the start, so this core also needs a routine in its firmware. [Recipes](recipes.md#the-real-time-clock) shows how to find out which kind yours is, and has the routine and the traps of the clock chip. The number of seconds since 1970, MiSTer's `TIMESTAMP`, does not exist.

### What has no replacement

Look for these before you promise a feature to anybody:

- The serial port to the outside. The serial port of the MEGA65 belongs to QNICE, which writes its messages there. A modem, MIDI or the MT-32 of MiSTer have no way out.
- Saving a file that does not exist. `ioctl_upload` lets a MiSTer core create a file. The Shell can overwrite bytes of a file that is on the SD card already. It cannot create one or change its length.
- A large memory. A core has 4 MB of the HyperRAM, and the SDRAM of the boards R4 to R6 belongs to the HDMI output. MiSTer cores that keep cartridges of 16 MB, a hard disk or save states in SDRAM or DDR3 need another plan. The Game Boy core has MiSTer's logic for save states in its sources and leaves it unconnected.
- A picture that the core paints into the memory of the scaler (`MISTER_FB`), and the rotation of the picture for arcade machines with an upright screen, which uses the same way.
- A picture size that the core calculates while it runs. A MiSTer core sees the size of the HDMI picture (`HDMI_WIDTH`, `HDMI_HEIGHT`) and can ask the scaler for an exact multiple of its own picture. In the template the sizes are constants in `globals.vhd`, and the menu chooses between them.
- Cheat codes, analog joysticks, gamma correction.

## The phases

| Phase | Main files | The check that ends it | Milestone of the guide |
| --- | --- | --- | --- |
| [1. Bring in the MiSTer core](#phase-1-bring-in-the-mister-core-and-choose-its-files) | the folder of the core below `CORE/` | the list of files is written down, with a reason for each part that is left out | 2, files and projects |
| [2. Make the sources clean](#phase-2-make-the-sources-clean-for-vivado) | the files of the machine | three free simulators, Icarus Verilog for Verilog and GHDL or nvc for VHDL, find nothing in your files that they do not find in the original ones | 3, the machine is connected |
| [3. The clock](#phase-3-the-clock) | `clk.vhd`, `globals.vhd`, `signoff_gates.tcl`, `CORE.xdc` | the suites `core-vhdl`, `build-tcl` and `core-flicker-free` | 3, the machine is connected |
| [4. Wire `main.vhd`](#phase-4-wire-mainvhd) | `main.vhd`, `keyboard.vhd`, for the picture also `globals.vhd` and `mega65.vhd` | `core-vhdl`, and a review against your table of the ports | 3, the machine is connected |
| [5. The memories](#phase-5-the-memories) | `mega65.vhd`, `globals.vhd` | `core-vhdl`, and the sum of the block RAM | 3, the machine is connected |
| [6. Replace the services](#phase-6-replace-the-services-one-by-one) | `mega65.vhd`, `globals.vhd`, `config.vhd`, `m2m-rom.asm` | the gate after each service | 3, later 7 to 11, from the keyboard to saving |
| [7. The four Vivado projects](#phase-7-the-four-vivado-projects) | `CORE-R3.xpr` to `CORE-R6.xpr` | the suites `vivado-projects`, `project-vhdl` and `project-verilog`. For milestone 2 it is enough that the errors of `vivado-projects` name only blocks of Quartus: these suites pass when phase 2 has replaced the last one | 2, files and projects |
| [8. The first build](#phase-8-the-first-build-and-what-its-log-tells) | | a `RESULT` line, and a log that you have read | 4, first build |
| [9. Timing](#phase-9-timing) | `CORE.xdc`, `signoff_gates.tcl` | `RESULT ... OK` | 6, timing |
| [10. The first run](#phase-10-the-first-run-on-the-machine) | | the agreed picture, seen by the porter | 5, first picture, then 7 to 11 |
| [11. Towards a release](#phase-11-towards-a-release) | texts, `release.toml` | four boards built and tested | 12, all four boards, and 13, release |

A *suite* is a test of the template, and the *gate* is the group of the quick ones: `python3 run_tests.py gate`. They need neither Vivado nor a MEGA65. [Testing](testing.md) describes them.

Phase 7 comes early in the guide, in the milestone of the files and the projects: add the files of the MiSTer core to the projects as soon as you have chosen them, and come back to this phase for each file that you add later.

You go through the phases more than once. The first time you do as little as possible in phase 6: the one ROM without which the machine does not start, and constants for all settings. This leads to the first picture. Then each further service is a small round of its own: phase 6 for this service, a build, a look at the timing, a test on the machine. Two services in one build cost more time than they save, because a fault can then come from either of them.

## Phase 1: bring in the MiSTer core and choose its files

**Make a fork and a branch.** If the MiSTer core comes in as a *submodule*, a repository inside of your repository, fork the MiSTer repository on GitHub, give the fork a name that cannot be mixed up with the original (`C64_MiSTerMEGA65`, `Minimig_MiSTerMEGA65`), and create a branch `develop` in it. All your changes go into `develop`. One other branch stays an untouched copy of the original, so that you can always see the difference and take over a later version. Then add the fork to your repository:

```
git submodule add -b develop https://github.com/<owner>/<Core>_MiSTerMEGA65.git CORE/<Core>_MiSTerMEGA65
git submodule update --init --recursive
```

Check the address in `.gitmodules` before somebody else clones your repository. It has to be your fork. In the Amiga core it was the original of MiSTer until the day on which the repository became public. On the computer of its author everything worked, because the commits were there already, but a fresh clone would not have found them.

After every change in the fork, push the fork first and your repository second. Your repository stores only the number of a commit of the fork, and if this commit is not on GitHub, a fresh clone fails.

**Choose the files.** The machine is usually much smaller than `rtl/`. Start at the module that you found in the walk, and follow the instances downward. Icarus Verilog, a free simulator, does the search for you: give it the top module of the machine, and it lists every module that it cannot find. This is the Game Boy with its first file only:

```
$ iverilog -g2012 -t null -s gb gb.v
...
*** These modules were missing:
        GBse referenced 1 times.
        boot_rom referenced 1 times.
        dualport_2clk_ram referenced 4 times.
        ...
        hdma referenced 1 times.
        link referenced 1 times.
        timer referenced 1 times.
        video referenced 1 times.
***
```

`-t null` means that it checks the files and builds nothing. Add the files of the modules `hdma`, `link`, `timer` and `video` to the command, and repeat it until only VHDL modules are left, which this program cannot read. `grep -rl "entity GBse" .` finds their files. `dualport_2clk_ram` is the block RAM of the template.

The three ports ended with these sizes: 33 files of the MiSTer core in the C64 core, 56 in the Amiga core, 20 in the Game Boy core. These parts stay out in every port:

- all of `sys/`, and the file with `emu`,
- `rtl/pll/` and everything that belongs to Quartus, the tool of Intel: `.qpf`, `.qsf`, `.qip`, `.sdc`,
- the controllers for the memory chips of the MiSTer, for example `sdram.v` and `ddram.sv`,
- the PS/2 keyboard of the machine, if you connect one level below it,
- every part of the machine that the first milestone does not need. In the C64 core these are the tape drive, the mouse and the OPL sound expansion, in the Amiga core the 68020 processor and a sound card.

**Leave out, do not delete.** A file that is not in the Vivado projects is not in your core, so there is no reason to remove it from the fork. Deleted files give a conflict with every later version of the MiSTer core.

**Mark every change.** When you change a file of the MiSTer core, keep the old line as a comment, and write above it who changed what and why. Its copyright lines stay as they are. The C64 core has a line like this in its machine: `Removed by sy2002 when switching from the PS/2 keyboard to a faithful CIA1-based implementation`. In a year the original will have changed, and this comment is what lets you do your change again in minutes. `doc/m2m/exceptions.md` collects the same knowledge as a list ("replace all `dpram` with `dualport_2clk_ram` in these files"), and [`doc/m2m/example-file-headers.md`](../m2m/example-file-headers.md) has headers for new and for changed files.

**What went wrong here.** The C64 core had two files with the name `video_sync.vhd`, one from its MiSTer core and an older one in `M2M/`, and for a while the wrong one was in the projects. They differ in a few numbers, and the picture was one pixel too wide on each side. If a file of your machine has the same name as one in `M2M/`, compare them, and put only one of them into the projects.

## Phase 2: make the sources clean for Vivado

MiSTer cores are written for Quartus. Vivado is another tool with other limits: it rejects some constructs, and it accepts others and builds something else than you expect. [From Quartus to Vivado](quartus-to-vivado.md) is the catalog of these places, with the message of Vivado and the replacement for each. This section is only about the way through your files.

1. **Search before you build.** Each problem that a `grep` finds costs seconds, and the same problem in Vivado costs a round of minutes or hours. Begin with the memories, because they are the most work:

```
cd CORE/<Core>_MiSTerMEGA65
grep -rnE 'altsyncram|altdpram|altera_mf|lpm_|dcfifo|scfifo|altpll|cyclonev' <your files>
grep -rnE 'ram_init_file|\.mif|ramstyle|readmem' <your files>
grep -rnE 'alias|: *work\.' <your VHDL files>
```

2. **Write the list of the hits first, then change.** A memory that you find here can end in block RAM inside the machine, in a memory that the Shell fills, or in the HyperRAM (Phase 5). Decide that before you rewrite it.
3. **Read the files with the free tools.** Icarus Verilog reads Verilog and SystemVerilog, with the command of Phase 1 and the option `-Wimplicit`. Do not use version 12.0, which does not give the warning below ([Testing](testing.md#the-tools)). GHDL and nvc read VHDL. A message about a missing VHDL module is expected, everything else is worth a look. Run the tools on the original files as well, because what they say there is not your mistake. One warning looks harmless and is not, also in an original file. This one was about a disk controller of the C64:

```
fdc1772.v:259: warning: implicit definition of wire 'fd_any'.
```

An instance gets a signal here whose name is not known yet, because it is declared further down in the file. If the instance stands inside of a `generate` block, Vivado makes a second signal with the same name, which nothing drives, and a part of the machine is dead. [From Quartus to Vivado](quartus-to-vivado.md#a-name-used-in-an-instance-before-its-declaration) has the cure. A message that ends with `Check for declaration after use` is about a name in an expression. Vivado connects it correctly, and the files of the finished Amiga core still give this message.

4. **One subject per commit**, for example "name the always blocks", "replace altsyncram in `denise_colortable_ram_mf.v`". When the core does not work in the end, you can go back step by step.

**What went wrong here.** The Amiga port swept its files before Vivado saw them, and the first build went through without a critical warning. A review found more: VHDL that only Quartus accepts, such as an instance without the word `entity`. The Game Boy port found a trap in the other direction: a VHDL file of the MiSTer core uses the name `default`, which is a reserved word since VHDL-2008. So these files are read as VHDL-93 (see [Phase 7](#phase-7-the-four-vivado-projects)), while all files of `M2M/` need VHDL-2008.

## Phase 3: the clock

[Clocks and resets](clocks-and-resets.md) has the formula for the clock generator, a script that finds the three numbers, the reasons for the rules, and the way to a second clock. This is the order of the work:

1. **List all clocks of the MiSTer core** with their frequencies, and what runs on each. Look also at the instance of the machine for inputs that get `CLK_50M` directly.
2. **Reduce them to one.** A part that runs at a half or a quarter of the clock gets a *clock enable*, a signal that is 1 in every second or fourth period. Most MiSTer cores already work like this: the whole Amiga runs on 28 MHz, and `amiga_clk.v` makes the enables. Make the enables that you write yourself at the rising edge, also where `emu` uses `always @(negedge clk_sys)`: from a falling edge, each path into the machine has only half a period. Only a machine that cuts its clock with the enable (`clk_sys & ce`) needs the falling edge. The files of the machine keep the edge that they have. [From Quartus to Vivado](quartus-to-vivado.md#divided-and-gated-clocks) has the reasons. The clock of the SDRAM disappears together with the SDRAM. If the PLL has a faster clock only for the picture, first check whether an enable can replace it. The C64 core does without MiSTer's 63 MHz. The Game Boy core kept its second clock, because the module that makes its picture needs exactly twice the clock of the machine.
3. **Write the numbers of the clock into two places**: the multiplier and the two dividers into the clock generator `i_clk_main` in `clk.vhd`, and the frequency that comes out into `CORE_CLK_SPEED` in `globals.vhd`, down to the Hertz.
4. **Give the second clock its numbers in the same step.** `clk.vhd` has another generator, `i_clk_fast`, for *flicker-free*: the machine switches between two nearly equal clocks and stays in step with the HDMI picture. The numbers in the template belong to the demo core, and with them your machine would jump to 54.128 MHz. You know the frame rate of the machine already, it is the clock divided by the clocks of a frame. So find the clock on the other side of the HDMI rate now: [Two clocks that are close together](clocks-and-resets.md#two-clocks-that-are-close-together) has the rules and five examples. If you want to wait until the first picture is there, give `i_clk_fast` the numbers of `i_clk_main`. The switch changes nothing then. A machine that cannot use a second clock takes it out: [A core with one clock](clocks-and-resets.md#a-core-with-one-clock).
5. **Write the period of the faster clock into `signoff_main_clk_period`** in `CORE/signoff_gates.tcl`: 1000 divided by its frequency in MHz. If your original clock is the faster one, `CORE/CORE.xdc` and the process `p_core_speed` in `mega65.vhd` change as well, see the same section. In the template flicker-free belongs to the HDMI modes with 50 Hz. For a machine with 60 Hz it has to belong to the other list, in the menu and in the process `p_menu_qnice` ([HDMI follows the machine](video.md#hdmi-follows-the-machine), "What your core changes"). If you rename a generator, change its name in `CORE.xdc`, too.
6. **Leave PAL and NTSC for later.** Where MiSTer programs its PLL again, a port has a pair of clock generators for each standard and switches between them. Begin with one standard.

The check:

```
python3 run_tests.py core-vhdl build-tcl core-flicker-free
```

`build-tcl` calculates both frequencies from `clk.vhd` and compares them with `CORE_CLK_SPEED` and with `signoff_main_clk_period`. If they do not fit, it names both numbers. It does not know which clock your machine had, so calculate this number once more yourself: 100 MHz times the multiplier, divided by both dividers. It also fails if the two clocks are more than 1 percent apart, for example because `i_clk_fast` still has the numbers of the demo core. Whether the second clock is the right one, it does not know.

`core-flicker-free` does. It lets the real `clk.vhd` and `mega65.vhd` follow a model of HDMI, and it needs no machine for this. First write the numbers of your machine into it: at the top of `CORE/vhdl/tests/flicker_free/test_core_flicker_free.py` the clocks and lines of a frame (`PICTURE` and `LINES`), the clocks of a line divided by 8 (`SLOWDOWN`) and the frame rate of HDMI (`RATE`), and in `tb_core_flicker_free.vhd` the constants that its head names. For a machine with 60 Hz, `MODES` gets the menu lines of its HDMI modes, and `OTHER_RATE` the line "50 Hz". With two equal clocks it fails. If you wait with the second clock, let `suite.json` in this folder consist of `[]`, an empty list, until you come back, and write that into the port record.

If your MiSTer core counts time somewhere, for example in a real-time clock or a serial port, search its files for the frequency of MiSTer as a number. The machine of the C64 core had `31527954` in the lines that make the time of day for its two CIAs, the chips of the C64 with the timers and a clock. Replace such a number with an input that gets `clk_main_speed_i`.

## Phase 4: wire `main.vhd`

`CORE/vhdl/main.vhd` takes the place of `emu`. It contains the machine and everything that translates between the machine and the template: clock enables, the reset, the keyboard, the picture, the sound. Two rules keep it simple:

- Keep it on one clock, `clk_main_i`. A memory that QNICE writes, or a way into the HyperRAM, has a second clock and belongs into `mega65.vhd`, so that the crossings between two clocks are in one place. The three cores have two exceptions: `vdrives.vhd` next to the disk drives of the C64, which needs the clock of QNICE as well, and the second clock for the picture of the Game Boy.
- Add ports, rename none. The entity has the ports that every core needs. For each setting and each memory of your machine you add ports of your own, as the C64 core did with `c64_rom_i`.

### Read first, then write

Make a table before you write a line, with one row for each port of the machine. Three rows of the Game Boy as an example:

| Port of `gb` | In `emu` | In `main.vhd` |
| --- | --- | --- |
| `ce`, `ce_2x` | from `speedcontrol` | the same module, so it comes along |
| `isGBC` | the menu (`status[15:14]`) or the type of the loaded file | a new port `gb_color_i`, driven by a menu line |
| `serial_clk_in` | the link cable | left out: `'0'` |

Four things in `emu` hide what you are looking for:

- An instance with `.*` does not name its ports. Print the port list of the module and go through it name by name.
- A small expression at a port is part of the machine's contract. `._joy1(~JOY0)` says "low active", `reset_n(reset_n)` with a counter above it says "hold the reset for 100,000 clocks".
- A signal can pass through a few lines of logic between the machine and `sys/`. The addition of the sound sources and the `video_sync` of the C64 are such places. This logic comes with you.
- A piece of the machine can stand in `emu` itself. In the version from which the Game Boy core was made, `Gameboy.sv` contained the memory controllers of the cartridges (`mbc1`, `mbc2` and so on). The Game Boy core has a file of its own for them, `gbc4mega65: CORE/vhdl/mbc.sv`.

### Instantiate the machine

A module in VHDL is instantiated with `entity work.<name>`. For a module in Verilog or SystemVerilog, declare a `component` with the same ports in `main.vhd` and instantiate that, as the Amiga core does:

```vhdl
   component amiga_clk is
      port (
         clk_28   : in  std_logic;
         clk7_en  : out std_logic;
         clk7n_en : out std_logic;
         -- c1, c3, cck and eclk are left out here
         reset_n  : in  std_logic
      );
   end component amiga_clk;
```

Vivado also takes `entity work.amiga_clk` for a Verilog module. But the suite `core-vhdl`, which reads all VHDL files of your core in seconds, knows only VHDL and stops with `design unit AMIGA_CLK not found in library WORK`. The suite `project-vhdl` of [Phase 7](#phase-7-the-four-vivado-projects) reads the Verilog files as well and compares your component with the module.

Some port names of Verilog are not allowed in VHDL: names that begin with an underscore (`_hsync` in `minimig.v`) and reserved words (`on` in the `lcd.v` of the Game Boy). Do not rename the ports in the file of the MiSTer core. Write a thin module in Verilog around it that only renames. The Amiga core has `minimig_m65.v` for this, the Game Boy core `gbc4mega65: CORE/vhdl/lcd_wrapper.v`. Such a wrapper is also a good place for the constants of the next section, because they are then out of your way in `main.vhd`.

Now delete the instance `i_democore` from `main.vhd`, and with it the lines of the demo core in `CORE/vhdl/tests/static/files.txt`. Four lines of the menu belong to the game: "ROM", "Paddle", "White ball" and "New game". So eight ports of `main.vhd` go as well, `new_game_i`, `ball_white_i`, the three `ball_rom_*` and the three `paddle_rom_*`, with the signal `ball_color` and their lines at `i_main` in `mega65.vhd`. There, also delete the signals `main_new_game` and `main_new_game_d` with their two lines in the process `p_menu_main`, and the constants `C_MENU_PADDLE`, `C_MENU_WHITE_BALL` and `C_MENU_NEW_GAME`. (The menu lines and the ROMs themselves go in Phase 6.) Three folders with tests look at the demo only, `CORE/vhdl/tests/demo_vga/`, `CORE/vhdl/tests/demo_rom/` and `CORE/tests/demo_menu/`. Delete them in the same commit, because the gate runs them. The suite `menu-wiring` stays, but its bench looks at the ball, at the paddle and at the start of a game, and it does not start without these signals. Take `ball`, `games`, `ended` and `paddle` out of `tb_menu_wiring.vhd`, as its head says, and the lines "White ball", "Paddle" and "New game" out of the tables `SWITCHES` and `ACTIONS` of its script. If you use a VHDL module of the machine as an entity, its files go into `files.txt`, each one behind the files that it needs. The suite `core-vhdl` reads all files of this list as VHDL-2008. So a VHDL file that is not valid there (Phase 2) does not go into the list. Declare a `component` for the module that needs it, as for Verilog: the suite then checks your port map and does not look into the machine.

### Unused inputs get their resting level

Everything that you leave out has inputs that somebody has to drive. This is how the Game Boy core leaves out the link cable:

```vhdl
         -- serial port: not supported on MEGA65
         sc_int_clock2           => open,                   -- output
         serial_clk_in           => c_dummy_0,              -- input
         serial_clk_out          => open,                   -- output
         serial_data_in          => c_dummy_0,              -- input
         serial_data_out         => open,                   -- output
```

The right constant is not always 0. It is the level that the signal has when nothing happens. A low active input at 0 is not switched off, it is pressed forever: the unused joystick ports of the Amiga get `16'hFFFF` in its wrapper `minimig_m65.v`, and the inputs of its serial port are 1. If you leave out a whole part of the machine, look also at its outputs. In a machine whose parts share a data bus through an OR, the missing part has to deliver 0.

### The reset

`main.vhd` gets two resets. `reset_soft_i` is 1 after the start until the Shell is ready, and while the reset button is pressed. Ready means: the settings and the ROMs are loaded, the user has left the welcome screen, a page of text that waits for Space, and the function `PREP_START` of the core has run. (With `RESET_KEEP` in `config.vhd` at `false` the machine starts earlier, as soon as the settings and the ROMs are loaded, and runs behind the welcome screen.) `reset_hard_i` is 1 after the start until the clocks are stable, and when the button is held for 1.5 seconds. Make one reset for the machine out of them, in one place, and use only this one everywhere else. For a first version it is `reset_soft_i or reset_hard_i`, as in the demo core.

Compare the length with `emu`. The C64 of MiSTer holds its reset for 100,000 clocks, 3 milliseconds. A press of the button is 50 milliseconds or longer here, so this is no problem, but a reset that your own logic makes can be too short. As soon as the machine writes to disks, a reset must also wait for unsaved data. [Clocks and resets](clocks-and-resets.md) has both subjects, and in "From power-on to the first picture" every step of the start.

If the machine has an input that stops it, connect `pause_i` to it. If it has none, leave `pause_i` unused, and leave `OPTM_PAUSE` in `config.vhd` at `false`.

### The picture

The template takes eight signals from `main.vhd`: three colors of 8 bits, two syncs, two blanks, and `video_ce_o`. (A machine with an interlaced picture also drives `video_fl_o` in `mega65.vhd`, see [Video](video.md#an-interlaced-picture).) Check three things in the MiSTer core before you connect them:

- All four timing signals are high active. `video_hs_o` is 1 during the sync pulse, `video_hblank_o` is 1 outside the visible part of a line. Many old machines make low active syncs, and MiSTer turns them around somewhere on the way. The Amiga core does it in `main.vhd`: `video_hs_o <= not vid_hsync_n;`. With the wrong polarity of a sync signal the picture on VGA is shifted or rolls, while HDMI looks right, because the scaler finds the picture by the blanking. The report on the serial console shows the mistake: it measures an inverted pulse as one of nearly 4,096 ([Debugging](debugging.md#the-report-about-the-picture)).
- A blank covers its sync. It begins before the sync pulse or together with it and does not end before it. The scaler takes the area between the blanks as the picture, so a blank that is too short shows garbage at the edge, and one that is too long cuts the picture off.
- There are blanks at all. A machine that only makes syncs needs a small generator that counts pixels and lines. The C64 core uses the one of its MiSTer core, and [Recipes](recipes.md) explains how to write your own.

Two settings of the picture are outside of `main.vhd`, and the template has the values of its demo core there:

- `VGA_DX` and `VGA_DY` in `globals.vhd` are the size of the visible picture as a VGA monitor gets it, so after the doubling of the lines. The template has 720 x 576. The C64 shows 270 lines, so its core has 720 x 540. Decision 7 of the guided start ([Round 1](../starting-a-core.md#round-1-before-the-first-line-of-code)) says how to find both numbers for your machine.
- `qnice_scandoubler_o` in `mega65.vhd` switches the doubling of the lines on. In the template it comes from the three VGA lines of the menu, together with `qnice_retro15kHz_o` and `qnice_csync_o`, and in the default mode, "Standard", the lines are doubled. This is right for a machine that sends about 15,000 lines per second, as a television wants them, and the demo core is such a machine. So you have nothing to do. A machine that sends 31,000 by itself needs the constant `'0'` in all three, and its menu does not need the three lines. With the doubling a VGA monitor would get twice the line rate and most would show nothing, while HDMI is right.

### The two clock enables

A clock enable is a signal that is 1 for one period of the clock and says "now". The template needs two of them, and they are the part of `main.vhd` that is most often wrong.

`video_ce_o` marks the pixels of the machine: it is 1 once for each pixel, at the rate at which the colors change. The C64 has a pixel in every fourth clock, so a small counter is enough:

```vhdl
  video_ce_o      <= '1' when video_ce = 0 else
                     '0';
  -- video_ce_ovl_o is left out here

  -- Clock divider: The core's pixel clock is 1/4 of the main clock
  video_ce_proc : process (clk_main_i)
  begin
    if rising_edge(clk_main_i) then
      video_ce <= video_ce + 1;
    end if;
  end process video_ce_proc;
```

`video_ce_ovl_o` is used on the way to VGA only, behind the doubling of the lines. There, each line is shown twice in the same time, so everything is twice as fast. The template draws the menu over this picture, and it takes over a new pixel, together with the syncs, whenever `video_ce_ovl_o` is 1. The number of these moments in the visible part of a line is the width of the picture as the menu sees it. From this follows the rule: **count how often `video_ce_ovl_o` is 1 in the visible part of one output line. The result has to be `VGA_DX`, or a little more.** The switch to 15 kHz, with which old monitors are used, turns the doubling off, and then a line lasts twice as long and the enable has to be half as fast. `main.vhd` has the input `video_retro15khz_i` for this. Keep it, and replace the calculation of the demo core behind it.

[Video](video.md#the-two-clock-enables) shows how to calculate this enable, with the numbers of the C64 and the Game Boy, and what to do when it cannot be 1 in every clock. The doubling of the lines has limits of its own, among them a clock of at least twice the pixel rate, see [The scandoubler](video.md#the-scandoubler) there. A mistake in one of these two shows only on VGA. The suite `menu-wiring` counts the clocks between two pulses of `video_ce_ovl_o` in each VGA mode: write yours as `overlay` into the table `MEANING` of its script.

**A machine that changes its resolution within a picture** cannot switch `video_ce_o` at the same moment, because neither the scaler nor the scandoubler can handle lines of different lengths. The Amiga core notes during a picture whether any line was in high resolution, and changes the enable only at the start of the next vertical sync, for the whole picture (`video_ce_proc` in `AExp: CORE/vhdl/main.vhd`). MiSTer does the same.

### Sound, keyboard, joystick

These three can wait until the first picture is there, but their ports need a driver from the beginning.

- `audio_left_o` and `audio_right_o` take signed samples. If the machine has 18 bits, take the upper 16; if it has 15, add a 0 at the end. If you add several sources, limit the sum, as `emu` does with `alm` and `arm` in `c64.sv`. For unsigned samples the usual conversion, minus `0x8000`, is wrong for a chip that rests at 0. The Game Boy is such a chip, and the result was loud crackling. A machine with a single bit for its speaker is the same case: `emu` makes a number of 16 bits out of the bit, and silence is 0. [Audio](audio.md) explains the right one.
- `keyboard.vhd` keeps the state of all 80 keys in a register and translates it. Use the names `m65_*` for the keys and never their numbers. The table that says which key does what on your machine goes into the head of the file, because users will ask for it. If the machine needs the Help key itself, let another key open the menu (`osm_key_a_o`, `osm_key_b_o` and `osm_combo_o` in `mega65.vhd`).
- The joystick lines are low while they are pressed. The ten outputs `main_joy_1_up_n_o` to `main_joy_2_fire_n_o` of `mega65.vhd` let a machine pull a line low itself. If yours does not, they keep the constant `'1'` that they have there. Do not connect the inputs to them: a line that was pressed once would stay low.

### The check, and the mistakes

`python3 run_tests.py core-vhdl` reads all files and finds wrong names, types and widths, and an assertion that stops the build. It does not know whether a level is right. So go through your table once more, row by row, and compare it with the finished file. In the Game Boy port this review, together with a simulation, found two faults of the picture before the first build. In the Amiga port it found a key that would have stayed pressed: `keyboard.vhd` threw away the release of a key when its queue was full.

## Phase 5: the memories

The decision where each memory lives is taken in the guided start, and [Memory](memory.md) explains block RAM, the HyperRAM and what they cost. For a rough check: a core has about 300 blocks of 4 KB. Add up the blocks of all your memories, one for each 4 KB and at least one for each memory, and write the sum below the table "Memories" of the port record. You need it after the first build. This phase puts the memories into the design.

**Where the instance goes.** A memory that only the machine uses stays inside the machine, or in `main.vhd`. A memory that the Shell fills, for example a ROM from the SD card, and everything in the HyperRAM goes into `mega65.vhd`, because two clocks meet there. The machine reaches it through ports that you add to `main.vhd`: address, data in both directions, and the write enable.

**The order.** Take first what the machine needs for its first step: the ROM and the main memory, both in block RAM. Everything else can wait.

**What to check for each memory:**

1. **How many clocks does the reader wait for the data?** `dualport_2clk_ram` answers one clock after the address, always. MiSTer's memory may have answered in the same clock, or after two. Compare this with the rhythm of the machine. The Amiga holds an address for four clocks and takes the data in the second half of this time, so one clock is no problem there.
2. **What does it show while it is written?** The RAM of the template shows the new value. A `.v` or `.vhd` file of MiSTer can ask for the old one.
3. **Does a word consist of several bytes?** A machine with 16 bits writes single bytes. Build the memory from two RAMs of 8 bits, one for each half. When a ROM comes from the SD card byte by byte, the even address belongs to the upper half if the processor is a 68000, which has the most significant byte first. With the halves exchanged everything builds and loads, and the processor reads nonsense and stops.
4. **Where does the content come from?** A ROM in the bitstream is a RAM with `ROM_PRELOAD`, and its file is a text file with one word per line. The `.mif` files of Quartus have to be converted ([From Quartus to Vivado](quartus-to-vivado.md)). A ROM from the SD card needs a QNICE port on the falling edge.
5. **Does Vivado see a block RAM?** The report of the first build tells you (Phase 8).

A free replacement for a ROM can go into the bitstream, and the original comes from the SD card if the user has it. The Game Boy core does this with its boot ROM: the same RAM is preloaded with the free version and is an optional entry of the ROMs that are loaded at the start.

`CORE/vhdl/demo_rom.vhd` shows such a memory at work, 256 bytes that the Shell fills and the machine reads. The files of `dualport_2clk_ram` are in `files.txt` for this reason. Another RAM of `M2M/`, for example `2port2clk_ram_byteenable.vhd`, needs a line of its own there, behind `2port2clk_ram.vhd` and in front of the files of the core.

**What went wrong here.** All three faults looked like timing problems of the first build, and the reason was a memory:

- The Amiga core gave QNICE a port to all memories of the machine, because it seemed useful for debugging. The address had to reach 256 blocks all over the FPGA in 10 ns, and missed by 0.76 ns. Only the memory that the Shell fills has the port.
- The Game Boy core let QNICE read back its cartridge of 1 MB. Nobody needs that, and the way back missed its time by 2.6 ns. Reading returns a constant.
- Vivado built the boot ROM of the Game Boy, 4 KB, from logic instead of a block RAM. Such a memory reads without a clock, and a path led from the clock of QNICE straight into the processor. It missed its time by 9.7 ns. One line in `gbc4mega65: CORE/CORE.xdc` with `RAM_STYLE BLOCK` cured it. In your core, give such a RAM the generic `RAM_STYLE_SELECT => "block"` of `dualport_2clk_ram`. It does the same, and it still works when somebody renames the instance.

## Phase 6: replace the services one by one

First remove the rest of the demo: its drives, its two ROMs, the file that it remembers, and the menu lines of all these. A line of a drive without a drive stops the Shell with an error, so take all these steps together.

- **`mega65.vhd`:** the signals `qnice_demo_*` and `main_demo_*`, the branches for `C_DEV_DEMO_VD`, `C_DEV_DEMO_ROM` and `C_DEV_DEMO_PADDLE` in `core_specific_devices` with the default values above them, and the instances `i_vdrives`, `i_demo_rom`, `i_cdc_demo_rom_loaded` and `i_demo_paddle`. `main_prevent_reset_o` gets the constant `'0'`. **Keep the list of the constants `C_MENU_*`:** the lines for HDMI, VGA and sound need them.
- **`globals.vhd`:** set the drives and the loaded files to nothing, as the comments there say: `C_VDNUM` to 0, `C_VD_DEVICE` to `x"EEEE"`, `C_VD_BUFFER` to `(x"EEEE", x"EEEE")`, `C_CRTROMS_MAN_NUM` to 0 and `C_CRTROMS_MAN` to `(x"EEEE", x"EEEE", x"EEEE")`. Delete the constants `C_DEV_DEMO_*`.
- **`config.vhd`:** remove the 13 lines from "Drive X" to the separator behind "New game" with their entries in `OPTM_GROUPS`. **"Drive X" has the flag `OPTM_G_START`: give it to another line, for example to "HDMI: %s",** because without a start line the Shell stops with an error. Make `OPTM_SIZE` smaller by 13, and each constant `C_MENU_*` of a line behind them as well, also both numbers of the ranges `C_MENU_VOLUME`, `C_MENU_STEREO` and `C_MENU_OSM_SCALING`. `OPTM_DY` stays, because the submenu of the volume is the highest view. Delete `C_MENU_REMEMBER_X`, `C_MENU_ROM` and `C_MENU_UNMOUNT`. In `config.vhd`, delete the constants that only these lines use: `OPTM_G_Drive_Y`, `OPTM_G_Drive_Z`, `OPTM_G_Unmount`, `OPTM_G_ROM`, `OPTM_G_Paddle`, `OPTM_G_White_Ball` and `OPTM_G_New_Game`.
- **The ROMs:** delete `CORE/vhdl/demo_rom.vhd` with its entries in the four Vivado projects ([Phase 7](#phase-7-the-four-vivado-projects) has a script) and in `CORE/vhdl/tests/static/files.txt`. In `CORE/m2m-rom/m2m-rom.asm` the callback `UNLOAD_CRTROM` then consists of the two instructions `AND 0xFFFB, SR` and `RET`, and `PREP_LOAD_IMAGE` of the three instructions `XOR R8, R8`, `XOR R9, R9` and `RET`. Its text `WRN_PADDLE_SIZE` goes with the example.
- **The window of "White ball":** in `CORE/m2m-rom/warning_windows.asm` delete the first two instructions behind `SYSCALL(enter, 1)`, the part from `_WARN_PRE_BALL` to the line before `_WARN_PRE_GO` with the comment above it, and the text `WRN_BALL`. The firmware does not build without this step.
- **The suite `menu-wiring`:** its bench `tb_menu_wiring.vhd` looks at two signals of `i_vdrives`, and it does not start when they are gone. Take `unmount` out of its process `p_watch`. In its process `p_firmware`, delete the alias `reset_drive` and the part that resets the core, from the comment `"Unmount on reset"` to the line in front of `finish;`. In `test_menu_wiring.py` next to it, take the three lines "Unmount X on reset" to "Unmount Z on reset" out of the table `SWITCHES`.
- **The remembered file:** "Remember Drive X" is the switch of a [file that the core remembers](menu.md#files-that-the-core-remembers). Set `RMB_FILES` in `config.vhd` to 0 and delete `OPTM_G_Remember_X`. If your core never remembers a file, also delete `CORE/m2m-rom/remembered_files.asm`, and in `m2m-rom.asm` its `#include` and the line that calls `RMB_POST`. They do no harm if they stay.
- **The keys F9 and F10** work with "Drive X", so give them no action: write `_SCK_NONE` into their two entries of the table `SC_KEY_ACTIONS` in `CORE/m2m-rom/shortcut_keys.asm`, and let the list `KEYS` in `M2M/rom/tests/shortcut_keys_test.py` say that nothing happens. Keep the code of the two actions and the constant `OPTM_G_Drive_X` in `config.vhd` until your core has drives or other keys of its own, because this code names the constant.

When your core has a drive or loads files, copy the examples from the template again. The [warning window](menu.md#warning-windows) of "Sync: Raw" stays with its line: write the frame rate of your machine into its text. All other lines of the menu are settings for picture and sound, and they work with every machine. Keep them, above all the lines for the HDMI modes, because you need these on the first day. For the first runs, also set `WELCOME_ACTIVE` in `config.vhd` to `false`: with the welcome screen and with `RESET_KEEP` at `true`, as in the template, the machine stays in reset until somebody presses Space. Then `core-vhdl`, `menu-rules`, `menu-wiring`, `board-tops`, `vivado-projects`, `bank-depth`, `shortcut-actions` and `shell-session` pass, and `make_rom.sh` builds the firmware. If one of them does not, you have removed too much or too little.

Two of these suites need the machine in `main.vhd` (Phase 4). Without `i_democore` nothing drives nine outputs of this file: the colors `video_red_o`, `video_green_o` and `video_blue_o`, the syncs `video_vs_o` and `video_hs_o`, the blanks `video_hblank_o` and `video_vblank_o`, and the sound, `audio_left_o` and `audio_right_o`. Then `board-tops` fails with nine errors, the first one is `main.vhd: nothing drives the output video_red_o`. If your machine does not drive all of them yet, give the others a constant: `'0'` for a sync or a blank, `(others => '0')` for a color and for the sound. The signal `video_ce`, from which `main.vhd` makes the two clock enables, needs a driver as well, and `board-tops` does not report it. `menu-wiring` passes only when `video_ce_ovl_o` has the distance that stands in its table.

The scenarios in `M2M/rom/tests/fullsystem/` follow these changes. They belong to the [simulation of the whole Shell](testing.md#the-whole-shell-in-a-simulation), which runs your firmware with your `config.vhd` on a simulated QNICE and presses the keys of a script. One of them, the suite `sim-boot`, is in the gate and looks at the welcome screen. It switches the screen on in its own copy of `config.vhd`, so it also passes with `WELCOME_ACTIVE` at `false`. The others are in the group `long`, and eleven of them use the line "Drive X": `sim-browser`, `sim-drive`, `sim-new-disk`, `sim-save-delay`, `sim-unmount`, `sim-remembered`, `sim-together`, `sim-long-names`, `sim-no-card`, `sim-other-card` and `sim-shortcuts`. `sim-rom` uses the line "ROM". Take their entries out of `suite.json` in the same folder until your core has a drive and loads files, and give them the texts of its lines then. `sim-menu` begins at "Drive X" and selects "White ball": give it two lines of your menu. `sim-fatal-lines` stays as it is, as long as the submenu of the volume is the highest view.

Then take the services in this order. Each one is small, and each has a first proof of its own:

| | Service | What you do | The first proof |
| --- | --- | --- | --- |
| 1 | The ROM that the machine needs | an entry in `C_CRTROMS_AUTO`, a device number, the RAM, and a few lines in `core_specific_devices`, the process in `mega65.vhd` that connects your memories with QNICE | with the file, the machine starts. Without it, the Shell shows the name of the missing file |
| 2 | Settings | each bit of `status` gets a constant: the value that you wrote down in the walk | the machine starts |
| 3 | Keyboard and joystick | `keyboard.vhd` | a diagnostic program of the machine, or its first screen, reacts |
| 4 | The menu | one constant after the other becomes a group of lines. The settings of the picture and of the sound belong here, too. The template has the lines for them: the HDMI modes with flicker-free and Raw, the eight filters, "Zoom-in" with its sizes, the VGA modes, the volume with the stereo mix, and the size of the menu. In this step they get the modes and the numbers of your machine | each setting has the effect that it has on MiSTer |
| 5 | Files from the menu | an entry in `C_CRTROMS_MAN`, a device with the handshake as in `demo_rom.vhd` of the template or [a plain memory without it](drives.md#a-plain-rom-in-the-menu), `FILTER_FILES`, `PREP_LOAD_IMAGE` | a program starts |
| 6 | Disks | `vdrives.vhd` next to the drive, the buffer, the menu line | the directory of a disk, then a program |
| 7 | Writing to disks | the reset that waits for unsaved data, the color of the drive LED | the file is right on another computer |
| 8 | Texts | the help pages in `config.vhd` | |

How each of them works is in the chapters [Drives and loading](drives.md) (1, 5, 6, 7), [Inputs](inputs.md) (3) and [The on-screen menu](menu.md) (4, 8). The callbacks with names in capital letters are routines in `CORE/m2m-rom/m2m-rom.asm` that the Shell calls, see [The firmware](firmware.md). Three rules hold for all of them:

- **Take one service per commit and per build.** After each one, run the gate, and run `make_rom.sh` when you have changed a `.asm` file or a constant that the firmware takes over: the numbers of drives and ROMs and `C_DEV_*` in `globals.vhd`, `C_MENU_*` in `mega65.vhd`, and `OPTM_G_*`, `OPTM_FLAGS`, `OPTM_FLAG_*` and `RMB_FILES` in `config.vhd`.
- **A new menu line moves all lines behind it.** Correct the constants `C_MENU_*` in the same commit. With a wrong one the core still works, and obeys the wrong line. Write the text of the line behind each constant, as the comment above the list shows. Then `python3 M2M/tools/check_menu.py` names every wrong one in less than a second, together with other mistakes in the menu ([The menu checker](menu.md#the-menu-checker)). The suite `menu-wiring` compares the ports of `mega65.vhd` with the texts of the menu, so write each new line into its tables ([How to test a change](menu.md#how-to-test-a-change)). A scenario that selects your lines and looks at the bits goes one step further: [Testing](testing.md#the-whole-shell-in-a-simulation) shows one.
- **Do not take the settings for the first picture from the menu.** A constant cannot be wrong because of a shifted line, or because an old settings file is on the SD card.

The suite `sim-boot` needs the same things at the start as your core. As soon as `C_CRTROMS_AUTO` has a ROM of the type `C_CRTROMTYPE_MANDATORY`, the Shell stops in the simulation, too, because it finds no SD card with this file. Give `scenarios/boot.py`, and each other scenario that you keep, a card with a short file of the same name: the function `card()`, and the line `sd int 1` in front of `reset`. [The README of the simulation](../../M2M/rom/tests/fullsystem/README.md) has an example under "The SD card".

### A machine that is configured by commands

Some machines do not take their settings from `status`. The Amiga of MiSTer expects a program on the Linux side that sends it commands: which chipset, how much memory, how many drives, and at the end "start the processor". Without these commands it stays in reset forever.

It is tempting to remove the receiver and to set its registers to constants. Do not do it. You would change a file of the MiSTer core in many places, and do it again with each new version. **Leave the receiver as it is, and write a small state machine that sends the same commands.** In the Amiga core this is `AExp: CORE/vhdl/amiga_config.vhd`, 370 lines, most of them comments:

1. Learn the protocol from the receiver (`rtl/userio.v`), because it decides what is needed. The program on the Linux side shows the order of the commands and the values: `minimig_config.cpp` in the repository `Main_MiSTer`.
2. Find out when the receiver takes over the values. The Amiga copies its configuration only while its chipset is in reset, and stopping the processor is not enough for that. So the first command holds this reset, the settings follow, and the last command releases the reset and starts the processor. The whole sequence runs again after each reset of the core.
3. Send constants first, and replace some of them with menu bits when the machine runs.
4. Respect the handshake of the receiver, also if it never makes you wait today.

What went wrong here shows why the time of a setting matters. The Amiga core got a menu line for its second half of the memory. Switching it off worked, and switching it on again had no effect until the MEGA65 was switched off: the operating system of the Amiga keeps its list of the memory over a reset. A machine reads some settings only when it is switched on, and then the core has to repeat exactly that.

## Phase 7: the four Vivado projects

Vivado knows a design by its project file, and there is one for each board: `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`. A file that is not listed there does not exist for Vivado, and a file that is listed in one project only is missing on the other boards.

The project files are text in the XML format, and each file has an entry with its path and its language, `SFType`. [From Quartus to Vivado](quartus-to-vivado.md#the-project-file) shows the entry and the few words that are allowed there. With any other word, Vivado crashes when it opens the project.

You can add files in the windows of Vivado, four times. With 20 to 60 files a script is quicker and makes no mistakes. This one adds files to all four projects or removes them:

```python
import glob, os, re, sys

# port_files.py VHDL2008|SVerilog|none|remove <file> ...
what, files = sys.argv[1], sys.argv[2:]
sftype = "" if what == "none" else ' SFType="%s"' % what
entry = """      <File Path="$PPRDIR/%s">
        <FileInfo%s>
          <Attr Name="UsedIn" Val="synthesis"/>
          <Attr Name="UsedIn" Val="simulation"/>
        </FileInfo>
      </File>
"""
end = '      <Config>\n        <Option Name="DesignMode" Val="RTL"/>\n'    # behind the list of sources

for project in sorted(glob.glob("CORE/CORE-R*.xpr")):
    with open(project, newline="") as f:
        text = f.read()
    for name in files:
        path = os.path.relpath(name, "CORE")
        if what == "remove":
            block = r' *<File Path="\$PPRDIR/%s">.*?</File>\n' % re.escape(path)
            text, count = re.subn(block, "", text, flags=re.S)
            assert count == 1, (project, name)
        else:
            assert end in text and os.path.isfile(name), (project, name)
            assert '$PPRDIR/%s"' % path not in text, (project, name, "is listed already")
            text = text.replace(end, entry % (path, sftype) + end, 1)
    with open(project, "w", newline="") as f:
        f.write(text)
```

Save it as `port_files.py` and run it in the root of the repository. The first word of the call is the language: `VHDL2008` for the VHDL files of the template and your own, `SVerilog` for a `.v` file with SystemVerilog inside, and `none` for all other `.v` and `.sv` files and for VHDL that is not valid in VHDL-2008. For the Game Boy the calls would be these:

```
python3 port_files.py none CORE/GameBoy/*.vhd CORE/GameBoy/T80/*.vhd CORE/GameBoy/{gb,hdma,link,sprites,timer,video}.v
python3 port_files.py SVerilog CORE/GameBoy/lcd.v
python3 port_files.py remove M2M/vhdl/democore/*.vhd
```

Then check the result:

```
python3 run_tests.py vivado-projects
```

The suite compares the four lists, looks for files that do not exist, for unknown types, and for entities and components that a VHDL file uses and no listed file contains. These are typical answers:

```
CORE-R3.xpr: no listed file contains altsyncram, which CORE/GameBoy/spram.vhd uses
CORE-R3.xpr: no listed file contains democore, which CORE/vhdl/main.vhd uses
CORE-R5.xpr: CORE/GameBoy/timer.v has the unknown type Verilog
CORE/GameBoy/timer.v has not the same type and use in all projects
```

The first line shows that `*.vhd` was one file too many: `spram.vhd` is a memory of Intel, and the machine does not use it. If your machine uses such a file, the suite fails until Phase 2 has replaced the memory. The second line means that `main.vhd` still contains the demo core.

It does not find a file that only Verilog files use and that is missing in all four projects. For this, and for mistakes inside of the files, let the simulators read all of them:

```
python3 run_tests.py project-vhdl project-verilog
```

`project-vhdl` puts the complete design of each board together with nvc, and `project-verilog` reads the Verilog files with Icarus Verilog. Both take a few seconds. A MiSTer core often has files that Vivado accepts and a simulator does not, for example SystemVerilog that Icarus does not know, or VHDL-93. Write each of them into `CORE/tests/projects/unchecked.txt`, with the tool and the reason. The suites are part of the gate, so the gate fails until the list is complete.

A few files belong to some of the boards only: the board top `M2M/vhdl/top_mega65-r3.vhd` and its sisters, the pin constraints, the files for sound, the one for the MAX10, a helper chip on R3, and the controller of the SDRAM on R4 to R6 with its FIFO. They are listed in `CORE/tests/projects/boards.txt`. Everything else is the same in all four.

When you open a project in Vivado, it writes into the file, also when you change nothing. Look at `git diff` before you commit a project, and take over only what you wanted.

**What went wrong here.** The first commit of the Amiga port had the 56 files in the project of R3 and nowhere else. The three other boards could not have been built, among them the R6, the newest one. The suite finds this in less than a second.

## Phase 8: the first build, and what its log tells

Run the gate, build the firmware, commit, and then build one board, the one that the porter owns:

```
python3 run_tests.py gate
( cd CORE/m2m-rom && ./make_rom.sh )
cd CORE && ./build_all.sh --no-reroll R3
```

Without `--no-reroll` the script tries up to 16 other arrangements of a design that misses its timing by a little. This *re-roll* is for a design that is right and only unlucky, and the first build of a port is not there yet.

[Building](building.md) explains the script, the `RESULT` line, and how to do this when Vivado runs on another machine. In the first build of a port something else is new: errors that only Vivado finds. If the build ends with `FAILED`, look at the first error in `build_R3.log`, repair it, and start again. The errors after the first one are often only its consequences. The Vivado IDE has a quicker round for this: "Open Elaborated Design" reads all sources and connects the design in minutes, without building it.

`SIGNOFF-FAILED` is another matter: a constraint did not find its object, for example after a new name in `clk.vhd`, the clock does not have the period that stands in `signoff_gates.tcl` ([Phase 3](#phase-3-the-clock)), or a clock is too fast for a part of the FPGA, for example for a block RAM. The `GATE` lines below the result name the reason. Repair that first.

A build that went through can still contain a dead machine. **So read the log once, completely, before anybody loads the bitstream.** These searches find what matters, in this order:

| Search `build_R3.log` for | What it means |
| --- | --- |
| `CRITICAL WARNING` | there should be none that you cannot explain. The first build of the Amiga had none |
| `readmem` | each ROM file of a Verilog module needs a line with `is read successfully`. A file that is not found is only a warning. The ROM is then empty. The 68000 of the Amiga core has its microcode, the program inside of the processor, in such files, and without it the processor does nothing |
| `does not have driver` | a signal that nothing drives. Look at each one in the files of your machine: it can be an input that you forgot, or a second signal that Vivado has invented (Phase 2) |
| `Synth 8-5835` | the design needs more block RAM than there is, and Vivado builds the rest from logic |
| `Block RAM: Final Mapping Report` | the table of all memories in block RAM. Each memory of Phase 5 has to be there with its size |
| `Distributed RAM: Final Mapping Report` | the table of the memories in logic. A large one of yours in this table is a mistake, a small one can be |

How full the FPGA is stands in the report of the run:

```
grep -E "Slice LUTs|Block RAM Tile" CORE-R3.runs/impl_1/mega65_r3_utilization_placed.rpt
```

Compare the number of blocks with the sum that you calculated in Phase 5. The report counts the whole design, so its number also contains the blocks of the template, at most about 60. The memory of the Amiga is 320 blocks, and the report showed exactly 320 for it. A larger number means that Vivado has built a memory in another way than you thought.

There are hundreds of other warnings, most of them about the style of old Verilog files and about the parts that you left out. Look at each kind once, write into the port record (`PORT.md`) why it is harmless, and look again when their number changes.

A memory can also disappear without a message that contains the word RAM. The Amiga core has a buffer of 512 bytes, which was read at an address that a function calculated. Vivado did not recognize a memory in it (`Synth 8-7186`) and used 4,096 flip-flops, the single-bit memories of the FPGA. It worked, and filled the FPGA for nothing.

**Do not wait for the timing.** If the result is `TIMING-FAILED` and the log is clean, load the bitstream. In this case the script has not looked for the faults that end in `SIGNOFF-FAILED`, because it stops before that. So let `build-tcl` pass first: without Vivado it looks for the same names and compares the clock. The first picture of the Amiga core came from a build that was 6.7 ns too slow, and it proved the processor, the ROM, the memory and the whole way of the picture on the first day.

## Phase 9: timing

A signal has one period of its clock to get from one flip-flop to the next. The first build of a port rarely manages this everywhere. The number looks frightening, and the reason is usually small: the Amiga core began at -6.7 ns and the Game Boy core at -9.7 ns, and both met the timing after a few changed lines.

Do not look at the worst path alone. Look at the groups: from which clock to which clock do the failing paths go, and how many are there? Ask for the timing report as [Building](building.md) shows. Then the failing path is one of these cases:

| The failing path | What it is | What to do |
| --- | --- | --- |
| goes from one clock to another one that has nothing to do with it, and its *requirement* is far below 1 ns | Vivado does not know that the clocks are unrelated. It looks for the smallest distance that their edges can have. In the Amiga core this was 0.044 ns, and no signal is that fast | find the crossing in the source. If it has no block for the crossing, add one. If it has one that you built yourself, add its constraint. [Clocks and resets](clocks-and-resets.md) shows both |
| goes from `qnice_clk` to a large memory, or back | QNICE has 10 ns for each way, and the memory is spread over the whole FPGA | take away the port, or the way back (Phase 5) |
| stays inside `main_clk` and passes through many cells of logic | a calculation that is too long for one clock | put a register in the middle, if the machine allows it |
| begins at a data line of the HyperRAM, `hr_d_io`, and misses its *hold* check by less than 0.1 ns, which means that a signal changes too early | the design is right, and its placement was unlucky | nothing by hand: [the re-roll](timing-closure.md), so build without `--no-reroll` |

**Repair the first case before you look at anything else.** For a path that can never be fast enough, Vivado also adds detours to satisfy the hold check, several nanoseconds long, and good paths next to it get slower by them. In the Amiga core the failing paths inside the clock of the HyperRAM disappeared by themselves as soon as the crossings next to them had their constraints.

**A constraint has to say something that is true about the design**: "this value stands still while it is read", "these two clocks are unrelated". A `set_false_path` that only makes the report green hides a fault that then shows up on the machine now and then. Write the reason next to each line in `CORE.xdc`, and add a gate for it in `CORE/signoff_gates.tcl`, which tells you when the line no longer finds its object.

After that, look at the timing of every build. A core that fills most of the block RAM leaves Vivado little freedom, and a small change somewhere can cost the last tenth of a nanosecond.

## Phase 10: the first run on the machine

**Prepare the SD card.** The card needs a partition table, and its first partition has to be FAT32. Most cards above 32 GB come with exFAT, which does not work, so such a card has to be formatted again. The card in the slot at the back comes before the one in the bottom tray. Each ROM that is loaded at the start goes into the folder and gets the name that `globals.vhd` says. Compare its size with what your core expects, to the byte, because the loader does not: a dump of twice the size ends up in a memory that is too small for it. The settings file can wait. Without it, the menu starts with its defaults.

**Write down what you expect, with times.** For the Amiga this was: dark gray, then light gray, after two to four seconds the hand with the disk, the picture with which an Amiga asks for its first disk, in color, on VGA and on HDMI. With such a list, "gray for four seconds" is a good sign and "gray forever" is a finding. The first two seconds are black when the core reads settings or ROMs at the start: the Shell gives the SD card this time, and holds the machine in reset meanwhile. If the welcome screen is switched on and `RESET_KEEP` in `config.vhd` is `true`, the machine stays in reset until somebody has pressed Space, and its first picture comes only then.

**Load the bitstream.** There are two ways, and [Building](building.md) shows both: over *JTAG*, with a small adapter that connects the FPGA to a computer, and with a `.cor` file, the form of the bitstream that the MEGA65 itself can store and start. On an R3 or R3A, switch on the MEGA65 first and the HDMI display after it. The display can feed current back into these boards, and then the SD card or the start of the core fails.

**If the screen stays black,** press Space, because a welcome screen may be waiting, and then Help, or the key that opens the menu in your core. The menu is drawn by the template and not by your machine, so it tells you which half to look at. [Debugging](debugging.md) goes on from there, and the serial console is its first tool.

**Know what the first picture proves.** The hand of the Amiga proved the processor, the loading of the ROM, half of the memory and the way of the picture. It said nothing about the other half of the memory, the sound, the keyboard, the joystick and the disk drive. Write both lists into the port record.

The best next program is one that tests the machine by itself. The ROM loader does not care what is in the file. So a diagnostic ROM, which exists for many old computers, can take the place of the system ROM without a change of the core. For the Amiga it is DiagROM, which tests the memory, the keyboard, the sound and the video modes. Expect that it complains about the parts that you left out.

From here on every service of Phase 6 and every part of the machine that you left out comes back in a round of its own: change, gate, build, timing, test on the machine, a line in the port record.

**What went wrong here.** Two faults of the Game Boy core passed all tests on HDMI. On VGA the lines were shifted against each other, and some monitors took the picture for another video mode and showed wrong colors. Test both outputs with each version, and VGA on more than one monitor if you can. `VGA_STD_SYNC` in `globals.vhd` is the cure for the second one.

## Phase 11: towards a release

Step 6 of [Starting a new core](../starting-a-core.md), "make the repository your own", lists what a core replaces before it goes to other people, and [Building](building.md) shows how `make_release.py` packs it. Four things belong to the port itself:

- All four boards. The projects have listed the same files since Phase 7, so this is a build of the other three, and a person with a machine for each. R3 differs most from the others: its HDMI scaler shares the HyperRAM with your core, the FPGA makes the analog sound itself where the other boards have a chip for it, and the core cannot drive the joystick lines.
- The settings file. Its length has to fit exactly to the menu, to the settings without a menu line and to the number of remembered files. A file of another length is ignored: the settings of the user are not saved, and only the serial log says so (`Corrupt config file`). The name of the file contains the version, because `CFG_FILE` in `config.vhd` is built from the constant `CORE_VERSION`. So a new version starts with a new file, which `make_release.py` puts into the release. The core does not create the file. So tell your users where to put it.
- One test as a user. Load the `.cor` file from the menu of the MEGA65 at least once, with an SD card that you have filled from the release and not from your own folder.
- The way back to MiSTer. Its core will get repairs after your fork. Write down on which version your port is based. To take over a later one, bring it into the untouched branch of the fork, merge it into `develop`, and use your comments at the changed lines to solve the conflicts. If you want only one repair, take that commit alone. The Amiga core did this with four repairs of the chipset. Afterwards the port goes through the phases 2 and 8 to 10 again: the free tools, a build, the log, the timing, a test on the machine.

## Things that break easily

The mistakes that belong to a single phase are described in that phase. Three come back in every phase:

- Never guess the level of an unused input. Look it up in `emu`, because a low active input at 0 is pressed forever.
- Move a menu line and its constants `C_MENU_*` in one commit. A line is a bit, and the machine obeys the bit. The suite `menu-wiring` finds a constant that you have forgotten, and so does the menu checker if the text of the line stands behind it.
- Count the moments of `video_ce_ovl_o` in a visible line when you change a clock, the pixel rate or `VGA_DX`. A wrong number shows only on VGA.

## How to test a change

Nothing here needs Vivado. `python3 run_tests.py <name>` runs one suite in the root of the repository, and `python3 run_tests.py gate` runs all quick ones, which takes about three quarters of an hour. Start the gate in the background, as [Testing](testing.md#the-short-answer) shows.

| Phase | Suite | What it finds | What it does not see |
| --- | --- | --- | --- |
| 2 | none before the files are in the projects: Icarus Verilog for the Verilog files of the machine, GHDL or nvc for the VHDL files | syntax, missing modules, names that are used before they are declared | what only Vivado rejects or builds in another way |
| 3 | `core-vhdl`, `build-tcl`, `core-flicker-free` | a clock that is not the one of `CORE_CLK_SPEED`, a wrong `signoff_main_clk_period`, a constraint with a wrong name, numbers that the MMCM does not allow, a second clock that has nothing to do with the first one or does not reach the other side of the HDMI rate | whether these are the clocks of your machine |
| 4, 5 | `core-vhdl`, `menu-wiring`, `framebuffer_budget` | wrong names, types and widths, a VHDL file that is not in the list, a distance of `video_ce_ovl_o` that is not the one in the table of the suite, a frame buffer of the HDMI scaler that reaches into the memory of the core on R3 | wrong levels, and everything inside Verilog modules |
| 6 | `core-vhdl`, `config-menu`, `menu-rules`, `menu-wiring`, `make-rom`, `bank-depth`, `shortcut-actions`, `qnice-devices`, `shell-session`, `sim-boot` | a Shell that stops at the start or when the menu opens, for example because the menu has more lines than its window, a table `OPTM_GROUPS` that does not have `OPTM_SIZE` entries, a menu that is too large for its memory, a constant `C_MENU_*` that points to the wrong line, a firmware that does not fit, a key that does something else than the list `KEYS` says, drives and ROMs that the firmware does not see as `globals.vhd` has them | whether a setting does the right thing inside of the machine. `menu-wiring` sees only the ports of `mega65.vhd`, and a scenario of your own shows that the Shell sets the right bit |
| 6, new ports of `mega65.vhd` | `board-tops` | a port that one of the four boards does not connect | two ports that are exchanged |
| 7 | `vivado-projects`, `project-vhdl`, `project-verilog` | a file that is missing on one board or everywhere, an unknown file type, wrong names, types and widths in all files, ports that do not fit between VHDL and Verilog | what the design does, and the files in `unchecked.txt` |

For every other change, "You changed X, run Y" in [Testing](testing.md#you-changed-x-run-y) names the suites. For a part of the machine that you wrote yourself, a keyboard translation or a small state machine, a simulation of an hour saves several builds. [Testing](testing.md) shows how to write one.

## Where to read next

- [Starting a new core](../starting-a-core.md): the decisions, the milestones, and the port record.
- [From Quartus to Vivado](quartus-to-vivado.md): what to do with a file that Vivado rejects.
- [Architecture](architecture.md): how the two sides `M2M/` and `CORE/` fit together.
- [Debugging](debugging.md): the black screen.
- [Recipes](recipes.md): what the three cores built for their machines.
- Files to open first: the top file of your MiSTer core, `CORE/vhdl/main.vhd` and `CORE/vhdl/mega65.vhd` of the template, and as finished examples `gbc4mega65: CORE/vhdl/main.vhd` (500 lines, the smallest of the three) and `AExp: CORE/vhdl/main.vhd`. The first one names its Verilog modules with `entity work.`; in your core write a component (Phase 4).
