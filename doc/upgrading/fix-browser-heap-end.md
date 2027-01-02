# A folder that fills the heap no longer writes behind its end

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

The file browser keeps the list of a folder on a heap. When the heap is full, it shows the files that fit and leaves out the rest. The check for "full" forgets the three words with which each entry is linked into the list. So if the last entry fits without them but not with them, the browser writes up to three words behind the end of the heap. And two of these three words are written before the check, so an entry that is left out can write up to two words there. What lies there depends on the core: often some free words, and nothing happens. In a core that uses its RAM up to the last word it is the end of the stack.

## Who needs it

Every core that uses the file browser. The defect needs a folder with more entries than fit into the heap, and names of just the wrong length.

## Does your core have it?

Run this in the root of your core:

```
grep -n "CMP     R7, R4" M2M/rom/dirbrowse.asm
```

If it finds a line, you have the defect.

## Files

- `M2M/rom/dirbrowse.asm`: the routine `_DIRBR_NEWELM`, from its beginning to the first lines behind the label `_DIRBR_NEWELM2`
- `M2M/rom/tests/dirbrowse_test.asm` and `dirbrowse_test.py` (the test), and `mkfat32.py` in the same folder, which makes the SD card for it

## How to take it over

1. Replace the lines from `_DIRBR_NEWELM2` up to `RBRA _DIRBR_NEOOM, N`. The sum of old size, data and `SLL$OVRHD_SIZE` now goes straight into `R10`, and `R10` is compared with `R4`.
2. The two lines `MOVE 0, @R0` and `MOVE 0, @R1` at the beginning of the routine clear the links of the new entry. Move them behind `RBRA _DIRBR_NEOOM, N`, so that nothing is written before the check.

The lines are the same in every version of the file since V2.0.0.

## Test

`python3 run_tests.py dirbrowse`. It opens folders in which the last file or folder ends exactly with the heap, or one to four words behind it, and folders with one more file when zero to three words are free. It looks at the words behind the heap.

For each entry the test counts 7 words besides the name. Two of them are the start cluster of the file, which `feature-next-disk.md` adds to the entries. If `_DIRBR_NEWELM` in your `dirbrowse.asm` has `ADD 1, R9` with the comment "space for attributes" (in the template it is `ADD 3, R9`), your entries do not have these two words. Then nearly all of these folders say FAIL, although your change is right: write 5 in place of each 7 in the functions `fits` and `full_folder` of `dirbrowse_test.py`.

## Origin

Found by reading while the documents of the firmware were checked. The C64, the Amiga and the Game Boy Color core have the defect as well.
