; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the string ROM (../strrom.asm, device M2M$STRROM)
;
; The emulator has no devices. So this program is a complete firmware with the
; Monitor, and strrom_sim_test.py builds it like the one of a core: with
; M2M/tools/asm_strrom.sh, which moves the strings into the string ROM. It runs
; on the real CPU in the real qnice_wrapper.vhd, in a simulation.
;
; The program checks nothing. It prints what the code under test does, and
; strrom_sim_test.py compares that with what it expects.
;
; strrom_sim_code.asm holds LOG_STR and the two routines that save the selected
; device, strrom_sim_strings.asm the strings T_... for the string ROM.
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#define RELEASE
#include "../main.asm"

TB_DEV          .EQU 0x0100                     ; device of the testbench, it..
TB_WIN          .EQU 0x0123                     ; ..has a text in this window
TB_FLAGS        .EQU 0x0024                     ; Carry and Overflow in SR
TB_ROWS         .EQU 3                          ; lines per call of SCR$PRINTSTR

                ; In the simulation the registers have no value at the start,
                ; so clear R0 to R7 in all 64 banks, from the last bank to
                ; the first one, and R8 to R12
START_FIRMWARE  MOVE    64, R8
_TB_RB          SUB     1, R8                   ; R8: bank 63 .. 0
                MOVE    R8, R9
                SWAP    R9, R9                  ; bank number to the high byte
                AND     0x00FF, SR              ; select the bank
                OR      R9, SR
                MOVE    0, R0
                MOVE    0, R1
                MOVE    0, R2
                MOVE    0, R3
                MOVE    0, R4
                MOVE    0, R5
                MOVE    0, R6
                MOVE    0, R7
                CMP     0, R8
                RBRA    _TB_RB, !Z
                MOVE    0, R9
                MOVE    0, R10
                MOVE    0, R11
                MOVE    0, R12

                RSUB    SCR$INIT, 1             ; size of the screen
                MOVE    TB_Y, R0
                MOVE    0, @R0
                MOVE    TB_NEXT, R0
                MOVE    TB_SELECTIONS, @R0
                MOVE    0, R5                   ; TB_REPORT: no flags

                ; ------------------------------------------------------------
                ; The routines that print
                ; ------------------------------------------------------------

                MOVE    TB_CASES, R0            ; R0: current case
_TB_CASE        MOVE    @R0++, R1               ; R1: routine under test
                RBRA    _TB_VALUES, Z

                XOR     R8, R8                  ; next free line of the screen
                MOVE    TB_Y, R9
                MOVE    @R9, R9
                RSUB    SCR$GOTOXY, 1

                MOVE    @R0++, R8               ; string
                RSUB    TB_SELECT, 1            ; device and window
                MOVE    R8, R2
                MOVE    SP, R3
                ASUB    R1, 1
                SUB     R2, R8                  ; R8, SP: unchanged?
                MOVE    SP, R4
                SUB     R3, R4
                RSUB    TB_REPORT, 1

                CMP     SCR$PRINTSTR, R1
                RBRA    _TB_CASE, !Z
                RSUB    TB_SCREEN, 1
                RBRA    _TB_CASE, 1

                ; ------------------------------------------------------------
                ; STRROM$OPEN and STRROM$CLOSE with handles and with values
                ; that are no handles
                ; ------------------------------------------------------------

_TB_VALUES      MOVE    TB_VALUES, R1
_TB_VALUE       MOVE    @R1++, R2               ; R2: value for R8
                MOVE    0, R3                   ; R3: flags
_TB_VALUE_1     XOR     R8, R8
                RSUB    TB_SELECT, 1
                MOVE    R2, R8
                MOVE    SP, R4
                AND     0xFFDB, SR
                OR      R3, SR
                RSUB    STRROM$OPEN, 1
                MOVE    SR, R5
                MOVE    SP, R6
                SUB     R6, R4                  ; R4: two words on the stack
                RSUB    TB_REPORT, 1

                AND     0xFFDB, SR
                OR      R3, SR
                RSUB    STRROM$CLOSE, 1
                MOVE    SR, R5
                SUB     SP, R6                  ; two words less
                MOVE    R6, R4
                RSUB    TB_REPORT, 1

                CMP     0, R3
                RBRA    _TB_VALUE_2, !Z
                MOVE    TB_FLAGS, R3
                RBRA    _TB_VALUE_1, 1
_TB_VALUE_2     CMP     TB_VALUES_END, R1
                RBRA    _TB_VALUE, !Z

                ; one string inside of the other
                XOR     R8, R8
                RSUB    TB_SELECT, 1
                MOVE    0, R4
                MOVE    0, R5
                MOVE    T_SHORT, R8
                RSUB    STRROM$OPEN, 1
                MOVE    R8, R1
                MOVE    T_END_3, R8
                RSUB    STRROM$OPEN, 1
                MOVE    @R8, R8
                SYSCALL(putc, 1)
                RSUB    STRROM$CLOSE, 1
                MOVE    @R1, R8
                SYSCALL(putc, 1)
                RSUB    STRROM$CLOSE, 1
                XOR     R8, R8
                RSUB    TB_REPORT, 1

                ; writing does not change the string ROM
                MOVE    T_SHORT, R8
                RSUB    STRROM$OPEN, 1
                MOVE    0x0021, @R8
                MOVE    @R8, R8
                SYSCALL(putc, 1)
                RSUB    STRROM$CLOSE, 1
                SYSCALL(crlf, 1)

                MOVE    M2M$CFD_ADDR, R0        ; tell the testbench that this
                MOVE    0, @R0                  ; ..is the end
                MOVE    M2M$CFD_DATA, R0
                MOVE    0x600D, @R0
                HALT

; ----------------------------------------------------------------------------
; Select the next one of the devices and windows in TB_SELECTIONS, but the one of
; the testbench for the text in there. No register is changed.
; ----------------------------------------------------------------------------

TB_SELECT       INCRB
                MOVE    TB_DEVTEXT, R0
                CMP     @R0, R8
                RBRA    _TB_SEL_1, Z
                MOVE    TB_NEXT, R1
                MOVE    @R1, R0
                ADD     2, @R1
                CMP     TB_DEVTEXT, @R1
                RBRA    _TB_SEL_2, !Z
                MOVE    TB_SELECTIONS, @R1
                RBRA    _TB_SEL_2, 1
_TB_SEL_1       MOVE    TB_DEVTEXT, R0
                ADD     1, R0
_TB_SEL_2       MOVE    M2M$RAMROM_DEV, R1
                MOVE    @R0++, @R1
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    @R0, @R1
                DECRB
                RET

; ----------------------------------------------------------------------------
; Print R8, R4 (words on the stack), Carry and Overflow of R5, and the device and
; the window that are selected. No register is changed.
; ----------------------------------------------------------------------------

TB_REPORT       MOVE    R8, @--SP
                MOVE    R7, @--SP
                MOVE    M2M$RAMROM_DEV, R7
                MOVE    @R7, @--SP
                MOVE    M2M$RAMROM_4KWIN, R7
                MOVE    @R7, @--SP

                SYSCALL(crlf, 1)
                MOVE    0x003D, R8              ; marks a line of this kind
                SYSCALL(putc, 1)
                MOVE    SP, R7
                ADD     3, R7
                MOVE    @R7, R8
                SYSCALL(puthex, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                MOVE    R5, R8
                AND     TB_FLAGS, R8
                SYSCALL(puthex, 1)
                MOVE    @SP++, R7               ; window
                MOVE    @SP++, R8               ; device
                SYSCALL(puthex, 1)
                MOVE    R7, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    @SP++, R7
                MOVE    @SP++, R8
                RET

; ----------------------------------------------------------------------------
; Print the lines of the screen that the last case has used, each one up to its
; first empty character
; ----------------------------------------------------------------------------

TB_SCREEN       SYSCALL(enter, 1)
                MOVE    TB_Y, R0                ; R0: first line
                MOVE    @R0, R0
                MOVE    TB_ROWS, R1
                MOVE    TB_Y, R2
                ADD     R1, @R2
_TB_SCR_1       MOVE    SCR$SYS_DX, R8          ; address of the line
                MOVE    @R8, R8
                MOVE    R0, R9
                SYSCALL(mulu, 1)
                MOVE    M2M$RAMROM_DATA, R2
                ADD     R10, R2
                MOVE    M2M$RAMROM_DEV, R3
                MOVE    M2M$VRAM_DATA, @R3
                MOVE    M2M$RAMROM_4KWIN, R3
                MOVE    0, @R3
_TB_SCR_2       MOVE    @R2++, R8
                AND     0x00FF, R8
                RBRA    _TB_SCR_3, Z
                SYSCALL(putc, 1)
                RBRA    _TB_SCR_2, 1
_TB_SCR_3       SYSCALL(crlf, 1)
                ADD     1, R0
                SUB     1, R1
                RBRA    _TB_SCR_1, !Z
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Data
; ----------------------------------------------------------------------------

; A device and a 4k window that is selected while the code under test runs
TB_SELECTIONS   .DW     TB_DEV, 0xFFFF
                .DW     M2M$STRROM, 0x0002
                .DW     M2M$CONFIG, M2M$CFG_OPTM_ITEMS
                .DW     M2M$VRAM_DATA, 0
                .DW     0x8000, 0x0001
; The text of the testbench: address, device, window
TB_DEVTEXT      .DW     M2M$RAMROM_DATA, TB_DEV, TB_WIN

TB_CASES        .DW     IO$PUTS, T_SHORT
                .DW     IO$PUTS, T_EMPTY
                .DW     IO$PUTS, T_LINES
                .DW     IO$PUTS, T_TAIL_1       ; label inside of a string
                .DW     IO$PUTS, T_END_1        ; ends with a 4k window
                .DW     IO$PUTS, T_TAIL_2
                .DW     IO$PUTS, T_END_2
                .DW     IO$PUTS, T_TAIL_3
                .DW     IO$PUTS, T_END_3        ; end of the string ROM
                .DW     IO$PUTS, TB_ORDINARY
                .DW     IO$PUTS, M2M$RAMROM_DATA
                .DW     LOG_STR, T_SHORT
                .DW     LOG_STR, T_EMPTY
                .DW     LOG_STR, T_LINES
                .DW     LOG_STR, T_END_3
                .DW     LOG_STR, TB_ORDINARY
                .DW     LOG_STR, M2M$RAMROM_DATA
                .DW     SCR$PRINTSTR, T_SHORT
                .DW     SCR$PRINTSTR, T_EMPTY
                .DW     SCR$PRINTSTR, T_LINES
                .DW     SCR$PRINTSTR, T_TAIL_3
                .DW     SCR$PRINTSTR, TB_ORDINARY
                .DW     SCR$PRINTSTR, M2M$RAMROM_DATA
                .DW     0

TB_VALUES       .DW     STRROM$TAB, T_LONG_1, T_LONG_3, T_END_3, STRROM$TAB_END
                .DW     TB_BEFORE, TB_ORDINARY, 0, 0x7000, 0x8000, 0xFFFF
TB_VALUES_END

TB_BEFORE       .EQU    0x0100                  ; an address in the Monitor
TB_ORDINARY     .ASCII_W "In the ROM\nof the firmware"

#include "strrom_sim_strings.asm"
#include "strrom_sim_code.asm"
#include "../screen.asm"

; ----------------------------------------------------------------------------
; Variables
; ----------------------------------------------------------------------------

                .ORG    0x8000

#include "../screen_vars.asm"

TB_Y            .BLOCK 1                        ; next free line of the screen
TB_NEXT         .BLOCK 1                        ; next one of TB_SELECTIONS

                .ORG    0xFEE0

#include "../main_vars.asm"
