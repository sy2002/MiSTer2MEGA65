; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the start of the core: runs START_SHELL of shell.asm up to
; the main loop, with RP_SYSTEM_START of gencfg.asm, and prints the control and
; status register at the moments that matter for a core:
;
;    WELCOME <register> <trap>            the welcome screen is shown
;    PREP_START <register> <trap>         the callback of the core
;    MAIN_LOOP <register> <trap>          the start is done
;
; The control and status register and the device window with the settings of
; config.vhd are plain RAM here. All routines that have nothing to do with the
; reset are empty, but they switch the register banks like the real ones. The
; registers of the routines contain the address of a trap when the start begins,
; so that the test notices a register that is used before it has a value.
;
; system_start_test.py cuts START_SHELL out of shell.asm, generates the
; settings, runs this program and judges what it prints:
;    python3 M2M/rom/tests/system_start_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    TB_SP, R0
                MOVE    SP, @R0
                MOVE    TB_NEXT, R0
                MOVE    SETTINGS, @R0

TB_LOOP         MOVE    TB_SP, R0               ; START_SHELL never cleans up
                MOVE    @R0, SP
                MOVE    TB_NEXT, R0
                MOVE    @R0, R1                 ; R1: settings of this start
                CMP     0xFFFF, @R1             ; end of the table?
                RBRA    TB_START, !Z
                SYSCALL(exit, 1)

TB_START        MOVE    M2M$RAMROM_DATA, R2     ; the device window: all zero
                MOVE    0x0100, R3
TB_CLEAR        MOVE    0, @R2++
                SUB     1, R3
                RBRA    TB_CLEAR, !Z

                MOVE    M2M$CFG_RP_WLCM_RST, R2
                MOVE    1, @R2
                MOVE    M2M$CFG_RP_WELCOME, R2
                MOVE    @R1++, @R2
                MOVE    M2M$CFG_RP_COUNTER, R2
                MOVE    @R1++, @R2
                MOVE    M2M$CFG_RP_RELEASE, R2
                MOVE    @R1++, @R2
                MOVE    M2M$CFG_RP_KB_RST, R2
                MOVE    @R1++, @R2
                MOVE    M2M$CFG_RP_J1_RST, R2
                MOVE    @R1++, @R2
                MOVE    M2M$CFG_RP_J2_RST, R2
                MOVE    @R1++, @R2
                MOVE    R1, @R0

                MOVE    M2M$CSR, R2             ; as after power-on
                MOVE    CSR_DEFAULT, @R2
                MOVE    TRAP, R2
                MOVE    0x1234, @R2

                MOVE    TRAP, R8
                INCRB                           ; the registers of the routines
                MOVE    R8, R0
                MOVE    R8, R1
                MOVE    R8, R2
                MOVE    R8, R3
                MOVE    R8, R4
                MOVE    R8, R5
                MOVE    R8, R6
                MOVE    R8, R7
                DECRB
                RBRA    START_SHELL, 1

; The routines that START_SHELL calls

SHOW_WELCOME    MOVE    STR_WELCOME, R8
                RBRA    TB_PRINT, 1

PREP_START      MOVE    STR_PREP, R8
                RSUB    TB_PRINT, 1
                XOR     R8, R8
                XOR     R9, R9
                RET

MAIN_LOOP       MOVE    STR_MAIN, R8
                RSUB    TB_PRINT, 1
                RBRA    TB_LOOP, 1

                ; print the string at R8, the register and the trap
TB_PRINT        SYSCALL(puts, 1)
                MOVE    M2M$CSR, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    TRAP, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RET

LOG_CORENAME
FRAME_FULLSCR
VD_INIT
CRTROM_INIT
SC$INIT
RMB$INIT
RMB$RESTORE
SDG$INSTALL
HELP_MENU_INIT
CRTROM_AUTOLOAD SYSCALL(enter, 1)
                SYSCALL(leave, 1)
LOG_PREP
WAIT333MS
SCR$GOTOXY
LOAD_ASCAL_FLT  RET

FATAL           HALT

LOG_M2M         .DW     0
STR_WELCOME     .ASCII_W "WELCOME "
STR_PREP        .ASCII_W "PREP_START "
STR_MAIN        .ASCII_W "MAIN_LOOP "
STR_BLANK       .ASCII_W " "

#include "system_start_constants.asm"
#include "system_start_code.asm"
#include "../gencfg.asm"

MENU_HEAP_SIZE  .EQU 0
B_STACK_SIZE    .EQU 0
TB_SP           .BLOCK 1
TB_NEXT         .BLOCK 1
TRAP            .BLOCK 1
#include "system_start_vars.asm"
HEAP            .BLOCK 1
