; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for HANDLE_IO in shell.asm, which serves the virtual drives and
; the background tasks of the core.
;
; The drives are a table: for every call of HANDLE_IO it says which SD card is
; in use and what each drive wants. The routines that HANDLE_IO calls print
; their name and the number of the drive.
;
; handle_io_test.py cuts HANDLE_IO out of shell.asm, generates the table, runs
; this program with several numbers of drives and judges what it prints:
;    python3 M2M/rom/tests/handle_io_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    SD_ACTIVE, R0
                MOVE    0, @R0
                MOVE    SD_CHANGED, R0
                MOVE    0, @R0

                MOVE    CALLS, R0               ; R0: next entry of the table
TB_LOOP         CMP     CALLS_END, R0
                RBRA    TB_END, Z
                MOVE    M2M$CSR, R1             ; SD card
                MOVE    @R0++, @R1
                MOVE    TB_DRIVES, R1           ; drives
                MOVE    R0, @R1
                ADD     TB_ENTRY_SIZE, R0

                MOVE    0x1234, R8
                RSUB    HANDLE_IO, 1
                CMP     0x1234, R8              ; registers are kept
                RBRA    TB_KEPT, Z
                MOVE    STR_REGS, R8
                SYSCALL(puts, 1)

TB_KEPT         MOVE    SD_CHANGED, R8          ; "SD <changed>"
                MOVE    @R8, R9
                MOVE    STR_SD, R8
                RSUB    TB_PRINT, 1
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1
TB_END          SYSCALL(exit, 1)

; Print the string at R8 and the number in R9
TB_PRINT        SYSCALL(puts, 1)
                INCRB
                MOVE    R8, R0
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    R0, R8
                DECRB
                RET

STR_SD          .ASCII_W "SD "
STR_REGS        .ASCII_W "REGISTERS CHANGED "
STR_CORE        .ASCII_W "CORE "
STR_READ        .ASCII_W "READ "
STR_WRITE       .ASCII_W "WRITE "
STR_FLUSH       .ASCII_W "FLUSH "
STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; What HANDLE_IO needs
; ----------------------------------------------------------------------------

ROSM_INTEGRITY  RET

                ; sd_guard_test.py looks at the guard of the SD card
SDG$POLL        RET
SDG$CORE        RET
SDG$CLEAN       RET
SDG$LOST        INCRB
                MOVE    SD_CHANGED, R0
                MOVE    1, @R0
                DECRB
                RET

HANDLE_CORE_IO  SYSCALL(enter, 1)
                MOVE    SD_CHANGED, R9
                MOVE    @R9, R9
                MOVE    STR_CORE, R8
                RBRA    TB_CALLED, 1
HANDLE_DRV_RD   SYSCALL(enter, 1)
                MOVE    R8, R9
                MOVE    STR_READ, R8
                RBRA    TB_CALLED, 1
HANDLE_DRV_WR   SYSCALL(enter, 1)
                MOVE    R8, R9
                MOVE    STR_WRITE, R8
                RBRA    TB_CALLED, 1
FLUSH_CACHE     SYSCALL(enter, 1)
                MOVE    R8, R9
                MOVE    STR_FLUSH, R8
TB_CALLED       RSUB    TB_PRINT, 1
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                SYSCALL(leave, 1)
                RET

; Read register R9 of drive R8: destroys R8 like the real one
VD_DRV_READ     INCRB
                MOVE    TB_DRIVES, R0
                MOVE    @R0, R0
                MOVE    R8, R1
                ADD     R1, R1
                ADD     R1, R1
                ADD     R8, R1
                ADD     R1, R0                  ; five words per drive
                ADD     R9, R0
                MOVE    @R0, R8
                DECRB
                RET

; The registers of a drive are the words of its entry in the table
VD_RD             .EQU 0
VD_WR             .EQU 1
VD_CACHE_DIRTY    .EQU 2
VD_CACHE_FLUSHING .EQU 3
VD_CACHE_FLUSH_ST .EQU 4

M2M$CSR           .EQU 0x7000                   ; plain RAM
M2M$CSR_SD_ACTIVE .EQU 0x0010

#include "handle_io.asm"
#include "handle_io_calls.asm"

TB_DRIVES       .BLOCK 1
SD_ACTIVE       .BLOCK 1
SD_CHANGED      .BLOCK 1
