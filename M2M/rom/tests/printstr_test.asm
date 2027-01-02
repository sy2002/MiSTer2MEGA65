; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for SCR$PRINTSTR in screen.asm
;
; It prints each string of the table on an empty screen and a second string
; right behind it, and then writes the lines of the screen to the serial line.
; The second string shows where the cursor is. The screen is plain RAM:
; printstr_test.py moves the addresses in the code of the Shell. It also makes
; the strings, with another text behind the zero of each one, and compares.
;
; Run it with: python3 M2M/rom/tests/printstr_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "printstr_sysdef.asm"

                .ORG    0x8000

                MOVE    SCR$SYS_DX, R0
                MOVE    TB_DX, @R0
                MOVE    SCR$SYS_DY, R0
                MOVE    TB_DY, @R0
                MOVE    SCR$ILX, R0             ; a new line starts here
                MOVE    TB_LEFT, @R0

                MOVE    TB_CASES, R0            ; R0: current case
TB_LOOP         MOVE    @R0++, R1               ; R1: string
                RBRA    TB_PRINT, !Z
                SYSCALL(exit, 1)

TB_PRINT        MOVE    TB_CHARS, R8
                MOVE    TB_CELLS, R9
                MOVE    0x0020, R10
                SYSCALL(memset, 1)
                MOVE    TB_LEFT, R8
                XOR     R9, R9
                RSUB    SCR$GOTOXY, 1

                MOVE    R1, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    TB_NEXT, R8             ; goes on at the cursor
                RSUB    SCR$PRINTSTR, 1

                MOVE    TB_CHARS, R2            ; R2: character
                MOVE    TB_DY, R3               ; R3: lines left
TB_LINE         MOVE    '|', R8
                SYSCALL(putc, 1)
                MOVE    TB_DX, R4               ; R4: characters left
TB_CHAR         MOVE    @R2++, R8
                SYSCALL(putc, 1)
                SUB     1, R4
                RBRA    TB_CHAR, !Z
                MOVE    '|', R8
                SYSCALL(putc, 1)
                SYSCALL(crlf, 1)
                SUB     1, R3
                RBRA    TB_LINE, !Z
                RBRA    TB_LOOP, 1

TB_CHARS        .EQU    0x6000
TB_COLORS       .EQU    0x6800
TB_DX           .EQU    40
TB_DY           .EQU    3
TB_CELLS        .EQU    120
TB_LEFT         .EQU    2

FATAL           SYSCALL(puts, 1)
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Code under test, the generated strings, and the variables
; ----------------------------------------------------------------------------

#include "printstr_code.asm"
#include "../strrom.asm"
#include "printstr_data.asm"
#include "../screen_vars.asm"
