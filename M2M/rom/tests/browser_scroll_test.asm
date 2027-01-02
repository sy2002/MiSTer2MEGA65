; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the list of the file browser: SELECT_FILE and SHOW_DIR of
; selectfile.asm together with screen.asm.
;
; A cursor key moves the highlight, or it scrolls the list. The program prints
; the whole screen each time the browser waits for a key. The screen is plain
; RAM: browser_scroll_test.py moves the addresses in the code of the Shell.
;
; What the program prints:
;
;    = <x> <y> <n>          the browser waits for a key: position of the
;                           internal cursor, and how often the browser has
;                           cleared its window since the last key
;    |<line>|<color>        a line of the screen. The color is that of the
;                           cells inside of the frame: a blank, > (highlighted)
;                           or ? (anything else)
;    = END <R9> <file>      SELECT_FILE has returned
;
; Run it with: python3 M2M/rom/tests/browser_scroll_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "browser_scroll_sysdef.asm"

                .ORG    0x8000

                MOVE    SESSIONS, R0            ; R0: table of sessions
TB_LOOP         MOVE    @R0++, R1               ; R1: session
                RBRA    TB_START, !Z
                SYSCALL(exit, 1)

TB_START        MOVE    SCR$SYS_DX, R2          ; the window fills the screen
                MOVE    @R1, @R2
                MOVE    SCR$OSM_M_DX, R2
                MOVE    @R1++, @R2
                MOVE    SCR$SYS_DY, R2
                MOVE    @R1, @R2
                MOVE    SCR$OSM_M_DY, R2
                MOVE    @R1++, @R2
                MOVE    SCR$OSM_M_X, R2
                MOVE    0, @R2
                MOVE    SCR$OSM_M_Y, R2
                MOVE    0, @R2
                MOVE    SD_CHANGED, R2
                MOVE    0, @R2
                MOVE    FB_HEAD, R2             ; the list is there already
                MOVE    @R1++, @R2
                MOVE    TB_STACK, R2            ; the stack of the browser with
                MOVE    @R1++, @R2              ; the selected entry
                MOVE    FB_STACK, R3
                MOVE    R2, @R3
                ADD     1, R2
                MOVE    FB_STACK_INIT, R3
                MOVE    R2, @R3
                MOVE    TB_KEYS, R2
                MOVE    R1, @R2
                RSUB    FRAME_FULLSCR, 1
                MOVE    TB_CLEARED, R2
                MOVE    0, @R2

                RSUB    SELECT_FILE, 1

                MOVE    R8, R1
                MOVE    R9, R2
                MOVE    STR_END, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                RBRA    TB_NO_NAME, Z
                SYSCALL(puts, 1)
TB_NO_NAME      SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1

; The browser waits for a key: print the screen and return the next key
KEYB$GETKEY     SYSCALL(enter, 1)
                MOVE    STR_WAIT, R8
                SYSCALL(puts, 1)
                MOVE    SCR$CUR_X, R0
                RSUB    TB_NUMBER, 1
                MOVE    SCR$CUR_Y, R0
                RSUB    TB_NUMBER, 1
                MOVE    TB_CLEARED, R0
                RSUB    TB_NUMBER, 1
                MOVE    0, @R0
                SYSCALL(crlf, 1)

                MOVE    TB_CHARS, R1            ; R1: character
                MOVE    TB_COLORS, R2           ; R2: color
                MOVE    SCR$SYS_DY, R3
                MOVE    @R3, R3                 ; R3: lines left
TB_PRT_LINE     MOVE    TB_LINE, R4             ; R4: line as text
                MOVE    '|', @R4++
                MOVE    SCR$SYS_DX, R5
                MOVE    @R5, R5                 ; R5: characters left
TB_PRT_CHAR     MOVE    @R1++, R6
                MOVE    TB_SIGNS, R7
TB_PRT_SIGN     CMP     0xFFFF, @R7             ; replace it?
                RBRA    TB_PRT_PUT, Z
                CMP     R6, @R7++
                RBRA    TB_PRT_FOUND, Z
                ADD     1, R7
                RBRA    TB_PRT_SIGN, 1
TB_PRT_FOUND    MOVE    @R7, R6
TB_PRT_PUT      MOVE    R6, @R4++
                SUB     1, R5
                RBRA    TB_PRT_CHAR, !Z
                MOVE    '|', @R4++

                MOVE    SCR$SYS_DX, R5          ; all cells need the same color
                MOVE    @R5, R5
                SUB     2, R5
                ADD     1, R2
                MOVE    @R2, R6                 ; R6: color of the line
TB_PRT_CELL     CMP     R6, @R2++
                RBRA    TB_PRT_SAME, Z
                XOR     R6, R6
TB_PRT_SAME     SUB     1, R5
                RBRA    TB_PRT_CELL, !Z
                ADD     1, R2
                MOVE    0x0020, R7
                CMP     M2M$SA_COL_STD, R6
                RBRA    TB_PRT_COLOR, Z
                MOVE    '>', R7
                CMP     M2M$SA_COL_STD_INV, R6
                RBRA    TB_PRT_COLOR, Z
                MOVE    '?', R7
TB_PRT_COLOR    MOVE    R7, @R4++
                MOVE    0, @R4
                MOVE    TB_LINE, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SUB     1, R3
                RBRA    TB_PRT_LINE, !Z

                MOVE    TB_KEYS, R0
                MOVE    @R0, R1
                MOVE    @R1, R1
                ADD     1, @R0
                MOVE    TB_RESULT, R0
                MOVE    R1, @R0
                SYSCALL(leave, 1)
                MOVE    TB_RESULT, R8
                MOVE    @R8, R8
                RET

TB_NUMBER       MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    @R0, R8
                SYSCALL(puthex, 1)
                RET

SCR$CLRINNER    INCRB
                MOVE    TB_CLEARED, R0
                ADD     1, @R0
                DECRB
                RSUB    TB_CLRINNER, 1
                RET

FATAL           SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

DIRBROWSE_READ
FILTER_FILES
CUSTOM_MSG
WAIT1SEC        HALT                            ; no folder is read here
WAIT_FOR_SD
HANDLE_IO
VD_ANY_DIRTY    AND     0xFFFB, SR              ; nothing to save
                RET
SDG$LOST
SDG$TELL
RMB$CD_PATH
KEYB$SCAN_ACC   RET

STR_WAIT        .ASCII_W "="
STR_END         .ASCII_W "= END "
STR_BLANK       .ASCII_W " "

; how a character of the screen is printed
TB_SIGNS        .DW     0, 0x0020
                .DW     M2M$FC_TL, '+', M2M$FC_TR, '+', M2M$FC_BL, '+'
                .DW     M2M$FC_BR, '+', M2M$FC_SH, '-', M2M$FC_SV, '#'
                .DW     M2M$DIR_L, '<', M2M$DIR_R, '>', 0xFFFF

TB_CHARS        .EQU    0x6000                  ; 0x0800 words each
TB_COLORS       .EQU    0x6800
HEAP_SIZE       .EQU    1
B_STACK_SIZE    .EQU    16

; ----------------------------------------------------------------------------
; Code under test, the generated lists and scripts, and the variables
; ----------------------------------------------------------------------------

#include "browser_scroll_code.asm"
#include "../llist.asm"
#include "../strrom.asm"
#include "../strings.asm"
#include "browser_scroll_data.asm"

#include "../dirbrowse_vars.asm"
#include "../screen_vars.asm"
HANDLE_DEV      .BLOCK 1
SD_ACTIVE       .BLOCK 1
SD_CHANGED      .BLOCK 1
SF_CONTEXT      .BLOCK 1
FB_HEAP         .BLOCK 1
FB_STACK        .BLOCK 1
FB_STACK_INIT   .BLOCK 1
FB_MAINSTACK    .BLOCK 1
FB_HEAD         .BLOCK 1
TB_KEYS         .BLOCK 1                        ; next key
TB_RESULT       .BLOCK 1
TB_CLEARED      .BLOCK 1                        ; number of clears
TB_LINE         .BLOCK 64
                .BLOCK 2000                     ; the browser puts a name that
TB_STACK        .BLOCK 1                        ; is too long on its stack
