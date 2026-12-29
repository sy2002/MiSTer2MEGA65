; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the dependent menu lines in optm_deps.asm:
; OPTM_DEPS_VAL, OPTM_DEPS_MINHID, OPTM_DEPS_RESOLVE and OPTM_DEP_OK. The last
; one is called by OPTM_STRUCT_BUILD and OPTM_SUMM_SCAN in menu_struct.asm.
;
; optm_deps_test.py generates the menus, runs this program and judges what it
; prints:
;    python3 M2M/rom/tests/optm_deps_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000

                ; ------------------------------------------------------------
                ; Check the dependencies of each menu and resolve them
                ; ------------------------------------------------------------

                MOVE    MENUS, R0               ; R0: table of menus
_DT_MENU        MOVE    @R0++, R1               ; R1: menu
                RBRA    _DT_STATES, Z           ; end of table
                MOVE    @R1++, R2               ; R2: number of lines
                                                ; R1: groups array
                MOVE    R1, R3                  ; R3: raw dependencies
                ADD     R2, R3
                MOVE    R3, R4                  ; R4: special lines
                ADD     R2, R4

                MOVE    R1, R8
                MOVE    R2, R9
                MOVE    R3, R10
                MOVE    R4, R11
                MOVE    0x1234, R12
                RSUB    OPTM_DEPS_VAL, 1
                RBRA    _DT_ERR, C
                CMP     R1, R8                  ; all registers are kept
                RBRA    _DT_CHANGED, !Z
                CMP     R2, R9
                RBRA    _DT_CHANGED, !Z
                CMP     R3, R10
                RBRA    _DT_CHANGED, !Z
                CMP     R4, R11
                RBRA    _DT_CHANGED, !Z
                CMP     0x1234, R12
                RBRA    _DT_CHANGED, !Z
                MOVE    STR_OK, R8              ; "V OK <always hidden> :"
                RSUB    TB_PRINT, 1
                MOVE    R1, R8
                MOVE    R3, R9
                MOVE    R2, R10
                RSUB    OPTM_DEPS_MINHID, 1
                RSUB    TB_HEX, 1
                MOVE    R3, R8
                MOVE    R1, R9
                MOVE    R2, R10
                RSUB    TB_RESOLVE, 1
                MOVE    DEPS, R8
                MOVE    R2, R9
                RSUB    TB_WORDS, 1
                RBRA    _DT_MENU, 1

_DT_ERR         MOVE    R9, R5                  ; "V ERR <class> <line>"
                MOVE    R10, R6
                MOVE    STR_ERR, R8
                RSUB    TB_PRINT, 1
                MOVE    R5, R8
                RSUB    TB_HEX, 1
                MOVE    R6, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RBRA    _DT_MENU, 1

_DT_CHANGED     MOVE    STR_CHANGED, R8
                RSUB    TB_PRINT, 1
                SYSCALL(crlf, 1)
                RBRA    _DT_MENU, 1

                ; ------------------------------------------------------------
                ; What is visible and what is the summary of a submenu?
                ; ------------------------------------------------------------

_DT_STATES      MOVE    OPTM_DATA, R0           ; OPTM_DEP_OK reads the record
                MOVE    REC, @R0
                MOVE    STATES, R0              ; R0: table of states
_DT_STATE       MOVE    @R0++, R1
                RBRA    _DT_DONE, Z
                MOVE    @R1++, R2               ; R2: level
                MOVE    @R1++, R3               ; R3: line that opens a submenu
                MOVE    @R1++, R4               ; R4: number of lines
                MOVE    REC, R5
                ADD     OPTM_IR_SIZE, R5
                MOVE    R4, @R5
                MOVE    REC, R5
                ADD     OPTM_IR_GROUPS, R5
                MOVE    R1, @R5                 ; R1: groups array
                MOVE    R1, R8                  ; behind it: dependencies
                ADD     R4, R8
                MOVE    R1, R9
                MOVE    R4, R10
                RSUB    TB_RESOLVE, 1
                MOVE    REC, R5
                ADD     OPTM_IR_DEPS, R5
                MOVE    DEPS, @R5
                MOVE    REC, R5
                ADD     OPTM_IR_STDSEL, R5
                MOVE    R1, R6                  ; R6: selected state
                ADD     R4, R6
                ADD     R4, R6
                MOVE    R6, @R5

                MOVE    BUFFER, R8
                MOVE    R4, R9
                MOVE    R1, R10
                MOVE    R2, R11
                RSUB    OPTM_STRUCT_BUILD, 1
                MOVE    STR_BUILD, R8           ; "B <visible> :"
                RSUB    TB_PRINT, 1
                MOVE    R9, R8
                RSUB    TB_HEX, 1
                MOVE    BUFFER, R8
                ADD     1, R8
                MOVE    R4, R9
                RSUB    TB_WORDS, 1

                CMP     0xFFFF, R3              ; is there a submenu?
                RBRA    _DT_STATE, Z
                MOVE    R1, R8
                ADD     R3, R8
                MOVE    R1, R9
                ADD     R4, R9
                MOVE    R6, R10
                MOVE    R1, R11
                RSUB    OPTM_SUMM_SCAN, 1
                RBRA    _DT_FOUND, C
                MOVE    R8, R7                  ; "S ERR <class>"
                MOVE    STR_SUMERR, R8
                RBRA    _DT_SUM_OUT, 1
_DT_FOUND       MOVE    R8, R7                  ; "S FOUND <line>"
                SUB     R1, R7
                MOVE    STR_FOUND, R8
_DT_SUM_OUT     RSUB    TB_PRINT, 1
                MOVE    R7, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RBRA    _DT_STATE, 1

_DT_DONE        SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Helpers
; ----------------------------------------------------------------------------

; Resolve a copy of the raw dependencies in DEPS
; Input: R8: raw dependencies, R9: groups array, R10: number of lines
TB_RESOLVE      SYSCALL(enter, 1)
                MOVE    R9, R0
                MOVE    DEPS, R9
                SYSCALL(memcpy, 1)
                MOVE    DEPS, R8
                MOVE    R0, R9
                RSUB    OPTM_DEPS_RESOLVE, 1
                SYSCALL(leave, 1)
                RET

; Print " :", R9 words from R8 on, and a line end
TB_WORDS        SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    STR_COLON, R8
                SYSCALL(puts, 1)
TB_WORD         MOVE    @R0++, R8
                RSUB    TB_HEX, 1
                SUB     1, R9
                RBRA    TB_WORD, !Z
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

; Print a string, print a blank and a number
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
STR_CHANGED     .ASCII_W "V CHANGED A REGISTER"
STR_BUILD       .ASCII_W "B"
STR_COLON       .ASCII_W " :"
STR_FOUND       .ASCII_W "S FOUND"
STR_SUMERR      .ASCII_W "S ERR"
STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; Code under test, the generated menus and the variables
; ----------------------------------------------------------------------------

#include "../menu.asm"
#include "optm_deps_menus.asm"

#include "../menu_vars.asm"
REC             .BLOCK OPTM_STRUCTSIZE
DEPS            .BLOCK 256
BUFFER          .BLOCK 256
