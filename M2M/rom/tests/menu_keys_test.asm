; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for OPT_MENU_GETKEY in options.asm, which waits for a key and
; translates it for the menu engine.
;
; The keyboard is a table of keys. For every call of OPT_MENU_GETKEY the
; program prints the result and how many keys the routine has read: it reads
; on when a key has no meaning in the menu.
;
; menu_keys_test.py cuts the routine out of options.asm, generates the table,
; runs this program and judges what it prints:
;    python3 M2M/rom/tests/menu_keys_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                MOVE    TB_NEXT, R0
                MOVE    KEYS, @R0
TB_LOOP         MOVE    @R0, R1                 ; R1: keys that were read
                CMP     KEYS_END, R1
                RBRA    TB_END, Z

                RSUB    OPT_MENU_GETKEY, 1      ; the code under test

                SYSCALL(puthex, 1)              ; "<OPTM_KEY_*> <keys read>"
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    @R0, R8
                SUB     R1, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1
TB_END          SYSCALL(exit, 1)

STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; What OPT_MENU_GETKEY needs
; ----------------------------------------------------------------------------

HANDLE_IO       RET
KEYB$SCAN       RET
KEYB$GETKEY     INCRB
                MOVE    TB_NEXT, R0
                MOVE    @R0, R1
                MOVE    @R1++, R8
                MOVE    R1, @R0
                DECRB
                RET

                ; nothing changes while the menu is open
VD_MNT_ST_GET   AND     0xFFFB, SR
                RET
CRTROM_MLST_GET AND     0xFFFB, SR
                RET
VD_DTY_ST_GET   AND     0xFFFB, SR
                RET
_OPTM_GK_MNT    RET
_OPTM_GK_CRTROM RET

; ----------------------------------------------------------------------------
; Code under test, the generated table and the variables
; ----------------------------------------------------------------------------

#include "menu_keys.asm"
#include "../menu.asm"

#include "../menu_vars.asm"
TB_NEXT         .BLOCK 1                        ; next key
