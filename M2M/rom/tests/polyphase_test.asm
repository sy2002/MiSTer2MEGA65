; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for M2M$LOAD_POLYPHASE in tools.asm and for LOAD_ASCAL_FLT in
; filters.asm, which copy a pair of filters into the scaler.
;
; The emulator has no scaler. Behind the address of the device window there is
; plain RAM, and the two registers that select the device are plain RAM as well.
;
; Run it and compare its output with polyphase_test.exp:
;    python3 M2M/rom/tests/testbed.py polyphase_test
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    STR_TITLE, R8
                SYSCALL(puts, 1)

                ; The pair that the Shell loads when it starts
                MOVE    STR_DEFAULT, R8
                SYSCALL(puts, 1)
                RSUB    TB_CLEAR, 1
                RSUB    LOAD_ASCAL_FLT, 1
                MOVE    LANCZOS2_12, R8
                MOVE    SCAN_BR_110_80, R9
                RSUB    TB_JUDGE, 1

                ; Another pair, as a menu of the core would load it
                MOVE    STR_PAIR, R8
                SYSCALL(puts, 1)
                RSUB    TB_CLEAR, 1
                MOVE    SCAN_BR_110_80, R8
                MOVE    LANCZOS2_12, R9
                MOVE    0x1234, R10
                MOVE    0x5678, R11
                MOVE    0x9ABC, R12
                RSUB    M2M$LOAD_POLYPHASE, 1
                RSUB    TB_JUDGE, 1

                MOVE    STR_REGS, R8            ; registers are kept
                SYSCALL(puts, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                MOVE    R11, R8
                SYSCALL(puthex, 1)
                MOVE    R12, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Helpers
; ----------------------------------------------------------------------------

; Fill the window and the registers with a value that is in no filter
TB_CLEAR        SYSCALL(enter, 1)
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    TB_FILL, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    TB_FILL, @R0
                MOVE    M2M$RAMROM_DATA, R8
                MOVE    TB_WINLEN, R9
                MOVE    TB_FILL, R10
                SYSCALL(memset, 1)
                SYSCALL(leave, 1)
                RET

; Print the selected device and window, the number of wrong words in both
; halves and the number of words that were written behind them
; Input: R8 = expected horizontal filter, R9 = expected vertical filter
TB_JUDGE        SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    R9, R1

                MOVE    STR_DEV, R8
                SYSCALL(puts, 1)
                MOVE    M2M$RAMROM_DEV, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    STR_WIN, R8
                SYSCALL(puts, 1)
                MOVE    M2M$RAMROM_4KWIN, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)

                MOVE    STR_WRONG, R8
                SYSCALL(puts, 1)
                MOVE    M2M$RAMROM_DATA, R2     ; R2: device
                XOR     R8, R8                  ; R8: number of wrong words
                MOVE    0x0100, R3
_TBJ_H          CMP     @R0++, @R2++
                RBRA    _TBJ_H1, Z
                ADD     1, R8
_TBJ_H1         SUB     1, R3
                RBRA    _TBJ_H, !Z
                MOVE    0x0100, R3
_TBJ_V          CMP     @R1++, @R2++
                RBRA    _TBJ_V1, Z
                ADD     1, R8
_TBJ_V1         SUB     1, R3
                RBRA    _TBJ_V, !Z
                SYSCALL(puthex, 1)

                MOVE    STR_BEHIND, R8
                SYSCALL(puts, 1)
                XOR     R8, R8
                MOVE    TB_WINLEN, R3
                SUB     0x0200, R3
_TBJ_B          CMP     TB_FILL, @R2++
                RBRA    _TBJ_B1, Z
                ADD     1, R8
_TBJ_B1         SUB     1, R3
                RBRA    _TBJ_B, !Z
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

STR_TITLE       .ASCII_W "polyphase filter testbed\n"
STR_DEFAULT     .ASCII_W "DEFAULT:"
STR_PAIR        .ASCII_W "PAIR:"
STR_DEV         .ASCII_W " DEV "
STR_WIN         .ASCII_W " WINDOW "
STR_WRONG       .ASCII_W " WRONG "
STR_BEHIND      .ASCII_W " BEHIND "
STR_REGS        .ASCII_W "REGS: "

TB_FILL         .EQU    0xBEEF
TB_WINLEN       .EQU    0x0400

; ----------------------------------------------------------------------------
; Code under test and what it needs
; ----------------------------------------------------------------------------

; The constants of sysdef.asm, but the two registers are plain RAM
M2M$RAMROM_DEV      .EQU 0x6FF4
M2M$RAMROM_4KWIN    .EQU 0x6FF5
M2M$RAMROM_DATA     .EQU 0x7000
M2M$ASCAL_MODE      .EQU 0x6FF3
M2M$ASCAL_NEAREST   .EQU 0x0000
M2M$ASCAL_SBILINEAR .EQU 0x0002
M2M$ASCAL_BICUBIC   .EQU 0x0003
M2M$ASCAL_POLYPHASE .EQU 0x0004
M2M$ASCAL_PPHASE    .EQU 0x0003
M2M$ASCAL_PP_HORIZ  .EQU 0x0000
M2M$ASCAL_PP_VERT   .EQU 0x0100
M2M$CFM_ADDR        .EQU 0xFFF0
M2M$CFM_DATA        .EQU 0xFFF1

#include "../filters.asm"
#include "../tools.asm"

; Stand-ins for the parts of the Shell that tools.asm needs
FATAL           HALT
OPTM_SET        HALT
FN_ELLIPSIS     .DW 0
ERR_F_NO_S      .DW 0
ERR_FATAL_TS    .DW 0
ERR_FATAL_TG    .DW 0
OPTM_ICOUNT     .DW 0
SD_WAIT         .EQU 0
SD_WAIT_DONE    .DW 0
SD_CYC_MID      .DW 0
SD_CYC_HI       .DW 0
