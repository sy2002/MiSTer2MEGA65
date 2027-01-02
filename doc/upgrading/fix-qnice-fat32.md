# QNICE: repairs in the code that reads and writes the SD card

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

The Shell reads and writes the SD card with the FAT32 library of QNICE, which is in the submodule `M2M/QNICE`. In the version of M2M V2.0.0 and V2.0.1 this library has four defects:

- A folder stops the core. The file browser ends with "SD Card: Unknown error while trying to browse. Error code: 2704". The list of files in a folder is stored in blocks, the clusters of the card. When the list fills its last cluster completely, the library does not see the end and reads on far behind the end of the card. One file more or less in the folder, and it works again. On cards with clusters of 8 KB and more, the browser may show garbage instead.
- A disk image loses data. The library has one buffer of 512 bytes for all open files. If the user opens the file browser while a virtual drive still writes its changes to the card, up to 512 bytes of these changes are lost. No error is shown.
- A broken long file name crashes the file browser.
- The check for impossible sector numbers does not work (issue #51). This only matters for a damaged card.

The newer version of the submodule also brings the batch mode of the QNICE emulator (option `-b`), which all firmware tests of the template need.

## Who needs it

Every core. The first defect can hit every core with a file browser, the second one every core with virtual drives that write.

## Does your core have it?

Run this in the root of your core:

```
grep -n fat32_library M2M/rom/main.asm
git ls-tree HEAD M2M/QNICE
grep -c _F32_RFDH_PARK M2M/QNICE/monitor/fat32_library.asm
```

The first command shows which library the firmware uses. The line has to name `M2M/QNICE/monitor/fat32_library.asm`. If it names another file, your core has a copy of its own. Issue #84 names this as a way around the first defect. Then the rest of the check says nothing about your firmware: do step 2 below in any case.

The second command prints the commit of the submodule:

```
2eb27dd   M2M V2.0.0 and V2.0.1: all four defects
2541cce   the first and the third defect are still there; on cards with
          clusters of 8 KB and more, the error code is then EE14
5ccb507   everything is repaired
```

For any other commit look at the third command: 0 means that the first defect is still there. It needs the content of the submodule (`git submodule update --init M2M/QNICE`).

## Files

The submodule `M2M/QNICE`, branch `dev-V1.61` of https://github.com/sy2002/QNICE-FPGA. The repairs are in its file `monitor/fat32_library.asm`, which `M2M/rom/main.asm` includes.

## How to take it over

1. Move the submodule and build the QNICE tools again:

```
git -C M2M/QNICE fetch origin
git -C M2M/QNICE checkout 5ccb507
CORE/make_qasm.sh
```

2. If your `M2M/rom/main.asm` includes a copy of the library, put the line of the template back and delete the copy. If your core has changed the copy for another reason than these defects, take that change into account first:

```
#include "../../M2M/QNICE/monitor/fat32_library.asm"
```

3. Build the firmware: `( cd CORE/m2m-rom && ./make_rom.sh )`. It becomes a little larger: 177 words in the Game Boy core, which came from the version of M2M V2.0.1.
4. Commit the new state of `M2M/QNICE`, and build the bitstreams with the new firmware.

If your core has no `CORE/make_qasm.sh`, see the card `fix-qasm-bootstrap.md`.

Apart from such a copy, nothing outside of the submodule has to change. The VHDL files that a core takes from the submodule are the same.

## Test

QNICE has a test for each of these repairs. Two of them need the QNICE emulator, which `CORE/make_qasm.sh` does not build. So build it first, and build it again if you have an old one:

```
( cd M2M/QNICE/emulator && bash make.bash )
cd M2M/QNICE
python3 test_programs/fat32_chain.py
python3 test_programs/fat32_multiwrite.py
python3 test_programs/fat32_lba.py
```

They run the library in the emulator, the first two with small images of SD cards. They need a C compiler and Perl. The first one builds all it needs by itself. The other two use the assembler and the emulator in `M2M/QNICE`, and `fat32_multiwrite.py` also the Monitor, the small operating system of QNICE, which `CORE/make_qasm.sh` has built.

## Origin

- The folder that stops the core: found and first repaired by Mikey351AU, issue #84. QNICE commit `5ed2100` (2026-11-22), which also repairs the long file names.
- The lost data: QNICE commit `a937af2` (2026-08-03).
- The sector numbers: found by MJoergen, issue #51. QNICE commit `2541cce` (2026-09-22).

In the template since the commits `80cbba3`, `2cc15e1`, `2e92c01` and `86de3aa` by sy2002.
