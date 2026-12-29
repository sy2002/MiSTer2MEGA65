; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the menu structure routines in menu_struct.asm:
; OPTM_STRUCT_BUILD, OPTM_STRUCT_VAL and OPTM_SUMM_SCAN.
;
; menu_struct_test.py generates the menus, runs this program and judges what
; it prints:
;    python3 M2M/rom/tests/menu_struct_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                ; There is no menu here, only its groups: without an init
                ; record, no line depends on another one
                MOVE    OPTM_DATA, R0
                MOVE    0, @R0

                ; ------------------------------------------------------------
                ; Check the brackets of each menu and build it at each level
                ; ------------------------------------------------------------

                MOVE    MENUS, R0               ; R0: table of menus
_ST_MENU        MOVE    @R0++, R1               ; R1: menu
                RBRA    _ST_SUM, Z              ; end of table

                MOVE    @R1++, R2               ; R2: start line
                MOVE    @R1++, R3               ; R3: number of lines
                                                ; R1: groups array
                XOR     R4, R4                  ; R4: last level to build

                MOVE    R1, R8
                MOVE    R3, R9
                MOVE    R2, R10
                RSUB    OPTM_STRUCT_VAL, 1
                RBRA    _ST_ERR, C

                MOVE    R9, R4                  ; all submenus
                MOVE    R10, R5
                MOVE    STR_OK, R8              ; "V OK <submenus> <height>"
                RSUB    TB_PRINT, 1
                MOVE    R4, R8
                RSUB    TB_HEX, 1
                MOVE    R5, R8
                RSUB    TB_HEX, 1
                RBRA    _ST_LEVELS, 1

_ST_ERR         MOVE    R9, R5                  ; "V ERR <class> <line>"
                MOVE    R10, R6
                MOVE    STR_ERR, R8
                RSUB    TB_PRINT, 1
                MOVE    R5, R8
                RSUB    TB_HEX, 1
                MOVE    R6, R8
                RSUB    TB_HEX, 1

_ST_LEVELS      SYSCALL(crlf, 1)
                XOR     R5, R5                  ; R5: level
_ST_LEVEL       MOVE    STR_BUILD, R8           ; "B <level>"
                RSUB    TB_PRINT, 1
                MOVE    R5, R8
                RSUB    TB_HEX, 1

                MOVE    BUFFER, R8
                MOVE    R3, R9
                MOVE    R1, R10
                MOVE    R5, R11
                RSUB    OPTM_STRUCT_BUILD, 1
                RBRA    _ST_BROKEN, C

                MOVE    R9, R8                  ; visible lines, parent,..
                RSUB    TB_HEX, 1               ; ..opener, and a colon
                MOVE    R10, R8
                RSUB    TB_HEX, 1
                MOVE    R11, R8
                RSUB    TB_HEX, 1
                MOVE    STR_COLON, R8
                RSUB    TB_PRINT, 1
                MOVE    BUFFER, R6              ; the size, then all lines
                MOVE    R3, R7
                ADD     1, R7
_ST_WORD        MOVE    @R6++, R8
                RSUB    TB_HEX, 1
                SUB     1, R7
                RBRA    _ST_WORD, !Z
                RBRA    _ST_NEXT, 1

_ST_BROKEN      MOVE    STR_BROKEN, R8          ; " BROKEN <line>"
                RSUB    TB_PRINT, 1
                MOVE    R10, R8
                RSUB    TB_HEX, 1

_ST_NEXT        SYSCALL(crlf, 1)
                ADD     1, R5
                CMP     R5, R4
                RBRA    _ST_LEVEL, !N           ; R5 <= R4: next level
                RBRA    _ST_MENU, 1

                ; ------------------------------------------------------------
                ; Find the line that summarizes a submenu
                ; ------------------------------------------------------------

_ST_SUM         MOVE    SUMMARIES, R0
_ST_SUM_NEXT    MOVE    @R0++, R1
                RBRA    _ST_DONE, Z
                MOVE    @R1++, R2               ; R2: opener
                MOVE    @R1++, R3               ; R3: number of lines
                                                ; R1: groups array
                MOVE    R1, R8
                ADD     R2, R8
                MOVE    R1, R9
                ADD     R3, R9
                MOVE    R9, R10                 ; behind it: selected state
                MOVE    R1, R11
                RSUB    OPTM_SUMM_SCAN, 1
                RBRA    _ST_FOUND, C
                MOVE    R8, R4                  ; "S ERR <class>"
                MOVE    STR_SUMERR, R8
                RBRA    _ST_SUM_OUT, 1
_ST_FOUND       MOVE    R8, R4                  ; "S FOUND <line>"
                SUB     R1, R4
                MOVE    STR_FOUND, R8
_ST_SUM_OUT     RSUB    TB_PRINT, 1
                MOVE    R4, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RBRA    _ST_SUM_NEXT, 1

_ST_DONE        SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Helpers: print a string, print a blank and a number
; ----------------------------------------------------------------------------

TB_PRINT        SYSCALL(puts, 1)
                RET

TB_HEX          INCRB
                MOVE    R8, R0
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                DECRB
                RET

STR_OK          .ASCII_W "V OK"
STR_ERR         .ASCII_W "V ERR"
STR_BUILD       .ASCII_W "B"
STR_COLON       .ASCII_W " :"
STR_BROKEN      .ASCII_W " BROKEN"
STR_FOUND       .ASCII_W "S FOUND"
STR_SUMERR      .ASCII_W "S ERR"
STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; Code under test, the generated menus and the variables
; ----------------------------------------------------------------------------

#include "../menu.asm"
#include "menu_struct_menus.asm"

#include "../menu_vars.asm"
BUFFER          .BLOCK 513
