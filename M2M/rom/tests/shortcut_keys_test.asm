; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for CORE/m2m-rom/shortcut_keys.asm: what the keys F9 to F14 do
; in the demo core. The routines of shortcuts.asm and VD_NEXT_DISK are
; stand-ins that print what they get.
;
; shortcut_keys_test.py runs this program and judges what it prints:
;    python3 M2M/rom/tests/shortcut_keys_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    KEYS, R1                ; R1: table of keys
TB_KEY          MOVE    @R1++, R0               ; R0: function key
                CMP     0xFFFF, R0
                RBRA    TB_END, Z
                MOVE    TB_STATUS, R8           ; result of VD_NEXT_DISK, or..
                MOVE    @R1++, @R8              ; ..the line of the volume
                MOVE    R0, R9
                MOVE    STR_KEY, R8
                RSUB    TB_PRINT, 1

                MOVE    R0, R8
                MOVE    0x1234, R9
                RSUB    SC_KEY, 1
                MOVE    SR, R2                  ; R2: Carry = repeat
                AND     0x0004, R2
                CMP     R0, R8
                RBRA    TB_CHANGED, !Z
                CMP     0x1234, R9
                RBRA    TB_REPEAT, Z
TB_CHANGED      MOVE    STR_CHANGED, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
TB_REPEAT       CMP     0, R2
                RBRA    TB_KEY, Z
                MOVE    STR_REPEAT, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_KEY, 1
TB_END          SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; What the keys use
; ----------------------------------------------------------------------------

SC$SESSION      INCRB
                MOVE    R9, R0                  ; the routine gets R9 in R8
                MOVE    R8, R1
                MOVE    STR_SESSION, R8
                RSUB    TB_PRINT, 1
                MOVE    R0, R8
                ASUB    R1, 1
                MOVE    R0, R9
                DECRB
                RET

VD_NEXT_DISK    MOVE    R8, R9
                MOVE    STR_NEXT, R8
                RSUB    TB_PRINT, 1
                MOVE    TB_STATUS, R8
                MOVE    @R8, R8
                MOVE    STR_FILE, R9
                RET

SC$MSG_START    MOVE    R8, @--SP
                MOVE    STR_MESSAGE, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
SC$MSG_ADD      SYSCALL(puts, 1)
                RET

SC$MSG_SHOW     SYSCALL(enter, 1)
                MOVE    STR_SHOW, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

SC$PRESS_IN
SC$PRESS        SYSCALL(enter, 1)
                MOVE    R8, R9
                MOVE    STR_PRESS, R8
                RSUB    TB_PRINT, 1
                SYSCALL(leave, 1)
                MOVE    1, R8                   ; the line was selected
                RET

                ; the lines of the volume: 1 for the line in TB_STATUS
M2M$GET_SETTING INCRB
                MOVE    TB_STATUS, R0
                MOVE    R8, R1
                SUB     OSM_VOLUME_100, R1
                MOVE    1, R9
                CMP     @R0, R1
                RBRA    TB_GET_RET, Z
                XOR     R9, R9
                CMP     21, R1                  ; another line of the volume?
                RBRA    TB_GET_RET, N
                MOVE    TB_SETTING, R0          ; no: the switch
                MOVE    @R0, R9
TB_GET_RET      DECRB
                RET

M2M$SET_SETTING SYSCALL(enter, 1)
                MOVE    TB_SETTING, R0
                MOVE    R9, @R0
                MOVE    R9, R0
                MOVE    R8, R9
                MOVE    STR_SET, R8
                RSUB    TB_PRINT, 1
                MOVE    R0, R9
                MOVE    STR_TO, R8
                RSUB    TB_PRINT, 1
                SYSCALL(leave, 1)
                RET

SC$SAVE_LATER   SYSCALL(enter, 1)
                MOVE    STR_SAVE, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

SC$TOAST2       SYSCALL(enter, 1)
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

                ; "<string at R8><R9>\n"
TB_PRINT        SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RET

STR_KEY         .ASCII_W "KEY "
STR_PRESS       .ASCII_W "PRESS "
STR_SESSION     .ASCII_W "SESSION "
STR_NEXT        .ASCII_W "NEXT DISK "
STR_FILE        .ASCII_W "SIDE B.D64"
STR_MESSAGE     .ASCII_W "MESSAGE "
STR_SHOW        .ASCII_W " SHOW"
STR_SET         .ASCII_W "SET "
STR_TO          .ASCII_W "TO "
STR_SAVE        .ASCII_W "SAVE LATER"
STR_REPEAT      .ASCII_W "REPEAT"
STR_CHANGED     .ASCII_W "REGISTERS CHANGED"

; ----------------------------------------------------------------------------
; Code under test, the generated names and the variables
; ----------------------------------------------------------------------------

#include "shortcut_names.asm"
#include "../../../CORE/m2m-rom/shortcut_keys.asm"

TB_SETTING      .BLOCK 1                        ; the setting that is toggled
TB_STATUS       .BLOCK 1                        ; result of VD_NEXT_DISK, line of the volume
