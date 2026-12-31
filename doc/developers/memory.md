# Memory: block RAM, HyperRAM, SDRAM

A MiSTer core finds its memory on the board that it was written for: a fast SDRAM chip and a large DDR3 memory. The MEGA65 has other memories, so the first job of a port is to decide where each RAM and each ROM of the machine lives. This decision can make a port impossible, so it comes before any code. This chapter is for everyone who makes it or changes it later. It shows what memory there is, how much of it is free, what an access costs, how a core reaches the HyperRAM, and how a file from the SD card gets into any of these memories.

## The three memories

Three terms first. *Block RAM* is memory inside the FPGA, the programmable chip that contains the whole machine. The FPGA of the MEGA65 (an Artix-7 `xc7a200t` on all boards) has 365 blocks of it. *HyperRAM* and *SDRAM* are chips next to the FPGA on the board. They are much larger, but the FPGA has to ask for the data and wait. R3 to R6 are the revisions of the MEGA65 board; R3A counts as R3.

| | Block RAM | HyperRAM | SDRAM |
| --- | --- | --- | --- |
| Boards | all | all | R4, R5, R6 |
| Size | 365 blocks of 4 KB, together 1,460 KB | 8 MB | 64 MB |
| Data width | what you like, up to 36 bits per port of a block | 16 bits | 16 bits |
| First word of a read | one clock after the address, always | 0.1 to 0.2 microseconds if nobody else uses it, up to about 2 microseconds if others do (calculated for R3) | about 0.1 microseconds |
| Further words | one per clock, any address | one per clock of 100 MHz, if they follow each other | one per clock of 100 MHz, if they follow each other |
| Who uses it | QNICE, the menu, the video path, the core | the core, QNICE, and on R3 the HDMI scaler | the HDMI scaler alone |
| Good for | everything that the machine reads or writes in its own rhythm | large things that can wait: disk images, cartridges, memory expansions | the frame buffer of HDMI |

*QNICE* is a small 16-bit CPU inside the FPGA. It runs the *Shell*, the firmware that draws the on-screen menu and reads the SD card. The *HDMI scaler* (`M2M/vhdl/av_pipeline/ascal.vhd`) writes each picture of the core into a memory, the *frame buffer*, and reads it back in the size and at the speed that the HDMI display needs.

A block has 36 Kbit, which is 4.5 KB. The odd half KB are parity bits, which are only of use when your words are 9, 18 or 36 bits wide. With words of 8 or 16 bits a block holds 4 KB, so calculate with 4 KB.

The large difference is in the row "First word of a read". The CPU of an old computer puts an address on its bus and takes the data a fixed time later. Block RAM can do that. The HyperRAM cannot promise it: it is shared, it has to refresh itself, and the answer comes when it comes. So the question for each memory of your machine is not how large it is, but whether its reader can wait.

## How much block RAM is free

The template itself needs at most about 60 of the 365 blocks. The sources show the large parts: 16 blocks for the RAM of QNICE, up to 16 for its ROM, 4 for the *string ROM*, which holds the messages of the firmware ([The firmware](firmware.md#the-string-rom)), and 6 for the four lines of the picture that the HDMI scaler keeps at hand. The text of the menu, the tables of the HDMI filters and a buffer for the SD card need 3 or 4 together. The rest of the 60 is a reserve, because Vivado decides how it packs a memory into blocks. The font of the menu is in *LUTs*, the small logic cells of the FPGA, and so are the two lines that the *scandoubler* stores, the block that sends each line of the machine twice so that a VGA monitor can show the picture. With `VGA_LINEDOUBLER` at `false` in `CORE/vhdl/globals.vhd`, the scandoubler of MiSTer takes five to eight blocks more ([Video](video.md#the-scandoubler)). So about 300 blocks, 1.2 MB, are free for your core. More is possible, but tight, as the Amiga core below shows. Only the report of a build has the exact number. Build the demo core first, the small game that the template contains in the place of a real machine: of its own it has only two small RAMs, at most one block each, so this line of the report shows what the template takes:

```
grep "Block RAM Tile" CORE/CORE-R3.runs/impl_1/mega65_r3_utilization_placed.rpt
```

Add up what your machine needs before you start: main memory, video memory, every ROM, and also the small RAMs inside the MiSTer core, in 4 KB blocks and rounded up for each memory. Three cores show what the sum means:

| Core | In block RAM | In the HyperRAM |
| --- | --- | --- |
| Game Boy Color (gbc4mega65) | the cartridge ROM of up to 1 MB (256 blocks), 128 KB of cartridge RAM, a boot ROM of 4 KB | nothing. The demo core and this core tie the HyperRAM port to `'0'` |
| Amiga 500 (AExp) | 1 MB of main memory, in two halves that are called Chip RAM and Slow RAM, and 256 KB of ROM with the operating system (Kickstart): together 320 blocks | three disk images of up to 934,912 bytes |
| Commodore 64 (C64MEGA65) | 64 KB main memory, 512 KB as a cache for cartridge banks, all ROMs, the buffers of the drives | a cartridge file of up to 3,047,424 bytes, two disk images of 819,200 bytes, 512 KB of a memory expansion |

The Amiga core is the upper limit. Its 320 blocks and the needs of `M2M/` are together a little more than the chip has: the build uses 364 or 365 blocks and makes the rest from logic. The memory also decided what this core can be: an Amiga 500 with 1 MB of RAM fits, an Amiga 1200 with its 2 MB does not.

**A full FPGA does not say that it is full.** When a design asks for more blocks than there are, Vivado, the program that turns the VHDL into the configuration of the FPGA, makes the rest from LUTs (such memory is called LUTRAM). It reports this only as a warning, `Synth 8-5835`. The build goes on, needs thousands of LUTs more, and may miss its timing in a place that has nothing to do with memory. So look for this warning in the log when your core uses most of the free blocks. In such a core each new buffer goes into the HyperRAM or, if it is small, into LUTRAM on purpose.

These questions lead to a place for each memory:

1. Does its reader need the data at a fixed time, in each access? Then it goes into block RAM. Main memory, video memory, the character ROM and the ROM of the operating system are of this kind.
2. Is it large, and can its reader wait? Then it goes into the HyperRAM. A disk image that only the firmware reads is the simplest case.
3. Is it large, and its reader cannot wait, but reads address after address? Then it goes into the HyperRAM with a small read-ahead cache in front of it (see [From the clock of the core to the HyperRAM](#from-the-clock-of-the-core-to-the-hyperram)).
4. Is it large, and its reader cannot wait and jumps? Then you need a cache of your own in block RAM and a way to stop the machine while the cache is filled. The C64 core does this for cartridges, see [When the reader jumps](#when-the-reader-jumps).
5. Is the sum of the first kind larger than what is free? Then the core has to become smaller: less memory for the machine, or an older model of it. Talk to your user before you write any code.

## Block RAM that the firmware can fill

A ROM of your machine often comes as a file on the SD card. Only the firmware can read the card, so the ROM is built as a RAM with two ports: the machine reads at one port, QNICE writes at the other one. The template has a ready block for it, the entity `dualport_2clk_ram` in `M2M/vhdl/2port2clk_ram.vhd`. Each port has its own clock, address, data and write enable, and a read takes one clock. This is the boot ROM of the Game Boy core (`gbc4mega65: CORE/vhdl/mega65.vhd`):

```vhdl
bios : entity work.dualport_2clk_ram
   generic map (
      ADDR_WIDTH        => 12,              -- 4 KB
      DATA_WIDTH        => 8,
      ROM_PRELOAD       => true,            -- load default ROM in case no other ROM is on the SD card
      ROM_FILE          => "../../BootROMs/cgb_boot.rom",
      FALLING_B         => true             -- QNICE reads/writes on the falling clock edge
   )
   port map (
      clock_a           => main_clk,
      address_a         => main_bios_addr,
      q_a               => main_bios_data,

      clock_b           => qnice_clk_i,
      address_b         => qnice_dev_addr_i(11 downto 0),
      data_b            => qnice_dev_data_i(7 downto 0),
      wren_b            => qnice_bios_we,
      q_b               => open
   ); -- bios
```

Port A belongs to the machine, port B to QNICE. Unused inputs have default values, so a RAM that only the machine uses leaves port B away. The demo core has a small RAM of this kind in `CORE/vhdl/demo_rom.vhd`, so its two files, `tdp_ram.vhd` and `2port2clk_ram.vhd`, are already in `CORE/vhdl/tests/static/files.txt`, the list of the quick check that compiles your VHDL without Vivado. Another RAM block of `M2M/`, for example `2port2clk_ram_byteenable.vhd`, has to be added there, behind the files that it uses. The generics:

| Generic | Meaning |
| --- | --- |
| `ADDR_WIDTH`, `DATA_WIDTH` | the RAM has two to the power of `ADDR_WIDTH` words |
| `ROM_PRELOAD`, `ROM_FILE`, `ROM_FILE_HEX` | contents that the RAM has after power-on: a text file with one word per line, binary, or hexadecimal if `ROM_FILE_HEX` is true. Without it the RAM starts with zeros. For the path see below |
| `FALLING_A`, `FALLING_B` | this port works on the falling edge of its clock |
| `LATCH_ADDR_A`, `LATCH_ADDR_B` | the port keeps its address while `do_latch_addr_a` or `do_latch_addr_b` is `'0'`, for machines that take the address away before they read the data. A read then takes two clocks. Data and write enable are not kept, so a write goes to the address that was kept before: use it for ports that only read |
| `RAM_STYLE_SELECT` | what Vivado builds the RAM from: `"block"` for block RAM, `"distributed"` for LUTs, as for the font of the menu, or `"auto"`, the default, with which Vivado decides. A small RAM between two clocks has to be `"block"`, as the one in `demo_rom.vhd` ([From Quartus to Vivado](quartus-to-vivado.md#block-ram-turns-into-logic) has the reason) |
| `MAXIMUM_SIZE` | nothing reads it. A ROM of 40 KB takes the blocks of 64 KB, unless you build it from two RAMs |

A path that starts with `../../` as seen from `M2M/vhdl/`, the folder of the file that opens it, begins in the root of the repository: `../../BootROMs/cgb_boot.rom` above, or `../../CORE/ram_init.hex` in the C64 core. The ROMs of the C64's disk drives have paths of a second kind, which fit the folder of the synthesis run, `CORE/CORE-R3.runs/synth_1`: `../../C64_MiSTerMEGA65/rtl/iec_drive/c1541_rom.mif.hex`. Both kinds are in use on hardware. The log of Vivado has no line about these files: if one is missing, the synthesis stops, and if it is there, Vivado says nothing. The suite `project-vhdl` opens the files of all RAMs that a VHDL file instantiates, so it finds a wrong path there in seconds and without Vivado. It does not see a RAM inside of a Verilog module, like those of the C64's disk drives. A ROM full of zeros, which looks like a dead machine, has another reason: `ROM_PRELOAD` is not `true`, and then nobody opens the file ([Did Vivado read the file?](quartus-to-vivado.md#did-vivado-read-the-file)).

For words that are written byte by byte there is `dualport_2clk_ram_byteenable` in `M2M/vhdl/2port2clk_ram_byteenable.vhd`, one RAM of 8 bits for each byte of the word. Its generics are called `G_FALLING_A` and `G_FALLING_B`. A machine with 16 bits can also use two RAMs of 8 bits directly. The Amiga core does it for its Kickstart ROM, because then the even byte of the file goes into the upper half and the odd byte into the lower half, and the file needs no conversion.

### How QNICE reaches it: devices and windows

QNICE sees all these memories through one small opening. It writes the number of a *device* to its register `0xFFF4` and the number of a *window* to `0xFFF5`. Then the 4,096 addresses from `0x7000` to `0x7FFF` show this part of this device: window 0 is the first 4,096 addresses of the device, window 1 the next ones, and so on. In the VHDL of the core this arrives as an address of 28 bits, 16 bits of window and 12 bits of offset (`qnice_dev_addr_i`), together with `qnice_dev_id_i`, `qnice_dev_ce_i`, `qnice_dev_we_i` and the data. The device numbers below `0x0100` belong to `M2M/`, the numbers from `0x0100` up are yours. The process `core_specific_devices` in `CORE/vhdl/mega65.vhd` is the place where the core connects them. A RAM for a ROM file needs these lines there:

```vhdl
when C_DEV_GB_BIOS =>
   if qnice_dev_addr_i(27 downto 12) = x"0000" then
      qnice_bios_we    <= qnice_dev_ce_i and qnice_dev_we_i;
      qnice_dev_data_o <= x"0000";
   end if;
```

The condition selects window 0. Without it a file that is longer than 4 KB would start again at address 0 and overwrite its own beginning. The firmware writes one byte of the file to each address, in the lower 8 bits of a 16-bit word. [The firmware](firmware.md) explains devices and windows from the side of the program, and [Drives and loading](drives.md) explains how a file gets a menu line or is loaded at the start.

### Why the QNICE port works on the falling edge

QNICE puts out an address on the rising edge of its 50 MHz clock and takes the data on the next rising edge, one clock later. A block RAM needs a clock edge of its own between the two. If it worked on the rising edge as well, the data would come one clock too late. The falling edge lies in the middle, so the answer is there in time. A QNICE port without `FALLING_B => true` returns the data of the address before.

The price is time: the address has only half a clock, 10 ns, to reach the RAM, and the data has 10 ns for the way back. A small RAM does this easily. A large one is spread over the whole chip. The Amiga core once gave QNICE access to its Chip RAM and Slow RAM, 256 blocks, and missed its timing by 0.76 ns on these paths. Two rules follow:

- Give a QNICE port only to a memory that the firmware has to reach. Leave port B of the others away.
- If the firmware only writes a memory, return a constant when it reads, as the lines above do. The Game Boy core does this for its cartridge of 256 blocks, because the way back from all these blocks to QNICE took too long.

### Why the RAM files look clumsy

Vivado recognizes block RAM by the way in which the VHDL is written. If the pattern does not fit, it builds the memory from thousands of LUTs and flip-flops, the single-bit memories of the FPGA, or it stops. `M2M/vhdl/tdp_ram.vhd`, the file inside of `dualport_2clk_ram`, therefore keeps two things that look useless: a clock enable that is always `'1'`, without which Vivado 2021.2 does not find a block RAM, and the function `InitRAM`, which looks like a needless detour to `InitRAMFromFile`, but without it Vivado 2019.2 crashes. Do not tidy them up. After a change in this file, compare the number of blocks in the report before and after.

The file also fixes what a port shows when it writes: the new value, one clock later. Compare this with the RAM that you replace, and also the number of clocks until the data comes. In MiSTer both differ from RAM to RAM: the one in the disk drives of the C64 (`iecdrv_mem`) also shows the new value, but answers after two clocks.

## The HyperRAM

The HyperRAM is a chip of 8 MB. Inside it is *DRAM*: each bit is a tiny charge that leaks away and has to be refreshed all the time. The chip refreshes itself, so you never have to think about it, except that an access has to wait a little longer when it meets a refresh. The chip has only eight data lines, on which it first gets the address and then delivers the data. This makes the start of an access slow and the rest fast: about 10 to 17 clocks of 100 MHz until the first word arrives (counted in the state machine of the controller, not measured), then one word of 16 bits per clock. At full speed that is 200 MB per second.

It follows that you should never ask for single words if you can ask for several. A read of one word takes about 0.15 microseconds, a read of eight words about 0.22. Such a group of words that one request asks for is a *burst*.

The controller in `M2M/vhdl/controllers/hyperram/` does everything that has to do with the chip. The core talks to it over a bus.

### The bus: `hr_core_*`

The bus follows the standard *Avalon Memory-Mapped*. The side that asks is the *master*, the side that answers is the *slave*. The core is the master, and these are its ports in the entity `MEGA65_Core` (`CORE/vhdl/mega65.vhd`). All of them belong to the clock `hr_clk_i` of 100 MHz:

| Port | Meaning |
| --- | --- |
| `hr_core_read_o`, `hr_core_write_o` | "I want to read" and "I want to write". Never both at the same time |
| `hr_core_address_o` | address of the first word, 32 bits |
| `hr_core_burstcount_o` | how many words, 1 to 255 |
| `hr_core_writedata_o` | the word to write |
| `hr_core_byteenable_o` | which half of the word to write: `"01"` bits 7 to 0, `"10"` bits 15 to 8, `"11"` both |
| `hr_core_waitrequest_i` | "not yet": the slave has not taken the request |
| `hr_core_readdata_i` | a word that was read |
| `hr_core_readdatavalid_i` | "`hr_core_readdata_i` holds a word in this clock" |
| `hr_rst_i` | the reset of this clock domain |

The two ports next to them, `hr_high_i` and `hr_low_i`, do not belong to the memory. They tell the core whether it runs too fast or too slow for a picture without tearing ([Video](video.md)).

A read has two halves with nothing fixed between them. First the master puts up its request and holds all its signals still until `waitrequest` is `'0'` at a clock edge: in this clock the request is taken. Some time later the words come, one for each clock in which `readdatavalid` is `'1'`, in the order of their addresses. A read of four words that has to wait two clocks:

```
clock            1    2    3    4    5    6    7    8    9    10
read           ---------------___________________________________
address        <      A      >...................................
burstcount     <      4      >...................................
waitrequest    ----------________________________________________
readdatavalid  _________________________-----_____---------------
readdata       .........................< D0>.....< D1>< D2>< D3>
```

The request is taken in clock 3, the first word comes in clock 6, and the gap after it is allowed. So a master counts the words and never the clocks. In a write burst each word is taken in a clock in which `write` is `'1'` and `waitrequest` is `'0'`. Hold the address and the number of words unchanged until the last word is taken, and do not count them up or down. The memory uses the address of the first word for the whole burst, but `avm_cache` looks at both signals with every word, and the controller at the number. If the number has gone down to 1 at the last word, the controller takes this word for a write of its own and adds a request that nobody asked for (`hyperram_errata.vhd`). A write has no answer: it is done, from the view of the master, when the last word was taken.

The demo core does not use the HyperRAM. It drives all these outputs with zeros at the top of the architecture in `CORE/vhdl/mega65.vhd`. Replace these lines when your core gets its first user.

### Addresses

**The bus counts words, not bytes.** Address 1 is the second word, bytes 2 and 3 of the memory. A machine that works with bytes uses bit 0 of its address to choose the half of the word (`byteenable` for a write, the half of `readdata` for a read) and the other bits as the word address. If you forget it, your data lies twice as far apart as you think and runs into the next region.

**Bit 31 of the address is not a part of the address.** It selects the registers of the chip in place of its memory: the identification and the configuration, in which the controller sets the delay after a reset. A write with bit 31 set changes the configuration, and after that the controller and the chip no longer agree. Calculate addresses with 22 bits, which is exactly the 4,194,304 words of the chip, and fill the upper bits with zeros.

Bits 22 to 30 are passed on to the chip, which has no memory for them. An address behind the end of the 8 MB does not fail. It most likely wraps around to address 0 (nobody has measured it), where the frame buffer of the HDMI scaler is on R3.

### Who shares it

The chip can serve one request at a time, and several masters want it. An *arbiter* decides whose turn it is. The template uses the same small one everywhere, `M2M/vhdl/memory/avm_arbit.vhd`: it has two masters, and when one of them has finished a request, the other one gets its turn. `avm_arbit_general.vhd` builds a tree of it for two, three or four masters. The one at the top is in `M2M/vhdl/framework.vhd`, and it looks different on the boards, because on R4, R5 and R6 the HDMI scaler has the SDRAM for itself:

```
 R3
                                          +---------+
 core (hr_core_*) ----------------------->|         |
 QNICE, device 0x0004 --> avm_fifo ------>| arbiter |--> HyperRAM
 HDMI scaler (frame buffer) ------------->| 3 to 1  |
                                          +---------+

 R4, R5, R6
                                          +---------+
 core (hr_core_*) ----------------------->| arbiter |--> HyperRAM
 QNICE, device 0x0004 --> avm_fifo ------>| 2 to 1  |
                                          +---------+
 HDMI scaler (frame buffer) ------------------------------> SDRAM
```

Your core sees the same port on all four boards. What differs is how long it waits:

- No master has priority. On R3 the scaler gets every second turn while it wants the memory. The core and QNICE share the other turns.
- A turn is a whole request. The scaler asks for 64 words at a time, about 0.8 microseconds. If your request comes just after that, it waits until the burst is over. In the other direction your own long bursts hold up the others. Do not ask for more than about 128 words at once: that is the size of the bursts with which the C64 core copies cartridge banks on R3, next to the scaler.
- The scaler needs much of the bandwidth on R3. A machine that sends 720 x 576 pixels of 3 bytes, 50 times per second, needs 62 MB per second to write them and about as much to read them, together more than half of what the chip can deliver.

A real number: when the C64 core switches to a cartridge bank that is not in its cache, it reads 16 KB from the HyperRAM. This takes about 90 microseconds if the memory is free, and 100 to 115 on R3 with the scaler running. So design for R3, even if your own machine is an R6, and ask somebody with an R3 to test the part of your core that has the least time to wait.

### The map

`CORE/vhdl/globals.vhd` divides the 8 MB between the users. The unit is 4,096 words, which is 8 KB. It is also the size of one window of [device `0x0004`](#device-0x0004-the-whole-chip), through which QNICE sees the HyperRAM word by word, so the same number works for both. A device with one byte per address, like the [mount buffer](#a-region-of-the-hyperram-as-a-target), needs two windows for each unit.

```vhdl
constant C_HMAP_M2M           : std_logic_vector(15 downto 0) := x"0000";     -- Reserved for the M2M framework
constant C_HMAP_DEMO          : std_logic_vector(15 downto 0) := x"0200";     -- Start address reserved for core
```

From `x"0000"` to `x"01FF"`, the first 4 MB, the memory belongs to `M2M/`, that is to the scaler on R3. From `x"0200"` to `x"03FF"`, the second 4 MB, it belongs to the core. Replace `C_HMAP_DEMO` with the regions of your machine. The word address of a region is its number with twelve zero bits appended, for example `X"0" & C_HMAP_DEMO & X"000"` for 32 bits.

This is the map of the C64 core. It shows two habits worth copying:

```
 byte address   unit       size       constant           used by
 0x000000       x"0000"    3 MB       C_HMAP_M2M         frame buffer on R3 (2 MB of it)
 0x300000       x"0180"    2.9 MB     C_HMAP_CRT         file of the simulated cartridge
 0x5E8000       x"02F4"    8 KB       C_HMAP_CRT_GUARD   guard
 0x5EA000       x"02F5"    800 KB     C_HMAP_VD0         disk image of drive 8
 0x6B2000       x"0359"    8 KB       C_HMAP_VD0_GUARD   guard
 0x6B4000       x"035A"    800 KB     C_HMAP_VD1         disk image of drive 9
 0x77C000       x"03BE"    8 KB       C_HMAP_VD1_GUARD   guard
 0x77E000       x"03BF"    512 KB     C_HMAP_REU         memory expansion (REU)
 0x7FE000       x"03FF"    8 KB       C_HMAP_REU_GUARD   guard
 0x800000       x"0400"               C_HMAP_SIZE        end of the chip
```

**A guard behind every region.** One unit of 8 KB behind each region belongs to nobody. In the C64 core without the last guard, a game crashed after a cartridge had saved a part of the C64's memory at the very end of the memory expansion and loaded it back. With the guard it works. Why the core needs it is not proven, and its `globals.vhd` says so ([issue #218 of C64MEGA65](https://github.com/MJoergen/C64MEGA65/issues/218) is open). The theory is that an access can touch more words than you asked for. The read-ahead cache of the next section fetches up to eight words behind the one that its reader wanted, and the controller turns a write of one word into a write of two words, of which the second one changes nothing (`hyperram_errata.vhd`, needed for one revision of the chip). So an access to the last word of a region can reach a few words into the next one. If the theory is right, the guard at the top of the chip matters most, because what follows it is address 0. A guard costs 8 KB, so copy the guards together with the map.

**Sizes that are calculated.** The largest cartridge file that the C64 core accepts is the difference of two of these constants times 8,192. The build script hands this number to the firmware, and the firmware refuses a file that is too large. A limit that is written down in two places will one day differ.

### The frame buffer of the HDMI scaler

The scaler keeps one picture of the core in its frame buffer. The buffer starts at address 0, and its size is a power of two: `VGA_DX` times `VGA_DY`, the columns and lines of the picture, times 3 bytes, rounded up (`RAMSIZE` in `M2M/vhdl/av_pipeline/digital_pipeline.vhd`, `VGA_DX` and `VGA_DY` in `CORE/vhdl/globals.vhd`). `VGA_DY` counts the lines as a VGA monitor gets them, twice as many as a machine with 15 kHz sends. So the demo core, with a picture of 720 x 288 pixels, fills only half of what is calculated here, and an interlaced picture fills all of it.

| `VGA_DX` x `VGA_DY` | Bytes | Frame buffer |
| --- | --- | --- |
| Game Boy core, 512 x 448 | 688,128 | 1 MB |
| demo core and Amiga core, 720 x 576 | 1,244,160 | 2 MB |
| C64 core, 720 x 540 | 1,166,400 | 2 MB |
| more than 699,050 pixels, for example 1024 x 768 | 2,359,296 | 4 MB |

Because of the rounding, a slightly larger picture can double the buffer. On R3 it lies in the HyperRAM, and if it grows into the region of the core, the scaler overwrites the core's data 50 times per second, without any message. So two *assertions* in `CORE/vhdl/mega65.vhd`, conditions that have to be true, watch the size. The first one compares it with `C_HMAP_DEMO`, the start of the core's memory, and counts on R3 only. The second one forbids a frame buffer of more than 8 MB on all boards, because the scaler cannot address more.

**A false assertion stops the build.** Vivado looks at assertions only if `synth_design` runs with the option `-assert`. All four projects of the template have it, and `CORE/build_bitstream.tcl` switches it on if a project has lost it. The synthesis then ends with the text of the assertion, which names the constant to change. This rests on the documentation of Vivado and was not tried with a build of the template. You do not have to wait for a build, though. The suite `core-vhdl` evaluates the assertions with the numbers of your `globals.vhd` in a second, for R3 and for R6. The suite `framebuffer_budget` does the same, and it also tries pictures and maps at the edge of what fits. Run both after each change of the picture or of the map.

Vivado promises this only for conditions about constants. An assertion about a signal is a check for the simulator, so in the template it stands between `-- synthesis translate_off` and `-- synthesis translate_on`, which hide it from the synthesis. Do the same with yours. The suite `build-tcl` names every VHDL file of the projects and of `M2M/vhdl/` in which such an assertion is not hidden.

One switch changes this calculation. With `qnice_ascal_triplebuf_o` at `'1'` the scaler uses three buffers one after the other, 6 MB for the demo core. The demo core and all three reference cores leave it at `'0'`. The assertions count one buffer only, so nothing warns you if you switch it on and the three buffers reach into the memory of your core. On R3 the demo core has 4 MB in front of `C_HMAP_DEMO`, which is too little for its 6 MB. On R4 to R6 the three buffers fit as long as one of them has at most 2 MB, because the scaler can address only 8 MB of the SDRAM and puts the third buffer at twice the size of one.

On R4, R5 and R6 the first 4 MB of the HyperRAM stay empty, because the frame buffer is in the SDRAM. Do not use them if your core is built for R3 as well. If 4 MB are too little for you, look at the size of your frame buffer first: the C64 core starts its own memory at 3 MB, and with a buffer of 2 MB you can start at `x"0100"`.

## From the clock of the core to the HyperRAM

The port of the HyperRAM runs at 100 MHz, your machine runs at a clock of its own. A signal that goes from one clock to another without precautions is sometimes read while it changes ([Clocks and resets](clocks-and-resets.md) explains it). And a machine that waits for each word separately is slow. The folder `M2M/vhdl/memory/` contains blocks for both problems. All of them have the bus of the last section on both sides: ports with `s_avm_` are the slave side, to which a master connects, and ports with `m_avm_` are the master side, which goes on in the direction of the memory. So you can put them in a row like pieces of a pipe:

```
 clock of the core                                          | hr_clk, 100 MHz
                                                            |
 machine --> adapter --> avm_cache --> avm_fifo ------------+--> arbiter --> hr_core_*
             (yours)     (optional)    (crosses the clocks) |    (if the core has
                                                            |     several users)
```

| Block | What it does | When you need it |
| --- | --- | --- |
| an adapter of your own | turns the memory signals of the machine into the bus and adds the start of the region | always |
| `avm_cache` | keeps the last words and reads ahead | when the machine reads address after address |
| `avm_fifo` | carries requests and answers between two clocks. Its words have at least 16 bits | always, unless your logic runs on `hr_clk_i` |
| `avm_arbit`, `avm_arbit_general` | two, or up to four, masters share one port | when several parts of your core use the HyperRAM |
| `avm_decrease` | from wide words to narrow ones. The scaler reads 128 bits at a time, and this block makes eight words of 16 bits of it | when your master has words of 32, 64 or 128 bits |
| `avm_increase` | from narrow words to wide ones | when you connect a memory of your own that is wider than your master |

The demo core uses none of them for itself. So when your core uses one, two lists need it:

- `CORE/vhdl/tests/static/files.txt`, the list of the quick check (suite `core-vhdl`). It needs every file of `M2M/` that your core uses, also the ones that a block uses inside, in the order of their dependencies, under "What the core uses of M2M". For a chain these are `axi_fifo.vhd`, `avm_fifo.vhd`, `avm_cache.vhd`, `avm_arbit.vhd` and `avm_arbit_general.vhd` from `M2M/vhdl/memory/`, in this order. For the mount buffer, the ready device for disk images ([below](#a-region-of-the-hyperram-as-a-target)), they are `axi_fifo.vhd` and `avm_fifo.vhd` from the same folder, then `M2M/vhdl/qnice2hyperram.vhd` and `M2M/vhdl/hyperram_mount_buffer.vhd`. If one is missing, the suite fails with a message like `design unit AVM_FIFO not found in library WORK`.
- The four Vivado projects `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`, with the file type VHDL 2008. Most of these files are there already, because `M2M/` uses them itself. Missing are `avm_cache.vhd`, `avm_increase.vhd` and `hyperram_mount_buffer.vhd`. `avm_increase` also needs `M2M/vhdl/axi_fifo_small.vhd`, which only the projects of R4 to R6 have: add it to R3 and delete its line in `CORE/tests/projects/boards.txt`, the list of files that belong to some boards only.

### `avm_fifo`: crossing the clocks

A *FIFO* is a queue: what goes in first comes out first. If both ends have their own clock, it is a safe way from one clock to the other. `avm_fifo` consists of two of them. One carries whole requests to the memory (address, data, byte enables, length of the burst, read or write), the other one carries the words that were read back to you. The generics that a core sets are the same in all cores:

```vhdl
main2hr_avm_fifo : entity work.avm_fifo
   generic map (
      G_WR_DEPTH     => 16,
      G_RD_DEPTH     => 16,
      G_FILL_SIZE    => 1,
      G_ADDRESS_SIZE => 32,
      G_DATA_SIZE    => 16
   )
```

`G_FILL_SIZE` is the width of two fill counters that nobody reads, so 1 is enough. `G_WR_DEPTH` and `G_RD_DEPTH` are the numbers of places in the two queues. The second one deserves a thought. Nothing can stop the memory once it delivers a burst, and `avm_fifo` cannot refuse a word: if the queue of the answers is full, the word is lost, without any sign. The reader then waits forever for the last word of its burst. The next burst can come in while you are still taking the words of the last one, so `G_RD_DEPTH` has to be at least twice the longest burst that goes through this FIFO.

A FIFO does not make anything faster. It adds a few clocks in each direction.

### `avm_cache`: reading ahead

A machine that asks for word after word and waits for each of them gets one word in 0.2 microseconds or worse. `avm_cache` hides most of this. It keeps one line of `G_CACHE_SIZE` words, 8 in the C64 core and in the Amiga core:

```
 the reader asks for w0:        the cache fetches 8 words with one burst
                                +----+----+----+----+----+----+----+----+
                                | w0 | w1 | w2 | w3 | w4 | w5 | w6 | w7 |
                                +----+----+----+----+----+----+----+----+

 the reader has taken w3:       the second half moves to the front, and
                                the next 4 words are fetched meanwhile
                                +----+----+----+----+----+----+----+----+
                                | w4 | w5 | w6 | w7 | w8 | w9 | wA | wB |
                                +----+----+----+----+----+----+----+----+
```

A word that is in the line comes back in the next clock, and while the reader takes the second half, the cache already fetches what follows. So a reader that goes forward address by address usually waits only for the first word. A reader that jumps gets nothing from it: each jump fetches eight words and uses one.

A write goes straight on to the memory, and if the word is in the line, the line is corrected too. So a read after a write returns the new value. A write burst over words of the line empties the line.

Put the cache on the side of the core, in front of `avm_fifo`. Behind the FIFO each word would have to cross the clocks twice, and the time that the cache saves would be lost again.

The cache makes five demands on what is around it. The header of the file explains them in more detail:

1. The FIFO behind it has twice its size. With 8 words in the cache, `G_RD_DEPTH` is at least 16. With a smaller FIFO a word of the line is lost, and the cache waits forever.
2. Nobody else writes to its region. The cache cannot know that the memory has changed. The Amiga core has the case: the firmware loads a new disk image while the cache still holds words of the old one. The core resets the cache after each change of a disk, and only when no read and no write is on its way.
3. The reader takes the high byte last. The line moves forward when the reader takes a word with the highest byte enable set, because a machine that reads bytes asks for each word twice, low byte first. A reader that only ever sets the low byte enable gets correct data, but no read-ahead. Let it set all byte enables when it reads; the cache returns the whole word in any case.
4. `G_CACHE_SIZE` is an even number, because the line moves by half. An assertion in the file says so, and the suite `core-vhdl` and the build stop at an odd number.
5. It does not belong behind `qnice2hyperram`, the bridge from QNICE to the HyperRAM. A short press of the reset button resets the HyperRAM, but not QNICE. If it comes in the middle of a line, the cache waits forever for the rest of the line and takes no other request. The watchdog of the bridge cannot help then, and QNICE stands still.

### An arbiter of your own

The core has one port to the HyperRAM. If several parts of it need the memory, for example a disk image for each drive and a memory expansion, an `avm_arbit_general` in front of `hr_core_*` brings them together. It runs on `hr_clk_i`, so each user that works with another clock comes out of its own `avm_fifo` first. The signals of all masters are joined into long vectors, and the last one in the line gets number 0. The C64 core has four masters:

```vhdl
hr_arb_write      <= hr_mnt2_write      & hr_mnt_write      & hr_crt_write      & hr_reu_write;
hr_arb_read       <= hr_mnt2_read       & hr_mnt_read       & hr_crt_read       & hr_reu_read;
```

Here the memory expansion (REU) is master 0. The number has nothing to do with priority, all masters take turns. If one of them must not wait long, keep the bursts of the others short, or move data at a time when it is idle: the disk buffers of the C64 only work while a disk is mounted, read or saved.

### A complete chain: the memory expansion of the C64

The C64 core simulates a RAM Expansion Unit (REU), a cartridge with 512 KB of memory that copies blocks between itself and the C64, one byte in each C64 cycle of a microsecond. It fits the HyperRAM well: it is large, and it reads its memory address after address. Its chain has every part of the picture above:

```
 core clock, main.vhd                                 | hr_clk, mega65.vhd
                                                      |
 reu.v ----> reu_mapper ----> avm_cache ----> main2hr_avm_fifo ----> i_avm_arbit --> hr_core_*
 (MiSTer)    bytes to words   8 words                 |              4 masters
```

The adapter `reu_mapper.vhd` shows the work that you have to do yourself. These are its central lines:

```vhdl
-- Limit REU to 512 kB, i.e. 0x80000 bytes.
avm_address_s    <= (X"000" & "00" & reu_addr_i(18 downto 1)) + G_BASE_ADDRESS;
avm_writedata_s  <= reu_dout_i & reu_dout_i;
avm_byteenable_s <= "01" when reu_addr_i(0) = '0' else "10";
avm_burstcount_s <= X"01";
```

Bits 18 to 1 of the byte address become the word address, so the memory cannot grow beyond its region, whatever the program asks for. `G_BASE_ADDRESS` moves it to its place in the map. The byte goes out on both halves of the word, and `byteenable` selects the half that is written. For a read, bit 0 selects the half of the answer. Each request asks for one word: making bursts is the job of the cache.

The REU needs its byte about 60 ns after it has asked for it, which the HyperRAM cannot do. Two things make it work. The cache has the next bytes ready, because a transfer goes forward address by address. And when a program writes a new start address to the REU, `reu_mapper` reads from there at once and throws the answer away, so the first words are in the cache before the transfer starts. If a byte is late in spite of this, the adapter holds the REU back for one cycle of the C64. That is the last and most important part of such a design: decide what the machine does when the data is not there yet.

The files: `C64MEGA65: CORE/vhdl/reu_mapper.vhd`, `reu_mapper_inst` and `avm_cache_inst` in `C64MEGA65: CORE/vhdl/main.vhd`, `main2hr_avm_fifo` and `i_avm_arbit` in `C64MEGA65: CORE/vhdl/mega65.vhd`. [The simulated REU](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/simulated-reu.md) tells the whole story.

### When the reader jumps

An EasyFlash cartridge of the C64 has 1 MB of ROM in 64 banks of 16 KB, 8 KB for each of the two ROM windows of the cartridge port, and the CPU executes code from it. It jumps, and it needs each byte within half a microsecond. A read-ahead cache does not help here. The C64 core therefore copies whole banks into block RAM: 32 banks for each of the two windows. A switch to a bank that is in block RAM costs nothing. For another one the core stops the CPU for about 90 microseconds, copies the bank from the HyperRAM and lets the CPU go on.

The pattern fits every memory that is too large for block RAM and is read in jumps, for example the graphics ROM of an arcade machine:

1. Choose the piece that the machine reuses (a bank, a page of tiles, a sector) and give the block RAM places for several of them.
2. Keep a small table that says which piece lies in which place, and compare all its entries at the same time.
3. If the piece is there, switch the address of the block RAM to its place. If not, replace the oldest one, read the new piece with long bursts and stop the machine meanwhile.
4. Use a block RAM with two clocks. `hr_clk_i` fills it at one port, the machine reads at the other one, and no FIFO is needed for the data.

The code to copy from is `C64MEGA65: CORE/vhdl/crt_cacher.vhd`, and [Simulated cartridges](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/simulated-cartridges.md) explains it.

### Resets inside the chain

A read is a conversation with two halves. If one side is reset between them, it forgets that it was waiting, or the other side forgets that it owes an answer. In both cases the bus stands still, or the next read gets the data of the last one. Three facts help to avoid it:

- `hr_rst_i` comes with every press of the reset button that resets the core, also with the short press that resets nothing but the core. The reset of the HyperRAM is tied to the reset of the core on purpose, because the scaler is reset too and could leave a burst unfinished ([Clocks and resets](clocks-and-resets.md)). QNICE goes on running during a short press.
- `avm_fifo` has two resets. `s_rst_i` empties the queue of the requests, `m_rst_i` empties the queue of the answers. Each has to come from the reset of its own clock: `m_rst_i` gets `hr_rst_i`, and `s_rst_i` gets the reset of the clock on your side. The C64 core and the Amiga core use `main_reset_m2m_i` for a chain that starts in the clock of the core, and `qnice_rst_i` for one that starts at QNICE. Never use a reset there that the machine makes for itself, for example the reset instruction of its CPU: the requests in the queue would vanish and the answers would still come.
- The cache and your adapter are reset together with the machine, so that nobody waits for an answer that a reset has swallowed. An answer that is still on its way can then reach a cache that has started again. Let the machine wait for a moment after a reset before it reads for the first time. The floppy of the Amiga core waits more than a millisecond.

## The SDRAM

The boards R4, R5 and R6 have an SDRAM chip of 64 MB. The HDMI scaler uses it alone, for its frame buffer: the first 2 MB in the demo core. The controller is `M2M/vhdl/controllers/SDRAM/sdram.vhd`, it runs on `hr_clk` like the HyperRAM, and `sdram_gen` in `M2M/vhdl/framework.vhd` decides from the name of the board which memory the scaler gets. A rule in `M2M/MEGA65-R4.xdc` to `M2M/MEGA65-R6.xdc` places the controller next to the pins of the chip, and it finds the controller by its name `i_framework/sdram_gen.sdram_inst`. Keep the two names, because no timing constraint watches these pins. A [sign-off gate](timing-closure.md#the-sign-off-gates) reports a design in which this name does not exist.

What your core gains is time. On these boards it shares the HyperRAM only with QNICE, and nothing that it does with the HyperRAM can disturb the HDMI picture. The port `hr_core_*` and the map are the same on all boards, so there is nothing to change in the core. It gains space only if you give up R3: then the first 4 MB of the HyperRAM are free as well.

R3 and R3A have no SDRAM. A core that needs the shorter waiting times of the newer boards does not run on R3, and most problems of this kind show there first.

**The core has no way to the SDRAM, and neither has QNICE.** `C_CRTROMTYPE_SDRAM` in `CORE/vhdl/globals.vhd` is only a name: the Shell stops with an error message if you use it. If a core for R4 to R6 cannot live without this memory, put an `avm_arbit_general` in front of `sdram_inst` in `framework.vhd` and lead a second port through `MEGA65_Core` and the four files `M2M/vhdl/top_mega65-r3.vhd` to `top_mega65-r6.vhd`. The one of R3 belongs to them, because `MEGA65_Core` and `framework.vhd` are the same on all boards: there the new inputs get constants and the outputs stay open. The controller is simple, and it has limits that the scaler never reaches but another master may:

- The words of a write burst have to come without a gap.
- A burst must stay inside a page of 1,024 words. At the end of the page the chip starts again at the beginning of the same page.
- A read has at most 252 words, a longer one gets no data. A write has at most 255 words.
- A reset lasts at least 256 clocks. The reset button gives 50 ms.

The controller does not check these rules. [The README of its benches](../../M2M/vhdl/tests/sdram/README.md) explains them and says what is known about the times at the pins. The C64 core runs this controller on hardware with a wait after each write that is one clock shorter. The version of the template, with the longer wait that the data sheet of the chip asks for, is simulated and has not run on a board.

## How the firmware loads a file into memory

The Shell loads three kinds of files: ROMs that are loaded at the start, files that the user picks in the menu (cartridges, programs), and disk images. For all three it does the same thing. It selects a device, starts at window 0 (for a ROM that goes straight into the HyperRAM, at the window that you name), and writes the file byte by byte, each byte to an address of its own. After 4,096 bytes it goes on with the next window. It does not know what kind of memory is behind the device. You name the device in `CORE/vhdl/globals.vhd`:

| File | Where the device is named |
| --- | --- |
| ROM that is loaded at the start | `C_CRTROMS_AUTO`: the type `C_CRTROMTYPE_DEVICE`, the device number, mandatory or optional, and the position at which the file name starts in the string `C_CRTROMS_AUTO_NAMES` |
| file from the menu | `C_CRTROMS_MAN`: the type `C_CRTROMTYPE_DEVICE` or `C_CRTROMTYPE_PLAIN`, and the device number |
| disk image of a virtual drive | `C_VD_BUFFER`: one device number for each drive |

In both lists of ROMs the type can also be `C_CRTROMTYPE_HYPERRAM`. Then the second value is a window of the HyperRAM and no device, see [below](#device-0x0004-the-whole-chip).

A target in block RAM is the RAM with two ports from [above](#block-ram-that-the-firmware-can-fill). The two types of a device for a file from the menu differ in one point, see [below](#a-file-from-the-menu-and-the-answer-of-its-device). [Drives and loading](drives.md) has the details of all three.

### A region of the HyperRAM as a target

A disk image is too large for block RAM: a D81 file, the image of a 3.5-inch disk of the C64, has 819,200 bytes, that is 200 blocks for each drive. For a region of the HyperRAM the template has a ready block, the *mount buffer* (`M2M/vhdl/hyperram_mount_buffer.vhd`). It shows QNICE one region of the HyperRAM as a device of its own. On one side it has the QNICE ports of a device, on the other side a master for your arbiter or for `hr_core_*`, and its generic `G_BASE_ADDRESS` is the word address of the region. Inside, it turns the bytes of the Shell into halves of HyperRAM words:

```vhdl
-- Bit 0 of the byte address selects the half of the word, the rest is the word address
qnice_word_address <= std_logic_vector(("00000" & unsigned(qnice_addr_i(27 downto 1))) +
                                       ("0000000000" & unsigned(G_BASE_ADDRESS)));
qnice_byteenable   <= "10" when qnice_addr_i(0) = '1' else
                      "01";
```

So the first byte of the file is in bits 7 to 0 of the first word, the second byte in bits 15 to 8. An adapter that reads the same data for the machine has to use the same order. To add a target you need these things:

1. a region in the map, large enough for the largest file, with its guard;
2. a device number from `0x0100` up and a branch for it in `core_specific_devices`. The branch also has to pass on the wait signal of the block to `qnice_dev_wait_o`, because QNICE has to stand still until the HyperRAM answers;
3. an instance of the mount buffer, connected to your arbiter, and its files in the [two lists of files](#from-the-clock-of-the-core-to-the-hyperram). The header of `hyperram_mount_buffer.vhd` has the lines for `globals.vhd` and `mega65.vhd`;
4. a check of the size in `PREP_LOAD_IMAGE` in `CORE/m2m-rom/m2m-rom.asm`. This is a *callback*: a routine of your core that the Shell calls, here before it loads a disk image or a file from the menu. The block does not know where its region ends. A file that is too large runs through the guard into the next region. For a ROM that is loaded at the start the Shell does not call it: there the branch in `core_specific_devices` has to ignore the windows behind the end of the region (it has two windows for each unit of the map);
5. for a file from the menu, the type `C_CRTROMTYPE_PLAIN`, because the mount buffer has no answer in window `0xFFFF`, see the next section. A disk image of a virtual drive has no type.

**Each region needs its own device number.** The Shell always starts at window 0 of a device of your core, for ROMs as well as for drives. Two drives cannot share one device and use different windows of it.

### A file from the menu, and the answer of its device

A device that is only a memory has the type `C_CRTROMTYPE_PLAIN` in `C_CRTROMS_MAN`. The Shell copies the file into it and is done. Nobody but `PREP_LOAD_IMAGE` can refuse a file then, so check the size there.

For an entry of the type `C_CRTROMTYPE_DEVICE`, copying the file is only the first half. Afterwards the Shell asks the core whether it accepts the file. It does this in window `0xFFFF` of the device, which does not belong to the memory: it writes the size of the file and the status "loaded" there, and then it reads address `0x7010` until it finds a 2 ("accepted") or a 3 ("rejected"). It waits as long as it takes, because a core may want to examine the file first. The demo core does so with the file for its ball: `CORE/vhdl/demo_rom.vhd` accepts it if it has the right length and begins with the right letters ([Drives and loading](drives.md#the-handshake-after-the-copy) explains the device). The smallest possible answer is in the Game Boy core, whose firmware has checked the file before: it accepts as soon as the Shell has written its status (`gbc4mega65: CORE/vhdl/mega65.vhd`):

```vhdl
if qnice_cart_csr_status = C_CRTROM_ST_OK then
   qnice_dev_data_o <= C_CRTROM_PT_OK;
else
   qnice_dev_data_o <= C_CRTROM_PT_IDLE;
end if;
```

The device also has to keep the status that the Shell writes to `0x7000` and to return it there, because the menu reads it again later to show the name of the file.

The mount buffer does not answer, because the whole device is the region. If a file from the menu goes into it, the entry gets the type `C_CRTROMTYPE_PLAIN`. With `C_CRTROMTYPE_DEVICE` the Shell would write its status into a word outside of the region and then wait for a 2 or a 3 that never comes. The menu would stand still, and with it QNICE. If your core has to look at the file before the machine gets it, take the type `C_CRTROMTYPE_DEVICE` and catch window `0xFFFF` in the branch of `core_specific_devices`: give the answer there, and hold the chip enable of the block at `'0'` for this window. The entity `qnice_csr` in `M2M/vhdl/qnice_csr.vhd` has all registers of this window ready, and its output `qnice_csr_o` is `'1'` while QNICE looks at them. `demo_rom.vhd` uses it.

### Device `0x0004`: the whole chip

QNICE can also reach the whole HyperRAM directly, as device `0x0004`. Each address of QNICE is one word of 16 bits. The windows `0x0000` to `0x03FF` are the memory, with the same numbers as in the map. **The windows from `0x8000` up are the registers of the chip,** because the highest bit of the window becomes bit 31 of the address: never write there. The windows between the two do not exist, but nothing stops you from using them: the upper bits are dropped, so window `0x0800` is window `0x0000` again.

The device is good for tests and for firmware of your own that handles words. The Shell itself uses it for a ROM with the type `C_CRTROMTYPE_HYPERRAM`: the entry names the first window, and the ROM lies in the memory from there on. This is the shortest way to a ROM in the HyperRAM, because it needs no device and no instance in your core. It has a price. The Shell writes one byte to each address, so each byte takes the lower half of a whole word, and the file needs twice its size. And nothing keeps the firmware out of the frame buffer or of another region: choose a window behind both, and leave room for the largest file, because a file that is longer runs on into the next region. In `PREP_LOAD_IMAGE` you can check the size of a file from the menu, but nobody checks a ROM that is loaded at the start. For disk images, and for files that should not waste half of the memory, take the mount buffer.

### The bridge and its watchdog

Device `0x0004` and the mount buffer reach the HyperRAM through the same small block, `M2M/vhdl/qnice2hyperram.vhd`. It makes one request of one word from each access of QNICE. A write goes into the queue of `avm_fifo`, and QNICE goes on at once. For a read the block stops the CPU with the wait signal until the answer is there. This is safe as long as the answer comes. After a short press of the reset button it may not come: the press resets the HyperRAM, QNICE runs on, and a read that was on its way is lost. Without help QNICE would then stand still forever: no menu, no keyboard, no saving, until a long press or until the power is switched off.

So the bridge has a *watchdog*. It counts the clocks while QNICE waits, and if no answer has come after 32,768 of them (0.65 ms, far longer than any real access takes), it sends the read again. While the HyperRAM is in reset it does not count, and it starts again at zero. This detail matters: a read that still stands in the queue of `avm_fifo` is not lost, it runs after the reset. A second copy of it would bring a second answer, and QNICE could take that one for the answer to its next read. It would be wrong data without any sign. [Clocks and resets](clocks-and-resets.md#qnice-asks-again-when-an-answer-is-lost) has the details.

The watchdog does not help a write, because QNICE has not waited for it. A write that still stands in the queue runs after the reset, but the last one that had left the queue can be lost, because the HyperRAM may have been in the middle of it. The mount buffer remembers this write and repeats it after the reset, before anything else: a wrong byte in a disk image would go back to the SD card with the next save ([Drives and loading](drives.md#the-mount-buffer)). Device `0x0004` does not repeat it. So load a file again if it goes through this device and there was a reset meanwhile.

If you use `qnice2hyperram` in a block of your own, connect it in the same way as the mount buffer does: `avm_fifo` with `qnice_rst_i` at `s_rst_i` and `hr_rst_i` at `m_rst_i`, and `hr_rst_i` once more, brought into the clock of QNICE with an `xpm_cdc_single`, at the input `m_avm_rst_i` of the bridge. The header of `qnice2hyperram.vhd` has the rules.

## Models for simulation

A chain to the HyperRAM is best tested in a simulator, with a model in the place of the chip. Four files in `M2M/vhdl/memory/` exist for this:

| File | What it is |
| --- | --- |
| `avm_memory.vhd` | a memory with the bus of the HyperRAM. It answers after one clock |
| `avm_rom.vhd` | the same, read only, filled from a binary file |
| `avm_pause.vhd` | a block for the chain that makes the memory slower: `G_REQ_PAUSE` clocks before each request, `G_RESP_PAUSE` clocks before each answer |
| `avm_memory_pause.vhd` | the first and the third one together |

**None of them belongs into a real build.** The memories are arrays as large as the address allows. With the 32 address bits of the HyperRAM bus this is more than any FPGA or simulator has, so give them a small `G_ADDRESS_SIZE` in the bench, for example 12, and connect the lower bits of the address only. Do not add these files to the Vivado projects.

`avm_memory` is polite: it never pauses inside a burst. The real HyperRAM is not. `M2M/vhdl/tests/memory/avm_test_memory.vhd` is the harder test (it needs `avm_test_pkg.vhd` from the same folder). It reports every violation of the bus rules, and it can make the master wait at random moments, answer after a random time and leave gaps in the bursts. You have to ask for that, because by default it is as polite as `avm_memory`: set for example `G_STALL => 30` and `G_GAP => 30` (percent of the clocks) and `G_MAX_LATENCY => 40` (clocks). Use it for a new adapter. `avm_fifo` contains a FIFO of Xilinx that simulators do not have. `M2M/vhdl/tests/stubs/` has a replacement for it, and its `README.md` shows how a bench compiles it.

If the real controller belongs into your bench, `M2M/vhdl/tests/hyperram/hyperram_device.vhd` takes the place of the chip behind `hyperram_ctrl.vhd`. It understands the commands and the write mask on the bus of the chip, and it knows nothing about the electrical timing, the refresh and the registers. `bridge_memory.vhd` in `M2M/vhdl/tests/qnice2hyperram/` shows the complete way from the arbiter to this model.

## Things that break easily

- Do not set bit 31 of a HyperRAM address, and do not write to the windows of device `0x0004` from `0x8000` up, which is the same. It selects the registers of the chip. A write there changes the configuration, and the memory fails until the next reset.
- The bus counts words. A byte address on `hr_core_address_o` puts everything at twice its place.
- Give each instance of `qnice2hyperram` the reset of the HyperRAM at `m_avm_rst_i`. The input has a default value, so nothing reports a missing line, and a press of the reset button can then give QNICE wrong data.
- Hold address and burst count during a whole write burst. The controller looks at the count with every word.
- Keep the guards in the map. The cache and the controller can touch words behind the one that you asked for, and the C64 core crashed without its last guard.
- Keep the picture below the memory of the core. A larger `VGA_DX` or `VGA_DY` can double the frame buffer. The build and the suites `core-vhdl` and `framebuffer_budget` stop then. They evaluate the assertion in `mega65.vhd`, which compares the size with `C_HMAP_DEMO`, so when you rename this constant, change the assertion and `REGION` at the beginning of the script of `framebuffer_budget` in the same step. None of them checks triple buffering, which needs three times the size.
- `G_RD_DEPTH` of the FIFO behind a cache is at least twice `G_CACHE_SIZE`. A smaller FIFO loses words, and the reader waits forever.
- Do not separate the reset of the HyperRAM from the reset of the core. The scaler, the arbiter and the controller each remember who is in the middle of a burst. If only one of them is reset, the others wait for the rest of it ([Clocks and resets](clocks-and-resets.md)).
- A QNICE port works on the falling edge. Without `FALLING_B => true` the firmware reads the data of the address before.
- No QNICE port for a memory that does not need one. In a large memory it costs you the timing.
- Never let the machine count clocks for the HyperRAM. The same read takes ten clocks in one moment and a hundred in the next. Look at `waitrequest` and `readdatavalid`.
- An entry of the type `C_CRTROMTYPE_DEVICE` in `C_CRTROMS_MAN` needs a device that answers in window `0xFFFF`. Without the answer the Shell waits forever. A memory without an answer gets the type `C_CRTROMTYPE_PLAIN`.
- A block of `M2M/` that your core uses belongs into `CORE/vhdl/tests/static/files.txt` and into all four Vivado projects. The quick check fails without the first entry, the build of a board without the second.
- Check the size of a disk image and of a file from the menu before it is loaded, in `PREP_LOAD_IMAGE`. No memory block does it for you.
- Leave `tdp_ram.vhd` as it is. Its odd lines make Vivado build block RAM.

## How to test a change

All commands run in the root of the repository. Most of them need GHDL, a free simulator for VHDL, and some need nvc, another one. [Testing](testing.md) explains the runner.

| Command | What it proves | Time |
| --- | --- | --- |
| `python3 run_tests.py avm_cache` | the cache returns the right data, reads ahead, notices write bursts | about 15 seconds |
| `python3 run_tests.py avm_decrease` | the converter of the scaler works as it should with random requests | about 10 seconds |
| `python3 run_tests.py avm_increase` | the converter to a wider bus waits for late data and survives a broken burst | about 10 seconds |
| `python3 run_tests.py qnice2hyperram hyperram-mount-buffer` | QNICE works with the HyperRAM through the bridge and through the mount buffer: the right data, the right half of each word, no hang after resets at many moments, and no lost byte in the mount buffer. The first suite also runs random instructions on the real CPU of QNICE | two minutes |
| `python3 run_tests.py qnice2hyperram-long` | the same for the bridge, with the start time of the real controller, the real watchdog and more random runs. For a change of `qnice2hyperram.vhd` | about 5 minutes |
| `python3 run_tests.py hyperram-ctrl` | the controller writes and reads the right words in front of a model of the chip, and in a write burst each word has its own byte enables | about 15 seconds |
| `python3 run_tests.py ascal_reset sdram` | the scaler and its frame buffer, in the HyperRAM and in the SDRAM, survive a reset in the middle of a burst. `sdram` also tests the SDRAM controller alone, and on each of the four boards who gets which memory. Needs nvc | one to two minutes |
| `python3 run_tests.py rom-types` | ROMs of all three types arrive in the right device or in the right window of the HyperRAM, at the start and from the menu. The firmware is real, the memories are models. In the group `long` | one and a half minutes |
| `python3 run_tests.py demo-rom` | the device of the demo core takes a file from QNICE into its block RAM, answers the Shell, refuses wrong files, and the core reads the bytes on its own clock. Needs nvc | half a minute |
| `python3 run_tests.py framebuffer_budget` | the assertions about the frame buffer, with your `globals.vhd` and with pictures and maps at the edge of what fits, for R3 and R6. Needs nvc | a few seconds |
| `python3 run_tests.py core-vhdl board-tops vivado-projects` | your VHDL compiles, no assertion in it stops the build, the memory ports are connected on all four boards, and the four Vivado projects list the same files. `core-vhdl` needs nvc. With GHDL alone run `core-vhdl-ghdl`: it compiles the same files but looks at no assertion, so a picture that is too large shows only in the build | under a minute |
| `python3 run_tests.py gate` | all quick suites together, before you hand work over. Start it in the background, as [Testing](testing.md#the-short-answer) shows | about three quarters of an hour |

What no simulation shows: whether Vivado builds block RAM or LUTs from your memory, whether the paths to a large block RAM meet their timing, and how the real chip behaves. Read the lines about `Block RAM Tile` and `Synth 8-5835` after a build. If the read path of the HyperRAM misses its timing by a few hundredths of a nanosecond, the reason is not your code: see [Timing closure](timing-closure.md). For a test on the machine, let the core work with the HyperRAM for a while on an R3, with HDMI switched on, and press the reset button many times while it does. Most faults in this area need a reset at the wrong moment to show themselves.

## Where to read next

- [Clocks and resets](clocks-and-resets.md): the clock domains, how to cross them, what each reset reaches.
- [Drives and loading](drives.md): how disk images get into their buffers and back to the SD card.
- [The firmware](firmware.md): QNICE, its devices and windows, the callbacks.
- [Video](video.md): what the scaler does with its frame buffer.
- [Recipes](recipes.md): features of the three cores that you can copy.
- In the code: `CORE/vhdl/globals.vhd` (the map, the devices), `CORE/vhdl/mega65.vhd` (the ports `hr_core_*`, the process `core_specific_devices`), `M2M/vhdl/framework.vhd` (the arbiter at the top), the headers of `avm_cache.vhd`, `avm_decrease.vhd` and `avm_increase.vhd` in `M2M/vhdl/memory/`, and the headers of `qnice2hyperram.vhd` and `hyperram_mount_buffer.vhd` in `M2M/vhdl/`. The last one shows the lines that a core needs.
- [MJoergen/HyperRAM](https://github.com/MJoergen/HyperRAM) and [MJoergen/SDRAM](https://github.com/MJoergen/SDRAM): the home of the two memory controllers, with their documentation.
