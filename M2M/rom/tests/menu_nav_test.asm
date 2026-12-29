; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the navigation in menu.asm: runs OPTM_RUN with the keys of
; a script instead of a user. There is no screen: the functions that draw only
; remember for each row of the window if there is a selection mark and in which
; color the row is. The other callbacks print what happens:
;
;    K L=<level> C=<cursor> P=<parent> O=<opener> M=<rows with a mark>
;      H=<rows that are highlighted> T=<rows with a title>
;                                         the menu waits for a key
;    W I=<line> Y=<row>                   a line with %s is drawn in this row
;    S G=<group word> I=<item> K=<key>    an item was selected
;    F I=<line> O=<old line>              the core selected an item itself; FFFF
;                                         means that no other line has changed
;    A H=<rows that are highlighted>      OPTM_SELECT was called for every line,
;                                         also for the hidden ones
;    R C=<cursor>                         the menu was closed
;
; A script is a list of keys. If bit 15 of a key is set, OPTM_SELECT is called
; for every line, and then the menu is drawn anew before the key arrives, as the
; Shell does it when the state of a drive changes. If bit 14 is set, it is no key: the core sets the line in bits 0 to
; 7 to the value in bit 8 while the menu waits for a key. When a key closes the
; menu and there are more keys in the script, the menu is opened again. The
; second list says what the core does in the selection callback: four words
; each for group word, item, and the line and the value that it hands to
; OPTM_SET.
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
                MOVE    NT_REC, R3              ; dependencies: resolve a copy
                ADD     OPTM_IR_SIZE, R3
                MOVE    @R3, R10
                MOVE    @R1++, R8
                MOVE    NT_DEPS, R9
                SYSCALL(memcpy, 1)
                MOVE    R9, R8
                MOVE    NT_REC, R3
                ADD     OPTM_IR_GROUPS, R3
                MOVE    @R3, R9
                RSUB    OPTM_DEPS_RESOLVE, 1
                MOVE    NT_CORE, R3             ; reactions of the core
                MOVE    @R1++, @R3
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
                MOVE    NT_ROWS, R12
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

NT_NOTHING      RET

                ; clear the screen: no marks, all rows in the standard color
NT_CLEAR        SYSCALL(enter, 1)
                MOVE    NT_MARKS, R8
                MOVE    NT_ROWS, R9
                XOR     R10, R10
                SYSCALL(memset, 1)
                MOVE    NT_COLORS, R8
                SYSCALL(memset, 1)
                SYSCALL(leave, 1)
                RET

                ; draw the row R8 in the color R9 (OPTM_SEL_*)
NT_SELECT       INCRB
                MOVE    NT_COLORS, R0
                ADD     R8, R0
                ADD     1, R0                   ; the frame is row 0
                MOVE    R9, @R0
                DECRB
                RET

                ; print the string at R8 at R9|R10: if it starts in the column
                ; of the marks, then its first character is a mark or a blank.
                ; The first one after NT_CB_SHOW is the text for the %s.
NT_PRINTXY      INCRB
                MOVE    NT_TEXT, R0
                CMP     0, @R0
                RBRA    NT_PXY_MARK, Z
                MOVE    0, @R0
                MOVE    R8, R1
                MOVE    STR_Y, R8
                SYSCALL(puts, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    R1, R8
NT_PXY_MARK     CMP     1, R9
                RBRA    NT_PXY_RET, !Z
                MOVE    NT_MARKS, R0
                ADD     R10, R0
                MOVE    0, @R0
                CMP     0x0020, @R8
                RBRA    NT_PXY_RET, Z
                MOVE    1, @R0
NT_PXY_RET      DECRB
                RET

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

                MOVE    STR_M, R8               ; rows that have a mark
                MOVE    NT_MARKS, R9
                MOVE    1, R10
                RSUB    NT_PRINT_ROWS, 1
                MOVE    STR_H, R8               ; rows that are highlighted
                MOVE    NT_COLORS, R9
                MOVE    OPTM_SEL_SEL, R10
                RSUB    NT_PRINT_ROWS, 1
                MOVE    STR_T, R8               ; rows with a title
                MOVE    OPTM_SEL_TLL, R10
                RSUB    NT_PRINT_ROWS, 1
                SYSCALL(crlf, 1)

NT_GK_NEXT      MOVE    NT_KEYS, R0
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
                AND     0x4000, R3              ; the core changes a line?
                RBRA    NT_GK_CORE, !Z
                MOVE    R2, R3
                AND     0x8000, R3
                RBRA    NT_GK_RET, Z

                XOR     R8, R8                  ; every line
                MOVE    NT_REC, R0
                ADD     OPTM_IR_SIZE, R0
NT_GK_ALL       MOVE    OPTM_SEL_SEL, R9
                RSUB    OPTM_SELECT, 1
                ADD     1, R8
                CMP     @R0, R8
                RBRA    NT_GK_ALL, !Z
                MOVE    STR_A, R8
                MOVE    NT_COLORS, R9
                MOVE    OPTM_SEL_SEL, R10
                RSUB    NT_PRINT_ROWS, 1
                SYSCALL(crlf, 1)

                RSUB    OPTM_SHOW, 1            ; draw the menu anew
                MOVE    OPTM_CUR_SEL, R8
                MOVE    @R8, R8
                MOVE    OPTM_SEL_SEL, R9
                RSUB    OPTM_SELECT, 1
NT_GK_RET       MOVE    R2, R8
                AND     0x7FFF, R8
                DECRB
                RET

                ; The menu goes on without a key if its lines have changed. The
                ; key that comes back must have no effect.
NT_GK_CORE      MOVE    R2, R8                  ; line
                AND     0x00FF, R8
                MOVE    R2, R9                  ; value
                SHR     8, R9
                AND     0x0001, R9
                RSUB    NT_SET, 1
                MOVE    OPTM_RELIST, R0
                CMP     0, @R0
                RBRA    NT_GK_NEXT, Z
                MOVE    OPTM_KEY_SELECT, R8
                DECRB
                RET

                ; a line that has a %s is drawn: keep the text as it is
NT_CB_SHOW      INCRB
                MOVE    R8, R0
                MOVE    STR_W, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    NT_TEXT, R8             ; NT_PRINTXY adds the row
                MOVE    1, @R8
                MOVE    R0, R8
                DECRB
                RET

                ; an item was selected
NT_CB_SEL       SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    R9, R1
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

                MOVE    NT_CORE, R2             ; does the core react?
                MOVE    @R2, R2
NT_CBS_NEXT     MOVE    @R2++, R3               ; group word, 0 = end of list
                RBRA    NT_CBS_RET, Z
                MOVE    @R2++, R4               ; item
                MOVE    @R2++, R8               ; line
                MOVE    @R2++, R9               ; value
                CMP     R0, R3
                RBRA    NT_CBS_NEXT, !Z
                CMP     R1, R4
                RBRA    NT_CBS_NEXT, !Z
                RSUB    NT_SET, 1
NT_CBS_RET      SYSCALL(leave, 1)
                RET

                ; the core sets the line R8 to the value R9
NT_SET          SYSCALL(enter, 1)
                MOVE    0xFFFF, R10
                RSUB    OPTM_SET, 1
                MOVE    R8, R4
                MOVE    STR_F, R8
                SYSCALL(puts, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                MOVE    STR_O, R8
                SYSCALL(puts, 1)
                MOVE    R10, R8                 ; line that is deselected
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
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

                ; print the string at R8 and the rows of the list at R9 that
                ; have the value R10
NT_PRINT_ROWS   INCRB
                SYSCALL(puts, 1)
                MOVE    R9, R0
                XOR     R1, R1
NT_PR_ROW       CMP     R10, @R0++
                RBRA    NT_PR_NEXT, !Z
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
NT_PR_NEXT      ADD     1, R1
                CMP     NT_ROWS, R1
                RBRA    NT_PR_ROW, !Z
                DECRB
                RET

NT_REC          .DW     NT_CLEAR, NT_NOTHING, NT_NOTHING, NT_PRINTXY
                .DW     NT_NOTHING, NT_SELECT, NT_GETKEY
                .DW     NT_CB_SEL, NT_CB_SHOW, NT_FATAL
                .DW     0x0078, 0, 0x0078, 0    ; selection characters
                .DW     0, 0, 0                 ; size, items, groups: above
                .DW     NT_STATE, NT_NO_LINES, NT_DEPS

NT_ROWS         .EQU    30                      ; height of the window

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
STR_M           .ASCII_W " M="
STR_H           .ASCII_W " H="
STR_A           .ASCII_W "A H="
STR_T           .ASCII_W " T="
STR_Y           .ASCII_W " Y="
STR_F           .ASCII_W "F I="
STR_BLANK       .ASCII_W " "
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
NT_DEPS         .BLOCK 256                      ; resolved dependencies
NT_CORE         .BLOCK 1                        ; reactions of the core
NT_MARKS        .BLOCK NT_ROWS                  ; per row: 1 = there is a mark
NT_COLORS       .BLOCK NT_ROWS                  ; per row: OPTM_SEL_*
NT_TEXT         .BLOCK 1                        ; 1 = the text for a %s follows
