# Large folders open much faster in the file browser

- Kind: feature
- Area: firmware
- Size: S

## What you get

The file browser reads all entries of a folder first and sorts them once at the end. Without this change it searches the right place for every entry while it reads, and that takes longer and longer with every file. In the C64 core, a folder with 3,546 files opened in 1.5 instead of 18.8 seconds.

Sorting needs no extra memory, and the order of the entries stays the same, with one exception. The compare function of the file browser has no clear order for folders that mix names that are numbers with other names, for example `9`, `10` and `10 small`. In such a folder the order depends on how the names are sorted, so it can be another one than before.

## Who needs it

Every core that uses the file browser. Users notice it from a few hundred files on.

## Does your core have it?

Run this in the root of your core:

```
grep -c 'SLL.SORT' M2M/rom/dirbrowse.asm
```

A 0 means that you do not have it.

## Files

- `M2M/rom/llist.asm`
- `M2M/rom/dirbrowse.asm`
- `M2M/rom/dirbrowse_vars.asm`
- `M2M/rom/selectfile.asm`: the lines behind `_ELEMENT_FOUND`
- `M2M/rom/tests/`: `llist_test.asm`, `llist_test.py`, `dirbrowse_test.asm`, `dirbrowse_test.py` and `mkfat32.py`

## How to take it over

Copy the first three files if you did not change them. All cores that are based on V2.0.1 have the same old version of them.

**Then change `selectfile.asm` in the same step.** In the `dirbrowse.asm` of the template each entry of the list has two more words at its end, the start cluster of the file, which `feature-next-disk.md` uses. The old `_ELEMENT_FOUND` looks for the mark "this is a folder" in the last word, so the file browser takes folders for files. Everything assembles, and the tests of this card do not notice it. In the template these lines are:

```
_ELEMENT_FOUND  MOVE    R11, R8                 ; R11: selected SLL element
                ADD     SLL$DATA_SIZE, R8
                MOVE    @R8, R8
                ADD     R11, R8
                CMP     0, @R8                  ; 0=file, 1=directory
                RBRA    _RETNAME, Z             ; return name
```

If you have changed `dirbrowse.asm` and take only the sorting, the entries keep their size, and `selectfile.asm` stays as it is.

What else to know:

- `SLL$S_INSERT` is gone. If your core has a list of its own, call `SLL$APPEND` for every element and `SLL$SORT` at the end.
- The compare function must not change `R11`, because `SLL$SORT` keeps the address of that function there.
- The sort is not stable: if your compare function calls two elements equal, they can change their order. `SLL$S_INSERT` kept it.
- Only one list can be built at a time: the word `_SLL_TAIL` in `dirbrowse_vars.asm` remembers its end. You can iterate backward only after the list was sorted.

## Test

`python3 run_tests.py llist dirbrowse`. The first suite sorts 500 strings, the second one reads folders from an image of an SD card. It also looks at the words behind a full heap. So if you take only the sorting and not the whole `dirbrowse.asm`, take `fix-browser-heap-end.md` with it. Your entries then do not have the two words of `feature-next-disk.md` for the start cluster, but the test counts them. The section "Test" of `fix-browser-heap-end.md` says what to change in `dirbrowse_test.py`.

## Origin

C64MEGA65, issue #228, commits `5d74f21b` and `83586e93` by sy2002.
