; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the first part of ROSM_SAVE in options.asm: Before the Shell
; saves the settings of the menu, it asks all virtual drives if they have data
; to save. If one of them has, the settings must not be saved now, because the
; drives and the config file share a buffer.
;
; The program tries all numbers of drives: with no unsaved data, and with unsaved
; data in exactly one of them. "SAVE" means that ROSM_SAVE goes on and looks for
; changes, "WAIT" that it does not. It does all of this a second time with
; ROSM_FORCE, which keyboard shortcuts use: "FORCED" means that ROSM_SAVE opens
; the config file without looking for changes. The number behind it is
; ROSM_FORCE after the call.
;
; rosm_save_test.py cuts ROSM_SAVE out of options.asm, runs this program and
; judges what it prints:
;    python3 M2M/rom/tests/rosm_save_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                XOR     R0, R0                  ; R0: number of drives
TB_DRIVES       MOVE    VDRIVES_NUM, R2
                MOVE    R0, @R2
                MOVE    0xFFFF, R1              ; R1: dirty drive, FFFF = none
TB_DIRTY        XOR     R3, R3                  ; R3: 1 = a shortcut forces it
TB_FORCE        MOVE    DIRTY, R2
                MOVE    R1, @R2
                MOVE    ROSM_FORCE, R2
                MOVE    R3, @R2
                MOVE    SAVES, R2
                MOVE    0, @R2
                MOVE    READS, R2
                MOVE    0, @R2

                RSUB    ROSM_SAVE, 1

                MOVE    R0, R8                  ; "<drives> <dirty> <result>
                                                ; <ROSM_FORCE>"
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                MOVE    STR_SAVE, R8
                MOVE    SAVES, R2
                CMP     1, @R2
                RBRA    TB_RESULT, Z
                MOVE    STR_FORCED, R8
                CMP     2, @R2
                RBRA    TB_RESULT, Z
                MOVE    STR_WAIT, R8
TB_RESULT       SYSCALL(puts, 1)
                MOVE    ROSM_FORCE, R2
                MOVE    @R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                XOR     1, R3
                RBRA    TB_FORCE, !Z
                ADD     1, R1
                CMP     R0, R1
                RBRA    TB_DIRTY, !Z
                ADD     1, R0
                CMP     16, R0                  ; the maximum is 15
                RBRA    TB_DRIVES, !Z
                SYSCALL(exit, 1)

; Read a register of the drive R8: destroys R8 like the real one
VD_DRV_READ     INCRB
                MOVE    READS, R0
                ADD     1, @R0
                CMP     16, @R0
                RBRA    TB_ENDLESS, Z
                MOVE    DIRTY, R0
                CMP     R8, @R0
                RBRA    TB_READ_DIRTY, Z
                XOR     R8, R8
                RBRA    TB_READ_RET, 1
TB_READ_DIRTY   MOVE    1, R8
TB_READ_RET     DECRB
                RET

TB_ENDLESS      MOVE    STR_ENDLESS, R8
                SYSCALL(puts, 1)
                SYSCALL(exit, 1)

; No changes: so the test ends here
ROSM_CHANGES    INCRB
                MOVE    SAVES, R0
                MOVE    1, @R0
                DECRB
RMB$DIRTY
ROSM_NO_SETTING AND     0xFFFB, SR              ; clear Carry
RMB$WRITE
RMB$SAVED
SC$SAVE_LATER   RET
SDG$BEGIN       RET                             ; see sd_guard_test.py
SDG_F_SAVE      .EQU 0x0020

; The first access to the config file. It fails, so that the test ends here
TB_SEEK         INCRB
                MOVE    SAVES, R0
                ADD     2, @R0
                DECRB
                MOVE    1, R9
                RET

FATAL           SYSCALL(leave, 1)               ; back to the caller of
                RET                             ; ROSM_SAVE

STR_BLANK       .ASCII_W " "
STR_SAVE        .ASCII_W " SAVE "
STR_FORCED      .ASCII_W " FORCED "
STR_WAIT        .ASCII_W " WAIT "
STR_ENDLESS     .ASCII_W "ENDLESS LOOP\n"

LOG_STR_CFG_NO  .DW 0
LOG_STR_CFG_REM .DW 0
ERR_FATAL_ROSMS .DW 0
ERR_FATAL_ROSMW .DW 0
ERR_FATAL_ROSMF .DW 0
CONFIG_FILE     .DW 1                           ; the settings are remembered
OPTM_ICOUNT     .DW 0
OPTM_FLAGS      .EQU 0

#include "rosm_save_code.asm"

ROSM_FORCE      .BLOCK 1
SDG_FLAGS       .BLOCK 1
VDRIVES_NUM     .BLOCK 1
DIRTY           .BLOCK 1
SAVES           .BLOCK 1
READS           .BLOCK 1
