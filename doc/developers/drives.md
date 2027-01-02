# Drives and loading: disk images, ROMs, cartridges

Read this chapter if your core gets data from the SD card: a disk image that the user mounts, a ROM that the machine needs to start, a cartridge, a savegame. It shows the three ways that data can take, follows a mount, a read and a write through all layers, and explains the rules that protect the disk images of your users.

Two terms come up in every section. *QNICE* is the small CPU that the template puts next to your core. The *Shell* is the firmware that runs on it: it draws the menu, shows the file browser and reads the SD card. A MiSTer core expects Linux on an ARM processor to do this work. More about both is in [The firmware](firmware.md), and about the two sides `M2M/` and `CORE/` in [Architecture](architecture.md).

## Three ways from the SD card into a core

QNICE reads the SD card with a FAT32 library in software, byte by byte. That is far too slow to answer a machine that waits for its data. So all three ways have one thing in common: the Shell copies the whole file into a memory first, and the machine works with this copy. The memory is either block RAM, which is inside the FPGA and fast but small, or the HyperRAM, a chip of 8 MB next to it. They differ in who reads the copy, and in whether changes go back to the file.

**A virtual drive.** The user mounts a disk image, and the Shell copies it into a buffer, the *mount buffer*. The disk drive of the MiSTer core asks for blocks of the disk, and the Shell copies each block from the mount buffer to the drive. If the drive changes a block, the change goes into the mount buffer, and the Shell writes it back to the file a little later. The drives 8 and 9 of the C64 core work like this.

```
  +-----------+                +--------------+            +-------------+        +---------------+
  | SD card   | -- mount ----> | mount buffer |-- blocks ->| vdrives.vhd |        | drive of the  |
  | GAME.D64  |                | the image in |            | requests of | <sd_*> | MiSTer core   |
  |           |<- write-back --| HyperRAM     |<- blocks --| the drives  |        |               |
  +-----------+                +--------------+            +-------------+        +---------------+
```

**A ROM or a cartridge.** The Shell copies the file once into a memory of the machine: at the start (the Amiga core loads its Kickstart ROM like this) or when the user picks it in the menu (the cartridge of the Game Boy core, the `.crt` and `.prg` files of the C64 core). Nothing is written back.

```
  +-----------+                +--------------------------+        +-------------+
  | SD card   | --- load ----> | memory of the machine    |        | the machine |
  | kick.rom  |                | block RAM or HyperRAM    | <----> | reads it    |
  +-----------+                +--------------------------+        +-------------+
```

**An engine of the core's own.** The floppy controller of an Amiga does not ask for blocks. It wants the raw magnetic signal of a whole track. So the Amiga core loads its disk images like a ROM, reads and writes the copy with its own VHDL, and writes changed tracks back with its own firmware, which the Shell calls regularly (`HANDLE_CORE_IO`).

```
  +-----------+                +--------------+            +---------------------+
  | SD card   | --- load ----> | image pool   |            | engine of the core  |
  | DISK.ADF  |                | in HyperRAM  | <--------> | in VHDL, serves     |
  |           |<- write-back --|              |            | the machine         |
  +-----------+                +--------------+            +---------------------+
```

Which way fits your core? Look into the MiSTer core that you port. The table names the signals to search for.

| The MiSTer core has | Way | Sections of this chapter |
| --- | --- | --- |
| ports `sd_lba`, `sd_rd`, `sd_wr`, `img_mounted` at its drive | virtual drive | from "The pieces of a virtual drive" to "More than one drive" |
| `ioctl_download`, `ioctl_addr`, `ioctl_dout` for ROMs and cartridges | load into a memory | "Loading ROMs and cartridges" |
| a floppy or tape that talks to the ARM through a channel of its own | your own engine | "Recipes" |

### What the virtual drives are not

A virtual drive connects a MiSTer drive with an image **file** on the SD card. It is no general disk buffer, and it is no path for a physical drive. If a core fills the mount buffer from the floppy drive of the MEGA65 and lets its machine write to it, the Shell tries to write the change back to a file that does not exist, and stops the core with the fatal error `Write disk: File handle is zero.` (issue #76). That stop is intended: the data has no place to go to, and a silent loss would be worse.

A physical drive gets its own controller and its own buffers in the core, and while it is selected, the requests of the drive do not reach `vdrives.vhd`. The section "Recipes" names two cores that do this.

## How the Shell reaches a memory of your core

Everything that the Shell loads, it writes into a *QNICE device*. A device is a memory or a set of registers with a 16-bit number. Your core gives the numbers from `0x0100` upward to its own devices and connects them in the process `core_specific_devices` of `CORE/vhdl/mega65.vhd`. The numbers below `0x0100` belong to the template.

The firmware selects a device and then sees 4096 of its addresses at a time, the *4k window*. The hardware puts window and offset together into one address of 28 bits, which arrives at your device as `qnice_dev_addr_i`. When the Shell loads a file, it writes one byte per address, in the lower 8 bits of the 16-bit data word. So byte `n` of the file is in window `n / 4096` at offset `n mod 4096`, and your device sees address `n`.

Three rules for such a device:

- QNICE reads and writes on the falling edge of its clock. A dual-clock block RAM (`dualport_2clk_ram`) gets `FALLING_A` or `FALLING_B` set to `true` for the port that QNICE uses.
- A device that cannot answer at once, for example because its data is in the HyperRAM, raises `qnice_dev_wait_o` until it can. QNICE stands still meanwhile.
- A device that is smaller than the file has to ignore the addresses behind its end. Otherwise the upper address bits are lost, and the rest of a file that is too long overwrites its beginning.

[Memory](memory.md) explains the memories themselves, and which of them fits which size.

## The pieces of a virtual drive

A virtual drive consists of five pieces, and all of them have to agree:

1. constants in `CORE/vhdl/globals.vhd`: how many drives there are and which devices belong to them,
2. one instance of `M2M/vhdl/vdrives.vhd` for all drives together: the translator between the drives and the Shell,
3. one mount buffer per drive, as large as the largest image that you accept,
4. one menu line per drive in `CORE/vhdl/config.vhd`,
5. the callback `PREP_LOAD_IMAGE` in `CORE/m2m-rom/m2m-rom.asm`, which accepts or refuses the file that the user picked. A *callback* is a routine of your core that the Shell calls at a fixed point.

The demo core of the template has the pieces 1, 2 and 4 for three drives, "Drive X" to "Drive Z". They are connected to nothing: you can mount any file, its name appears in the menu, and its bytes go to a device number behind which there is no memory. This is enough to try the file browser, and a real core replaces it. Each drive has a device number of its own (`C_DEV_DEMO_BUFFER_X`, `_Y` and `_Z`), and a real core needs that, too: with one buffer for two drives, the second disk overwrites the first one, and the Shell saves the mixture to the SD card.

### The constants

This is the C64 core with its two drives (`C64MEGA65: CORE/vhdl/globals.vhd`):

```vhdl
constant C_DEV_C64_VDRIVES       : std_logic_vector(15 downto 0) := x"0101";     -- Virtual Device Management System
constant C_DEV_C64_MOUNT         : std_logic_vector(15 downto 0) := x"0102";     -- RAM to buffer disk images
constant C_DEV_C64_MOUNT2        : std_logic_vector(15 downto 0) := x"0109";     -- RAM to buffer disk images: drive 9 (issue #93)

constant C_VDNUM              : natural := 2;                                          -- amount of virtual drives, maximum is 15
constant C_VD_DEVICE          : std_logic_vector(15 downto 0) := C_DEV_C64_VDRIVES;    -- device number of vdrives.vhd device
constant C_VD_BUFFER          : vd_buf_array := (  C_DEV_C64_MOUNT,
                                                   C_DEV_C64_MOUNT2,
                                                   x"EEEE");                           -- Always finish the array using x"EEEE"
```

`C_VD_DEVICE` is the device number under which the Shell reaches the registers of `vdrives.vhd`. `C_VD_BUFFER` lists the mount buffers in the order of the drives, and the value `x"EEEE"` marks its end. A core without virtual drives sets `C_VDNUM` to 0, `C_VD_DEVICE` to `x"EEEE"` and `C_VD_BUFFER` to `(x"EEEE", x"EEEE")`.

`CORE/m2m-rom/make_rom.sh` reads `C_VDNUM` as well and reserves one file handle per drive in the firmware. A *file handle* is the block of variables with which the FAT32 library remembers an open file. So a new number of drives needs a new build of the firmware. Vivado does that by itself before each synthesis.

### The mount buffer

The buffer is a QNICE device that holds the image, one byte per address, for reading and writing. Only the Shell uses it: the drive never sees it. The C64 core accepts D81 images, the disks of the 3.5 inch drive 1581, with 819,200 bytes. That would be 200 of the 365 block RAMs of the FPGA (RAMB36, 4 KB each) for a single drive, so the images are in the HyperRAM, 100 units of 8 KB in [its map](memory.md#the-map) for each drive. The template has a ready device for this, `M2M/vhdl/hyperram_mount_buffer.vhd`: it turns each byte access of QNICE into an access to a 16-bit word of the HyperRAM. A write waits in a queue while QNICE goes on, and for a read it holds QNICE with the wait signal until the HyperRAM has answered. You need one instance per drive, each with its own device number and its own start address (the generic `G_BASE_ADDRESS`). The header of the file shows the lines for `globals.vhd` and `mega65.vhd`, and [Memory](memory.md#a-region-of-the-hyperram-as-a-target) explains them. Small images fit into a dual-clock block RAM, which is simpler.

The Shell does not know how large your buffer is. It copies the file until the file ends. In the HyperRAM a file that is too large runs into the memory of its neighbor, for example the image of the next drive. Refusing such a file is the job of `PREP_LOAD_IMAGE`.

A short press of the reset button also resets the HyperRAM. QNICE goes on, and the buffer repeats what the reset has cut off. One is a read whose answer was lost. The other one is the last write that the HyperRAM has taken, because the HyperRAM may have been in the middle of it. Without this repeat, one byte of the copy could be wrong, and the next write-back would take it to the card, because it writes the complete image. A buffer that you build yourself needs the same. It does no harm to do a write twice as long as nobody but the buffer writes into its region: a repeated write would undo a newer one of another user. (This was simulated with the controller of the HyperRAM and not tried on hardware.) [Clocks and resets](clocks-and-resets.md#qnice-asks-again-when-an-answer-is-lost) explains what happens in the buffer.

### `vdrives.vhd`: the side of the drive

In a MiSTer core, the module `hps_io.sv` connects the drives with the ARM processor. `vdrives.vhd` has the same signals, so the drive of a MiSTer core can be connected to it directly. The names in the table are those of `hps_io.sv`, except `img_type`: that is an input of the C64 drives (`iec_drive.sv`), so do not expect it in another core. The ports of `vdrives.vhd` add `_o` or `_i`.

| Signal | From | Meaning |
| --- | --- | --- |
| `img_mounted` | Shell | one bit per drive. A short pulse says: your disk has changed, look at the next three signals |
| `img_size` | Shell | size of the image in bytes. 0 means: the disk was taken out |
| `img_readonly` | Shell | write protection. The Shell mounts every image for reading and writing, so this is always 0 |
| `img_type` | Shell | 2 bits that `PREP_LOAD_IMAGE` returned, for drives that know more than one format |
| `sd_rd`, `sd_wr` | drive | one bit per drive: I want to read or write blocks. Stays high until the drive sees `sd_ack` |
| `sd_lba` | drive | number of the first block (*logical block address*), counted from 0 |
| `sd_blk_cnt` | drive | number of blocks **minus one**. 0 means one block |
| `sd_ack` | Shell | one bit per drive: your request is being served. The falling edge ends the request |
| `sd_buff_addr` | Shell | address inside the buffer of the drive, 14 bits |
| `sd_buff_dout` | Shell | data byte for the drive. The name is meant from the view of `hps_io.sv` |
| `sd_buff_wr` | Shell | write enable for this byte |
| `sd_buff_din` | drive | the byte that the drive has at `sd_buff_addr`, when the drive writes |

The size of a block is a property of the drive. The generic `BLKSZ` of `vdrives.vhd` sets it for all drives together: 0 stands for 128 bytes, 1 for 256, 2 for 512 (the default), and so on up to 7 for 16,384. One request may ask for at most 16,384 bytes, because the buffer address has 14 bits.

`drive_mounted_o` is an addition of the template: a level that stays high as long as an image is mounted. The C64 core uses it to hold a drive in reset while it has no disk, if the user has chosen the mode "If mounted" for this drive. `cache_dirty_o` and `cache_flushing_o` belong to the write-back, see "Following a write". Your core needs the first one for its resets.

Four differences to a MiSTer system decide whether an unmodified drive works:

- **The `sd_*` signals run on the clock of QNICE**, 50 MHz, not on the clock of your core. The `img_*` signals, `drive_mounted_o` and the cache signals run on the core clock. In MiSTer, both sides of a drive often share one clock that is called `clk_sys`. In your core, the clock input of the drive that belongs to its `sd_*` side gets `qnice_clk_i`. The buffer between the two sides has to be a RAM with two clocks, and every other signal that crosses inside the drive needs a synchronizer ([Clocks and resets](clocks-and-resets.md)). Search for `clk_sys` in the MiSTer drive before you connect anything: some drives have the two clocks already, others have to be changed.
- **`sd_buff_wr` is long.** QNICE sets it with one write to a register and clears it with another one, so it stays high for many clock cycles. For a RAM this makes no difference. A drive that counts bytes, or that has a FIFO, must react to the rising edge.
- **The acknowledge of a write comes at the end.** On MiSTer `sd_ack` is high while the data travels, in both directions. The Shell does this for a read only. For a write it copies all bytes first and then pulses `sd_ack`. So the drive has to show the right byte on `sd_buff_din` for each `sd_buff_addr` while its `sd_ack` is still low.
- **An answer takes longer.** QNICE copies byte by byte, and while it copies a file from the SD card it does not answer at all. A drive with a timeout of a few milliseconds gives up.

The option "WIDE" of `hps_io.sv`, with 16 bits per transfer, does not exist here, and `img_size` has 32 bits instead of 64.

### `vdrives.vhd`: the side of the Shell

The Shell sees `vdrives.vhd` as a device with two kinds of windows. Window 0 holds the registers that all drives share, window 1 belongs to drive 0, window 2 to drive 1, and so on.

| Window 0 | Register | Windows 1 and up | Register |
| --- | --- | --- | --- |
| `0x0` | `img_mounted`, one bit per drive | `0x0`, `0x1` | `sd_lba`, low and high word |
| `0x1` | `img_readonly` | `0x2` | number of blocks |
| `0x2`, `0x3` | `img_size`, low and high word | `0x3`, `0x4` | `sd_lba` in bytes, low and high word |
| `0x4` | `img_type` | `0x5` | number of bytes |
| `0x5` | `sd_buff_addr` | `0x6`, `0x7` | `sd_lba` as 4k window and offset |
| `0x6` | `sd_buff_dout` | `0x8`, `0x9` | `sd_rd`, `sd_wr` |
| `0x7` | `sd_buff_wr` | `0xA` | `sd_ack` |
| `0x8` | number of drives | `0xB` | `sd_buff_din` |
| `0x9` | block size in bytes | `0xC`, `0xD` | dirty flag, flushing flag |
| `0xA` | `drive_mounted`, one bit per drive | `0xE`, `0xF` | write-back may start, delay in milliseconds |

The registers hang on the device bus of QNICE, in the process `core_specific_devices` of `CORE/vhdl/mega65.vhd`. The demo core has a complete example with its instance `i_vdrives`. The address and the data of the bus go straight to `qnice_addr_i` and `qnice_data_i`, and the branch for the device number connects the rest:

```vhdl
         when C_DEV_DEMO_VD =>
            qnice_demo_vd_ce     <= qnice_dev_ce_i;
            qnice_demo_vd_we     <= qnice_dev_we_i;
            qnice_dev_data_o     <= qnice_demo_vd_data_o;
```

Above the `case`, the process sets `qnice_demo_vd_ce` and `qnice_demo_vd_we` to 0. Keep these defaults when you rename the signals: `vdrives.vhd` takes every write as its own while `qnice_we_i` is 1, so without them a write to another device changes a register of the drives.

The Shell answers a write with a 3 in `0xA` and not with a 1 (`VD_ACK_WR` in `sysdef.asm`). With this value `sd_ack` only goes high if the drive is still waiting with `sd_wr`. A reset may have ended the request while the Shell was copying the block, and the drive would take the late acknowledge for the answer to its next request.

The dirty flag in `0xC` and the output `cache_dirty_o` differ in one point. The flag says that the mount buffer is newer than the file. The output is also `'1'` while the drive has handed in a block that the Shell has not taken yet, which the firmware sees in `sd_wr` (`0x9` in the window of the drive). So the firmware asks both registers when it wants to know what your core sees.

The hardware does the arithmetic (bytes, window, offset), because it costs nothing there and a 16-bit CPU would need many instructions per request.

The firmware knows these registers under names like `VD_LBA_L` in `M2M/rom/sysdef.asm`, and uses them in `M2M/rom/vdrives.asm` and `M2M/rom/shell.asm`. No tool compares the two lists. If you add or move a register, change `vdrives.vhd` and `sysdef.asm` in the same commit, and then run `python3 run_tests.py sim-drive`: it mounts an image, reads, writes and saves with the real firmware on the real `vdrives.vhd`. The numbers of the registers are in the tests as well, so change them there, too: in the benches `vdrives_test.vhd`, `vdrives_transfer_test.vhd` and `vdrives_keep_test.vhd` in `M2M/vhdl/tests/`, and in the model of the drives in `M2M/rom/tests/shell_emu.c`.

### The strobe, the level and the toggle

A mount reaches the drive as a pulse on `img_mounted`, the *mount strobe*. The drive takes size, write protection and type at its rising edge. These three exist once for all drives, so two drives can never be mounted by the same strobe with different images.

`vdrives.vhd` offers the same event in three forms:

```
  the Shell                mount       other image      unmount       mount
  img_mounted_o         ___|--|________|--|_____________|--|__________|--|____________
  drive_mounted_o       ____|----------------------------|_____________|--------------
  img_mounted_toggle_o  ____|-----------|________________|-------------|______________

                           mount            reset       unmount by vdrives.vhd
  reset_core_i          ____________________|-------|_________________________________
  img_mounted_o         ___|--|_________________________|--|__________________________
  drive_mounted_o       ____|----------------|________________________________________
  img_mounted_toggle_o  ____|------------------------------|__________________________
```

The length of the strobe is the time that QNICE needs between two writes to a register. It is not one clock cycle of your core. Some cores need a flag that changes once per event instead of a pulse. If a core built this flag itself by inverting it in every clock cycle in which `img_mounted` is high, the result would be random, because the number of cycles is. For this case there is `img_mounted_toggle_o`: the bit of a drive changes exactly once for each mount and each unmount. Compare it with a registered copy of itself, and a difference is a disk change. No reset clears the bit, only power-on does, because a jump back to 0 would look like a new disk.

A reset of the core (input `reset_core_i`) unmounts every drive that your core does not let [keep its image](#a-drive-that-keeps-its-image-over-a-reset). The second group of waveforms shows how the drive learns about it: a few clock cycles after the reset has ended, `vdrives.vhd` sends a strobe with `img_size` 0 to each drive that had an image. Without this strobe, a drive that keeps running while no disk is mounted would go on reading the old image.

### The menu line

A menu line becomes a mount line by the attribute `OPTM_G_MOUNT_DRV`. In the demo core the text of the first drive is `" Drive X:%s\n"` in `OPTM_ITEMS`, and its entry in `OPTM_GROUPS` is `OPTM_G_Drive_X + OPTM_G_MOUNT_DRV + OPTM_G_START`. The last part belongs to one line of the menu only: the cursor starts there.

The Shell replaces `%s` with `<Mount Drive>`, with the name of the mounted file, or with `<Saving>` while the drive holds data that is not on the SD card yet. The first and the last of these texts are the constants `OPTM_S_MOUNT` and `OPTM_S_SAVING` in `config.vhd`. When everything is saved, the name comes back. The Shell keeps it in a buffer of its own for each drive, so several drives can save at the same time.

The first line with this attribute is drive 0, the second is drive 1. The position alone decides, so exchanging two lines exchanges the drives. Every drive needs its line, and every line needs its drive. With more lines than `C_VDNUM`, the Shell stops with a fatal error as soon as it draws the menu. With fewer lines the error comes later: when a reset unmounts a drive while the menu is open, or after a ROM was loaded. A short test on the machine does not find it, but [the menu checker](menu.md#the-menu-checker) does: `python3 M2M/tools/check_menu.py` compares the number of these lines with `C_VDNUM`. How menu lines and groups work is explained in [The on-screen menu](menu.md).

## Following a mount

The user opens the menu, puts the cursor on a mount line and presses Return. `OPTM_CB_SEL` in `M2M/rom/options.asm` sees that the line belongs to a drive and calls `HANDLE_MOUNTING` in `M2M/rom/shell.asm`. From there:

1. If the drive holds unsaved data, also in a block that it has just handed in, nothing happens. The image stays mounted until it is saved.
2. If the drive has an image and the user pressed Space instead of Return, the Shell unmounts it: a mount strobe with size 0. Return goes on with step 3 and replaces the image, without switching the drive off in between.
3. The Shell opens the file browser. For each file and folder it asks the callback `FILTER_FILES` whether to show it.
4. The user picks a file. The machine was running meanwhile, so the drive may hold unsaved data by now. Then a window "Please wait" says that it is still saving its old disk image, and the mount goes on by itself as soon as everything is on the card. Space, Run/Stop and Return leave the window, and the old image stays. After that `LOAD_IMAGE` opens the file with a file handle that is only used for this check, and asks the callback `PREP_LOAD_IMAGE`. If the core refuses the file, the Shell shows the message of the core, waits for Space and goes back to the file browser.
5. If the core accepts the file, `LOAD_IMAGE` opens it once more, now with the file handle of the drive, and asks the core a second time. This handle stays open as long as the image is mounted, because the write-back needs it. Then the Shell copies the file into the mount buffer, byte by byte, with a progress bar.
6. If the drive has handed in a block while the Shell was copying, this block belongs to the old disk. `SAVE_OLD_DISK` writes it into the old file.
7. `VD_STROBE_IM` in `vdrives.asm` writes size, write protection and type into the registers of `vdrives.vhd`, then sets and clears the bit of the drive in `img_mounted`. The drive sees the strobe and has a new disk. `drive_mounted_o` goes high.
8. The name of the file goes into the menu line.

The machine keeps running during all of this, unless your core pauses it while the menu is open. But in step 5 no drive gets an answer, see "Things that break easily".

### `FILTER_FILES`: what the user sees

The Shell calls `FILTER_FILES` with the name of a file in capital letters (`R8`), a flag for folders (`R9`), the context (`R10`) and the menu group (`R11`), which is the number that `config.vhd` gives to the menu line that opened the file browser. The context is `CTX_MOUNT_DISKIMG` for a disk image and `CTX_LOAD_ROM` for a ROM or a cartridge. The callback returns 0 in `R8` to show the file or 1 to hide it. Only these two values have a meaning, so return no other one. The helper `M2M$CHK_EXT` compares the end of a name with an extension. The C64 core shows `.D64` and `.D81` for its drives, and `.CRT` or `.PRG` depending on the menu group.

Always show folders. Otherwise the user cannot get to files that are not in the root folder.

### `PREP_LOAD_IMAGE`: accept or refuse

The extension of a file says nothing about its content. `PREP_LOAD_IMAGE` gets the open file (`R8`), the context (`R9`) and the menu group (`R10`), and looks at the size and, if necessary, at the first bytes. It returns 0 in `R8` and the image type in `R9`, or an error code in `R8` and in `R9` the address of a message (or 0 for none). The message can be a text in [the string ROM](firmware.md#the-string-rom).

The image type is a number from 0 to 3 that your core defines. It arrives at the drive as `img_type`. The C64 core decides by the size alone (D64 is the image of a disk of the 5.25 inch drive 1541, D81 that of a disk of the 3.5 inch drive 1581):

| Size in bytes | Image | Image type |
| --- | --- | --- |
| 174,848 | D64 with 35 tracks | 0, the drive becomes a 1541 |
| 196,608 | D64 with 40 tracks | 0 |
| 819,200 | D81 | 2, the drive becomes a 1581 |
| anything else | refused | |

Five rules for this callback:

- **Refuse everything that does not fit into the mount buffer.** Nobody else checks it.
- **Leave the read pointer of a disk image at the first byte.** You may read a header, but go back to the start afterwards: `SYSCALL(f32_fseek, 1)` with the file handle in `R8` and the position 0 in `R9` (low word) and `R10` (high word). It returns 0 in `R9`, or an error code. `LOAD_IMAGE` copies from the read pointer to the end, while the write-back writes the buffer to the file from its first byte on. If the buffer started behind a header, the first save would shift the whole file. For a ROM, which is never written back, skipping a header is fine.
- **Do nothing but check.** For a disk image the callback runs twice, once in step 4 and once in step 5, and once more whenever the Shell has to read the file again, because somebody has [touched a card](#when-the-sd-card-changes) at this moment. [Next disk](#next-disk-the-image-that-follows-with-one-key) calls it for each file that it tries, also for one that it does not mount afterwards, and before a [remembered file](#a-disk-that-comes-back-at-the-next-start) is mounted or loaded, the Shell asks once more. So do not remember anything here that is only true for a file that is loaded.
- **Refuse a file that you cannot read.** If a call of the FAT32 library ends with an error that is not the end of the file, return an error code. The controller of the SD card ignores every command after an error until a mount resets it. So the Shell asks the controller behind each refusal (`SDG$REFUSED`) and mounts the card again if it was the reason. If it is still the same card, all drives keep their disks and go on saving, and the file browser starts again in its first folder. If you accept such a file, the Shell reads it itself, and the error stops the core. You cannot see every error: the Shell opens the file before it asks you, and copies it afterwards. [An error while a file is loaded](#an-error-while-a-file-is-loaded) says what the stop costs.
- **Always return a message, and end it without a prompt.** The Shell prints `Error code: ` with your code, then your message, then its own line that asks for Space. Without a message it prints neither and waits for Space all the same, so the user looks at a bare number. Start the message with `\n\n` and end it with `\n`, and the three parts are separated by empty lines.

Why does step 4 use a file handle of its own? The write-back goes through the handle of the drive. If a refused file had already taken over this handle, the old image would still be in the buffer, and the next save of the machine would write it over the file that was refused.

In step 5 the handle of the drive already belongs to the new file when the core is asked. A callback that does nothing but check has accepted this file a moment before, so it can only refuse it now if the SD card has failed in between or is gone. Then the Shell gives the handle of the old file back to the drive, from the copy in `_DIRBR_FH`. If the card is still the same one, the drive goes on with its old disk, as after a refusal in step 4. There is one exception. When somebody touches a card during the copy, the Shell may have to open the file again, and then it asks the core again. If the card fails at this moment, the buffer already has bytes of the new image, and they must not get into the old file. So the core stops with a fatal error, as after every other [read error in the middle of the copy](#an-error-while-a-file-is-loaded).

### Next disk: the image that follows, with one key

Many games come on several disks, one image per disk side, and all of them are in one folder. In the middle of a game the user would have to open the menu, go to the drive and find the right file. The routine `VD_NEXT_DISK` in `M2M/rom/vdrives.asm` needs one key press for it. It mounts the image that follows the mounted one, in the order of the file browser, and after the last image it starts again with the first one. Folders, empty files and files that `FILTER_FILES` hides or `PREP_LOAD_IMAGE` refuses are skipped.

A core calls it in the action of a [keyboard shortcut](menu.md#keyboard-shortcuts). In the demo core this is F10, that is Shift and F9, for "Drive X" (`CORE/m2m-rom/shortcut_keys.asm`):

```
_SCK_NEXT_X     MOVE    SC_NEXT_IN, R8          ; mount it in an invisible menu
                XOR     R9, R9                  ; ..session; R9: virtual drive
                RSUB    SC$SESSION, 1           ; R8: result of VD_NEXT_DISK
```

`SC$SESSION` opens the menu without showing it and runs the routine `SC_NEXT_IN` there. This is necessary because a mount also changes the line of the drive in the data of the menu. `SC_NEXT_IN` calls `VD_NEXT_DISK` with the number of the drive in `R8`, and gets one of these results in `R8`:

| Result | What it means | What the demo core does |
| --- | --- | --- |
| 0 | the next image is mounted, and `R9` points to its name | shows `Drive X:` and the name for a second |
| 1 | the drive has no image | opens the file browser |
| 2 | the folder has no other image that the core accepts | shows `Drive X: no other disk image` |
| 3 | the drive holds unsaved data, also a block that it has handed in while the Shell was reading the folder | shows `Drive X: still saving` |
| 4 | the SD card was changed after the mount, or the folder or a file in it cannot be read | opens the file browser |

With every result but 0, nothing has changed for the drive. A file that cannot be read is not skipped: it gives the result 4 each time, and the user needs the file browser to get past it. An error during the copy has no result, because [it stops the core](#an-error-while-a-file-is-loaded). A mounted image arrives like any other: the Shell shows the progress bar while it copies the file, the drive sees a strobe, and when the user opens the file browser for this drive again, it is in the same folder with the cursor on the new image.

Two rules for a core that uses it:

- **Make the message inside of the session.** The name in `R9` is a part of the list of the file browser and is valid only until the next file operation. `SC_NEXT_IN` copies it with `SC$MSG_START` and `SC$MSG_ADD` into the buffer of the message.
- **Write one action per drive, and check whether the drive is switched on** if the user can switch it off. `VD_NEXT_DISK` does not look at the other drives. If the next image is already in another drive, for example side 2 of a game in the second one, both drives work with a copy of their own and write it back to the same file, and the last one wins. The file browser allows this as well, but with one key it happens more easily.

### A disk that comes back at the next start

The core can remember the image of a drive, and also a cartridge or a ROM, and mount or load it again when it starts. The user switches this on in the menu. [The on-screen menu](menu.md#files-that-the-core-remembers) explains the switch, the callbacks and the window for a file that is gone. Four points concern the drives:

- **The mount comes when the machine runs.** `vdrives.vhd` ignores a mount during a reset that empties the drive, so the Shell mounts the image behind `START_CONNECT`, where it has ended the reset. If your core makes this reset longer, for example with a counter of its own, the mount is lost, and a window says that the file could not be used. Then keep the additional time away from `reset_core_i` of `vdrives.vhd`.
- **A machine that looks for a disk only once, right after its start, can be faster than the Shell.** Starting it again afterwards helps only if this reset does not take the disk out again: let the drive [keep its image](#a-drive-that-keeps-its-image-over-a-reset), or do not lead this reset to `reset_core_i`.
- **A cartridge comes before the disks** if loading it resets the machine. The callback `RMB_SLOT` sets the order.
- **A reset does not bring the disk back.** After a short press of the reset button a drive that does not keep its image is empty, but the core still remembers the image. It comes back when the Shell starts again: after a long press, or when the MEGA65 is switched on.

## Following a read

Example: drive 8 of the C64 core has a D64 image, so it works as a 1541, and a program starts to load from track 17. `BLKSZ` is 1, so a block has 256 bytes.

1. The simulated 1541 needs the whole track. Tracks 1 to 17 have 21 blocks each, so track 17 starts at block 16 x 21 = 336. The drive sets `sd_lba` to 336 and `sd_blk_cnt` to 20, which means 21 blocks, and raises `sd_rd`.
2. `vdrives.vhd` calculates what the Shell needs: block 336 is byte 86,016 of the image, and that is window 21, offset 0. 21 blocks are 5,376 bytes.
3. The Shell calls `HANDLE_IO` all the time, in its main loop and in the loops that wait for a key. `HANDLE_IO` finds `sd_rd` of drive 0 set and calls `HANDLE_DRV_RD`.
4. `HANDLE_DRV_RD` sets `sd_ack` of this drive. For each of the 5,376 bytes it reads the mount buffer, writes `sd_buff_addr` and `sd_buff_dout`, and sets and clears `sd_buff_wr`. All drives get the same byte stream. Only the drive whose `sd_ack` is high stores it.
5. It clears `sd_ack`. The falling edge tells the drive that its track is complete.

```
  machine          drive                  vdrives.vhd                   Shell            mount buffer
     |----- load --->|                         |                          |                    |
     |               |-- sd_rd, sd_lba = 336 ->|                          |                    |
     |               |                         |<----- any request? ------|                    |
     |               |                         |----- drive 0, read ----->|                    |
     |               |                         |<------ sd_ack = 1 -------|                    |
     |               |<------ sd_ack = 1 ------|                          |                    |
     |               |                         |                          |<--- next byte -----|
     |               |                         |<-- address, byte, wr ----|                    |
     |               |<-- sd_buff_*, 5,376 x --|                          |                    |
     |               |                         |<------ sd_ack = 0 -------|                    |
     |               |<------ sd_ack = 0 ------|                          |                    |
     |<---- data ----|                         |                          |                    |
```

`vdrives.vhd` sets no time limit for a request. The drive keeps `sd_rd` high until it is served, and the machine waits for the drive as it would wait for a slow mechanical one. Whether the drive itself gives up after some time, you find in its source.

## Following a write: the write-back cache

The machine saves a file, and the drive writes a block. The way back has two halves. The first one is as fast as a read and ends in the mount buffer. The second one brings the change to the SD card, and it starts later.

1. The drive sets `sd_lba` and `sd_blk_cnt` and raises `sd_wr`. From this moment on its bit of `cache_dirty_o` is `'1'`, the output with which `vdrives.vhd` tells your core that data is not saved yet.
2. `HANDLE_IO` sees the request and calls `HANDLE_DRV_WR`. For each byte it sets `sd_buff_addr`, reads `sd_buff_din` and writes the byte into the mount buffer. Then it pulses `sd_ack`, and the drive is done.
3. The acknowledge of a write sets the *dirty flag* of the drive in `vdrives.vhd`. Dirty means: the mount buffer is newer than the file. The flag also starts a delay, and every further write starts the delay again. The constant `VD_ANTI_THRASHING_DELAY` in `config.vhd` is its length in milliseconds, for all drives. In the template it is 2000, two seconds.
4. When this time has passed without a write, `vdrives.vhd` reports that the write-back may start. `HANDLE_IO` calls `FLUSH_CACHE`, which goes to the first byte of the file and writes the complete image back, 100 bytes per call. Meanwhile the *flushing flag* of the drive is set, and its bit of `cache_flushing_o` is high. A core can use this output to show that the card is being written, for example with an LED.
5. After the last byte, `FLUSH_CACHE` empties the sector buffer of the FAT32 library (`f32_fflush`) and clears the dirty flag. `cache_dirty_o` goes back to `'0'`.

```
  the machine         saves a file
  sd_wr               _______|-|____|-|___________________________________________________________
  cache_dirty_o       _______|-----------------------------------------------------------------|__
  dirty flag (0xC)    _________|---------------------------------------------------------------|__
  delay                        |-2 s| |--------- 2 s -------|  (the second write starts it again)
  write-back          ______________________________________|----------------------------------|__
  menu line           name     <Saving>                                                        name
  reset of the core   works  held back                                                         works
```

**Why the delay?** Saving one file means several writes: the data, the table of used blocks, the directory. Each of them would stop a write-back that is running and start it again from the beginning, because the part that is already on the card may be out of date. Two seconds of silence are a good sign that the machine has finished.

**Why 100 bytes at a time?** While QNICE writes to the card, it answers no drive. In small pieces, a drive waits for one piece at most. The constant `VD_ITERATION_SIZE` in `config.vhd` sets the size. A D64 image needs 1,749 such calls, a D81 image 8,192.

**Why the complete image?** The mount buffer keeps no record of which parts have changed. For images of a few hundred kilobytes that is fast enough. The Amiga core, whose images have 880 KB, built its own write-back that knows the changed tracks.

A new write in the middle of a write-back stops it. It starts again from the first byte, one delay after the last write.

A mount of the same SD card in the middle of a write-back sends it back to the first byte, too. The mount drops what is in the sector buffer of the FAT32 library, and up to 512 bytes of the image may be waiting there. This happens when the card fails while the Shell opens a [remembered file](#a-disk-that-comes-back-at-the-next-start) or a file that the user has picked: the controller ignores every command after an error until a mount resets it. `FLUSH_CACHE` notices in its next call that the buffer does not belong to its file any more, and writes the complete image again. Nothing is lost, because the image is still in the mount buffer. If the mount finds another card, the drive never writes again, see [When the SD card changes](#when-the-sd-card-changes). (This was tried in the emulator and not with a failing card.)

If your core needs another delay, change `VD_ANTI_THRASHING_DELAY`. With a short delay, a program that saves several files in a row makes the Shell start the write-back again and again. The Shell writes the number into the register `0xF` of each drive once, at its start (`VD_INIT`), when the core is still in reset. So `vdrives.vhd` takes a write to this register during a reset as well, and no reset changes it.

### What the FAT32 library can do

The library can overwrite bytes of a file that exists. It cannot create a file, make one longer or shorter, or delete one. For a disk image this is exactly enough, because its size never changes. It also means that your core cannot make an empty disk: the user copies an empty image onto the SD card. The same holds for savegames and high scores, see "Recipes".

The library has one buffer for one sector of 512 bytes, the buffer of the SD card controller. All open files share it. That is why the Shell writes back one drive after the other. If it took turns, every change of the drive would cost an extra write and an extra read of a sector. And it is why the Shell does not save the settings of the menu while any drive is dirty.

### While a drive holds unsaved data

From the moment in which a drive hands in a block until the end of the write-back, the file on the SD card is not complete. The new data is in the drive first and then in the mount buffer. During this time three things must not happen: an unmount, a mount of another image, and a reset.

The Shell takes care of the first two. `HANDLE_MOUNTING` ignores Return and Space on the line of a dirty drive, and the line shows `<Saving>`. The same holds for a drive that has handed in a block which the Shell has not taken yet: the routine `VD_DIRTY` in `M2M/rom/vdrives.asm` looks at both.

For Space this question is enough, because the unmount follows at once. When a disk is replaced, the file browser and the copy of the new image take time, and the machine may write to the old disk meanwhile. So the Shell looks at the drive two more times:

- **When the user has picked a file.** If there is unsaved data now, `WARN$WAIT_FOR` shows the window "Please wait" until this drive has saved everything. Then the Shell checks that the file is still on the card in the slot. Without the wait the new image would overwrite the data in the buffer, or a write-back that is running would go on with the new image and the old position.
- **When the new image is copied.** From the last question to the end of the copy nobody calls `HANDLE_IO`, so a block that the drive hands in stays where it is. The buffer has the new image already, so this block must not go there. `SAVE_OLD_DISK` in `shell.asm` takes it from the drive and writes it directly into the old file, right before the mount strobe, and it looks once more right behind the strobe. If the block cannot be saved because the card is gone, nothing is written into the new image either, and the window "Unsaved data is lost" names the old one. `LOAD_IMAGE` keeps the file handle of the old image for this in the spare handle `_DIRBR_FH`. So a real machine and the core do the same: what was written before the change of the disk is on the old disk.

If the user picks the file that is mounted already, such a block goes into the new copy as always. [Next disk](#next-disk-the-image-that-follows-with-one-key) shows no window: it answers with the result 3 if there is unsaved data, and the blocks that come during the copy go into the old file as well. (Tested in the emulator, and the block during the copy also in the simulation with the real `vdrives.vhd`, `sim-new-disk`. Not tried on hardware.)

**The reset is the job of your core.** When its input `reset_core_i` goes high, `vdrives.vhd` clears the dirty flag and stops the write-back of each drive that this reset unmounts. ([The next section](#a-drive-that-keeps-its-image-over-a-reset) shows how a drive keeps both.) If that happens in the middle of a write-back, the file on the card is partly new and partly old. The C64 core shows the solution in `C64MEGA65: CORE/vhdl/main.vhd`. It combines the bits of all drives in `cache_dirty_o` of `vdrives.vhd` into one signal:

```vhdl
  prevent_reset     <= '0' when unsigned(cache_dirty) = 0 else '1';
```

The core knows two kinds of resets: a soft reset, for example from a short press of the reset button, and a hard reset, for example from a long press. In its reset process, a soft reset arrives at the machine only while this signal is 0, and a hard reset always. The signal `reset_core_int_n` is active low:

```vhdl
        -- reset_core_n is low-active, so prevent_reset = 0 means execute reset
        -- but a hard reset can override
        reset_core_int_n <= prevent_reset and (not reset_hard_i);
```

Two details make this work:

- `vdrives.vhd` has to get the reset **behind** this gate, the one that the machine really gets. If you connect `main_reset_core_i` directly, as the demo core does, `vdrives.vhd` unmounts the drives and forgets the unsaved data although your machine kept running. The demo core may do that because its drives never write.
- The mount buffer in the HyperRAM must survive as well. A short press of the reset button also resets the HyperRAM side of the template, before your core is asked. So hand the signal to the output `main_prevent_reset_o` of `MEGA65_Core`. The reset manager then ignores a short press as a whole. [Clocks and resets](clocks-and-resets.md) shows the complete chain.

A long press of the reset button (1.5 seconds) still goes through, as an emergency exit. The unsaved data is lost then, and a write-back that was running leaves a mixed file. Tell the user when it is safe: the C64 core makes the drive LED yellow while any drive is dirty (`main_drive_led_col_o`), and its help page says that the user must not switch off, reset or remove the card during this time.

### A drive that keeps its image over a reset

Some users start their machine from the same disk again and again, and some programs reset the machine by themselves. Nobody wants to mount the disk again each time. So `vdrives.vhd` lets your core decide for each drive what a reset does. Two inputs in the clock domain of the core belong to this:

| Input | Meaning |
| --- | --- |
| `unmount_on_reset_i` | one bit per drive. With `'1'`, the default, every reset takes the disk out. With `'0'` the drive keeps its image |
| `reset_hard_core_i` | while it is `'1'` together with `reset_core_i`, every drive is unmounted, whatever the other input says |

A drive that keeps its image hears nothing about the reset. What the Shell has already taken from it stays: the data in the mount buffer is still unsaved data, its bit of `cache_dirty_o` stays `'1'`, and a write-back that is running goes on. **A block that the drive has handed in and that the Shell has not taken yet is lost,** without a message: the reset has to reset the drive as well, and the drive then takes the block back. Most of the time the Shell takes a block within a moment, but while it copies a file, a block can wait for seconds. The drive also accepts a mount in the middle of the reset. In the demo core, `i_vdrives` in `CORE/vhdl/mega65.vhd` has both inputs:

```vhdl
         unmount_on_reset_i   => main_osm_control_i(C_MENU_UNMOUNT),
         reset_hard_core_i    => main_reset_m2m_i,
```

The user decides for each drive, with the menu lines "Unmount X on reset" to "Unmount Z on reset". They are switches and on by default. `C_MENU_UNMOUNT` is the range of these three lines. It counts down, so the first line, the one of drive X, is bit 0. The C64 core has such a line for each of its two drives. A core that does not let the user decide writes `(others => '1')` in the place of the menu bits. `main_reset_m2m_i` goes high when the user holds the reset button for 1.5 seconds, so a long press always empties the drives.

Four rules come with a `'0'`:

- **The same reset has to reset the drive.** If it hits a block that is on its way to the drive, `sd_ack` goes low, and the rest of the block never comes. Only a drive that was reset asks for it again.
- **The drive has to accept a mount strobe while it is in reset,** because the user may exchange the disk at this moment.
- **A drive that waits with a block to be written has to take back `sd_wr` no later than it changes `sd_lba`.** The Shell reads the address of the block and then looks at `sd_wr` once more. If `sd_wr` were still high next to an address that the reset has cleared, the block would go to the beginning of the image.
- **The memory with the image has to survive the reset.** Block RAM and the HyperRAM keep their content. The mount buffer of the template repeats the write that a reset of the HyperRAM has cut off.

A short press of the reset button is ignored while any drive holds unsaved data, also a drive that keeps its image, because the press resets the HyperRAM as well. A reset that your core makes itself is not stopped there, and it costs such a drive the block that waits at this moment. So gate it with `cache_dirty_o`, also when all your drives keep their images: [While a drive holds unsaved data](#while-a-drive-holds-unsaved-data) shows how. (All of this was tested in simulations and in the emulator, not on hardware.)

### When the SD card changes

A file handle says where on the SD card a file is, and so does the *device handle* behind it, the block of variables that `f32_mnt_sd` fills when it mounts the card. If the user exchanges the card, both still point to the old places, and a write would destroy what the new card has there. The hardware does not prevent this: the controller starts a new card by itself and repeats the write.

So as soon as the ROMs of the start are loaded, every access of the Shell to the card goes through a guard, `M2M/rom/sdguard.asm`. It stands in the place of the two functions with which the FAT32 library reads and writes a sector, and it lets a write pass only if the card is still the one of the file. It knows two signs of another card:

- **The other slot is active.** The MEGA65 has two slots, and the template uses one of them at a time: the slot at the back if a card is in it, otherwise the one in the bottom tray, until the user chooses a slot in the file browser with F1 (bottom) or F3 (back). `HANDLE_IO` looks at the active slot in every call.
- **The card in the same slot is another one.** Nobody can exchange a card within a quarter of a second. So if the last access is longer ago, the guard first compares a checksum of three sectors: the one with the serial number of the card, the one with the amount of free space, and the beginning of the root folder.

This is what the user sees when the card of a mounted disk is gone:

| Situation | What the Shell does |
| --- | --- |
| the drive has no unsaved data | unmounts it. The machine sees an empty drive, and the menu shows `<Mount Drive>` |
| the drive has unsaved data | says in a window "Unsaved data is lost" which disk image is not complete now. After Space the drive is empty. While the menu is open, its line shows `<Saving>`, and the window comes when the menu closes or when the user selects a line that mounts or loads something |
| the user presses F1 or F3 while a drive has unsaved data | asks the user to wait until everything is saved. Then it changes the card, and all drives are empty. The user can leave the window and keep the card |
| the card was only taken out of the bottom tray and put back | goes on as if nothing had happened, if the Shell did not need the card while it was out and no computer has changed it. If a drive wanted to save in this time, the card counts as gone for all drives, although it is back: the unsaved data is lost, as in the second row. The same happens when the user has opened the file browser meanwhile. At the back the active slot changes as soon as the card is out, unless the user has chosen this slot with F3, so there the drives have lost their card |
| the card is exchanged, taken out or fails while the Shell opens or copies a disk image or a ROM | stops the core with a fatal error, for example `File selected in the browser not found.` with the error code `EE40`. What the drives have not saved yet is lost, and the file of another drive can stay half new and half old, see [An error while a file is loaded](#an-error-while-a-file-is-loaded) |

Another card in the same slot is noticed when the Shell uses the card the next time: when a drive saves, when the user opens the file browser or picks a file, or when the settings are saved. Until then the machine works with the image in the memory, and the menu still shows its name.

**What the guard does not notice.** If a computer changes a file in a folder without making it longer or shorter, or puts another file of the same size in its place, the three sectors can stay as they were. All D64 images have the same size. A drive that still has the old image then writes it over the new content with its next save. So tell your users: after a card was in a computer, mount the disks again.

**A card that is only touched for a moment** makes the slot change and come back before anybody looks. This resets the controller of the card, and what the firmware reads at this moment is wrong, without an error. The reset leaves a trace in the registers of the controller, and the guard looks for it. The Shell then does its work again: it reads the sector, the settings or the complete image once more, asks the core once more whether it accepts the file, or starts the write-back from the beginning. One moment is left: the few microseconds in which the firmware uses an entry of the table that says where the parts of a file are (the FAT). After a reset in this moment the card can count as gone. If a drive is saving, its unsaved data is lost, and the window from above says so. If the Shell is copying a file, the core stops with a fatal error, with the damage that [An error while a file is loaded](#an-error-while-a-file-is-loaded) describes.

**A Shell that is busy** for more than a quarter of a second in the middle of a sector, for example because `HANDLE_CORE_IO` of your core takes long, cannot check the card any more: the check needs the sector buffer, and the sector is waiting there. So it drops the sector, and the write-back starts again from the first byte, because the image is still complete in the mount buffer. From then on each call writes a complete sector and not 100 bytes, so the write-back comes to its end, no matter how slow the core is.

Two variables tell your firmware about the card. `VD_SDGEN` is a number that changes whenever the card is gone and whenever a card is mounted. `SD_CHANGED` is 1 from the moment in which the card is gone until the next one is mounted. The Shell mounts a card for the drives, the files of the menu and the file browser only with `SDG$MOUNT`. Do the same, because a plain `f32_mnt_sd` on `HANDLE_DEV` takes the guard out of the device handle, without a message.

(All of this was tried in the emulator with two images of SD cards, which were compared byte by byte. A real exchange of cards has not been tried.)

### A file that your core opens itself

A core can need a file of its own, for example a table or the high scores. Open it through `HANDLE_DEV`, the device handle of the Shell, also if you only read it. Do this in `PREP_START`, `OSM_SEL_PRE`, `OSM_SEL_POST` or `SC_KEY`, because the file browser is closed there. These are the steps, and [High scores and savegames](recipes.md#high-scores-and-savegames) has the lines for the first two:

1. **Ask `SDG$CHECK`.** With the carry flag 1, the card is mounted and still in its slot. With 0, call `WAIT_FOR_SD`, `FB_RE_INIT` and `SDG$MOUNT`, and go on only if `R9` is 0. `FB_RE_INIT` makes the file browser forget its list, which it keeps for the next visit. After the mount this list belongs to the card before: if the user picks a file from it, the Shell stops with a fatal error (`EE20`).
2. **Give `f32_fopen` the complete path,** beginning with `/`. Without it, the library looks in the folder that the user has opened last. That folder stays the active one, whatever file you open.
3. **Read the file to its end in the same call of your callback.** A file that stays open can read from another card, without an error. The guard compares the card in the slot with the one that was mounted last, and the file handle still has its place on the card before. If you keep the file open, compare `VD_SDGEN` and ask `SDG$CHECK` before you read on, as for [a file that you write](#recipes).
4. **Look whether somebody has touched a card while you were reading.** Then a part of the bytes is wrong, also without an error. Call `SDG$BEGIN` before `f32_fopen` and `SDG$WAS_RESET` behind the last byte, and start again if it returns the carry flag 1.
5. **Stop at the first error,** and go on without the file or show a message. Behind an error, `f32_fread` can return wrong bytes without another one.

**In all other callbacks, never call `SDG$MOUNT` or `FB_RE_INIT`.** `HANDLE_CORE_IO` and `FILTER_FILES` also run while the file browser is open, and `PREP_LOAD_IMAGE` runs while the Shell loads a file. `SDG$MOUNT` sets `SD_CHANGED` back, so the Shell does not notice that the list on the screen belongs to the card before, and the next file that the user picks stops the core (`EE20`). `FB_RE_INIT` deletes the context, and `PREP_LOAD_IMAGE` gets a 0 in `R9` in place of `CTX_MOUNT_DISKIMG`. So ask only `SDG$CHECK` there. If it returns the carry flag 0, give up, and open the file later in one of the four callbacks above. In `PREP_LOAD_IMAGE`, also leave out the two calls of step 4. When the Shell loads a file, it looks for a touched card itself: it calls `SDG$BEGIN` before it opens the file, and after a reset of the controller it asks `PREP_LOAD_IMAGE` again. An `SDG$BEGIN` of your code would delete the sign that it looks for.

**Never open a file through `CONFIG_DEVH`, the device handle of the settings file.** The guard also watches this handle, if there is a settings file on the card, but it is made for the Shell alone. Four things go wrong with it:

- **A read while a drive saves destroys a sector of its disk image,** without a message. The SD card controller has one sector buffer for everybody, and the FAT32 library remembers the owner of its content for each device handle on its own. So a read through `CONFIG_DEVH` does not see that a drive has half a sector in there. It overwrites the bytes, and the Shell then writes the mixture into the image. The other way round, a file that your core keeps open can read on in bytes that the Shell has loaded for another file. Through `HANDLE_DEV`, the library first writes what a drive has in the buffer. The Shell itself saves the settings only while no drive has unsaved data.
- **The guard can switch it off.** Then `f32_fopen`, `f32_fseek` and `f32_fread` end with an error, mostly with `SDG_ERR_CARD` (`0xEE40`), and the settings are not saved any more. This happens when the guard finds another card or none, when the Shell sees the active slot change, also for a moment, when the user presses F1 or F3 in the file browser, when the card fails, and when a sector for this handle is written too late: more than a quarter of a second after the last access, or after somebody has touched a card. It stays so until the next start, also with the right card in the slot. There is one exception: when the Shell mounts the card again after an error (`SDG$AGAIN`) and finds the card with the settings, the handle works again. The settings can stay off all the same. Through `HANDLE_DEV`, step 1 above mounts the new card.
- **A write can get lost without an error.** The bytes that are in the buffer when one of these things happens are dropped, and `f32_fflush` returns 0. You get an error only if `f32_fseek` or `f32_fwrite` has to read a sector first.
- **A second mount takes the guard out.** Never call `f32_mnt_sd` for this handle. The Shell still has the place of the settings file on the old card, and the next save of the settings can destroy a file on the new one.

If the card has no settings file, nobody guards `CONFIG_DEVH`, and after a change of the card a core reads from the other one.

(This was tried in the emulator with two images of SD cards: the steps in each of the four callbacks, with the same card and with another one, and in `PREP_START` also with a card that is touched while the core reads. Three things are only read in the source: what `SDG$AGAIN` does to `CONFIG_DEVH`, a mount in `FILTER_FILES`, and the two calls of step 4 in `PREP_LOAD_IMAGE`.)

### An error while a file is loaded

The Shell opens the file that the user has picked, asks `PREP_LOAD_IMAGE`, and copies the file. A sector that cannot be read, or a card that is exchanged, taken out or fails, can hit each of these steps. Only an error that your callback meets before the copy begins, and answers with a refusal, does no harm. Every other one is a fatal error, up to the last byte of the copy: `File selected in the browser not found.` when the file is opened, `Unkown error while loading disk image` (spelled like this) during the copy.

A fatal error ends the Shell for good. The machine runs on, but nobody calls `HANDLE_IO` any more, so this happens to the drives:

- **What they have not saved yet is lost,** also a block that waits for the Shell.
- **If another drive is in the middle of its write-back, its file stays half new and half old.** A write-back takes many calls of `HANDLE_IO`, stands still while a file is copied, and goes on afterwards. After a fatal error it never goes on: the file has the new image up to this place and the old one behind it, and the rest of the new one is lost in the memory. Before a disk image is mounted, the Shell waits only for the drive that gets it, so only the old file of this drive is complete.

Before a cartridge or a ROM the Shell waits for all drives. So no write-back is running then, and only blocks that come during the load are lost, unless you have [taken out this wait](#a-load-that-resets-the-machine).

What you can do about it:

- **Tell your users to pick a disk only when no drive shows `<Saving>`,** and to keep copies of their disk images. Nothing on the screen names the damaged file afterwards.
- **In an action that calls `VD_NEXT_DISK`, ask `VD_ANY_DIRTY` first,** and show a message instead of mounting while it returns with the Carry flag set. `VD_NEXT_DISK` itself asks only its own drive.
- **Or let the Shell wait for all drives when the user has picked a disk image, too.** Take the line `MOVE R7, R9` with the comment "only this drive" out of `HANDLE_MOUNTING`. The user then also waits for a drive that has nothing to do with the new disk. The text `WRN_WAIT_MOUNT` in `M2M/rom/warnings.asm` speaks of "this drive", so change it as well. And in the suite `mount-wait` three sessions expect that the Shell does not wait for the other drive: `unsaved data of the other drive`, `300 blocks without a break` and `a write during the restore`. They fail then, although every file is right. Change what they expect.

(The fatal error, the half new file and the wait for all drives were tried in the emulator, with errors at the opening and at the first byte of the copy.)

## More than one drive

All drives share one instance of `vdrives.vhd`. Set `C_VDNUM`, list one buffer per drive in `C_VD_BUFFER`, and add one menu line per drive. Each drive also takes two buffers of `OPTM_DX + 2` words from the memory of the menu, one for the text of its line and one for the name behind `<Saving>`: `python3 M2M/tools/check_menu.py` says whether they fit ([The firmware](firmware.md#the-menu-heap)), and whether the menu has as many lines for drives as `C_VDNUM` says. The variables of a drive need some RAM of the firmware as well. If there are so many drives that it gets too small, `make_rom.sh` stops and says by how much you have to lower `HEAP_SIZE`. Two more points need care.

### The order of SystemVerilog arrays

Most MiSTer drives are written in SystemVerilog, and they have one element per drive in ports like this one (`NDR` is the number of drives):

```
output reg [31:0] sd_lba[NDR],
output reg  [5:0] sd_blk_cnt[NDR],
output reg  [N:0] sd_rd,
```

`sd_rd` is a vector, and it can be connected to a VHDL vector as usual. `sd_lba[NDR]` is an *unpacked array* with the ascending range `0` to `NDR-1`. When Vivado connects it to a VHDL array, it matches the elements from the left. If the VHDL side is declared with `downto`, the leftmost element is the one with the highest number, so drive 0 gets the block number of drive 1 and the other way round. With a single drive nobody notices the mistake.

The cure is a VHDL signal with an ascending range and a copy, element by element. From `C64MEGA65: CORE/vhdl/main.vhd`:

```vhdl
  signal   iec_sd_lba_sv       : vd_vec_array(0 to G_VDNUM - 1)(31 downto 0);
  signal   iec_sd_blk_cnt_sv   : vd_vec_array(0 to G_VDNUM - 1)( 5 downto 0);
  signal   iec_sd_buf_dout_sv  : vd_vec_array(0 to G_VDNUM - 1)( 7 downto 0);
```

```vhdl
  iec_sd_order_gen : for i in 0 to G_VDNUM - 1 generate
    iec_sd_lba(i)          <= iec_sd_lba_sv(i);
    iec_sd_blk_cnt(i)      <= iec_sd_blk_cnt_sv(i);
    iec_sd_buf_data_out(i) <= iec_sd_buf_dout_sv(i);
  end generate iec_sd_order_gen;
```

The drive is connected to the signals that end with `_sv`, `vdrives.vhd` to the others, which are declared with `downto`. All three unpacked ports need this: `sd_lba`, `sd_blk_cnt` and `sd_buff_din` (issue #57).

### Different block sizes

`BLKSZ` holds for all drives. If your drives think in different sizes, take the smallest one and convert at the others. The C64 core works with 256 bytes. Its 1581 asks for sectors of 512 bytes, so `iec_drive.sv` doubles its `sd_lba` and sets its `sd_blk_cnt` to 1, which means two blocks.

A drive can ask for up to 64 blocks at once (`sd_blk_cnt` is 63), as long as they are no more than 16,384 bytes. With the default of 512 bytes that makes 32 blocks.

## Loading ROMs and cartridges

For everything that is only read by the machine there is a simpler way than a virtual drive: the Shell copies the file into a memory of your core and is done. It happens in one of two ways, and both are lists in `CORE/vhdl/globals.vhd`.

| | Automatic | Manual |
| --- | --- | --- |
| List | `C_CRTROMS_AUTO` | `C_CRTROMS_MAN` |
| When | once, before the machine leaves its reset | when the user picks a file in the menu |
| File | a fixed path on the SD card | any file that your callbacks accept |
| Checks | none | `FILTER_FILES`, `PREP_LOAD_IMAGE` |
| Afterwards | the machine starts | a handshake with your device, if its type is `C_CRTROMTYPE_DEVICE` |

Both hold at most 16 entries.

### Automatic loading at the start

An Amiga does not start without its Kickstart ROM, and this ROM is protected by copyright, so it cannot be part of the core. The user puts the file on the SD card, and the Amiga core loads it before the machine starts (`AExp: CORE/vhdl/globals.vhd`):

```vhdl
constant KICK_ROM_NAME           : string := "/amiga/kick.rom" & ENDSTR;
constant KICK_ROM_NAME_START     : std_logic_vector(15 downto 0) := x"0000";

constant C_CRTROMS_AUTO_NUM      : natural := 1;                                       -- Amount of automatically loadable ROMs and carts, maximum is 16
constant C_CRTROMS_AUTO_NAMES    : string  := KICK_ROM_NAME;
constant C_CRTROMS_AUTO          : crtrom_buf_array := ( C_CRTROMTYPE_DEVICE, C_DEV_AMIGA_KICK,
                                                         C_CRTROMTYPE_MANDATORY, KICK_ROM_NAME_START,
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"
```

An entry has four values:

1. the type of the target: `C_CRTROMTYPE_DEVICE` for a QNICE device of your core, or `C_CRTROMTYPE_HYPERRAM` for the HyperRAM. (There is a third type, `C_CRTROMTYPE_PLAIN`. In this list it means the same as the first one, see [A plain ROM in the menu](#a-plain-rom-in-the-menu).)
2. the device number. For the HyperRAM it is the first 4k window of the ROM, so `x"0234"` stands for the word address `0x0234000`,
3. `C_CRTROMTYPE_MANDATORY` or `C_CRTROMTYPE_OPTIONAL`,
4. the position of the file name inside `C_CRTROMS_AUTO_NAMES`.

All file names are in one string, each with `ENDSTR` at its end. With more than one file, calculate the positions with `'length`, as the Game Boy core does with its two names. Nothing checks these numbers.

If a **mandatory** file is missing, the Shell shows its name in a fatal error message and stops. If an **optional** file is missing, the Shell writes `FAILED` to the serial console and goes on. The array `CRTROM_AUT_LDF` in the firmware holds a 1 for each file that was loaded. The C64 core looks at it in its callback `PREP_START`, which the Shell calls once at the start, after the automatic loading: JiffyDOS, a faster disk system for the C64, needs a new system ROM for the computer and at least one for the drives. If they are not there, the core switches the menu back to the standard ROMs.

An optional file needs something to replace. The Game Boy core has a free boot ROM in the bitstream, and the file on the SD card overwrites it. Its device is the simplest one possible, a RAM that takes bytes (`gbc4mega65: CORE/vhdl/mega65.vhd`):

```vhdl
         when C_DEV_GB_BIOS =>
            if qnice_dev_addr_i(27 downto 12) = x"0000" then
               qnice_bios_we    <= qnice_dev_ce_i and qnice_dev_we_i;
               qnice_dev_data_o <= x"0000";
            end if;
```

Look at the condition in the second line. The automatic loading does not ask `PREP_LOAD_IMAGE`, so nobody checks the size of the file. This device has 4 KB and ignores all windows but the first one, so a file that is too long is cut off and does no harm.

A ROM that is too large for block RAM goes into the HyperRAM, in one of two ways. With the type `C_CRTROMTYPE_HYPERRAM` you need no device at all, and each byte of the file takes a whole word of 16 bits, in its lower half. Or you give the ROM a device, the mount buffer of the section "The pieces of a virtual drive", which puts two bytes into each word. In both cases a file that is too long overwrites what lies behind the ROM.

The list is read once, when the firmware starts. After a change on the SD card the user holds the reset button for 1.5 seconds or switches the MEGA65 off and on.

### Loading from the menu

A menu line loads a file if it has the attribute `OPTM_G_LOAD_ROM`. The first line with this attribute belongs to the first entry of `C_CRTROMS_MAN`, the second line to the second entry. An entry has only the first two values of the automatic list, the type and the device or window:

```vhdl
constant C_CRTROMS_MAN_NUM       : natural := 2;                                       -- Amount of manually loadable ROMs and carts, maximum is 16
constant C_CRTROMS_MAN           : crtrom_buf_array := ( C_CRTROMTYPE_DEVICE, C_DEV_C64_PRG,
                                                         C_CRTROMTYPE_DEVICE, C_DEV_C64_CRT,
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"
```

These are the lines `PRG:<Load>` and `CRT:<Load>` of the C64 core. The demo core has two such lines. "ROM" loads another picture for the ball of the game into the device `C_DEV_DEMO_ROM`, and "Paddle" loads colors for the paddle into a plain memory, `C_DEV_DEMO_PADDLE`. `python3 M2M/vhdl/democore/make_ball.py ball.rom paddle.rom` makes a file for each, so you can try all of this in your copy. The way through the firmware is the one of a mount, with the file browser, `FILTER_FILES`, `PREP_LOAD_IMAGE` and the progress bar. The context in the callbacks is `CTX_LOAD_ROM`, and `PREP_LOAD_IMAGE` runs only once, or twice for a remembered file at the start, and once more if somebody [touches a card](#when-the-sd-card-changes) at this moment. It may move the read pointer behind a header that your machine does not want.

`PREP_LOAD_IMAGE` can do more than look at the size. The Game Boy core reads the header of the cartridge there: it refuses files of more than 1 MB, cartridges with a memory controller that the core does not have, and games for the Game Boy Color while the user has selected the old Game Boy. A file that is refused at this point does not touch the machine: the cartridge that is loaded keeps running, its device hears nothing about the attempt, and its name stays in the menu line. The message in `R9` can be a text of the firmware ROM or of [the string ROM](firmware.md#the-string-rom), one that your firmware has put together in the RAM, or 0 for none. Only the address `0x7100` belongs to the message of a device, see the next section.

One thing does change. The Shell opens the new file with the file handle of the menu line (`HNDL_RM_FILES`) before it asks `PREP_LOAD_IMAGE`, so after a refusal this handle belongs to the refused file. A cartridge that is only read does not care. **A core that writes changes back through this handle** would write the data of the old file into the refused one. The Amiga core has such a write-back for its floppy images, and its own Shell writes state 1 of the next section before it asks `PREP_LOAD_IMAGE`. Code that you copy from there relies on this other order. There are two ways to avoid the mistake:

- Keep the old file: make a copy of the handle when a file has been loaded, use only this copy for writing, and make no new one after a refusal.
- Give the old file up: let `PREP_LOAD_IMAGE` write state 1 into the device before it does anything else, if its context is `CTX_LOAD_ROM`. A device that drops its data in this state is then empty after a refused file. These are the instructions. Save `R8` to `R10` around them:

```
                MOVE    <device id>, R8
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    CRTROM_CSR_ST_LDNG, R10
                RSUB    CRTROM_CSR_W, 1
```

### The handshake after the copy

A cartridge file is often more than an image of a ROM. A `.crt` file of the C64 consists of a header and many small packets, and the core has to find out where each bank is before the C64 may start. So after the copy, the Shell hands the file over and waits for an answer.

This is the job of an entry with the type `C_CRTROMTYPE_DEVICE`. The handshake uses window `0xFFFF` of your device, a window that no file ever reaches:

| Offset | Written by | Meaning |
| --- | --- | --- |
| `0x000` | Shell | state of the load: 0 nothing loaded, 1 the copy is running, 2 the load failed, 3 the file is complete. The device has to keep it and return it when QNICE reads it, because the open menu looks at it all the time |
| `0x001`, `0x002` | Shell | size of the complete file in bytes, low and high word. A header that `PREP_LOAD_IMAGE` skipped is included |
| `0x010` | device | answer: 0 idle, 1 still busy, 2 the file is good, 3 the file is bad |
| `0x011` | device | error code |
| `0x012`, `0x013` | device | position of the error in the file, low and high word |
| `0x100` | device | error message, one character per address, ends with 0 |

The order for a load is: the core accepts the file in `PREP_LOAD_IMAGE`, the Shell writes state 1, copies the file, writes the size, writes state 3, and then reads the answer until it is 2 or 3. If it is 3, the user sees the error code and the message and picks another file. At this point the device already has the new file, and the old one is gone. So the menu line shows the name of the bad file, and for the Shell this file counts as loaded: Space on the line can unload it. The error code must not be 0 in this case, because the Shell hands the code on as the result of the load, and there 0 means that all is well: the user would see no message.

The Shell looks at the answer right after it has written state 3. If the answer to the previous file is still there, it counts for the new one. So your device has to go back to the answer 0 as soon as the state is no longer 3.

You do not have to build these registers. `M2M/vhdl/qnice_csr.vhd` has them. The entity has simple signals towards your logic: `qnice_req_status_o` and `qnice_req_length_o` tell you what the Shell wrote, and with `qnice_resp_status_i` and `qnice_resp_error_i` you answer. The generic `G_ERROR_STRINGS` holds the messages, 16 strings of 21 characters each, and the four bits of `qnice_resp_error_i` select one of them. Use the codes 1 to 15 for errors. The output `qnice_csr_o` is high while QNICE accesses window `0xFFFF`. Use it to keep these accesses away from your memory.

`CORE/vhdl/demo_rom.vhd`, the device of the demo core, is a complete example in less than 200 lines: a RAM, an instance of `qnice_csr`, and the answer. A file for the ball has 204 bytes and begins with the letters `BALL`. The device compares these letters while the file comes in, and this is its answer:

```vhdl
      answer <= C_CSR_RESP_IDLE;
      error  <= 0;
      if request = C_CSR_REQ_OK then
         if unsigned(length) /= C_LENGTH then
            answer <= C_CSR_RESP_ERROR;
            error  <= C_WRONG_LENGTH;
         elsif head_ok /= (head_ok'range => '1') then
            answer <= C_CSR_RESP_ERROR;
            error  <= C_WRONG_HEAD;
         else
            answer <= C_CSR_RESP_READY;
         end if;
      end if;
```

`request` and `length` come from `qnice_req_status_o` and `qnice_req_length_o`, and `answer` and `error` go to `qnice_resp_status_i` and `qnice_resp_error_i`. In every other state than 3 the answer is "idle", so the answer to one file never counts for the next one. `head_ok` has one bit for each letter, and the device clears it when a new file begins. A device that has to walk through the whole file starts when `request` becomes `C_CSR_REQ_OK`, and answers `C_CSR_RESP_PARSING` until it is ready. The size could be checked in `PREP_LOAD_IMAGE` as well, and in a real core this is the better place: then a wrong file does not take the place of the old one, and the user does not wait until all of it is copied.

Two files of the C64 core to learn from: `C64MEGA65: CORE/vhdl/prg_loader.vhd` is a small device that writes the file straight into the RAM of the C64. When it sees state 1, it resets the C64 and stops QNICE with the wait signal until the C64 has started. `C64MEGA65: CORE/vhdl/crt_parser.vhd` is a real parser, which walks through a cartridge file in the HyperRAM and returns to the answer 0 when the state changes.

### A plain ROM in the menu

A ROM without a header has nothing to parse. For such a file there are two types without the handshake:

| Type in `C_CRTROMS_MAN` | Second value | The target |
| --- | --- | --- |
| `C_CRTROMTYPE_PLAIN` | device number | a QNICE device that is only a memory, for example a `dualport_2clk_ram` |
| `C_CRTROMTYPE_HYPERRAM` | first 4k window | the HyperRAM, with one byte of the file in each word |

The Shell copies the file and is done. It never touches window `0xFFFF` of such a target, it waits for nothing, and the menu line shows the name of the file. Three things that a device with the handshake can do are then the work of your firmware:

- **`PREP_LOAD_IMAGE` has to check the file, above all its size.** A plain memory cannot refuse a file. The end of one that is too large overwrites the beginning of the ROM, and in the HyperRAM whatever lies behind it.
- **A reset of the machine.** The memory does not know when a load begins and ends. If your machine has to start again with the new ROM, set the reset bit (`M2M$CSR_RESET` in `M2M$CSR`) in `PREP_LOAD_IMAGE` when you accept the file, and clear it in `OSM_SEL_POST`.
- **The unload.** `CRTROM_M_UNLD` only makes the menu line show `<Load>` again, and the ROM stays in the memory. If the machine has to forget it, do this in `UNLOAD_CRTROM`, or let the core look at the bit of the menu line in `main_osm_control_i`, which is `'1'` while the line has a file.

The line "Paddle" of the demo core is an example of all this. Its memory `i_demo_paddle` in `CORE/vhdl/mega65.vhd` is a `dualport_2clk_ram`, and its branch in `core_specific_devices` has two lines:

```vhdl
         when C_DEV_DEMO_PADDLE =>
            qnice_demo_paddle_we <= qnice_dev_ce_i and qnice_dev_we_i;
            qnice_dev_data_o     <= x"00" & qnice_demo_paddle_data;
```

A file for the paddle has 100 bytes, one color for each column. `PREP_LOAD_IMAGE` in `CORE/m2m-rom/m2m-rom.asm` compares the size, both words of it, and refuses every other file with a message. The bit of the menu line tells the game whether it shows the colors. So the paddle gets its old look back as soon as the user unloads the file, although the colors are still in the memory.

With the type `C_CRTROMTYPE_DEVICE` the Shell waits for the answer **without a time limit**. A device of this type that only consists of a RAM breaks in two ways (issue #56). It never answers, so the Shell hangs after the copy. And if it ignores the upper bits of the address, the registers of the handshake are written into the ROM itself. So take the type `C_CRTROMTYPE_PLAIN` for it, or give it the handshake, if only to say "good". The handshake is the better choice when your device has to know that a new file has arrived. With `qnice_csr.vhd` it takes one assignment: set `qnice_resp_status_i` to `C_CSR_RESP_READY` while `qnice_req_status_o` is `C_CSR_REQ_OK`, and to `C_CSR_RESP_IDLE` otherwise. The entity keeps the state and returns it by itself. For the second mistake look at `demo_rom.vhd` once more. Its RAM has 256 bytes, and it only listens to the addresses below 256:

```vhdl
   ram_selected <= '1' when qnice_ce_i = '1' and unsigned(qnice_addr_i(27 downto 8)) = 0 else '0';
```

The Game Boy core has the registers in its own code. It checks its cartridges in `PREP_LOAD_IMAGE` and has no parser, so its device says "good" in state 3 and "idle" in every other state (`gbc4mega65: CORE/vhdl/mega65.vhd`):

```vhdl
                     if qnice_cart_csr_status = C_CRTROM_ST_OK then
                        qnice_dev_data_o <= C_CRTROM_PT_OK;
                     else
                        qnice_dev_data_o <= C_CRTROM_PT_IDLE;
                     end if;
```

The device also keeps the state that the Shell has written to offset `0x000`, here in `qnice_cart_csr_status`, and returns it when QNICE reads this offset. The open menu reads it again and again. With any other value than 3 the Shell takes the ROM for not loaded: the line shows `<Load>`, its bit goes back to 0, and Space opens the file browser instead of unloading the ROM.

`prg_loader.vhd` answers `C_CSR_RESP_READY` all the time. That is enough only for a device that is never unloaded.

A file in the HyperRAM that needs the handshake, for example because a parser walks through it, needs a device of your own that has the registers and passes the data on. The mount buffer of the section "The pieces of a virtual drive" is a good start.

### A load that resets the machine

Many machines have to start again when a cartridge or a program is loaded. Such a reset is a reset like any other: **it must not start while a drive holds unsaved data** (`cache_dirty_o`). There are two ways to get it wrong. The reset of `prg_loader.vhd` is a hard reset, so it passes the gate of the section "While a drive holds unsaved data", and what the drives have not saved is lost. A soft reset is stopped by the gate, and then the new cartridge is in the memory, but the machine has not started again.

**The Shell waits for the drives before it loads.** When the user has picked a file for a line with `OPTM_G_LOAD_ROM`, `HANDLE_MOUNTING` calls `HANDLE_IO`, which also notices a new SD card. Then it asks the routine `VD_ANY_DIRTY` in `M2M/rom/vdrives.asm`, which looks at two things of each drive: at the dirty flag, and at `sd_wr`, because a drive may have handed in a block that the Shell has not taken yet. If one of them is set, a window "Please wait" says that a drive is still saving. It closes by itself when everything is on the SD card. Closing it takes time, and a drive can hand in the next block meanwhile, so the Shell asks once more before the load begins. Space, Run/Stop and Return leave the window without loading. A device of your core cannot do this work: if it stops QNICE with the wait signal until all drives are clean, it waits forever, because QNICE does the write-back as well.

At the end of this wait everything that the drives have handed in is on the SD card, and the Shell does not call `HANDLE_IO` until the file is loaded. **This is the time in which your core has to reset the machine:**

- in the device, when it sees state 1 or when it has parsed the file, as the two devices of the C64 core do (a [plain memory](#a-plain-rom-in-the-menu) cannot do this),
- or in the callback `PREP_LOAD_IMAGE`, if `R9` is `CTX_LOAD_ROM`. Never call `HANDLE_IO` in this callback, also not for a disk image: when the callback runs for the second time, the file handle of the drive points to the new file already, and a write-back would put the old disk into it. For a [remembered file](#a-disk-that-comes-back-at-the-next-start) the callback runs twice at the start, and the first time comes before the wait. The machine is reset twice then. It does no harm if the cartridges and ROMs come before the disks.

`OSM_SEL_POST` is the wrong place to begin a reset. The Shell calls it also when the user has left the file browser or the window without loading, and then a drive may still hold unsaved data.

One case remains, and only your core can take care of it. The machine runs while the file is copied. If it writes to a disk in this time and the drive hands in a block, `cache_dirty_o` of this drive goes to `'1'` at once, although nobody takes the block before the end of the load. A hard reset takes the block away. A gate for soft resets throws the reset away instead, and the machine runs on with the new cartridge and without a reset. So remember such a reset, and do it as soon as all bits of `cache_dirty_o` are `'0'`: after the load the Shell takes the block and saves it, and then the reset follows. The C64 core does this for the change between PAL and NTSC, see `mode_change_reset_proc` in `C64MEGA65: CORE/vhdl/main.vhd`.

If a load does not reset your machine, nobody has to wait. Then write `_HM_SDMOUNTED3S` in place of `_HM_SDMOUNTED3D` in this line of `HANDLE_MOUNTING`:

```
                RBRA    _HM_SDMOUNTED3D, Z      ; yes: all drives
```

A load then goes past the wait, and only looks whether the SD card is still there. Leave the rest of the block as it is, because a new disk image waits there as well. Two suites test the wait and fail without it. Take the entry `load-wait` out of `M2M/rom/tests/suite.json`. For `sd-guard`, from the group `long`, change two places in `M2M/rom/tests/sd_guard_test.py`: take `waits` out of the list `PARTS`, and in the function `firmware_in_ram` take out the entry that begins with `"a load"`. Leave a comma behind the entry that remains there, because without it Python does not see a list with one entry.

### Unloading with Space

Space on the line of a loaded cartridge means "pull it out". Only the core knows what this has to do to the machine, so the Shell asks the callback `UNLOAD_CRTROM` with the number of the ROM in `R8`: the first line with `OPTM_G_LOAD_ROM` is 0. `CRTROM_G_ID` in `M2M/rom/crts-and-roms.asm` finds this number for a menu group. While nothing is loaded, Space opens the file browser like Return, and the callback is not asked. If the callback returns with the Carry flag cleared (`AND 0xFFFB, SR`), Space opens the file browser as well. If your core supports the unload, the callback calls `CRTROM_M_UNLD`, which writes state 0 into the register of the device, and returns with the Carry flag set (`OR 0x0004, SR`). The menu line shows `<Load>` again. The callback of the demo core consists of these two steps, and the ball or the paddle gets its old look back at once.

A device with the handshake has to understand state 0 as "no cartridge" and give the answer 0. `CRTROM_M_UNLD` waits for this answer and gives up after 65,536 reads. The C64 core holds the C64 in reset while the cartridge disappears and starts it again without it. This is again a reset that must not start while a drive holds unsaved data: the Shell does not wait here, so the callback of the C64 core unloads only if no dirty flag is set, and ignores Space otherwise. In your callback, call `VD_ANY_DIRTY` as the last step before the reset. While it returns with the Carry flag set, a drive holds unsaved data, or a block of it still waits for the Shell. Do not unload then, and return with the Carry flag set as well, so that Space does nothing.

## Recipes

Some things around drives belong to one machine, and a core builds them itself. [Recipes](recipes.md) collects such solutions. These are about storage.

**Storage that is no block device.** The Amiga core has no virtual drives (`C_VDNUM` is 0). It loads each disk image through the manual list, serves it with its own VHDL and writes changed tracks back in the callback `HANDLE_CORE_IO`, which the Shell calls in each pass of `HANDLE_IO`. It took over the ideas of the write-back cache: a dirty flag (one per track), a delay of two seconds, small steps, one drive at a time. Its document [floppy-adf.md](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/floppy-adf.md) explains every decision. The code is in `AExp: CORE/m2m-rom/m2m-rom.asm`, routine `FLUSH_ADF_STEP`, and in `AExp: CORE/vhdl/adf_mount_wrapper.vhd`.

**High scores and savegames.** A cartridge with a battery, or an arcade machine that keeps its high scores, needs a small file that is written now and then (issue #46). None of the three cores does this, and [High scores and savegames](recipes.md#high-scores-and-savegames) has a plan for it, step by step.

**When a file may still be written.** [The guard of the SD card](#when-the-sd-card-changes) also watches the files that your own firmware writes in `HANDLE_CORE_IO`, if they were opened through `HANDLE_DEV`, the device handle of the Shell. This includes a copy that you have made of a file handle of the Shell. For the drives the guard repeats what went wrong. It cannot do this for your files, because only your code has their data. So these rules are yours:

- **Remember `VD_SDGEN` when you open the file, and compare it in every call.** After one difference the card is gone: give up the file handle and your copy of the device handle, if you have one, and never use them again. The slot alone is not enough. It can be the old one again, with another card in it.
- **Call `SDG$CHECK` at the beginning of each call in which you write.** It looks whether the card in the slot is still the same, and returns the carry flag 0 if it is not. Then write whole sectors of 512 bytes, and call `f32_fflush` before you return, because all files share one sector buffer.
- **Go to the place in the file in every call.** Call `f32_fseek` and `f32_fwrite` in the same call of `HANDLE_CORE_IO`, not one now and one later.
- **`SDG_ERR_LATE` is not fatal.** `f32_fseek`, `f32_fwrite` and `f32_fflush` end with this error when the guard could not check the card before a sector was written: the last access was more than a quarter of a second ago, or somebody has touched a card. The sector is not on the card. Go back to its beginning and write it again. `FAT32$ERR_CORRUPT_DH` means the same here: the Shell needed the buffer while your data was still in it.
- **The Shell does not know your unsaved data.** Before F1 and F3 it waits for the virtual drives only. When the file browser finds no file, it goes back to the automatic choice of the slot, but not while a drive has a disk image or a ROM from the menu is loaded.

The comment above `HANDLE_CORE_IO` in `CORE/m2m-rom/m2m-rom.asm` has the complete contract. The Amiga core has a guard of its own that compares only the slot (part 1 of its `HANDLE_CORE_IO`, variable `ADF_SD_SLOT`), and it stops at every error of the FAT32 library. Change both when you copy its code.

**The floppy drive of the MEGA65 as a real drive.** Two cores can use the internal floppy drive with real disks. In the C64 core it becomes a 1581 ([The 1581 Book](https://github.com/MJoergen/C64MEGA65/blob/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f/doc/developers/the-1581-book.md), code in `C64MEGA65: CORE/vhdl/physical_1581/`), in the Amiga core any one of its three drives ([hardware-floppy.md](https://github.com/sy2002/AExp/blob/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d/doc/developers/hardware-floppy.md), code in `AExp: CORE/vhdl/physical_fdd/`). Both have a controller of their own for the mechanism, with its own buffers, and neither sends its data through `vdrives.vhd`. The C64 core blocks `sd_rd` and `sd_wr` of a drive while it uses the real mechanism.

## When a mount or a save fails

Connect a serial terminal first ([Debugging](debugging.md#the-serial-console)): the Shell writes each step of a mount to it. The registers of `vdrives.vhd` can be read in the QNICE Monitor, which the same chapter explains.

| What you see | Where to look |
| --- | --- |
| The file browser does not show the file | `FILTER_FILES`. The name arrives in capital letters, so the extension has to be written in capital letters, too |
| An error message after the selection | `PREP_LOAD_IMAGE` refused the file |
| The log ends with `Selected file:` | the copy did not finish. A buffer device that never releases `qnice_dev_wait_o` stops QNICE for good |
| `Mounted disk image for drive #` is in the log, but the machine sees no disk | look at window 0, offset `0xA` (`drive_mounted`), where drive 0 is bit 0. If the bit is 0, the core was in reset during the mount strobe: `vdrives.vhd` ignores a mount during a reset that empties the drive, and the Shell does not notice it. If the bit is 1, follow `img_mounted` and the reset of the drive in your core |
| The machine waits forever at its first access | the drive raised `sd_rd` and did not see `sd_ack`: is its `sd_*` side connected to the QNICE clock? |
| The machine reads, but the data is wrong | `BLKSZ` does not fit the drive, the order of the SystemVerilog arrays with more than one drive, or a buffer RAM that is written on the wrong clock |
| `<Saving>` never appears after a save | `sd_wr` did not arrive, or the drive writes only when its head moves on or its motor stops |
| `<Saving>` never goes away | the machine writes all the time and starts the delay again and again |
| The core stops with `Write disk:` and a reason | the FAT32 library failed although the card is still there. With `File handle is zero.` a drive wrote although no image was ever mounted in it. During a save, a card that was removed or that fails does not stop the core: it brings the window "Unsaved data is lost" |
| The core stops with `File selected in the browser not found.`, or with `SD Card:` and an error while loading | the file has a sector that cannot be read, or the card was exchanged, was taken out or has failed while the Shell opened or copied the file. The code `EE40` means that the card of the file is gone. Check the disk images of the other drives: one that was being saved is half new and half old now, see [An error while a file is loaded](#an-error-while-a-file-is-loaded) |
| A drive is empty all of a sudden | the log says `The SD card is gone. Unmounted virtual drive #`. Somebody has exchanged the card or changed the slot, or the card did not answer, see [When the SD card changes](#when-the-sd-card-changes) |
| "Unsaved data is lost" comes when the user mounts another image, nobody has touched a card, and then all drives are empty | the drive with the new image does not take back `sd_wr` after `sd_ack`. So it hands in the same block again and again when `SAVE_OLD_DISK` collects the last blocks of the old image. At the 256th time (`SOD_ROUNDS` in `shell.asm`) the Shell stops this and treats the card as gone, for all drives |
| The saved data is gone after a reset | nothing holds the reset back while `cache_dirty_o` is set |

## Things that break easily

- **`HANDLE_IO` has to keep running.** It is the only place where a drive gets an answer and where the write-back moves on. A callback or a loop in your firmware that takes long without calling it stops every drive, and the machine stops with them. The Shell itself does it while it copies a file, while it reads a folder, and in some places where it waits: for one second when the file browser sees another card, for a third of a second when an SD card cannot be mounted, for up to two seconds before the first access to the card after the start, and after the load or the unload of a ROM or cartridge until its device has answered.
- **But no `HANDLE_IO` from `PREP_LOAD_IMAGE` on until the image is mounted.** First the file handle of the drive changes to the new file, and a write-back would put the old disk into it. Then, from the copy to the mount strobe, the buffer holds the new image, and the drive still believes that it has the old one. A read that is served now brings the wrong disk, and a block that is taken now lands in the new image. `SAVE_OLD_DISK` can only bring a block into the old file if it still waits in the drive. For the same reason leave the handle `_DIRBR_FH` alone in this time: it has the old file.
- **`vdrives.vhd` and `sysdef.asm` describe the same registers.** The build does not compare them. A register that moved on one side only makes the Shell read something else, without any message. After a change of the registers run `sim-drive`, which has the real firmware and the real `vdrives.vhd`.
- **A reset with a dirty drive destroys data.** Gate the reset of your machine with `cache_dirty_o`, and give `vdrives.vhd` the reset behind the gate. If it gets the reset in front of the gate, it forgets the unsaved data while the machine keeps running.
- **A load or an unload that resets the machine is a reset like any other.** It must not start while a drive holds unsaved data. Before a load the Shell waits for the drives, and your reset has to come before the load ends. If a drive hands in a block during the load, remember the reset and do it when all bits of `cache_dirty_o` are `'0'`. For an unload, ask `VD_ANY_DIRTY` in your callback.
- **Unpacked SystemVerilog arrays arrive in the opposite order** at a VHDL array that is declared with `downto`. Connect them to signals with the range `0 to N-1` and copy element by element. A test with one drive cannot find this mistake, so test with two.
- **A refused file must not touch the mounted drive.** The write-back trusts the file handle of the drive. Whatever changes this handle while the old image is still in the buffer sends the next save into the wrong file.
- **A disk image starts at the first byte of its file.** If `PREP_LOAD_IMAGE` leaves the read pointer somewhere else, reading works and the first save shifts the file.
- **Nobody checks the size but you:** `PREP_LOAD_IMAGE` for mounts and manual loads, the address decoder of the device for automatic loads. A file that is too large overwrites what comes next in the HyperRAM, or its own beginning in a block RAM.
- **A drive without an image must not write.** If no image was ever mounted in it, the core stops with the fatal error `Write disk: File handle is zero.` two seconds later. If one was unmounted, by the user or by a reset, its file handle still exists, and the write goes into that file. Only when the SD card of this file is gone, the Shell forgets what the drive writes.
- **One strobe, one drive.** Size, type and write protection exist once. Never set two bits of `img_mounted` at once for different images.
- **A device of the type `C_CRTROMTYPE_DEVICE` in the manual list has to answer the handshake**, because the Shell waits for it without a limit. It has to take the answer back when the state is no longer 3, otherwise the next file gets the answer of this one. And it has to return the state itself, otherwise the menu shows that nothing is loaded.
- **A change of the SD card empties the drives.** The other card is safe, but unsaved data is lost, with a message. F1 and F3 in the file browser change the card, too, so two drives cannot have images from two cards. A card that was in a computer needs a new mount, because [the guard](#when-the-sd-card-changes) does not notice every change.
- **`CONFIG_DEVH`, the device handle of the settings file, is for the Shell alone.** A core that reads a file through it while a drive saves destroys a sector of the disk image. Open your files through `HANDLE_DEV`: [A file that your core opens itself](#a-file-that-your-core-opens-itself) has the steps and the reasons.
- **Every loop that waits until the drives have saved has to call `SDG$TELL`.** A drive that has lost its card never gets clean by itself, so the loop would wait forever. `WARN$WAIT` and `WARN$WAIT_FOR` do it for you.
- **The number of drives is in four places:** `C_VDNUM`, `C_VD_BUFFER`, the menu lines, and the firmware, which has to be built again.

## How to test a change

Run these suites from the root of the repository. The ones with `sim-` in front of their names, `keep-mounted`, `mount-wait`, `remember-full`, `rom-types`, `sd-guard` and `vdrives-ghdl` belong to the group `long`, which the gate does not run. A `sim-` suite takes about one to eight minutes, `sd-guard` about eleven, `mount-wait` and `remember-full` about six, `keep-mounted`, `rom-types` and `vdrives-ghdl` one and a half. All others belong to the group `gate`. Most of them take a few seconds, `vdrives` 20 seconds, `menu-close`, `hyperram-mount-buffer` and `demo-rom` up to a minute each, and `remember`, `load-wait` and `warnings` one to two minutes.

| You changed | Command | What it checks |
| --- | --- | --- |
| `vdrives.vhd` | `python3 run_tests.py vdrives` | mount toggle, unmount after a reset at every moment around the strobe, a drive that keeps its image while a reset comes at hundreds of random moments of a write and a write-back, block counts for all block sizes, two drives that read and write blocks, when the cache is dirty and when the write-back may start, and that a short press of the reset button does nothing while a block waits for the Shell or is not saved yet. The benches play the firmware. `vdrives` runs with nvc, and `vdrives-ghdl` in the group `long` is the same with GHDL and more random moments |
| `hyperram_mount_buffer.vhd` | `python3 run_tests.py hyperram-mount-buffer` | loads an image byte by byte as the Shell does, reads it back, and reads and writes single bytes in random order. Resets of the HyperRAM come in between, and the words around the region have to stay as they are. A second bench puts the real controller of the HyperRAM behind the buffer, copies a small image again and again, and lets the reset come one clock later each time: no byte may be wrong |
| `HANDLE_MOUNTING` | `python3 run_tests.py mounting mount-wait` | mounting, replacing and unmounting an image, a drive with unsaved data, a refused file and the name in the menu line after it, an empty folder, a new SD card, loading a ROM, and Space on a loaded one. `mount-wait`, in the group `long`, lets the machine write while the user looks for another image and while the Shell copies it: the data arrives in the old file, also with "Next disk". And it lets somebody touch the SD card, or the card fail, while the core looks at the new file: a good file is not refused, and after an error the drive keeps its old disk and its old file |
| `OPTM_CB_SHOW` in `options.asm`, which writes the text of a mount line | `python3 run_tests.py drive-lines` | three drives save in every order, with short and long names, and each line gets its own name back |
| `sdguard.asm`, or a place that mounts the SD card or changes its slot | `python3 run_tests.py load-wait remember sd-guard mount-wait` | the user exchanges the card in every way, before a drive saves and in the middle of it: the other card stays as it is, byte for byte, a window says what is lost, and nothing gets lost when the card was only touched or the Shell was busy. Also a core that writes a file of its own, and one that reads a file through `CONFIG_DEVH` and gets an error when the card is gone. `load-wait` has a few of these sessions, and `remember` the errors of the card. `sd-guard`, in the group `long`, has all of them |
| `VD_NEXT_DISK`, the file browser | `python3 run_tests.py next-disk` | a user mounts images from an SD card and asks for the next one, with the real file browser, loader and FAT32 library |
| `remember.asm`, or a place that calls it | `python3 run_tests.py remember remember-full` | two disks and a ROM come back in the right order, a new disk is remembered although another drive is saving, and what Space takes out is forgotten. When the SD card fails meanwhile, or when the user picks a file that cannot be read and the core refuses it, the other drive loses no data. When somebody touches a card at the start, the settings and the remembered files are right all the same. `remember-full`, in the group `long`, starts a core several times, with files that are gone, refused or unreadable, with paths of 255 and 256 characters, and with another SD card |
| `CRTROM_M_UNLD`, `CRTROM_G_ID` | `python3 run_tests.py crt-unload` | the unload, also with a device that never answers and with a plain memory |
| `CRTROM_INIT`, `CRTROM_AUTOLOAD`, `CRTROM_HAS_CSR`, the types of ROMs | `python3 run_tests.py rom-types` | the complete firmware loads files at the start and from the menu into a device, a plain memory and the HyperRAM. The bytes arrive, the menu shows the names, and nobody touches the window `0xFFFF` of a memory. Wrong lists stop the core with the right message |
| the wait before a cartridge or ROM is loaded | `python3 run_tests.py load-wait mounting` | the data of the drives is on the card before the reset, also if a drive writes or the SD card changes in the last moment; the user can leave the window |
| `VD_ANY_DIRTY`, `VD_DIRTY` | `python3 run_tests.py load-wait warnings` | a block that comes at the worst moment is saved before a load, before a setting that resets the machine and before Space takes out the disk, also the block of the second drive |
| `LOAD_IMAGE` | `python3 run_tests.py load-image strrom remember mount-wait` | an image arrives completely in the buffer, and its type at the drive; a file that the core refuses touches neither the file handle of the drive nor the ROM that is loaded. `strrom` compares the lines around the two questions to the core with a copy, because the answer can be a message. `remember` and `mount-wait` have the errors of the SD card between these questions |
| `HANDLE_IO`, `FLUSH_CACHE`, the order of the write-back | `python3 run_tests.py handle-io menu-close keep-mounted` | requests of several drives, one write-back at a time, the call of `HANDLE_CORE_IO`; and in the complete firmware, a drive gets its blocks also while the menu closes. `keep-mounted`, in the group `long`, is about a drive that keeps its image when the machine resets itself: the menu still shows the disk, and what the Shell has taken from the drive arrives in the right file. A model plays `vdrives.vhd` there, so this suite does not notice a mistake in the real one |
| `M2M$CHK_EXT`, with which `FILTER_FILES` looks at the end of a name | `python3 run_tests.py chk-ext` | extensions at the end and in the middle of a name, and names that are shorter than the extension |
| `HANDLE_DRV_RD`, `HANDLE_DRV_WR` | `python3 run_tests.py drive-block` | a block on its way between image and drive, in both directions |
| the check for unsaved data before the settings are saved | `python3 run_tests.py rosm-save` | every drive is asked |
| `qnice_csr.vhd`, the constants for drives and ROMs in `globals.vhd` | `python3 run_tests.py qnice-devices demo-rom` | the registers of the handshake, and the device through which the Shell reads your constants. `demo-rom` sends good and wrong files to the device of the demo core, in the way of the Shell, and looks at its answers and at the ball. It also fills the memory of the paddle and looks at its colors |
| the way of a file from the menu into its device, `PREP_LOAD_IMAGE` for a plain ROM, `UNLOAD_CRTROM` | `python3 run_tests.py demo-menu sim-rom` | the complete Shell loads a file, shows its name in the menu, and unloads it with Space: `demo-menu` in the emulator with both lines of the demo core, also with files of the wrong size, and `sim-rom` in a simulation. The devices are models there that find every file good |
| the reset inputs of `i_vdrives` in `mega65.vhd`, the lines "Unmount X on reset" | `python3 run_tests.py menu-wiring` | a reset of the core takes the image out of exactly the drives whose line is on, and a hard reset out of all of them |
| any VHDL file of the core | `python3 run_tests.py core-vhdl` | the files analyze |
| the way of an image through all of these parts | `python3 run_tests.py sim-drive sim-new-disk sim-unmount sim-together sim-save-delay` | the complete Shell with `vdrives.vhd` and an SD card in a simulation: a drive reads and writes blocks, and they arrive in the file on the card; a block that comes while another image is copied goes into the old file; Space and a reset empty the drives; two drives and the settings save in turns; when the write-back begins |
| the restore of a remembered image, with the real `vdrives.vhd` | `python3 run_tests.py sim-remembered` | the image of a drive comes back behind the reset of the core, and the core reads a block of it |
| what the Shell does when the SD card is missing or another one | `python3 run_tests.py sim-no-card sim-other-card` | the message and the way on, and that the settings do not go to the other card |

In the `sim-` suites the registers of the drives are real, the drive behind them is a model, and the buffer of an image is a simple memory. [Testing](testing.md#the-whole-shell-in-a-simulation) says what each of them leaves out. `remember`, `remember-full`, `load-wait`, `mount-wait`, `sd-guard`, `keep-mounted`, `rom-types`, `warnings` and `menu-close` run the complete firmware in the QNICE emulator, and the other firmware suites run single routines of the Shell there. In both cases the registers of the drives are a model. No suite runs the Shell together with the mount buffer in the HyperRAM, and none connects a real MiSTer drive with `vdrives.vhd` and the firmware, so the wiring of your drive is only tested on the machine. Try this there, with a copy of an image that you can afford to lose:

1. Mount an image and read a file. Mount a second image without unmounting the first one, and look at its directory.
2. Save a file, wait until `<Saving>` has gone, switch the MEGA65 off, and check the image on a PC or in an emulator.
3. With two drives: write to both at the same time, and check both images.
4. Save a file and press the reset button briefly while `<Saving>` is shown. The machine must not reset. Press it again afterwards: it resets, and the drives have no disk, except the ones that keep their image.
5. Pick a file with a wrong size while an image is mounted. The old image stays mounted, its name stays in the menu, and a save still goes into the old file.
6. Save the largest file that fits onto a disk, and compare it.
7. Use two cards whose files you can afford to lose. Mount an image, save a file, and exchange the card at once, before `<Saving>` has gone. The window "Unsaved data is lost" has to come, and a computer has to find the other card unchanged. Do the same in the other slot.

How to write a suite of your own is in [Testing](testing.md).

## Where to read next

- [The firmware](firmware.md): the Shell, its callbacks, the serial console and the QNICE Monitor
- [The on-screen menu](menu.md): menu lines, groups, and lines that are only visible while an option is selected
- [Memory](memory.md): block RAM and HyperRAM, and the ready-made buffer for disk images
- [Clocks and resets](clocks-and-resets.md): clock domain crossings, and the way of a reset from the button to the core
- [Recipes](recipes.md): solutions that stay in a core

| File | What to look at |
| --- | --- |
| `M2M/vhdl/vdrives.vhd` | the comment at the top: register map and MiSTer protocol. Then the processes `handle_drive_mounted` and `write_qnice_registers` |
| `M2M/vhdl/hyperram_mount_buffer.vhd` | the comment at the top: how a core connects a mount buffer in the HyperRAM |
| `M2M/rom/shell.asm` | `HANDLE_MOUNTING`, `LOAD_IMAGE`, `HANDLE_IO`, `HANDLE_DRV_RD`, `HANDLE_DRV_WR`, `SAVE_OLD_DISK`, `FLUSH_CACHE` |
| `M2M/rom/vdrives.asm` | `VD_INIT`, `VD_STROBE_IM`, the routines that read and write the registers, and `VD_NEXT_DISK` |
| `M2M/rom/sdguard.asm` | the comment at the top: how the guard recognizes an SD card, and what it does not notice |
| `M2M/rom/crts-and-roms.asm` | `CRTROM_INIT`, `CRTROM_AUTOLOAD`, `HANDLE_CRTROM_M`, `CRTROM_M_UNLD` |
| `M2M/rom/sysdef.asm` | the registers `VD_*` and `CRTROM_*` |
| `M2M/vhdl/qnice_csr.vhd`, `CORE/vhdl/demo_rom.vhd` | the handshake of a loaded ROM, and a small device that uses it |
| `CORE/vhdl/globals.vhd` | the lists of drives, buffers and ROMs |
| `M2M/rom/remember.asm`, `CORE/m2m-rom/remembered_files.asm` | the files that come back at the start |
| `CORE/vhdl/mega65.vhd` | `core_specific_devices` and `i_vdrives`: how the devices of a core hang on the bus of QNICE |
| `CORE/m2m-rom/m2m-rom.asm` | the callbacks with their contracts |
| `C64MEGA65: CORE/vhdl/main.vhd` | a complete example: `vdrives_inst`, `iec_drive_inst`, `iec_drv_reset_gen`, `iec_sd_order_gen`, `prevent_reset` |
