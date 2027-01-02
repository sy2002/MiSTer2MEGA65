; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the places in which the Shell connects the keyboard
; shortcuts: the main loop in shell.asm, and VD_INIT in vdrives.asm, which
; clears the variables of HANDLE_MOUNTING.
;
; First it calls VD_INIT with a RAM that is not empty and prints how many of
; these words are not zero afterwards. Then the main loop runs with three keys
; and prints who gets them.
;
; main_loop_test.py cuts the code and the variables out of the files of the
; Shell, runs this program and judges what it prints:
;    python3 M2M/rom/tests/main_loop_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                MOVE    OPTM_DIRECT, R8         ; the variables of
                MOVE    TB_VARS_END, R9         ; HANDLE_MOUNTING
                SUB     R8, R9
                MOVE    0x5555, R10
                SYSCALL(memset, 1)
                RSUB    VD_INIT, 1
                MOVE    OPTM_DIRECT, R0
                XOR     R9, R9                  ; R9: words that are not zero
TB_VAR          CMP     0, @R0++
                RBRA    TB_VAR_1, Z
                ADD     1, R9
TB_VAR_1        CMP     TB_VARS_END, R0
                RBRA    TB_VAR, !Z
                MOVE    STR_NOT_ZERO, R8
                RSUB    TB_PRINT, 1

                MOVE    TB_KEYS, R7             ; R7: next key
                RBRA    MAIN_LOOP, 1

; ----------------------------------------------------------------------------
; The Shell around the code under test
; ----------------------------------------------------------------------------

KEYB$GETKEY     MOVE    @R7++, R8
                RET

SC$MAIN         INCRB
                MOVE    STR_SHORTCUTS, R0
                RBRA    TB_KEY, 1

HELP_MENU       INCRB
                MOVE    STR_MENU, R0
                CMP     0, R8                   ; no key: the last pass
                RBRA    TB_KEY, !Z
                SYSCALL(exit, 1)

                ; print the string at R0 and the key in R8, leave the bank
TB_KEY          MOVE    R8, R9
                MOVE    R0, R8
                RSUB    TB_PRINT, 1
                MOVE    R9, R8
                DECRB
                RET

                ; "<string at R8> <R9>\n"
TB_PRINT        SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RET

FATAL           SYSCALL(puts, 1)
                SYSCALL(exit, 1)
VD_MNT_ST_SET   RET
VD_DRV_WRITE    RET

STR_NOT_ZERO    .ASCII_W "NOT ZERO "
STR_SHORTCUTS   .ASCII_W "SHORTCUTS "
STR_MENU        .ASCII_W "MENU "
ERR_FATAL_VDMAX .ASCII_W "VDMAX\n"
ERR_FATAL_VDBUF .ASCII_W "VDBUF\n"

TB_KEYS         .DW     M2M$KEY_F9, M2M$KEY_HELP, 0

; ----------------------------------------------------------------------------
; Code under test and the variables
; ----------------------------------------------------------------------------

VDRIVES_MAX     .EQU 3

#include "main_loop_code.asm"

HNDL_VD_FILES   .DW     TB_FILE, TB_FILE, TB_FILE
TB_FILE         .BLOCK 1
OPTM_MNT_STATUS .BLOCK 1
OPTM_DTY_STATUS .BLOCK 1
VDRIVES_NUM     .BLOCK 1
VDRIVES_DEVICE  .BLOCK 1
VDRIVES_BUFS    .BLOCK VDRIVES_MAX
VDRIVES_ITERSIZ .BLOCK VDRIVES_MAX

#include "main_loop_vars.asm"
TB_VARS_END     .BLOCK 1
