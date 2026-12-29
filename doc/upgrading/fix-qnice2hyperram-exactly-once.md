# A reset during HyperRAM accesses of QNICE no longer ends in wrong data

- Kind: fix
- Area: memory
- Size: S

## What goes wrong without it

`qnice2hyperram.vhd` connects QNICE to the HyperRAM. Its watchdog (card `fix-qnice2hyperram-watchdog.md`) repeats a read that got no answer, because a press of the reset button can swallow the answer. But the read may also still wait in the queue of `avm_fifo`, and then it is answered after the reset as well. During a press of 50 ms or more the watchdog fills the queue with copies of the same read. Each copy gets its own answer, and QNICE can take a surplus answer for the data of its next read. The data is wrong and nothing tells you so. When QNICE writes back a disk image at this moment, the wrong data ends up on the SD card. A surplus answer can also make the bridge forget a write.

The new file closes two more holes that need no reset:

- An instruction with two operands in the HyperRAM, like `ADD @R0, @R1`, got the first word for both operands, and its result was not written.
- With `avm_cache` directly behind the bridge, some reads were sent twice, and others were taken back before the cache had seen them. QNICE then stood still. The new file works with the cache behind it, but only until somebody presses the reset button: the cache waits forever for the rest of a line that the reset has cut off, and the watchdog cannot help. So do not put `avm_cache` between the bridge and its `avm_fifo`.

## Who needs it

Every core that uses `qnice2hyperram.vhd`, first of all with disk images in the HyperRAM.

## Does your core have it?

```
grep -c m_avm_rst_i M2M/vhdl/qnice2hyperram.vhd
```

`0`: your core has an older version. Any other number says only that the file is there. Without its connection the cure does nothing, and no error tells you so. So look at each place that uses the bridge, most cores have some of their own:

```
grep -rn -e "work.qnice2hyperram" -e "m_avm_rst_i *=>" CORE M2M --include="*.vhd" --exclude-dir=tests
```

Below each line with `work.qnice2hyperram` there has to be a line with `m_avm_rst_i` from the same file. Where it is missing, this bridge is not repaired: steps 2 and 3 connect it.

## Files

- `M2M/vhdl/qnice2hyperram.vhd`: its header explains the problem and has the rules for using it
- `M2M/vhdl/framework.vhd`, `M2M/vhdl/qnice_wrapper.vhd`: the reset of the HyperRAM goes to the bridge
- `M2M/vhdl/memory/avm_cache.vhd`: rule 3 in the header, only a comment
- `M2M/vhdl/tests/qnice2hyperram/`, `M2M/vhdl/tests/hyperram/hyperram_device.vhd` (the test)
- `avm_test_pkg.vhd` and `avm_test_memory.vhd` in `M2M/vhdl/tests/memory/`, `xpm_vcomponents.vhd` in `M2M/vhdl/tests/stubs/` (the test needs them)

## How to take it over

1. Copy `qnice2hyperram.vhd`. The new port `m_avm_rst_i` has a default, so your core still compiles, but a surplus answer is only impossible when the port is connected.
2. In `framework.vhd` take the instance `i_hr_rst2qnice` and the signal `qnice_hr_rst`, and hand it to the new port `qnice_hr_rst_i` of `qnice_wrapper.vhd`. In `qnice_wrapper.vhd` this port goes to the bridge: `m_avm_rst_i => qnice_hr_rst_i` at the instance `i_qnice2hyperram`.
3. For each instance in your core: bring `hr_rst_i` into the clock domain of QNICE with an `xpm_cdc_single` and connect it to `m_avm_rst_i`. `xpm_cdc_single` has its own timing constraints, so the constraint files stay as they are.
4. Look at the `avm_fifo` behind each instance: `s_rst_i` has to be the reset of QNICE only. It is tempting to reset it together with the HyperRAM, and it would also prevent wrong data. But the queue holds writes, too, and they would be lost.

What stays: if the HyperRAM works on a write of QNICE at the moment of the reset, this one write is lost. All writes behind it in the queue are done after the reset.

## Test

`cd M2M/vhdl/tests/qnice2hyperram && ./run.sh` (GHDL, about a minute), and `./run.sh long` with the real start time of the HyperRAM.

## Origin

Issue #82 of MiSTer2MEGA65. That the bridge looks at `waitrequest` half a cycle too late, which causes the trouble with `avm_cache`, was found by Rhialto (issue #71). The fix is new in the template and in no core yet.
