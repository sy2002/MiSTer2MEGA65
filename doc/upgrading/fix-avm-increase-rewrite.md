# `avm_increase.vhd` waits for late read data and survives an abandoned write burst

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

`avm_increase` connects a master with narrow words to a memory with wide words, for example a DDR3 controller with 128 bits. The old file has two defects:

- When the memory sends the words of a read burst with gaps, the block does not wait for the next word. It sends old data instead. On the machine this shows as wrong vertical bands in a picture that comes from this memory.
- When a master dies in the middle of a write burst, for example because only the master was reset, the block accepts the next read and forgets it. The master then waits for its data forever, and the memory waits for the rest of the burst.

The new file waits for every word. It sends a write burst to the memory only when the burst is complete, so there are no gaps in it and the memory never waits for a dead master. When a read arrives before the burst is complete, the block fills up the burst with words that change nothing and then answers the read.

## Who needs it

Every core that uses `avm_increase`. The template and its reference cores do not use it, but a port to another board or a core with its own memory controller may.

## Does your core have it?

```
grep -c WAIT_WRITE_FIFO_ST M2M/vhdl/memory/avm_increase.vhd
grep -c "state = WRITING_ST and s_avm_read_i = '1'" M2M/vhdl/memory/avm_increase.vhd
grep -rn "work.avm_increase" CORE M2M --include="*.vhd"
```

`0` for the first command: you have the old file with both defects. `0` only for the second one: the read data is right, but a read after an abandoned burst gets lost. No output of the third one: your core does not use the block.

## Files

- `M2M/vhdl/memory/avm_increase.vhd`
- `M2M/vhdl/axi_fifo_small.vhd`, which it uses (not changed)
- `M2M/vhdl/tests/memory/` (the test)

## How to take it over

1. Copy the file. The ports have the same names as before, but `s_avm_waitrequest_o` and `m_avm_waitrequest_i` moved to the top of their groups. An instance that lists its ports by position has to be adapted. New is the generic `G_BURST_SIZE` with the default 8.
2. If your core uses the block, all four `CORE/CORE-R*.xpr` need both files, with the file type VHDL 2008. In the template `avm_increase.vhd` is in none of them, and `axi_fifo_small.vhd` is in those of R4, R5 and R6, because the SDRAM controller uses it (`feature-sdram-framebuffer.md`). So look first, and add what is missing. When `axi_fifo_small.vhd` is in all four projects, remove its line from `CORE/tests/projects/boards.txt`, if your core has this list (`tool-xpr-sync-check.md`).
3. The block now has two FIFOs of 256 words instead of one. If you only send short bursts, make `G_BURST_SIZE` smaller: the depth is two to the power of it.
4. The block cannot see that a master died when the next request is a write: it takes the words for the rest of the old burst. So reset both sides of the block together.

## Test

`cd M2M/vhdl/tests/memory && ./run.sh avm_increase` (GHDL, about 10 seconds).

## Origin

0xa000 found both defects on a board with DDR3 memory and described them in pull request #74 of MiSTer2MEGA65. The new file is the one of C64MEGA65, commits `85ebf36` and `d042ddf` by Michael Jørgensen, which repairs the first defect. Completing an abandoned burst follows the idea of the pull request.
