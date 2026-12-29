# Bitstreams of all boards with one command

- Kind: tool
- Area: build
- Size: M

## What you get

`cd CORE && ./build_all.sh` builds the firmware and then the bitstreams of R3, R4, R5 and R6 one after another, without the Vivado IDE. `./build_all.sh R3 R6` builds only these boards. The output ends with one line per board, which a person or an agent can judge without reading a Vivado log:

```
RESULT R3 OK WNS=0.345 WHS=0.021 bit=CORE-R3.runs/impl_1/mega65_r3.bit
RESULT R6 TIMING-FAILED WNS=-0.412 WHS=0.018
```

The exit status is 0 only if every board is OK. The script uses the `.xpr` projects as they are, so it builds the same bitstream as the IDE.

## Who needs it

Every core. Four boards take a night, and nobody has to click between them.

## Does your core have it?

```
ls CORE/build_all.sh CORE/build_bitstream.tcl
```

Both files are there if your core has it. C64MEGA65, AExp and gbc4mega65 have their own versions.

## Files

- `CORE/build_all.sh`
- `CORE/build_bitstream.tcl`
- `CORE/tests/build_scripts/`

## How to take it over

1. Copy the files. They contain nothing that belongs to one core.
2. `build_all.sh` calls `CORE/make_qasm.sh` and `CORE/m2m-rom/make_rom.sh` and stops if one of them ends with an error. Take over the versions of the template for both, too: an old `make_rom.sh` ends with status 0 when the assembler is missing, and Vivado then uses the old firmware.
3. The projects have to be named `CORE/CORE-R3.xpr` and so on, their runs `synth_1` and `impl_1`, and the top entities `mega65_r3` and so on.
4. Add `CORE/build_*.log`, `CORE/build_*.jou` and `CORE/build_all.out` to `.gitignore`.

Vivado has to be on the path (`source <Vivado folder>/settings64.sh`), version 2022.2 or newer.

## Test

`CORE/tests/build_scripts/test_build_all.py` runs the script with a fake Vivado. `CORE/tests/build_scripts/test_build_tcl.py` runs `build_bitstream.tcl` in `tclsh` with stubs for the Vivado commands.

## Origin

C64MEGA65 (`ded91f58`, `f168da2e`). AExp (`31cb282`) and gbc4mega65 (`5ca090c`) use scripts of the same origin.
