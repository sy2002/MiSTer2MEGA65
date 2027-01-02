; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for FATAL and FATAL_IDX in shell.asm, which show an error and
; stop the core. The messages also go to the serial line, so this program needs
; no screen: the functions that draw do nothing.
;
; FATAL never returns, so there is one call per run. fatal_test.py generates it,
; runs this program and judges what it prints:
;    python3 M2M/rom/tests/fatal_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    MESSAGE, R8
#include "fatal_call.asm"

MESSAGE         .ASCII_W "A message.\n"

SCR$OSM_OFF     RET
SCR$OSM_M_ON    RET
SCR$CLR         RET
SCR$PRINTSTR    RET

#include "fatal_code.asm"
#include "../strings.asm"

SCR$ILX         .BLOCK 1
SCRATCH_HEX     .BLOCK 5
