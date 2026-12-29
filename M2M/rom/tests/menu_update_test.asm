; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for _OPTM_GK_MNT and _OPTM_GK_CRTROM in options.asm: they update
; the menu when a drive was unmounted or a ROM was loaded or unloaded in the
; background or by a keyboard shortcut.
;
; The program calls them with the entries of a table. The register with the
; bits of the menu is a variable here, and the program prints it after every
; drive.
;
; menu_update_test.py cuts the routines out of options.asm, generates the
; table, runs this program and judges what it prints:
;    python3 M2M/rom/tests/menu_update_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    VDRIVES_NUM, R8
                MOVE    TB_DRIVES, @R8
                MOVE    OPTM_CUR_SEL, R8
                MOVE    0x0123, @R8

                MOVE    CALLS, R0               ; R0: table of calls
TB_LOOP         MOVE    @R0++, R1               ; R1: call
                RBRA    TB_END, Z
                MOVE    @R1++, R2               ; R2: routine
                MOVE    OPTM_DIRECT, R8
                MOVE    @R1++, @R8
                MOVE    TB_STATUS, R8           ; mounted drives
                MOVE    @R1, @R8
                MOVE    TB_CHANGES, R8          ; or list of changed ROMs
                MOVE    R1, @R8
                RSUB    CRTROM_MLST_GET, 1      ; the first one goes to R8, R9
                MOVE    R8, R3
                MOVE    R9, R4
                ASUB    R2, 1
                CMP     R3, R8
                RBRA    TB_CHANGED, !Z
                CMP     R4, R9
                RBRA    TB_NEXT, Z
TB_CHANGED      MOVE    STR_CHANGED, R8
                RSUB    TB_PRINT, 1
TB_NEXT         MOVE    STR_END, R8
                RSUB    TB_PRINT, 1
                RBRA    TB_LOOP, 1
TB_END          SYSCALL(exit, 1)

; Print the string at R8, the numbers in R9 and R10 and the end of the line
TB_PRINT2       SYSCALL(enter, 1)
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

TB_PRINT        SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RET

STR_SET         .ASCII_W "SET "
STR_SETTING     .ASCII_W "SETTING "
STR_SELECT      .ASCII_W "SELECT "
STR_BITS        .ASCII_W "BITS "
STR_SHOW        .ASCII_W "SHOW"
STR_END         .ASCII_W "END"
STR_CHANGED     .ASCII_W "REGISTERS CHANGED"
STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; What the routines need
; ----------------------------------------------------------------------------

VD_ACTIVE       OR      0x0004, SR              ; there are drives
                RET

VD_MNT_ST_GET   INCRB
                MOVE    TB_STATUS, R0
                MOVE    @R0, R8
                DECRB
                RET

                ; menu line of a drive
VD_MENGRP       MOVE    DRIVE_LINES, R9
                ADD     R8, R9
                MOVE    @R9, R9
                OR      0x0004, SR
                RET

                ; menu line of a ROM
CRTROM_M_GI     MOVE    ROM_LINES, R9
                ADD     R8, R9
                MOVE    @R9, R9
                OR      0x0004, SR
                RET

                ; Carry = 1: there is another change: ROM in R8, state in R9
CRTROM_MLST_GET INCRB
                MOVE    TB_CHANGES, R0
                MOVE    @R0, R1
                CMP     0xFFFF, @R1
                RBRA    CRTROM_MLST_0, Z
                MOVE    @R1++, R8
                MOVE    @R1++, R9
                MOVE    R1, @R0
                DECRB
                OR      0x0004, SR
                RET
CRTROM_MLST_0   DECRB
                AND     0xFFFB, SR
                RET

                ; the bits of the menu are written after this call, so print
                ; what the last write did in the next one
OPTM_SET        SYSCALL(enter, 1)
                MOVE    R9, R10
                MOVE    R8, R9
                MOVE    STR_SET, R8
                RSUB    TB_PRINT2, 1
                MOVE    TB_CFM_DATA, R8         ; some bits are set already
                MOVE    0x5555, @R8
                SYSCALL(leave, 1)
                RET

                ; the same for a ROM
M2M$SET_SETTING SYSCALL(enter, 1)
                MOVE    R9, R10
                MOVE    R8, R9
                MOVE    STR_SETTING, R8
                RSUB    TB_PRINT2, 1
                SYSCALL(leave, 1)
                RET

OPTM_SHOW       MOVE    STR_SHOW, R8
                RBRA    TB_PRINT, 1

OPTM_SELECT     SYSCALL(enter, 1)
                MOVE    R9, R10
                MOVE    R8, R9
                MOVE    STR_SELECT, R8
                RSUB    TB_PRINT2, 1
                SYSCALL(leave, 1)
                RET

                ; the generated code calls this after a drive
TB_BITS         SYSCALL(enter, 1)
                MOVE    TB_CFM_ADDR, R9
                MOVE    @R9, R9
                MOVE    TB_CFM_DATA, R10
                MOVE    @R10, R10
                MOVE    STR_BITS, R8
                RSUB    TB_PRINT2, 1
                SYSCALL(leave, 1)
                RET

FATAL           SYSCALL(exit, 1)
ERR_FATAL_INST
ERR_FATAL_INST4
ERR_FATAL_INSTB .DW     0

; ----------------------------------------------------------------------------
; Code under test, the generated table and the variables
; ----------------------------------------------------------------------------

OPTM_SEL_SEL    .EQU    1

#include "menu_update.asm"

OPTM_CUR_SEL    .BLOCK 1
OPTM_DIRECT     .BLOCK 1
VDRIVES_NUM     .BLOCK 1
TB_STATUS       .BLOCK 1                        ; one bit per mounted drive
TB_CHANGES      .BLOCK 1                        ; next change of a ROM
TB_CFM_ADDR     .BLOCK 1                        ; instead of M2M$CFM_ADDR
TB_CFM_DATA     .BLOCK 1                        ; instead of M2M$CFM_DATA
