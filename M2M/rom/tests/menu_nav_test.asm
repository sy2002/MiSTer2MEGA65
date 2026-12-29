; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the navigation in menu.asm: runs OPTM_RUN with the keys of
; a script instead of a user. There is no screen: the functions that draw do
; nothing, and the other callbacks print what happens:
;
;    K L=<level> C=<cursor> P=<parent> O=<opener>   the menu waits for a key
;    W I=<line>                                     a line with %s is drawn
;    S G=<group word> I=<item> K=<key>              an item was selected
;    R C=<cursor>                                   the menu was closed
;
; A script is a list of keys. If bit 15 of a key is set, the menu is drawn
; anew before the key arrives, as the Shell does it when the state of a drive
; changes. When a key closes the menu and there are more keys in the script,
; the menu is opened again.
;
; menu_nav_test.py generates the menus and scripts, runs this program and
; judges what it prints:
;    python3 M2M/rom/tests/menu_nav_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                MOVE    SCRIPTS, R0             ; R0: table of scripts
NT_NEXT         MOVE    @R0++, R1               ; R1: script
                RBRA    NT_DONE, Z              ; end of table

                MOVE    STR_MENU, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)

                MOVE    @R1++, R2               ; R2: start line
                MOVE    NT_REC, R3              ; menu for the init record
                ADD     OPTM_IR_SIZE, R3
                MOVE    @R1++, R4               ; R4: number of lines
                MOVE    R4, @R3
                MOVE    NT_REC, R3
                ADD     OPTM_IR_ITEMS, R3
                MOVE    @R1++, @R3
                MOVE    NT_REC, R3
                ADD     OPTM_IR_GROUPS, R3
                MOVE    @R1++, @R3
                MOVE    @R1++, R5               ; the menu changes the state..
                MOVE    NT_STATE, R6            ; ..of the lines: use a copy
NT_COPY         MOVE    @R5++, @R6++
                SUB     1, R4
                RBRA    NT_COPY, !Z
                MOVE    @R1++, R3               ; number of keys
                MOVE    NT_KEYS, R4
                MOVE    R1, @R4
                MOVE    NT_KEYS_END, R4
                ADD     R3, R1
                MOVE    R1, @R4

                MOVE    NT_REC, R8
                XOR     R9, R9                  ; x and y
                XOR     R10, R10
                MOVE    30, R11                 ; width and height
                MOVE    30, R12
                RSUB    OPTM_INIT, 1

                ; Draw and run the menu like HELP_MENU does it
NT_RUN          RSUB    OPTM_SHOW, 1
                MOVE    R2, R8
                RSUB    OPTM_RUN, 1
                MOVE    R8, R2                  ; cursor for the next time

                MOVE    STR_R, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                MOVE    NT_KEYS, R8             ; more keys?
                MOVE    NT_KEYS_END, R9
                CMP     @R8, @R9
                RBRA    NT_RUN, !Z              ; yes: open the menu again
                RBRA    NT_NEXT, 1

NT_DONE         SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; The callbacks of the menu
; ----------------------------------------------------------------------------

NT_NOTHING      RET                             ; all functions that draw

                ; print the state of the menu, return the next key of the script
NT_GETKEY       INCRB
                MOVE    STR_K, R8
                MOVE    OPTM_MENULEVEL, R9
                RSUB    NT_PRINT, 1
                MOVE    STR_C, R8
                MOVE    OPTM_CUR_SEL, R9
                RSUB    NT_PRINT, 1
                MOVE    STR_P, R8
                MOVE    OPTM_LVL_PARENT, R9
                RSUB    NT_PRINT, 1
                MOVE    STR_O, R8
                MOVE    OPTM_LVL_OPENER, R9
                RSUB    NT_PRINT, 1
                SYSCALL(crlf, 1)

                MOVE    NT_KEYS, R0
                MOVE    NT_KEYS_END, R1
                CMP     @R0, @R1
                RBRA    NT_GK_KEY, !Z
                MOVE    STR_X, R8               ; the script is too short
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

NT_GK_KEY       MOVE    @R0, R1
                ADD     1, @R0
                MOVE    @R1, R2                 ; R2: key
                MOVE    R2, R3
                AND     0x8000, R3
                RBRA    NT_GK_RET, Z
                RSUB    OPTM_SHOW, 1            ; draw the menu anew
                MOVE    OPTM_CUR_SEL, R8
                MOVE    @R8, R8
                MOVE    OPTM_SEL_SEL, R9
                RSUB    OPTM_SELECT, 1
NT_GK_RET       MOVE    R2, R8
                AND     0x7FFF, R8
                DECRB
                RET

                ; a line that has a %s is drawn: keep the text as it is
NT_CB_SHOW      INCRB
                MOVE    R8, R0
                MOVE    STR_W, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET

                ; an item was selected
NT_CB_SEL       INCRB
                MOVE    R8, R0
                MOVE    STR_S, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    STR_I, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    STR_KEY, R8
                SYSCALL(puts, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET

NT_FATAL        SYSCALL(puts, 1)                ; the message and the code
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

                ; print the string at R8 and the variable at R9
NT_PRINT        SYSCALL(puts, 1)
                MOVE    @R9, R8
                SYSCALL(puthex, 1)
                RET

NT_REC          .DW     NT_NOTHING, NT_NOTHING, NT_NOTHING, NT_NOTHING
                .DW     NT_NOTHING, NT_NOTHING, NT_GETKEY
                .DW     NT_CB_SEL, NT_CB_SHOW, NT_FATAL
                .DW     0x0078, 0, 0x0078, 0    ; selection characters
                .DW     0, 0, 0                 ; size, items, groups: above
                .DW     NT_STATE, NT_NO_LINES

STR_MENU        .ASCII_W "MENU"
STR_K           .ASCII_W "K L="
STR_C           .ASCII_W " C="
STR_P           .ASCII_W " P="
STR_O           .ASCII_W " O="
STR_W           .ASCII_W "W I="
STR_S           .ASCII_W "S G="
STR_I           .ASCII_W " I="
STR_KEY         .ASCII_W " K="
STR_R           .ASCII_W "R C="
STR_X           .ASCII_W "THE SCRIPT IS TOO SHORT"

; ----------------------------------------------------------------------------
; Code under test, the generated scripts and the variables
; ----------------------------------------------------------------------------

#include "../menu.asm"
#include "menu_nav_scripts.asm"

#include "../menu_vars.asm"
NT_KEYS         .BLOCK 1                        ; next key of the script
NT_KEYS_END     .BLOCK 1
NT_STATE        .BLOCK 256                      ; state of the lines
NT_NO_LINES     .BLOCK 256                      ; no separator lines
