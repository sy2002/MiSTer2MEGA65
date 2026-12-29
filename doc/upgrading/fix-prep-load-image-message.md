# Error messages for a refused file must not ask for the Space key

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

When the user selects a disk image or a cartridge, the Shell calls `PREP_LOAD_IMAGE` in the firmware of the core. The core can refuse the file: it returns an error code in R8 and, if it wants, a message in R9. The Shell then prints the error code, the message, and its own line "Press Space to continue."

If the message ends with such a line too, the user sees it twice. Nothing in M2M V2.0.1 says that the Shell adds the line.

## Who needs it

Every core that returns a message from `PREP_LOAD_IMAGE`. The same is true for messages that a loader in the hardware reports through `G_ERROR_STRINGS` of `M2M/vhdl/qnice_csr.vhd`, because the Shell prints them in the same place.

## Does your core have it?

This check finds the mistake, not the fix. Run these two commands in the root of your core:

```
grep -n -i "ASCII.*press space" CORE/m2m-rom/*.asm
grep -rn -i "press space" CORE/vhdl
```

The first command searches the firmware. Look at each line of its output: find the label of its message and the place that uses the label. If `PREP_LOAD_IMAGE` puts it into R9, the user sees the line twice.

The second command searches the texts in the hardware. Lines in `config.vhd` are right, because they belong to the welcome screen and the help pages. A line in a list for `G_ERROR_STRINGS` is the mistake.

If the first command prints nothing and the second one only lines of `config.vhd`, everything is right.

The first command also finds messages that `CUSTOM_MSG` returns, for example the one that a core shows when a folder has no files for it. Here it depends on your Shell. The one of M2M V2.0.1 does not add the line to them, so they need their own. Once your core has the change of `fix-rom-string-sharing.md`, the Shell adds it here, too.

## Files

Only comments have changed in the template:

- `CORE/m2m-rom/m2m-rom.asm`, above `PREP_LOAD_IMAGE`
- `M2M/rom/shell.asm`, behind `_HM_SDMOUNTED5S`, where the Shell prints the line

## How to take it over

1. Remove the line from each of these messages. Begin a message of `PREP_LOAD_IMAGE` with `\n\n` and end it with `\n`. The end makes one empty line between the message and the line of the Shell. This is a message of the Amiga core for `PREP_LOAD_IMAGE`:

```
WRN_ADF_SIZE    .ASCII_P "\n\nThis is not a valid ADF disk image:\n"
                .ASCII_P "the file size must be 901,120 bytes\n"
                .ASCII_P "(880 KB standard ADF; 81..83-track over-\n"
                .ASCII_W "dumps up to 934,912 bytes are accepted).\n"
```

2. Look at the last line that is left. It has to be `.ASCII_W`, which writes the zero at the end of the message. `.ASCII_P` writes no zero, and the Shell would go on and print whatever stands behind the message.
3. Copy the comment above `PREP_LOAD_IMAGE`, so that the next message is right from the start.

## Test

Build the firmware and select a file that your core refuses. The line has to be there once, with one empty line above it.

## Origin

Seen in a live stream by Phaze101 in the Amiga core (AExp, `9ba5397`). MiSTer2MEGA65, commit `2f2d1bc` (2026-08-21) by sy2002.
