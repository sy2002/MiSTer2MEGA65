; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for HANDLE_MOUNTING in shell.asm: the user selects the line of
; a virtual drive or of a cartridge or ROM in the menu.
;
; The program plays a list of sessions. Everything that HANDLE_MOUNTING calls
; is a stand-in that prints its name and its input. What the file browser, the
; SD card and the loader answer is part of the list.
;
; mounting_test.py cuts HANDLE_MOUNTING out of shell.asm, generates the list,
; runs this program and judges what it prints:
;    python3 M2M/rom/tests/mounting_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                MOVE    TB_KEYBOARD, R8         ; Return and Space are pressed
                MOVE    0xFFCF, @R8
                MOVE    FB_LASTCALLER, R8
                MOVE    0xFFFF, @R8
                MOVE    VDRIVES_NUM, R8
                MOVE    TB_DRIVES, @R8
                MOVE    OPTM_SCOUNT, R8
                MOVE    1, @R8
                MOVE    SCR$OSM_O_DX, R8
                MOVE    TB_WIDTH, @R8
                MOVE    OPTM_HEAP, R8
                MOVE    TB_NAMES, @R8

                MOVE    TB_NAMES, R0            ; each line of the menu shows..
                MOVE    TB_DRIVES, R1           ; ..a complete text: "?"
                ADD     3, R1                   ; submenu and two ROMs
TB_INIT         MOVE    0x003F, @R0
                MOVE    R0, R2
                ADD     1, R2
                MOVE    0, @R2
                ADD     TB_WIDTH, R0
                MOVE    R0, R2
                SUB     1, R2
                MOVE    1, @R2
                SUB     1, R1
                RBRA    TB_INIT, !Z

                MOVE    SESSIONS, R0            ; R0: table of sessions
TB_LOOP         MOVE    @R0++, R1               ; R1: session
                RBRA    TB_END, Z
                MOVE    STR_SESSION, R8
                MOVE    TB_COUNT, R9
                ADD     1, @R9
                RSUB    TB_PRINT, 1
                SYSCALL(crlf, 1)

                MOVE    @R1++, R4               ; R4: number
                MOVE    @R1++, R5               ; R5: key
                MOVE    @R1++, R6               ; R6: mode
                MOVE    OPTM_DIRECT, R8
                MOVE    @R1++, @R8
                MOVE    SD_CHANGED, R8
                MOVE    @R1++, @R8
                MOVE    TB_UNSAVED, R8
                MOVE    @R1++, @R8
                MOVE    @R1++, R7               ; R7: is there a new file?
                MOVE    HM_PRESELECT, R8        ; file that VD_NEXT_DISK wants
                MOVE    @R1++, @R8
                MOVE    TB_ANSWERS, R8
                MOVE    R1, @R8

                ; HM_KEYREAD: no key was read. The first register of the bank
                ; that HANDLE_MOUNTING works with points to a guard word
                MOVE    HM_KEYREAD, R8
                MOVE    0, @R8
                MOVE    TB_GUARD, R8
                MOVE    0x5555, @R8
                SYSCALL(enter, 1)
                MOVE    TB_GUARD, R0
                SYSCALL(leave, 1)

                MOVE    R4, R8
                MOVE    R5, R9
                MOVE    R6, R10
                RSUB    HANDLE_MOUNTING, 1
                CMP     R4, R8
                RBRA    TB_CHANGED, !Z
                CMP     R5, R9
                RBRA    TB_CHANGED, !Z
                CMP     R6, R10
                RBRA    TB_STATUS, Z
TB_CHANGED      MOVE    STR_CHANGED, R8
                RSUB    TB_PUTLINE, 1

TB_STATUS       MOVE    STR_STATUS, R8          ; "END <key read> <SD changed>
                MOVE    HM_KEYREAD, R9          ; <guard>"
                RSUB    TB_PRINT, 1
                MOVE    SD_CHANGED, R9
                RSUB    TB_PRINTV, 1
                MOVE    TB_GUARD, R9
                RSUB    TB_PRINTV, 1
                MOVE    HM_PRESELECT, R9
                RSUB    TB_PRINTV, 1
                SYSCALL(crlf, 1)

                CMP     0, R6                   ; the name for the menu line
                RBRA    TB_DRIVE, Z
                ADD     TB_DRIVES, R4           ; ROMs: behind the drives and..
                ADD     1, R4                   ; ..the submenu
                RBRA    TB_NAME_1, 1

TB_DRIVE        CMP     0, R7                   ; no new image?
                RBRA    TB_NAME_1, Z
TB_FOLDER       MOVE    STR_FOLDER, R8          ; what is remembered about the
                SYSCALL(puts, 1)                ; folder: 4 words per drive
                MOVE    R4, R9
                ADD     R9, R9
                ADD     R9, R9
                ADD     VD_NXT_INFO, R9
                MOVE    4, R2
TB_FOLDER_1     RSUB    TB_PRINTV, 1
                ADD     1, R9
                SUB     1, R2
                RBRA    TB_FOLDER_1, !Z
                SYSCALL(crlf, 1)

TB_NAME_1       MOVE    R4, R8
                MOVE    TB_WIDTH, R9
                SYSCALL(mulu, 1)
                MOVE    R10, R2
                ADD     TB_NAMES, R2
                MOVE    STR_NAME, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puts, 1)
                MOVE    R2, R9
                ADD     TB_WIDTH, R9            ; last word: %s is replaced
                SUB     1, R9
                RSUB    TB_PRINTV, 1
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1
TB_END          SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Stand-ins that answer with the next words of the list
; ----------------------------------------------------------------------------

                ; next answer in R8
TB_ANSWER       INCRB
                MOVE    TB_ANSWERS, R0
                MOVE    @R0, R1
                MOVE    @R1, R8
                ADD     1, @R0
                DECRB
                RET

                ; the SD card is mounted: R9 = error code
TB_MNT_SD       RSUB    TB_ANSWER, 1
                MOVE    R8, R9
                MOVE    HANDLE_DEV, R8
                MOVE    1, @R8
                MOVE    STR_CARD, R8
                RSUB    TB_PRINT1V, 1
                MOVE    HANDLE_DEV, R8
                RET

                ; the file browser: R8 = name, R9 = status. It goes to
                ; another folder each time.
SELECT_FILE     MOVE    HANDLE_DEV, R8
                ADD     FAT32$DEV_AD_1STCLUS_LO, R8
                ADD     0x0100, @R8++
                ADD     1, @R8
                MOVE    FB_STACK, R8
                SUB     1, @R8
                MOVE    STR_BROWSE, R8
                MOVE    SF_CONTEXT, R9
                RSUB    TB_PRINT, 1
                MOVE    FB_LASTCALLER, R9
                RSUB    TB_PRINTV, 1
                SYSCALL(crlf, 1)
                RSUB    TB_ANSWER, 1
                MOVE    R8, R9
                RSUB    TB_ANSWER, 1
                RET

                ; the loader: R8 = error code, R9 = type or message
LOAD_IMAGE      INCRB
                MOVE    R9, R0
                MOVE    R8, R9
                MOVE    CRTROM_MAN_LDF, R1      ; R1: flag of this ROM
                ADD     R8, R1
                MOVE    STR_LOAD, R8
                RSUB    TB_PRINTX, 1
                MOVE    R10, R9
                RSUB    TB_PRINTR, 1
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_PUTLINE, 1
                MOVE    STR_DEVICE, R8          ; message in the window of the..
                MOVE    CRTROM_CSR_ERR_STRT, R9 ; ..device
                SYSCALL(strcpy, 1)
                RSUB    TB_ANSWER, 1
                MOVE    R8, R9
                RSUB    TB_ANSWER, 1
                CMP     0, R10                  ; a ROM that works is loaded
                RBRA    LOAD_IMAGE_RET, Z
                CMP     0, R8
                RBRA    LOAD_IMAGE_OK, Z
                CMP     CRTROM_CSR_ERR_STRT, R9 ; refused by the device: this..
                RBRA    LOAD_IMAGE_RET, !Z      ; ..file is in there anyway
LOAD_IMAGE_OK   MOVE    1, @R1
LOAD_IMAGE_RET  DECRB
                RET

                ; the core: Carry = 1: Space is handled. With the answer 1 the
                ; ROM is gone, with the answer 2 it stays
UNLOAD_CRTROM   INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R8, R9
                MOVE    STR_UNLOAD, R8
                RSUB    TB_PRINT1V, 1
                RSUB    TB_ANSWER, 1
                CMP     0, R8
                RBRA    UNLOAD_NO, Z
                CMP     2, R8
                RBRA    UNLOAD_YES, Z
                MOVE    CRTROM_MAN_LDF, R2
                ADD     R0, R2
                MOVE    0, @R2
UNLOAD_YES      MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                RBRA    TB_CARRY_1, 1
UNLOAD_NO       MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                RBRA    TB_CARRY_0, 1

; ----------------------------------------------------------------------------
; Stand-ins that print what they get and remember what matters
; ----------------------------------------------------------------------------

                ; Carry = 1: the drive in R8 is mounted
VD_MOUNTED      INCRB
                MOVE    TB_MOUNTED, R0
                ADD     R8, R0
                MOVE    @R0, R1
                DECRB
                RBRA    TB_CARRY_0, Z
TB_CARRY_1      OR      0x0004, SR
                RET
TB_CARRY_0      AND     0xFFFB, SR
                RET

                ; tell the core about a new image: R8 = drive, R9 | R10 = size
VD_STROBE_IM    SYSCALL(enter, 1)
                MOVE    R9, R0
                MOVE    TB_MOUNTED, R1
                ADD     R8, R1
                MOVE    R9, @R1
                OR      R10, @R1
                MOVE    R8, R9
                MOVE    STR_STROBE, R8
                RSUB    TB_PRINTX, 1
                MOVE    R0, R9
                RSUB    TB_PRINTR, 1
                MOVE    R10, R9
                RSUB    TB_PRINTR, 1
                MOVE    R11, R9
                RSUB    TB_PRINTR, 1
                MOVE    R12, R9
                RSUB    TB_PRINTR, 1
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

                ; unsaved data of the drive that is mounted already;
                ; mount_wait_test.py waits for it
VD_ALL          .EQU    0xFFFF
VD_DIRTY        INCRB
                MOVE    TB_UNSAVED, R0
                CMP     1, @R0
                DECRB
                RBRA    TB_CARRY_1, Z
                RBRA    TB_CARRY_0, 1

                ; menu lines: drive n is line 0x20 + n, ROM n is line 0x30 + n
VD_MENGRP       MOVE    R8, R9
                ADD     0x0020, R9
                RBRA    TB_CARRY_1, 1
CRTROM_M_GI     MOVE    R8, R9
                ADD     0x0030, R9
                RBRA    TB_CARRY_1, 1

OPTM_SET        SYSCALL(enter, 1)
                MOVE    R9, R0
                MOVE    R8, R9
                MOVE    STR_SET, R8
                RSUB    TB_PRINTX, 1
                MOVE    R0, R9
                RSUB    TB_PRINTR, 1
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

FB_RE_INIT      INCRB
                MOVE    STR_FORGET, R0
                RBRA    TB_CALLED, 1
OPTM_SHOW       INCRB
                MOVE    STR_DRAW, R0
                RBRA    TB_CALLED, 1
SCR$OSM_O_ON    INCRB
                MOVE    STR_MENU, R0
                RBRA    TB_CALLED, 1
SCR$OSM_M_ON    INCRB
                MOVE    STR_WINDOW, R0
                RBRA    TB_CALLED, 1
SCR$OSM_OFF     INCRB
                MOVE    STR_OFF, R0
                RBRA    TB_CALLED, 1
_OPTM_GK_MNT    INCRB
                MOVE    STR_UPDATE, R0
                RBRA    TB_CALLED, 1
VD_MNT_ST_SET   INCRB
                MOVE    STR_REMEMBER, R0

                ; print the string at R0, keep the other registers and leave
                ; the bank
TB_CALLED       MOVE    R8, R1
                MOVE    R0, R8
                RSUB    TB_PUTLINE, 1
                MOVE    R1, R8
                DECRB
                RET

                ; of all messages, only the one of the device matters here
SCR$PRINTSTR    CMP     0x0021, @R8             ; it begins with "!"
                RBRA    SCR$PRINTSTR_R, !Z
                RSUB    TB_PUTLINE, 1
SCR$PRINTSTR_R  RET
SCR$CLRINNER    RET
SCR$GOTOXY      RET
FRAME_FULLSCR   RET
WORD2HEXSTR     RET
WAIT333MS       RET
HANDLE_IO       RET
KEYB$SCAN       RET
SAVE_DEVSEL     RET
RESTORE_DEVSEL  RET

                ; the guard of the SD card (sd_guard_test.py): only the flag
SDG$MOUNT       INCRB
                MOVE    SD_CHANGED, R0
                MOVE    0, @R0
                MOVE    VD_SDGEN, R0
                ADD     1, @R0
                RSUB    TB_MNT_SD, 1
                DECRB
                RET
SDG$CHECK       INCRB
                MOVE    SD_CHANGED, R0
                MOVE    @R0, R0
                DECRB
                RBRA    TB_CARRY_1, Z
                RBRA    TB_CARRY_0, 1
SDG$TELL
SDG$REFUSED     AND     0xFFFB, SR              ; remember_test.py has the error
                RET

                ; mount_wait_test.py looks at the blocks of the old disk, and
                ; sd_guard_test.py at the slot if the browser finds nothing
SAVE_OLD_DISK   AND     0xFFFB, SR              ; everything is saved
VD_CAD_READ     RET
VD_ACTIVE       RBRA    TB_CARRY_0, 1

VD_MNT_ST_OTH   AND     0xFFFB, SR              ; no other drive changes
                RET

                ; remembered files: remember_test.py looks at them
RMB$NOTE
RMB$FORGET
RMB$TELL_DUE    RET

                ; another key first, then Space
KEYB$GETKEY     INCRB
                MOVE    TB_SPACE, R0
                XOR     1, @R0
                MOVE    M2M$KEY_F1, R8
                CMP     1, @R0
                RBRA    KEYB$GETKEY_RET, Z
                MOVE    STR_SPACE_KEY, R0
                MOVE    R0, R8
                RSUB    TB_PUTLINE, 1
                MOVE    M2M$KEY_SPACE, R8
KEYB$GETKEY_RET DECRB
                RET

FATAL           RSUB    TB_PUTLINE, 1
                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Output
; ----------------------------------------------------------------------------

                ; "<string at R8>\n"
TB_PUTLINE      SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RET

                ; "<string at R8> <R9>\n"
TB_PRINT1V      RSUB    TB_PRINTX, 1
                SYSCALL(crlf, 1)
                RET

                ; "<string at R8> <variable at R9>"
TB_PRINT        SYSCALL(puts, 1)
                ; " <variable at R9>"
TB_PRINTV       INCRB
                MOVE    R9, R0
                MOVE    @R9, R9
                RSUB    TB_PRINTR, 1
                MOVE    R0, R9
                DECRB
                RET

                ; "<string at R8> <R9>"
TB_PRINTX       SYSCALL(puts, 1)
                ; " <R9>"
TB_PRINTR       INCRB
                MOVE    R8, R0
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                MOVE    R0, R8
                DECRB
                RET

STR_SESSION     .ASCII_W "SESSION"
STR_CHANGED     .ASCII_W "REGISTERS CHANGED"
STR_STATUS      .ASCII_W "END"
STR_NAME        .ASCII_W "NAME "
STR_FOLDER      .ASCII_W "FOLDER"
STR_CARD        .ASCII_W "MOUNT CARD"
STR_BROWSE      .ASCII_W "BROWSE"
STR_LOAD        .ASCII_W "LOAD"
STR_DEVICE      .ASCII_W "!DEVICE"
STR_UNLOAD      .ASCII_W "UNLOAD"
STR_STROBE      .ASCII_W "STROBE"
STR_SET         .ASCII_W "SET"
STR_FORGET      .ASCII_W "FORGET FOLDER"
STR_DRAW        .ASCII_W "DRAW MENU"
STR_MENU        .ASCII_W "SHOW MENU"
STR_WINDOW      .ASCII_W "SHOW WINDOW"
STR_OFF         .ASCII_W "HIDE"
STR_UPDATE      .ASCII_W "UPDATE DRIVES"
STR_REMEMBER    .ASCII_W "REMEMBER DRIVES"
STR_SPACE_KEY   .ASCII_W "SPACE"
STR_BLANK       .ASCII_W " "

                ; the log of the Shell
LOG_STR_SD      .ASCII_W "LOG CARD CHANGED\n"
LOG_STR_FILE    .ASCII_W "LOG FILE "
LOG_STR_MOUNT   .ASCII_W "LOG MOUNTED "

                ; messages on the screen
ERR_MOUNT
ERR_MOUNT_RET
ERR_CODE
ERR_BROWSE_UNKN
ERR_FATAL_INST
ERR_FATAL_INST2
ERR_FATAL_INST3
ERR_FATAL_INST7
ERR_FATAL_INSTA
ERR_FATAL_INSTD
NEWLINE
STR_SPACE       .ASCII_W "MESSAGE"

                ; file handles: the size of each image
HNDL_VD_FILES   .DW     TB_HANDLE_0, TB_HANDLE_1, TB_HANDLE_2

; ----------------------------------------------------------------------------
; Code under test, the generated list and the variables
; ----------------------------------------------------------------------------

OPTM_KEY_SELALT .EQU    5
CRTROM_CSR_4KWIN .EQU   0xFFFF
CRTROM_CSR_ERR_STRT .EQU 0x7100
TB_DRIVES       .EQU    3                       ; number of virtual drives
TB_WIDTH        .EQU    12                      ; width of the menu

#include "mounting_code.asm"
#include "mounting_sessions.asm"

FB_LASTCALLER   .BLOCK 1
FB_STACK        .BLOCK 1
HANDLE_DEV      .BLOCK FAT32$DEV_STRUCT_SIZE
SD_CHANGED      .BLOCK 1
SF_CONTEXT      .BLOCK 1
SCR$OSM_O_DX    .BLOCK 1
SCRATCH_HEX     .BLOCK 5
OPTM_HEAP       .BLOCK 1
OPTM_SCOUNT     .BLOCK 1
OPTM_DIRECT     .BLOCK 1
HM_KEYREAD      .BLOCK 1
HM_PRESELECT    .BLOCK 1
VD_SDGEN        .BLOCK 1
VD_NXT_INFO     .BLOCK 12                       ; four words per drive
VDRIVES_NUM     .BLOCK 1
CRTROM_MAN_NUM  .DW     2
CRTROM_MAN_LDF  .BLOCK 2                        ; 1 = the ROM is loaded
CRTROM_MAN_DEV  .BLOCK 2

TB_KEYBOARD     .BLOCK 1                        ; instead of M2M$KEYBOARD
TB_CSR          .BLOCK 1                        ; instead of M2M$CSR
TB_COUNT        .BLOCK 1                        ; number of the session
TB_ANSWERS      .BLOCK 1                        ; next answer
TB_UNSAVED      .BLOCK 1                        ; 1: unsaved data
TB_GUARD        .BLOCK 1
TB_SPACE        .BLOCK 1
TB_MOUNTED      .BLOCK 3                        ; not 0: drive is mounted
TB_NAMES        .BLOCK 128                      ; names for the menu lines
