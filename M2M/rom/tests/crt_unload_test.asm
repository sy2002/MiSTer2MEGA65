; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for CRTROM_M_UNLD and CRTROM_G_ID in crts-and-roms.asm, which a
; core uses in its callback UNLOAD_CRTROM: unload a cartridge or ROM, and find
; the cartridge or ROM that belongs to a menu group.
;
; The control register of the device is a stand-in: its parser becomes idle
; after some questions, or never. The last ROM has no such register.
;
; crt_unload_test.py cuts the routines out of crts-and-roms.asm, runs this
; program and judges what it prints:
;    python3 M2M/rom/tests/crt_unload_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                MOVE    CRTROM_MAN_NUM, R8
                MOVE    TB_ROMS, @R8

                ; Unload each ROM while all of them are loaded
                MOVE    UNLOADS, R0             ; R0: table of ROM | questions
TB_UNLOAD       MOVE    @R0++, R1               ; R1: ROM
                CMP     0xFFFF, R1
                RBRA    TB_FIND, Z
                MOVE    TB_QUESTIONS, R8
                MOVE    @R0++, @R8
                MOVE    CRTROM_MAN_LDF, R8
                MOVE    1, @R8++
                MOVE    1, @R8++
                MOVE    1, @R8++
                MOVE    1, @R8

                MOVE    R1, R8
                MOVE    0x1234, R9
                MOVE    0x5678, R10
                RSUB    CRTROM_M_UNLD, 1
                CMP     R1, R8
                RBRA    TB_CHANGED, !Z
                CMP     0x1234, R9
                RBRA    TB_CHANGED, !Z
                CMP     0x5678, R10
                RBRA    TB_CHANGED, !Z

                MOVE    STR_LOADED, R8          ; "LOADED <flag of each ROM>"
                SYSCALL(puts, 1)
                MOVE    CRTROM_MAN_LDF, R2
                MOVE    @R2++, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    @R2++, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    @R2++, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    @R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_UNLOAD, 1

TB_CHANGED      MOVE    STR_CHANGED, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_UNLOAD, 1

                ; Which ROM belongs to a menu group?
TB_FIND         MOVE    GROUPS, R0              ; R0: table of groups
TB_FIND_1       MOVE    @R0++, R1               ; R1: group
                CMP     0xFFFF, R1
                RBRA    TB_END, Z
                MOVE    STR_GROUP, R8           ; "GROUP <group> <Carry> <R8>"
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    R1, R8
                MOVE    0x1234, R9
                RSUB    CRTROM_G_ID, 1
                MOVE    SR, R2
                MOVE    R8, R3
                CMP     0x1234, R9
                RBRA    TB_FIND_2, Z
                MOVE    STR_CHANGED, R8
                SYSCALL(puts, 1)
TB_FIND_2       MOVE    R2, R8
                AND     0x0004, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_FIND_1, 1
TB_END          SYSCALL(exit, 1)

TB_SPACE        SYSCALL(enter, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; What the routines need
; ----------------------------------------------------------------------------

                ; "WRITE <device> <register> <value>"
CRTROM_CSR_W    SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    TB_DEVICE, R1
                MOVE    R0, @R1
                MOVE    STR_WRITE, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                RSUB    TB_SPACE, 1
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

                ; the state of the parser: busy at first. It is an error to
                ; ask another device or for another register
CRTROM_CSR_R    INCRB
                MOVE    CRTROM_CSR_PT_PRSNG, R10
                CMP     CRTROM_CSR_PARSEST, R9
                RBRA    TB_CSR_BAD, !Z
                MOVE    TB_DEVICE, R0
                CMP     @R0, R8
                RBRA    TB_CSR_BAD, !Z
                MOVE    TB_QUESTIONS, R0
                CMP     0xFFFF, @R0             ; never becomes idle
                RBRA    TB_CSR_RET, Z
                CMP     0, @R0
                RBRA    TB_CSR_IDLE, Z
                SUB     1, @R0
                RBRA    TB_CSR_RET, 1
TB_CSR_IDLE     MOVE    CRTROM_CSR_PT_IDLE, R10
TB_CSR_RET      DECRB
                RET
TB_CSR_BAD      MOVE    STR_BAD, R8
FATAL           SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

                ; only the last ROM has no control register
CRTROM_HAS_CSR  AND     0xFFFB, SR
                CMP     TB_PLAIN, R8
                RBRA    TB_HAS_CSR_RET, Z
                OR      0x0004, SR
TB_HAS_CSR_RET  RET

                ; menu group with flags, and line
CRTROM_M_GI     MOVE    ROM_GROUPS, R9
                ADD     R8, R9
                MOVE    @R9, R8
                MOVE    0x0077, R9
                OR      0x0004, SR
                RET

STR_WRITE       .ASCII_W "WRITE "
STR_LOADED      .ASCII_W "LOADED "
STR_GROUP       .ASCII_W "GROUP "
STR_CHANGED     .ASCII_W "REGISTERS CHANGED "
STR_BAD         .ASCII_W "WRONG DEVICE OR REGISTER"
STR_BLANK       .ASCII_W " "
LOG_STR_ROMUNL  .ASCII_W "UNLOADED "
LOG_STR_ROMUNLT .ASCII_W " LATE"
ERR_FATAL_INST  .ASCII_W "WRONG NUMBER"
ERR_FATAL_INSTC .EQU    12

; ----------------------------------------------------------------------------
; Code under test, the generated tables and the variables
; ----------------------------------------------------------------------------

#include "crt_unload_code.asm"

CRTROM_MAN_NUM  .BLOCK 1
CRTROM_MAN_LDF  .BLOCK 4
TB_QUESTIONS    .BLOCK 1                        ; until the parser is idle
TB_DEVICE       .BLOCK 1                        ; device of the last WRITE
