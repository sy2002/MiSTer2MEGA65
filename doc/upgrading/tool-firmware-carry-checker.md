# A checker for 32-bit additions that lose their carry

- Kind: tool
- Area: firmware
- Size: S

## What you get

QNICE adds 32-bit numbers in two halves, with `ADD` and `ADDC`. If the address of the high word is calculated between the two, the `ADD` of that calculation overwrites the carry. The sum is then wrong as soon as the low word overflows. The checker finds these places in the source.

In a file, such a defect shows only behind the first 64 KB. When it sits in the code that writes a disk image back to the SD card, the data lands in the wrong place of the image and destroys it.

## Who needs it

Every core that has assembly code of its own in `CORE/m2m-rom/` or that changes the Shell in `M2M/rom/`.

## Does your core have it?

Run this in the root of your core:

```
ls M2M/tools/check_firmware.py tools/check_firmware.py
```

The Amiga core has a version in `tools/`, which also checks tables of that core and reads only `m2m-rom.asm`.

## Files

- `M2M/tools/check_firmware.py`
- `M2M/tools/tests/check_firmware_test.py`
- the entries `firmware-carry` and `check-firmware` in `M2M/tools/tests/suite.json`, only for a core with `run_tests.py`

## How to take it over

Copy the script and its test. They need nothing but Python 3, and the script finds the firmware by itself. Run it after every change of the firmware.

If your core has `run_tests.py` (see `tool-test-runner.md`), add the two entries to the file `M2M/tools/tests/suite.json` of your core. Do not copy the whole file: it also describes tests of other tools, and an entry whose test is missing in your core fails.

The script reports two things. Either the carry comes from an instruction that cannot belong to the addition, or there is a jump, a call or a label between the two halves or a label at the second one, so that the carry can come from anywhere. In both cases, calculate the addresses first and put the two halves next to each other. A `MOVE` or a `CMP` between them is fine.

It does not see an instruction between the two halves that destroys the carry but writes to the same kind of place as they do. Examples are another addition in memory between two halves in memory, and an address that is calculated in a register between two halves in registers:

```
ADD     R0, @R1
ADD     1, @R5
ADDC    0, @R2
```

## Test

```
python3 M2M/tools/check_firmware.py
python3 M2M/tools/tests/check_firmware_test.py
```

The first command checks the firmware, the second one checks the checker with short pieces of assembly. With the two entries both are part of `python3 run_tests.py gate`.

## Origin

The Amiga core (AExp), `tools/check_firmware.py` (`32fa120`), written by sy2002.
