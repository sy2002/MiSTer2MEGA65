; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the checks of the menu in HELP_MENU_INIT (options.asm),
; which run when the Shell starts: submenus, dependencies, height.
;
; menu_start_test.py cuts this part out of options.asm and adds a call of
; TB_WINDOW wherever it selects a table of config.vhd. TB_WINDOW copies this
; table of the menu to the address of the device window, which is plain RAM
; here.
;
; For each menu, the program prints "OK <submenus>" or the name of the error
; message and the error code. "INDEX" in front of them means that the code is
; the index of a menu item (FATAL_IDX in shell.asm):
;    python3 M2M/rom/tests/menu_start_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                ; The number of lines: HELP_MENU_INIT stops if it is wrong
                MOVE    SIZES, R0
TB_SIZE_NEXT    MOVE    @R0++, R7               ; R7: number of lines
                CMP     0xFFFF, R7
                RBRA    TB_MENUS, Z
                MOVE    R0, R6
                MOVE    TB_SP, R1
                MOVE    SP, @R1
                RBRA    TB_SIZE, 1
_HLP_ITEM       MOVE    STR_OK, R8              ; the check goes on here
                SYSCALL(puts, 1)
                MOVE    R7, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
TB_SIZE_DONE    MOVE    R6, R0
                RBRA    TB_SIZE_NEXT, 1

TB_MENUS        MOVE    TB_NEXT, R1
                MOVE    1, @R1
                MOVE    MENUS, R0               ; table of menus
                MOVE    TB_NEXT, R1
                MOVE    R0, @R1

TB_LOOP         MOVE    TB_NEXT, R1
                MOVE    @R1, R0
                ADD     1, @R1
                MOVE    @R0, R0                 ; R0: menu
                RBRA    TB_END, Z
                MOVE    TB_FORMAT, R1           ; format of the dependencies
                MOVE    @R0++, @R1
                MOVE    SCR$OSM_O_DY, R1        ; window height with frame
                MOVE    @R0++, @R1
                MOVE    OPTM_START, R1
                MOVE    @R0++, @R1
                MOVE    OPTM_ICOUNT, R1
                MOVE    @R0++, @R1
                MOVE    TB_TABLES, R1           ; groups, dependencies, help
                MOVE    R0, @R1

                MOVE    TB_SP, R0               ; FATAL comes back to TB_LOOP
                MOVE    SP, @R0
                MOVE    TB_SR, R0
                MOVE    SR, @R0
                RSUB    TB_START, 1

                MOVE    STR_OK, R8
                SYSCALL(puts, 1)
                MOVE    OPTM_SCOUNT, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1

TB_END          SYSCALL(exit, 1)

TB_START        SYSCALL(enter, 1)               ; as HELP_MENU_INIT does
                RBRA    _HLP_S3, 1

; Copy the selected table to the device window
TB_WINDOW       SYSCALL(enter, 1)
                MOVE    M2M$RAMROM_DATA, R9
                MOVE    0x1000, R10             ; default of config.vhd
                MOVE    0xEEEE, R11
TB_WIN_FILL     MOVE    R11, @R9++
                SUB     1, R10
                RBRA    TB_WIN_FILL, !Z

                MOVE    OPTM_ICOUNT, R10
                MOVE    @R10, R10
                MOVE    TB_TABLES, R8
                MOVE    @R8, R8                 ; R8: groups
                MOVE    M2M$RAMROM_4KWIN, R0
                CMP     M2M$CFG_OPTM_GROUPS, @R0
                RBRA    TB_WIN_COPY, Z
                ADD     R10, R8                 ; R8: dependencies
                CMP     M2M$CFG_OPTM_DEPS, @R0
                RBRA    TB_WIN_HELP, !Z
                MOVE    M2M$RAMROM_DATA, R1
                ADD     0x0FFF, R1
                MOVE    TB_FORMAT, R2
                MOVE    @R2, @R1
                CMP     0xEEEE, @R2             ; an old config.vhd has none
                RBRA    TB_WIN_RET, Z
                RBRA    TB_WIN_COPY, 1
TB_WIN_HELP     ADD     R10, R8                 ; R8: help lines
                CMP     M2M$CFG_OPTM_HELP, @R0
                RBRA    TB_WIN_COPY, Z
                HALT                            ; no other table is known
TB_WIN_COPY     MOVE    M2M$RAMROM_DATA, R9
                SYSCALL(memcpy, 1)
TB_WIN_RET      SYSCALL(leave, 1)
                RET

; Print the name of the message at R8 and the code in R9
FATAL_IDX       MOVE    R8, R0
                MOVE    STR_INDEX, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
FATAL           MOVE    NAMES, R0
TB_FTL_NAME     MOVE    @R0++, R1               ; end of table: unknown message
                RBRA    TB_FTL_PRINT, Z
                CMP     R1, R8
                RBRA    TB_FTL_FOUND, Z
                ADD     1, R0
                RBRA    TB_FTL_NAME, 1
TB_FTL_FOUND    MOVE    @R0, R8
TB_FTL_PRINT    SYSCALL(puts, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_SP, R8
                MOVE    @R8, SP
                MOVE    TB_NEXT, R8             ; still the number of lines?
                CMP     0, @R8
                RBRA    TB_SIZE_DONE, Z
                MOVE    TB_SR, R8
                MOVE    @R8, SR
                RBRA    TB_LOOP, 1

STR_OK          .ASCII_W "OK "
STR_BLANK       .ASCII_W " "
STR_INDEX       .ASCII_W "INDEX "

; The constants of sysdef.asm, but the two registers are plain RAM
M2M$RAMROM_DEV      .EQU 0x6FF4
M2M$RAMROM_4KWIN    .EQU 0x6FF5
M2M$RAMROM_DATA     .EQU 0x7000
M2M$CONFIG          .EQU 0x0002
M2M$CFG_OPTM_GROUPS .EQU 0x0301
M2M$CFG_OPTM_HELP   .EQU 0x0310
M2M$CFG_OPTM_DEPS   .EQU 0x0313

; ----------------------------------------------------------------------------
; Code under test, the generated menus and the variables
; ----------------------------------------------------------------------------

#include "menu_start_code.asm"
#include "../menu.asm"
#include "../strings.asm"
#include "menu_start_menus.asm"

#include "../menu_vars.asm"
TB_NEXT         .BLOCK 1
TB_FORMAT       .BLOCK 1
TB_TABLES       .BLOCK 1
TB_SP           .BLOCK 1
TB_SR           .BLOCK 1
SCR$OSM_O_DY    .BLOCK 1
OPTM_START      .BLOCK 1
OPTM_ICOUNT     .BLOCK 1
OPTM_SCOUNT     .BLOCK 1
OPTM_MAXHT      .BLOCK 1
HEAP            .BLOCK 1024
