; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the menu lines of the virtual drives and ROMs: OPTM_CB_SHOW
; of options.asm puts the name of the file or a text like <Saving> into the
; line, and HELP_MENU checks whether there is enough memory for these lines.
;
; The program plays a list of steps: a file is mounted, the drive has unsaved
; data, the menu is drawn. The data of config.vhd and the state of the drives
; are part of the list.
;
; drive_lines_test.py cuts the code out of the files, generates the list, runs
; this program and judges what it prints:
;    python3 M2M/rom/tests/drive_lines_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                ; ------------------------------------------------------------
                ; The check of the memory
                ; ------------------------------------------------------------

                MOVE    SIZES, R0               ; R0: current case
_TB_SIZE        CMP     0xFFFF, @R0
                RBRA    _TB_STEPS, Z
                MOVE    VDRIVES_NUM, R1
                MOVE    @R0++, @R1
                MOVE    OPTM_SCOUNT, R1
                MOVE    @R0++, @R1
                MOVE    CRTROM_MAN_NUM, R1
                MOVE    @R0++, @R1
                MOVE    SCR$OSM_O_DX, R1
                MOVE    @R0++, @R1
                MOVE    OPTM_HEAP_SIZE, R1
                MOVE    @R0++, @R1
                MOVE    OPTM_HEAP, R1
                MOVE    0x1000, @R1
                MOVE    R0, @--SP
                MOVE    TB_STACK, R1
                MOVE    SP, @R1
                RSUB    TB_HEAP_CHECK, 1        ; prints the demand
_TB_SIZE_OK     MOVE    OPTM_HEAP_LAST, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    @SP++, R0
                RBRA    _TB_SIZE, 1

                ; ------------------------------------------------------------
                ; The lines of the menu
                ; ------------------------------------------------------------

_TB_STEPS       MOVE    VDRIVES_NUM, R1
                MOVE    TB_DRIVES, @R1
                MOVE    OPTM_SCOUNT, R1
                MOVE    TB_SUBMENUS, @R1
                MOVE    CRTROM_MAN_NUM, R1
                MOVE    TB_ROMS, @R1
                MOVE    SCR$OSM_O_DX, R1
                MOVE    TB_WIDTH, @R1
                MOVE    OPTM_HEAP, R1
                MOVE    TB_SLOTS, @R1
                MOVE    OPTM_HEAP_SIZE, R1
                MOVE    0x1000, @R1
                MOVE    TB_SLOTS, R8            ; guard behind the last slot
                MOVE    0x1000, R9
                MOVE    0xA5A5, R10
                SYSCALL(memset, 1)
                RSUB    TB_HEAP_CHECK, 1        ; sets OPTM_HEAP_LAST
                SYSCALL(crlf, 1)

                MOVE    TB_STACK, R0            ; from now on FATAL is the end
                MOVE    0, @R0
                MOVE    M2M$RAMROM_DATA, R0     ; menu groups: 1, 2, 3, ...
                XOR     R1, R1
_TB_GROUPS      ADD     1, R1
                MOVE    R1, @R0++
                CMP     TB_LINES, R1
                RBRA    _TB_GROUPS, !Z

                MOVE    STEPS, R0               ; R0: current step
_TB_STEP        MOVE    @R0++, R1               ; address of the routine
                RBRA    _TB_END, Z
                MOVE    @R0++, R8               ; drive or ROM
                MOVE    @R0++, R9               ; name or state
                ASUB    R1, 1
                RBRA    _TB_STEP, 1

                ; nothing behind the last slot was written
_TB_END         MOVE    OPTM_HEAP_LAST, R8
                MOVE    @R8, R8
                MOVE    TB_PARK_SIZE, R9
                ADD     R9, R8
                MOVE    TB_SLOTS, R9
                ADD     0x1000, R9
_TB_GUARD       CMP     0xA5A5, @R8
                RBRA    _TB_GUARD_BAD, !Z
                ADD     1, R8
                CMP     R8, R9
                RBRA    _TB_GUARD, !Z
                SYSCALL(exit, 1)
_TB_GUARD_BAD   SYSCALL(puthex, 1)
                MOVE    TB_BAD, R8
                SYSCALL(puts, 1)
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Steps: R8 and R9 are the two words behind the name of the routine
; ----------------------------------------------------------------------------

; Mount the file R9 in drive R8, or load it as a ROM: numbers behind the drives
; are ROMs. HANDLE_MOUNTING writes the name into the slot, at most
; @SCR$OSM_O_DX - 1 characters, and clears the flag in the last word.
TB_MOUNT        INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    TB_STATE, R2
                ADD     R0, R2
                MOVE    1, @R2
                CMP     TB_DRIVES, R0           ; a drive?
                RBRA    _TB_MOUNT_1, N          ; yes
                ADD     TB_SUBMENUS, R0         ; no: behind the submenus
_TB_MOUNT_1     MOVE    R0, R8
                MOVE    TB_WIDTH, R9
                SYSCALL(mulu, 1)
                ADD     TB_SLOTS, R10
                MOVE    R1, R8
                MOVE    R10, R9
                SYSCALL(strcpy, 1)
                ADD     TB_WIDTH, R9
                SUB     1, R9
                MOVE    0, @R9
                DECRB
                RET

; The state of drive R8: 0 = unmounted, 1 = mounted, 2 = unsaved data
TB_SET          INCRB
                MOVE    TB_STATE, R0
                ADD     R8, R0
                MOVE    R9, @R0
                DECRB
                RET

; Draw the menu: print the text that each line shows
TB_DRAW         SYSCALL(enter, 1)
                XOR     R0, R0
_TB_DRAW_1      MOVE    R0, R1                  ; R1: "%s" line of this item
                ADD     TB_LABELS, R1
                MOVE    @R1, R8
                RBRA    _TB_DRAW_RET, Z
                MOVE    R0, R9
                RSUB    OPTM_CB_SHOW, 1
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                ADD     1, R0
                RBRA    _TB_DRAW_1, 1
_TB_DRAW_RET    SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Stand-ins for the other parts of the Shell
; ----------------------------------------------------------------------------

                ; menu groups: drive n is group n + 1, the ROM comes next
VD_DRVNO        CMP     R8, TB_DRIVES
                RBRA    TB_NO, N
                SUB     1, R8
                RBRA    TB_YES, 1
CRTROM_M_NO     SUB     TB_DRIVES, R8
                SUB     1, R8
                RBRA    TB_YES, 1
CRTROM_CHK_NO   RET

VD_MOUNTED      INCRB
                MOVE    TB_STATE, R0
                ADD     R8, R0
                CMP     0, @R0
                DECRB
                RBRA    TB_NO, Z
TB_YES          OR      0x0004, SR
                RET
TB_NO           AND     0xFFFB, SR
                RET

                ; the only register that is read: unsaved data
VD_DRV_READ     INCRB
                MOVE    TB_STATE, R0
                ADD     R8, R0
                XOR     R8, R8
                CMP     2, @R0
                RBRA    _TB_READ_RET, !Z
                MOVE    1, R8
_TB_READ_RET    DECRB
                RET

                ; R8 = address of the text of config.vhd in the 4k window
TB_TEXT         INCRB
                MOVE    TB_WINDOW, R0
                MOVE    @R0, R0
                MOVE    S_MOUNT, R8
                CMP     M2M$CFG_OPTM_MSTR, R0
                RBRA    _TB_TEXT_RET, Z
                MOVE    S_SAVING, R8
                CMP     M2M$CFG_OPTM_SSTR, R0
                RBRA    _TB_TEXT_RET, Z
                MOVE    S_CRTROM, R8
                CMP     M2M$CFG_OPTM_CRSTR, R0
                RBRA    _TB_TEXT_RET, Z
                MOVE    TB_BAD, R8
_TB_TEXT_RET    DECRB
                RET

                ; R10 = words that the lines need
LOG_HEAP2       MOVE    R8, @--SP
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                RET

                ; R9 = words that are missing. Continue with the next case
FATAL           SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    TB_STACK, R0
                CMP     0, @R0
                RBRA    _TB_FATAL_END, Z
                MOVE    @R0, SP
                RBRA    _TB_SIZE_OK, 1
_TB_FATAL_END   SYSCALL(exit, 1)

                ; there are no submenus here
SUBMENU_SUMMARY RET
OPTM_SUMM_SCAN  RET
SAVE_DEVSEL     RET
RESTORE_DEVSEL  RET
FATAL_IDX       RBRA    FATAL, 1

TB_BLANK        .ASCII_W " "
ERR_F_MENUSUB                                   ; none of these may happen
ERR_F_MENUNGRP
ERR_F_MENUDRV
ERR_F_NO_S
ERR_FATAL_INST
TB_BAD          .ASCII_W "BAD "
ERR_FATAL_HEAP2 .ASCII_W "FATAL "
ERR_FATAL_INST1 .EQU    1
ERR_FATAL_INST6 .EQU    6
ERR_FATAL_INST8 .EQU    8
ERR_FATAL_INST9 .EQU    9
OPTM_SUBMENU    .EQU    0x4000
OPTM_IR_ITEMS   .EQU    0
OPTM_IR_STDSEL  .EQU    0
OPTM_NL         .ASCII_W "\n"
FN_ELLIPSIS     .ASCII_W "..."

; ----------------------------------------------------------------------------
; Code under test and the list
; ----------------------------------------------------------------------------

#include "drive_lines_code.asm"
#include "drive_lines_steps.asm"

; ----------------------------------------------------------------------------
; Variables
; ----------------------------------------------------------------------------

VDRIVES_NUM     .BLOCK 1
OPTM_SCOUNT     .BLOCK 1
OPTM_ICOUNT     .BLOCK 1
CRTROM_MAN_NUM  .BLOCK 1
SCR$OSM_O_DX    .BLOCK 1
OPTM_HEAP       .BLOCK 1
OPTM_HEAP_LAST  .BLOCK 1
OPTM_HEAP_SIZE  .BLOCK 1
SCRATCH_HEX     .BLOCK 5
HEAP            .BLOCK 1
TB_STACK        .BLOCK 1
TB_DEVICE       .BLOCK 1                        ; M2M$RAMROM_DEV
TB_WINDOW       .BLOCK 1                        ; M2M$RAMROM_4KWIN
TB_STATE        .BLOCK TB_DRIVES                ; state of the drives and..
CRTROM_MAN_LDF  .BLOCK TB_ROMS                  ; ..behind it the ones of the ROMs
TB_SLOTS        .BLOCK 1                        ; needs 0x1000 words
