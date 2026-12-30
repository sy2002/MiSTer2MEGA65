; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for M2M$CHK_EXT in tools.asm, which a core uses in FILTER_FILES:
; does a file name end with a certain extension?
;
; For each pair in the table TB_CASES it prints the answer (the Carry flag), or
; CHANGED if a register is not as before.
;
; chk_ext_test.py cuts the routine out of tools.asm, writes the table, runs this
; program and judges what it prints:
;    python3 M2M/rom/tests/chk_ext_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    TB_CASES, R0            ; R0: name | extension
TB_NEXT         MOVE    @R0++, R1               ; R1: name
                RBRA    TB_END, Z
                MOVE    @R0++, R2               ; R2: extension
                MOVE    R1, R8
                MOVE    R2, R9
                MOVE    0x1234, R10
                MOVE    0x5678, R11
                MOVE    0x9ABC, R12
                RSUB    M2M$CHK_EXT, 1
                MOVE    STR_YES, R3             ; (MOVE keeps the Carry flag)
                RBRA    TB_KNOWN, C
                MOVE    STR_NO, R3
TB_KNOWN        CMP     R1, R8
                RBRA    TB_CHANGED, !Z
                CMP     R2, R9
                RBRA    TB_CHANGED, !Z
                CMP     0x1234, R10
                RBRA    TB_CHANGED, !Z
                CMP     0x5678, R11
                RBRA    TB_CHANGED, !Z
                CMP     0x9ABC, R12
                RBRA    TB_PRINT, Z
TB_CHANGED      MOVE    STR_CHANGED, R3
TB_PRINT        MOVE    R3, R8
                SYSCALL(puts, 1)
                RBRA    TB_NEXT, 1

TB_END          SYSCALL(exit, 1)

STR_YES         .ASCII_W "YES\n"
STR_NO          .ASCII_W "NO\n"
STR_CHANGED     .ASCII_W "CHANGED\n"

#include "chk_ext_code.asm"
