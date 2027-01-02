# The read-ahead cache `avm_cache.vhd` no longer returns old or misplaced data

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

`avm_cache` keeps the last words that a client has read from the HyperRAM and reads ahead. The old file has two defects:

- A write burst over words that are in the buffer goes to the memory, but the buffer keeps the old words. Later reads return them.
- A client may send its next read before the data of the last one has arrived. The cache then answers the second read too early: one of the answers gets lost, or they come in the wrong order.

The new file also fetches no needless line after a read burst, drives all byte enables when it reads, checks its generics, has a generic for the width of the burst counter, and explains itself. Its header holds three rules about the FIFO behind the cache, about clients that use one byte lane only, and about clients that work on the other clock edge.

## Who needs it

Every core whose client writes bursts through `avm_cache`, or sends a read before the last one is answered. A client that writes single words and waits for the data of each read gets the same data as before.

## Does your core have it?

```
grep -c cache_wr_inv_s M2M/vhdl/memory/avm_cache.vhd
```

`0`: your core has an older version. To see whether your core uses the cache at all: `grep -rn "work.avm_cache" CORE M2M --include="*.vhd"`.

## Files

- `M2M/vhdl/memory/avm_cache.vhd`
- `M2M/vhdl/tests/memory/` (the test)

## How to take it over

1. Copy the file. The ports have the same names as before. New is the generic `G_BURST_BITS` with the default 8, so your instance stays as it is.
2. `G_CACHE_SIZE` must be an even number. The file now stops the build when it is not.
3. The template does not use the cache itself, so the file is in none of its Vivado projects. If your core starts to use it, add it to all four `CORE/CORE-R*.xpr` with the file type VHDL 2008.
4. If your core has its own changes in this file, keep the condition on `s_avm_byteenable_i` at the place where the window slides, unless your client always reads whole words. Without it a client that fetches every word as two bytes causes about 3.6 times the traffic.

## Test

`cd M2M/vhdl/tests/memory && ./run.sh avm_cache` (GHDL, about 15 seconds).

## Origin

C64MEGA65, commits `6eec994`, `860ba29` and `a55a3ef` by Michael Jørgensen, issue #243 there. The fix for write bursts is commit `ba4fb43` of `MJoergen/fpga_utilities`, where the block is maintained as `avm_readahead.vhd`. The three rules come from the findings of Rhialto in issue #71 of MiSTer2MEGA65.
