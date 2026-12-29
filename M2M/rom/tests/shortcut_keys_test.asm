; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for CORE/m2m-rom/shortcut_keys.asm: what the keys F9 to F14 do
; in the demo core. Each key is pressed twice. The routines of shortcuts.asm
; are stand-ins that print what they get.
;
; shortcut_keys_test.py runs this program and judges what it prints:
;    python3 M2M/rom/tests/shortcut_keys_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                XOR     R0, R0                  ; R0: function key
TB_KEY          XOR     R1, R1                  ; R1: how often it was pressed
TB_AGAIN        MOVE    STR_KEY, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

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
                RBRA    TB_NEXT, Z
                MOVE    STR_REPEAT, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)

TB_NEXT         ADD     1, R1
                CMP     2, R1
                RBRA    TB_AGAIN, !Z
                ADD     1, R0
                CMP     6, R0
                RBRA    TB_KEY, !Z
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; What the keys use
; ----------------------------------------------------------------------------

SC$PRESS        SYSCALL(enter, 1)
                MOVE    R8, R9
                MOVE    STR_PRESS, R8
                RSUB    TB_PRINT, 1
                SYSCALL(leave, 1)
                MOVE    1, R8                   ; the line was selected
                RET

M2M$GET_SETTING INCRB
                MOVE    TB_SETTING, R0
                MOVE    @R0, R9
                DECRB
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
