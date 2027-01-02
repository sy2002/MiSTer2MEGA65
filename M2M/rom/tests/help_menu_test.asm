; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the menu of the Shell as a user sees it: runs HELP_MENU_INIT
; and HELP_MENU of options.asm together with menu.asm, screen.asm and
; vdrives.asm, and prints the menu window as text.
;
; The devices are plain RAM. help_menu_test.py takes the code of the Shell and
; changes three things: the registers of sysdef.asm are at other addresses, the
; screen memory is at TB_CHARS and TB_COLORS, and wherever the code selects a
; table of config.vhd, there is a call of TB_WINDOW, which copies this table of
; the menu to the address of the device window.
;
; What the program prints:
;
;    |<color><line>|                      a line of the window, each time the
;                                         menu waits for a key. The color is a
;                                         blank, > (highlighted) or # (title)
;    = START OK                           HELP_MENU_INIT has accepted the menu
;    = FATAL <message> <code>             a fatal error
;    = REGISTER <settings>                M2M$CFM_DATA, below each window
;    = CLOSED <words>                     the menu was closed; the number of
;                                         words that have changed behind the
;                                         strings of the menu
;
; A script is a list of keys. If bit 14 is set, it is no key: the core calls
; M2M$FORCE_MENU for the line in bits 0 to 7 and the value in bit 8 while the
; menu waits. If bit 13 is set, the mount status of the drive becomes bit 8.
;
; Run it with: python3 M2M/rom/tests/help_menu_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "help_menu_sysdef.asm"

                .ORG    0x8000

                MOVE    TB_NEXT, R0
                MOVE    CASES, @R0

TB_LOOP         MOVE    TB_NEXT, R0
                MOVE    @R0, R1
                ADD     1, @R0
                MOVE    @R1, R1                 ; R1: case
                RBRA    TB_START, !Z
                SYSCALL(exit, 1)

TB_START        MOVE    SCR$SYS_DX, R2
                MOVE    TB_WIDTH, @R2
                MOVE    SCR$SYS_DY, R2
                MOVE    TB_HEIGHT, @R2
                MOVE    SCR$OSM_O_DX, R2        ; the window with its frame, at
                MOVE    @R1++, @R2              ; the right side of the screen
                MOVE    SCR$OSM_O_X, R3
                MOVE    TB_WIDTH, @R3
                SUB     @R2, @R3
                RBRA    TB_FITS, !N
                MOVE    0, @R3
TB_FITS         MOVE    SCR$OSM_O_DY, R2
                MOVE    @R1++, @R2
                MOVE    SCR$OSM_O_Y, R2
                MOVE    0, @R2
                MOVE    TB_FORMAT, R2           ; format of the dependencies
                MOVE    @R1++, @R2
                MOVE    TB_TABLES, R2           ; tables of config.vhd
                MOVE    @R1++, @R2
                MOVE    TB_KEYS_END, R2         ; keys
                MOVE    @R1++, R3
                ADD     R1, R3
                MOVE    R3, @R2
                MOVE    TB_KEYS, R2
                MOVE    R1, @R2

                MOVE    TB_ACTION, R2
                MOVE    0, @R2
                MOVE    TB_MOUNT, R2
                MOVE    0, @R2
                MOVE    OPTM_MNT_STATUS, R2
                MOVE    0, @R2
                MOVE    TB_LOADED, R2
                MOVE    0xFFFF, @R2
                MOVE    CONFIG_FILE, R2         ; settings are not saved
                MOVE    0, @R2
                MOVE    VDRIVES_NUM, R2
                MOVE    1, @R2
                MOVE    CRTROM_MAN_NUM, R2
                MOVE    0, @R2
                MOVE    TB_SP, R2               ; FATAL comes back to TB_LOOP
                MOVE    SP, @R2
                MOVE    TB_SR, R2
                MOVE    SR, @R2

                MOVE    HEAP, R8                ; old data on the heap: whoever
                MOVE    MENU_HEAP_SIZE, R9      ; takes it for the address of a
                MOVE    TB_STRAY, R10           ; routine lands in TB_STRAY
                SYSCALL(memset, 1)
                RSUB    HELP_MENU_INIT, 1
                MOVE    STR_START, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)

                MOVE    TB_KEYS_END, R2
TB_OPEN         MOVE    TB_KEYS, R1             ; keys left?
                CMP     @R1, @R2
                RBRA    TB_LOOP, Z

                MOVE    HEAP, R8                ; fill the heap with a pattern
                MOVE    MENU_HEAP_SIZE, R9
                MOVE    0xA5A5, R10
                SYSCALL(memset, 1)
                MOVE    M2M$KEY_HELP, R8
                RSUB    HELP_MENU, 1

                ; Behind the strings for %s there is one more buffer, which
                ; is not in use, and the rest of the heap
                MOVE    OPTM_HEAP_LAST, R3
                MOVE    @R3, R3
                XOR     R4, R4                  ; R4: number of changed words
TB_HEAP         CMP     0xA5A5, @R3++
                RBRA    TB_HEAP_OK, Z
                ADD     1, R4
TB_HEAP_OK      CMP     HEAP_END, R3
                RBRA    TB_HEAP, !Z
                MOVE    STR_CLOSED, R8
                SYSCALL(puts, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    TB_OPEN, 1

TB_STRAY        MOVE    STR_STRAY, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; The devices
; ----------------------------------------------------------------------------

; Copy the selected table of config.vhd to the device window. All registers are
; preserved.
TB_WINDOW       SYSCALL(enter, 1)
                MOVE    M2M$RAMROM_DEV, R0
                CMP     M2M$CONFIG, @R0
                RBRA    TB_WIN_RET, !Z
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    @R0, R0                 ; R0: selector
                MOVE    TB_LOADED, R1
                CMP     R0, @R1                 ; is it there already?
                RBRA    TB_WIN_RET, Z
                MOVE    R0, @R1

                MOVE    M2M$RAMROM_DATA, R8     ; default of config.vhd
                MOVE    0x1000, R9
                MOVE    0xEEEE, R10
                SYSCALL(memset, 1)

                MOVE    TB_TABLES, R1           ; find the table
                MOVE    @R1, R1
TB_WIN_FIND     MOVE    @R1++, R2               ; selector, 0 = end
                RBRA    TB_WIN_UNKNOWN, Z
                MOVE    @R1++, R8               ; address
                MOVE    @R1++, R10              ; size
                CMP     R0, R2
                RBRA    TB_WIN_FIND, !Z

                CMP     M2M$CFG_OPTM_DEPS, R0   ; dependencies have a format
                RBRA    TB_WIN_COPY, !Z
                MOVE    M2M$RAMROM_DATA, R1
                ADD     0x0FFF, R1
                MOVE    TB_FORMAT, R2
                MOVE    @R2, @R1
                CMP     0xEEEE, @R2             ; an old config.vhd has none
                RBRA    TB_WIN_RET, Z
TB_WIN_COPY     MOVE    M2M$RAMROM_DATA, R9
                SYSCALL(memcpy, 1)
TB_WIN_RET      SYSCALL(leave, 1)
                RET

TB_WIN_UNKNOWN  MOVE    STR_TABLE, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

; Registers of vdrives.vhd: the mount status is the only one that is not 0
VD_CAD_READ     MOVE    TB_MOUNT, R8
                MOVE    @R8, R8
                RET
VD_DRV_READ     XOR     R8, R8
                RET

; ----------------------------------------------------------------------------
; The rest of the Shell and the callbacks of the core
; ----------------------------------------------------------------------------

; The background: the core and the drives do what the script says
HANDLE_IO       SYSCALL(enter, 1)
                MOVE    TB_ACTION, R0
                MOVE    @R0, R1                 ; R1: what to do
                RBRA    TB_HIO_RET, Z
                MOVE    0, @R0
                MOVE    R1, R9                  ; R9: value
                SHR     8, R9
                AND     0x0001, R9
                MOVE    R1, R2
                AND     0x4000, R2
                RBRA    TB_HIO_FORCE, !Z
                MOVE    TB_MOUNT, R2
                MOVE    R9, @R2
                RBRA    TB_HIO_RET, 1
TB_HIO_FORCE    MOVE    R1, R8                  ; R8: line
                AND     0x00FF, R8
                RSUB    M2M$FORCE_MENU, 1
TB_HIO_RET      SYSCALL(leave, 1)
                RET

; The menu waits for a key: print the window, return the next key of the script
KEYB$GETKEY     SYSCALL(enter, 1)
                RSUB    TB_PRINT, 1
                MOVE    TB_KEYS, R0
                MOVE    TB_KEYS_END, R1
                CMP     @R0, @R1
                RBRA    TB_KEY, !Z
                MOVE    STR_SHORT, R8           ; the script is too short
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)
TB_KEY          MOVE    @R0, R1
                ADD     1, @R0
                MOVE    @R1, R1                 ; R1: key
                MOVE    R1, R2
                AND     0x6000, R2
                RBRA    TB_KEY_RET, Z
                MOVE    TB_ACTION, R2           ; HANDLE_IO does it
                MOVE    R1, @R2
                XOR     R1, R1                  ; no key
TB_KEY_RET      MOVE    TB_RESULT, R0
                MOVE    R1, @R0
                SYSCALL(leave, 1)
                MOVE    TB_RESULT, R8
                MOVE    @R8, R8
                RET

; Print the inside of the window and the settings
TB_PRINT        SYSCALL(enter, 1)
                MOVE    SCR$OSM_O_DY, R0        ; R0: number of lines
                MOVE    @R0, R0
                SUB     2, R0
                MOVE    SCR$OSM_O_X, R1         ; R1: first word of a line
                MOVE    @R1, R1
                ADD     1, R1
                ADD     TB_WIDTH, R1
TB_PRT_LINE     MOVE    TB_LINE, R2
                MOVE    '|', @R2++
                MOVE    TB_COLORS, R3
                ADD     R1, R3
                MOVE    0x0020, R4              ; R4: sign for the color
                CMP     M2M$SA_COL_STD, @R3
                RBRA    TB_PRT_COLOR, Z
                MOVE    '>', R4
                CMP     M2M$SA_COL_STD_INV, @R3
                RBRA    TB_PRT_COLOR, Z
                MOVE    '#', R4
                CMP     M2M$SA_COL_TTLE, @R3
                RBRA    TB_PRT_COLOR, Z
                MOVE    '?', R4
TB_PRT_COLOR    MOVE    R4, @R2++

                MOVE    TB_CHARS, R3
                ADD     R1, R3
                MOVE    SCR$OSM_O_DX, R5
                MOVE    @R5, R5
                SUB     2, R5
TB_PRT_CHAR     MOVE    @R3++, R4
                CMP     0, R4                   ; an empty cell
                RBRA    TB_PRT_BAR, !Z
                MOVE    0x0020, R4
TB_PRT_BAR      CMP     M2M$NC_SH, R4           ; a separator line
                RBRA    TB_PRT_MARK, !Z
                MOVE    '-', R4
TB_PRT_MARK     CMP     M2M$OPT_SEL_MULTI, R4   ; a selected item of a group
                RBRA    TB_PRT_NEXT, !Z
                MOVE    '*', R4
TB_PRT_NEXT     MOVE    R4, @R2++
                SUB     1, R5
                RBRA    TB_PRT_CHAR, !Z
                MOVE    '|', @R2++
                MOVE    0, @R2
                MOVE    TB_LINE, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                ADD     TB_WIDTH, R1
                SUB     1, R0
                RBRA    TB_PRT_LINE, !Z

                MOVE    STR_REGISTER, R8
                SYSCALL(puts, 1)
                MOVE    M2M$CFM_ADDR, R0        ; a menu of up to 16 lines only
                MOVE    0, @R0                  ; uses the first word
                MOVE    M2M$CFM_DATA, R0
                MOVE    @R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

; The user mounts a disk image
HANDLE_MOUNTING INCRB
                MOVE    TB_MOUNT, R0
                MOVE    1, @R0
                RSUB    VD_MNT_ST_SET, 1
                DECRB
                RET

; Callbacks that have nothing to do: R8 = 0 is the default
OSM_SEL_PRE
OSM_SEL_POST    XOR     R9, R9
SUBMENU_SUMMARY XOR     R8, R8
                RET

; There are no keyboard shortcuts
SC$IN_SESSION   HALT

; No help lines, no ROMs and no remembered files: Carry = 0
RMB$DIRTY
HANDLE_HELP
CRTROM_ACTIVE
CRTROM_MLST_GET
CRTROM_M_NO
CRTROM_M_GI
CRTROM_CHK_NO   AND     0xFFFB, SR
                RET

RMB$READ
RMB$WRITE
RMB$SAVED
SC$SAVE_LATER
KEYB$SCAN
LOG_HEAP1
LOG_HEAP2
RP_OPTM_START
WAIT333MS_IO
WAIT_PULSE
WAIT_FOR_SD     RET
SDG$BEGIN       RET                             ; no reset of the SD card..
_SDG_TRACE
SDG$WAS_RESET   AND     0xFFFB, SR              ; ..controller: sd_guard_test.py
                RET

; Print the name of the message at R8 and the code in R9
FATAL_IDX
FATAL           MOVE    R8, R1
                MOVE    STR_FATAL, R8
                SYSCALL(puts, 1)
                MOVE    NAMES, R0
TB_FTL_NAME     MOVE    @R0++, R2               ; end of table: unknown message
                RBRA    TB_FTL_PRINT, Z
                CMP     R2, R1
                RBRA    TB_FTL_FOUND, Z
                ADD     1, R0
                RBRA    TB_FTL_NAME, 1
TB_FTL_FOUND    MOVE    @R0, R8
                SYSCALL(puts, 1)
TB_FTL_PRINT    MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_SR, R8
                MOVE    @R8, SR
                MOVE    TB_SP, R8
                MOVE    @R8, SP
                RBRA    TB_LOOP, 1

STR_START       .ASCII_W "= START OK"
STR_FATAL       .ASCII_W "= FATAL "
STR_CLOSED      .ASCII_W "= CLOSED "
STR_REGISTER    .ASCII_W "= REGISTER "
STR_BLANK       .ASCII_W " "
STR_STRAY       .ASCII_W "= JUMP TO A RANDOM ADDRESS"
STR_TABLE       .ASCII_W "= UNKNOWN TABLE "
STR_SHORT       .ASCII_W "= THE SCRIPT IS TOO SHORT"

TB_WIDTH        .EQU    40                      ; size of the screen
TB_HEIGHT       .EQU    25
TB_CHARS        .EQU    0x6000                  ; 0x0800 words each
TB_COLORS       .EQU    0x6800
OPTM_FLAGS      .EQU    0                       ; no settings without a line
RMB_CFG_BYTES   .EQU    0                       ; no remembered files
SDG_F_SAVE      .EQU    0x0020                  ; see sd_guard_test.py

; ----------------------------------------------------------------------------
; Code under test, the generated menus and the variables
; ----------------------------------------------------------------------------

#include "help_menu_code.asm"
#include "../menu.asm"
#include "../strings.asm"
#include "../strrom.asm"
#include "help_menu_cases.asm"

#include "help_menu_vars.asm"
TB_NEXT         .BLOCK 1
TB_FORMAT       .BLOCK 1
TB_TABLES       .BLOCK 1
TB_KEYS         .BLOCK 1
TB_KEYS_END     .BLOCK 1
TB_ACTION       .BLOCK 1
TB_MOUNT        .BLOCK 1
TB_LOADED       .BLOCK 1
TB_RESULT       .BLOCK 1
TB_SP           .BLOCK 1
TB_SR           .BLOCK 1
TB_LINE         .BLOCK 48
HNDL_VD_FILES   .BLOCK 1
MENU_HEAP_SIZE  .EQU    1024
HEAP            .BLOCK  1024
HEAP_END        .BLOCK  1
