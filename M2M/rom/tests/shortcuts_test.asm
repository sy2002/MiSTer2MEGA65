; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the keyboard shortcuts: shortcuts.asm, the end of HELP_MENU
; in options.asm and the menu engine menu.asm, which shortcuts use invisibly.
; One line of the menu opens a help page with the real whs.asm.
;
; The program plays a list of events, for example a pass of the main loop with
; a certain key at a certain time. It prints the number of the event, then
; what the screen, the menu and the settings get to do, and in the end the
; control register of the Shell and the window of the on-screen menu. The
; registers of the hardware are variables here, so time only passes when an
; event says so.
;
; shortcuts_test.py generates the events and the code under test, runs this
; program and judges what it prints:
;    python3 M2M/rom/tests/shortcuts_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                ; the menu: a copy of the record, because it is changed
                MOVE    TB_REC, R8
                MOVE    HEAP, R9
                MOVE    OPTM_IR_DEPS, R10
                ADD     1, R10
                SYSCALL(memcpy, 1)
                MOVE    HEAP, R8
                ADD     OPTM_IR_SIZE, R8
                MOVE    @R8, R0                 ; R0: number of lines
                MOVE    OPTM_ICOUNT, R8
                MOVE    R0, @R8
                MOVE    STATE, R8               ; state of the lines
                MOVE    TB_STATE, R9
                MOVE    R0, R10
                SYSCALL(memcpy, 1)
                MOVE    DEPS, R8                ; dependencies
                MOVE    TB_DEPS, R9
                SYSCALL(memcpy, 1)
                MOVE    TB_DEPS, R8
                MOVE    GROUPS, R9
                RSUB    OPTM_DEPS_RESOLVE, 1
                MOVE    HEAP, R8
                XOR     R9, R9
                XOR     R10, R10
                MOVE    30, R11
                MOVE    30, R12
                RSUB    OPTM_INIT, 1

                MOVE    OPTM_START, R8
                MOVE    START_LINE, @R8
                MOVE    OPTM_SELECTED, R8
                MOVE    START_LINE, @R8
                MOVE    SCR$SYS_DX, R8
                MOVE    45, @R8
                MOVE    SCR$SYS_DY, R8
                MOVE    36, @R8
                MOVE    TB_CSR, R8              ; the menu is closed
                MOVE    M2M$CSR_KBD_JOY, @R8
                MOVE    TB_KEYBOARD, R8
                MOVE    0xFFFF, @R8
                MOVE    OPTM_DIRECT, R8         ; VD_INIT does this
                MOVE    0, @R8
                MOVE    HM_KEYREAD, R8          ; the Shell does not
                MOVE    1, @R8                  ; initialize this one
                MOVE    SC_REP_KEY, R8          ; SC$INIT does not rely on
                MOVE    4, R9                   ; an empty RAM
                MOVE    0x5555, R10
                SYSCALL(memset, 1)
                RSUB    SC$INIT, 1

                MOVE    M2M$RAMROM_DATA, R8     ; config.vhd: which line is a
                MOVE    R0, R9                  ; help line, and one page
                XOR     R10, R10
                SYSCALL(memset, 1)
                ADD     HELP_LINE, R8
                MOVE    1, @R8
                MOVE    M2M$WHS_PAGES, R8
                MOVE    1, @R8

                MOVE    EVENTS, R0              ; R0: table of events
TB_LOOP         MOVE    @R0++, R1               ; R1: event
                RBRA    TB_END, Z
                MOVE    STR_EVENT, R8
                MOVE    TB_COUNT, R9
                ADD     1, @R9
                RSUB    TB_PRINT1, 1
                MOVE    @R1++, R2               ; R2: routine for this event
                ASUB    R2, 1                   ; R1: its arguments
                MOVE    STR_STATE, R8
                MOVE    TB_CSR, R9
                RSUB    TB_PRINT, 1
                MOVE    TB_OSM_XY, R9
                RSUB    TB_PRINTV, 1
                MOVE    TB_OSM_DXDY, R9
                RSUB    TB_PRINTV, 1
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1
TB_END          SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Events; R1 points to the arguments. They run in the registers of the main
; program, so that a register that is not kept attracts attention.
; ----------------------------------------------------------------------------

                ; a pass of the main loop: time, keyboard, new key
EV_MAIN         MOVE    TB_TIME, R3
                MOVE    @R1++, @R3
                MOVE    TB_KEYBOARD, R3
                MOVE    @R1++, @R3
                MOVE    @R1++, R8
                MOVE    R8, R4
                RSUB    SC$MAIN, 1
                CMP     R4, R8
                RBRA    EV_CHANGED, !Z
                RET

                ; a variable gets a new value: address, value
EV_POKE         MOVE    @R1++, R3
                MOVE    @R1++, @R3
                RET

                ; the core selects the first line of a menu group
EV_PRESS        MOVE    @R1++, R8
                MOVE    0x1234, R9
                RSUB    SC$PRESS, 1
                RBRA    EV_RESULT, 1

                ; a session that selects a line without the menu engine:
                ; line. R8 returns what the session returns
EV_SET          MOVE    TB_SET_IN, R8
                MOVE    @R1++, R9
                MOVE    R9, R4
                RSUB    SC$SESSION, 1
                CMP     R4, R9
                RBRA    EV_CHANGED, !Z
                MOVE    0x1234, R9
EV_RESULT       CMP     0x1234, R9
                RBRA    EV_CHANGED, !Z
                MOVE    R8, R9
                MOVE    STR_RESULT, R8
                RBRA    TB_PRINT1V, 1

TB_SET_IN       MOVE    1, R9
                MOVE    0xFFFF, R10
                RSUB    OPTM_SET, 1
                MOVE    R10, R8                 ; line that was deselected
                RET

EV_CHANGED      MOVE    STR_CHANGED, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RET

                ; a message: one or two strings
EV_TOAST        MOVE    R1, R8
                RBRA    SC$TOAST, 1
EV_TOAST2       MOVE    @R1++, R8
                MOVE    R1, R9
                RBRA    SC$TOAST2, 1

EV_SAVE_LATER   RBRA    SC$SAVE_LATER, 1

                ; the user opens the menu: keys that he presses in there
EV_HELP         MOVE    TB_NEXT_KEY, R8
                MOVE    R1, @R8
                MOVE    M2M$KEY_HELP, R8
                RBRA    HELP_MENU, 1

; ----------------------------------------------------------------------------
; The core
; ----------------------------------------------------------------------------

                ; print the key and the state of Shift; the action of some
                ; keys repeats
SC_KEY          SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    R8, R9
                MOVE    STR_KEY, R8
                RSUB    TB_PRINT1V, 1
                MOVE    SC_REPEATS, R1
                ADD     R0, R1
                OR      0x0004, SR
                CMP     0, @R1
                RBRA    SC_KEY_RET, !Z
                AND     0xFFFB, SR
SC_KEY_RET      SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; The Shell around the code under test
; ----------------------------------------------------------------------------

OPTM_READ_BITS  RET                             ; here nobody changes a line

                ; the head of HELP_MENU: the core is paused and gets no keys
HELP_MENU       SYSCALL(enter, 1)
                MOVE    STR_HELP, R8
                MOVE    OPTM_DIRECT, R9
                RSUB    TB_PRINT1, 1
                MOVE    TB_CSR, R0
                AND     M2M$CSR_UN_KBD_JOY, @R0
                OR      M2M$CSR_PAUSE, @R0
                MOVE    HEAP, R8                ; the menu record is new each
                ADD     OPTM_FP_GETKEY, R8      ; time
                MOVE    TB_GETKEY, @R8
                MOVE    GROUPS, R12
                RBRA    _HLP_HEAP2_OK, 1

ROSM_REM_OLD    INCRB
                MOVE    STR_REMEMBER, R0
                RBRA    TB_NAME, 1

                ; the settings cannot be saved while a drive has unsaved data
ROSM_SAVE       SYSCALL(enter, 1)
                MOVE    STR_SAVE, R8
                MOVE    ROSM_FORCE, R9
                RSUB    TB_PRINT1, 1
                CMP     0, @R9
                RBRA    ROSM_SAVE_RET, Z
                MOVE    TB_UNSAVED, R0
                CMP     0, @R0
                RBRA    ROSM_SAVE_RET, Z
                MOVE    2, @R9
ROSM_SAVE_RET   SYSCALL(leave, 1)
                RET

WAIT333MS_IO    INCRB
                MOVE    STR_WAIT, R0
                RBRA    TB_NAME, 1

SCR$OSM_O_ON    INCRB
                MOVE    TB_CSR, R0
                OR      M2M$CSR_OSM, @R0
                MOVE    STR_ON, R0
                RBRA    TB_NAME, 1

SCR$OSM_OFF     INCRB
                MOVE    TB_CSR, R0
                AND     M2M$CSR_UN_OSM, @R0
                MOVE    STR_OFF, R0
                RBRA    TB_NAME, 1

SCR$OSM_M_ON    INCRB
                MOVE    TB_CSR, R0
                OR      M2M$CSR_OSM, @R0
                MOVE    STR_WINDOW, R0
                RBRA    TB_NAME, 1

FRAME_FULLSCR   INCRB
                MOVE    STR_PAGE, R0
                RBRA    TB_NAME, 1

                ; the user closes the help page
KEYB$GETKEY     INCRB
                MOVE    M2M$KEY_SPACE, R8
                MOVE    STR_SPACE, R0
                RBRA    TB_NAME, 1

SCR$CLR         INCRB
                MOVE    STR_CLEAR, R0

                ; print the string at R0, keep R8 to R12 and leave the bank
TB_NAME         MOVE    R8, R1
                MOVE    R0, R8
                RSUB    TB_PUTLINE, 1
                MOVE    R1, R8
                DECRB
                RET

SCR$PRINTFRAME  SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    STR_FRAME, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_PRINTR, 1
                MOVE    R1, R8
                RSUB    TB_PRINTR, 1
                MOVE    R10, R8
                RSUB    TB_PRINTR, 1
                MOVE    R11, R8
                RSUB    TB_PRINTR, 1
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

SCR$PRINTSTRXY  SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    STR_TEXT, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                RSUB    TB_PRINTR, 1
                MOVE    R10, R8
                RSUB    TB_PRINTR, 1
                MOVE    STR_BAR, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puts, 1)
                MOVE    STR_BAR, R8
                RSUB    TB_PUTLINE, 1
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; The callbacks of the menu
; ----------------------------------------------------------------------------

TB_NOTHING      RET
SCR$PRINTSTR    RET
HANDLE_IO       RET
KEYB$SCAN       RET

                ; print the state of the menu, return the next key
TB_GETKEY       INCRB
                MOVE    STR_MENU, R8
                MOVE    OPTM_MENULEVEL, R9
                RSUB    TB_PRINT, 1
                MOVE    OPTM_CUR_SEL, R9
                RSUB    TB_PRINTV, 1
                SYSCALL(crlf, 1)
                MOVE    TB_NEXT_KEY, R0
                MOVE    @R0, R1
                MOVE    @R1, R8
                ADD     1, @R0
                DECRB
                RET

                ; an item was selected. The Shell might open the file browser
                ; now, which reads keys of the user.
TB_CB_SEL       SYSCALL(enter, 1)
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    STR_SELECT, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_PRINTR, 1
                MOVE    R1, R8
                RSUB    TB_PRINTR, 1
                MOVE    R10, R8
                RSUB    TB_PRINTR, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8                  ; a help line shows its page
                RSUB    HANDLE_HELP, 1
                MOVE    TB_BROWSER, R0
                CMP     0, @R0
                RBRA    TB_CB_SEL_RET, Z
                MOVE    HM_KEYREAD, R0
                MOVE    1, @R0
TB_CB_SEL_RET   SYSCALL(leave, 1)
                RET

                ; a line with a %s is drawn
TB_CB_SHOW      INCRB
                MOVE    R8, R0
                MOVE    STR_DRAW, R8
                RSUB    TB_PRINT1V, 1
                MOVE    R0, R8
                DECRB
                RET

TB_FATAL        RSUB    TB_PUTLINE, 1
                SYSCALL(exit, 1)

TB_REC          .DW     TB_NOTHING, TB_NOTHING, TB_NOTHING, TB_NOTHING
                .DW     TB_NOTHING, TB_NOTHING, TB_GETKEY
                .DW     TB_CB_SEL, TB_CB_SHOW, TB_FATAL
                .DW     0x0078, 0, 0x0078, 0    ; selection characters
                .DW     MENU_SIZE, ITEMS, GROUPS
                .DW     TB_STATE, TB_NO_LINES, TB_DEPS

; ----------------------------------------------------------------------------
; Output
; ----------------------------------------------------------------------------

                ; "<string at R8>\n"
TB_PUTLINE      SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RET

                ; "<string at R8> <variable at R9>\n"
TB_PRINT1       RSUB    TB_PRINT, 1
                SYSCALL(crlf, 1)
                RET

                ; "<string at R8> <variable at R9>"
TB_PRINT        SYSCALL(puts, 1)
                ; " <variable at R9>"
TB_PRINTV       INCRB
                MOVE    R8, R0
                MOVE    @R9, R8
                RSUB    TB_PRINTR, 1
                MOVE    R0, R8
                DECRB
                RET

                ; "<string at R8> <R9>\n"
TB_PRINT1V      SYSCALL(puts, 1)
                INCRB
                MOVE    R8, R0
                MOVE    R9, R8
                RSUB    TB_PRINTR, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET

                ; " <R8>"
TB_PRINTR       INCRB
                MOVE    R8, R0
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                DECRB
                RET

STR_EVENT       .ASCII_W "EVENT"
STR_STATE       .ASCII_W "STATE"
STR_RESULT      .ASCII_W "RESULT"
STR_CHANGED     .ASCII_W "REGISTERS CHANGED"
STR_KEY         .ASCII_W "KEY"
STR_HELP        .ASCII_W "HELP"
STR_REMEMBER    .ASCII_W "REMEMBER"
STR_SAVE        .ASCII_W "SAVE"
STR_WAIT        .ASCII_W "WAIT"
STR_ON          .ASCII_W "ON"
STR_OFF         .ASCII_W "OFF"
STR_CLEAR       .ASCII_W "CLEAR"
STR_WINDOW      .ASCII_W "WINDOW"
STR_PAGE        .ASCII_W "PAGE"
STR_SPACE       .ASCII_W "SPACE"
STR_FRAME       .ASCII_W "FRAME"
STR_TEXT        .ASCII_W "TEXT"
STR_BAR         .ASCII_W "|"
STR_MENU        .ASCII_W "MENU"
STR_SELECT      .ASCII_W "SELECT"
STR_DRAW        .ASCII_W "DRAW"
STR_BLANK       .ASCII_W " "

; ----------------------------------------------------------------------------
; Code under test, the generated events and the variables
; ----------------------------------------------------------------------------

#include "shortcuts_code.asm"
#include "../menu.asm"
#include "../whs.asm"
#include "shortcuts_events.asm"

#include "../menu_vars.asm"
#include "../shortcuts_vars.asm"

KEYB_NEWKEYS    .BLOCK 1
OPTM_ICOUNT     .BLOCK 1
OPTM_START      .BLOCK 1
OPTM_SELECTED   .BLOCK 1
OPTM_DIRECT     .BLOCK 1
HM_KEYREAD      .BLOCK 1
SCR$SYS_DX      .BLOCK 1
SCR$SYS_DY      .BLOCK 1

TB_TIME         .BLOCK 1                        ; instead of IO$CYC_MID
TB_KEYBOARD     .BLOCK 1                        ; instead of M2M$KEYBOARD
TB_CSR          .BLOCK 1                        ; instead of M2M$CSR
TB_OSM_XY       .BLOCK 1                        ; instead of M2M$OSM_XY
TB_OSM_DXDY     .BLOCK 1                        ; instead of M2M$OSM_DXDY
TB_COUNT        .BLOCK 1                        ; number of the event
TB_NEXT_KEY     .BLOCK 1                        ; next key in the menu
TB_BROWSER      .BLOCK 1                        ; 1: selecting reads a key
TB_UNSAVED      .BLOCK 1                        ; 1: a drive has unsaved data
TB_STATE        .BLOCK 64                       ; state of the lines
TB_NO_LINES     .BLOCK 64                       ; no separator lines
TB_DEPS         .BLOCK 64                       ; resolved dependencies
HEAP            .BLOCK 32                       ; the menu record
