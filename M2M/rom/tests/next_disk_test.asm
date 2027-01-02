; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for VD_NEXT_DISK in vdrives.asm, which mounts the disk image that
; follows the mounted one in its folder.
;
; The file browser, the mounting code, the loader and the file system are the
; real ones, and there is an SD card. The screen, the menu and the virtual
; drives are stand-ins. The keyboard is a list of keys. So the program can do
; what a user does: mount an image with the file browser, ask for the next
; one, and open the file browser again.
;
; next_disk_test.py builds the SD card, generates the events, runs this program
; and judges what it prints:
;    python3 M2M/rom/tests/next_disk_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                ; the variables that START_SHELL and VD_INIT set
                MOVE    TB_VARS, R8
                MOVE    TB_VARS_END, R9
                SUB     R8, R9
                XOR     R10, R10
                SYSCALL(memset, 1)
                MOVE    TB_KEYBOARD, R8
                MOVE    0xFFFF, @R8
                MOVE    FB_LASTCALLER, R8
                MOVE    0xFFFF, @R8
                MOVE    SCR$OSM_M_DX, R8
                MOVE    45, @R8
                MOVE    SCR$OSM_M_DY, R8
                MOVE    36, @R8
                MOVE    SCR$OSM_O_DX, R8
                MOVE    25, @R8
                MOVE    OPTM_HEAP, R8
                MOVE    TB_NAMES, @R8
                MOVE    FB_HEAP, R8
                MOVE    HEAP, @R8
                MOVE    0, @--SP                ; the stack of the browser
                MOVE    0, @--SP
                MOVE    FB_STACK_INIT, R8
                MOVE    SP, @R8
                MOVE    FB_STACK, R8
                MOVE    SP, @R8
                SUB     B_STACK_SIZE, SP

                MOVE    EVENTS, R0              ; R0: table of events
TB_LOOP         MOVE    @R0++, R1               ; R1: event
                RBRA    TB_END, Z
                MOVE    @R1++, R2               ; R2: kind of event
                MOVE    @R1++, R3               ; R3: drive or address
                ABRA    R2, 1
TB_END          SYSCALL(exit, 1)

                ; the user selects a drive in the menu and presses keys
EV_BROWSE       MOVE    TB_KEYS, R8
                MOVE    R1, @R8
                RSUB    TB_GROUP_OF, 1
                MOVE    SF_CONTEXT_DATA, R8     ; OPTM_CB_SEL does this
                MOVE    R9, @R8
                MOVE    R3, R8
                MOVE    3, R9                   ; Return
                XOR     R10, R10
                RSUB    HANDLE_MOUNTING, 1
                RBRA    TB_LOOP, 1

                ; a keyboard shortcut asks for the next disk
EV_NEXT         MOVE    TB_KEYS, R8             ; no key is read
                MOVE    TB_NO_KEYS, @R8
                RSUB    TB_GROUP_OF, 1
                MOVE    SF_CONTEXT_DATA, R8     ; from some other action
                MOVE    0x0099, @R8
                MOVE    OPTM_DIRECT, R8
                MOVE    1, @R8
                MOVE    R3, R8
                RSUB    VD_NEXT_DISK, 1
                MOVE    R8, R4
                MOVE    R9, R5
                MOVE    OPTM_DIRECT, R8
                MOVE    0, @R8
                MOVE    STR_NEXT, R8            ; "NEXT <status> <name>"
                SYSCALL(puts, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                CMP     0, R4
                RBRA    EV_NEXT_END, !Z
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R5, R8
                SYSCALL(puts, 1)
EV_NEXT_END     SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1

                ; a variable changes
EV_POKE         MOVE    @R1++, @R3
                RBRA    TB_LOOP, 1

; R9: menu group of drive R3. The callbacks of the core compare with it.
TB_GROUP_OF     MOVE    R3, R9
                ADD     0x0021, R9
                MOVE    TB_GROUP, R8
                MOVE    R9, @R8
                RET

; ----------------------------------------------------------------------------
; The core
; ----------------------------------------------------------------------------

                ; show folders and files that end with .D64 or .D81
FILTER_FILES    INCRB
                RSUB    TB_CONTEXT, 1
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R10, R2
                XOR     R8, R8
                CMP     1, R1                   ; a folder
                RBRA    FILTER_RET, Z
                MOVE    R0, R8
                SYSCALL(strlen, 1)
                ADD     R9, R8
                SUB     4, R8                   ; the last four characters
                MOVE    R8, R3
                MOVE    EXT_D64, R9
                SYSCALL(strcmp, 1)
                CMP     0, R10
                RBRA    FILTER_SHOW, Z
                MOVE    R3, R8
                MOVE    EXT_D81, R9
                SYSCALL(strcmp, 1)
                MOVE    1, R8
                CMP     0, R10
                RBRA    FILTER_RET, !Z
FILTER_SHOW     XOR     R8, R8
FILTER_RET      MOVE    R1, R9
                MOVE    R2, R10
                DECRB
                RET

                ; the first byte of a file is its image type; 0xEE: refuse it
PREP_LOAD_IMAGE INCRB
                MOVE    R10, R11
                MOVE    R9, R10
                RSUB    TB_CONTEXT, 1
                SYSCALL(f32_fread, 1)           ; R9: byte
                MOVE    R9, R0
                XOR     R8, R8
                CMP     0xEE, R0
                RBRA    PREP_RET, !Z
                MOVE    1, R8
                XOR     R9, R9
PREP_RET        DECRB
                RET

                ; both get the context and the menu group of the drive
TB_CONTEXT      INCRB
                MOVE    R8, R0
                CMP     CTX_MOUNT_DISKIMG, R10
                RBRA    TB_CONTEXT_BAD, !Z
                MOVE    TB_GROUP, R1
                CMP     @R1, R11
                RBRA    TB_CONTEXT_RET, Z
TB_CONTEXT_BAD  MOVE    STR_CONTEXT, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
TB_CONTEXT_RET  DECRB
                RET

CUSTOM_MSG      XOR     R8, R8
                RET

; ----------------------------------------------------------------------------
; Virtual drives
; ----------------------------------------------------------------------------

VD_MOUNTED      INCRB
                MOVE    TB_MOUNTED, R0
                ADD     R8, R0
                MOVE    @R0, R0
                DECRB
                RBRA    TB_CARRY_0, Z
TB_CARRY_1      OR      0x0004, SR
                RET
TB_CARRY_0      AND     0xFFFB, SR
                RET

VD_STROBE_IM    SYSCALL(enter, 1)
                MOVE    TB_MOUNTED, R0
                ADD     R8, R0
                MOVE    R9, @R0
                MOVE    R9, R1
                MOVE    R8, R2
                MOVE    STR_STROBE, R8          ; "STROBE <drive> <size> <type>"
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                MOVE    STR_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R12, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

VD_ALL          .EQU    0xFFFF
VD_DIRTY        INCRB
                MOVE    TB_UNSAVED, R0
                CMP     1, @R0
                DECRB
                RBRA    TB_CARRY_1, Z
                RBRA    TB_CARRY_0, 1

                ; group with flags, and line
VD_MENGRP       MOVE    R8, R9
                ADD     0x0010, R9
                ADD     0x8821, R8
                RBRA    TB_CARRY_1, 1

; ----------------------------------------------------------------------------
; Screen, menu and keyboard
; ----------------------------------------------------------------------------

                ; the browser reads its first folder from the device window
WAIT_FOR_SD     INCRB
                MOVE    M2M$RAMROM_DATA, R0
                MOVE    0x002F, @R0++
                MOVE    0, @R0
                DECRB
                RET

KEYB$GETKEY     INCRB
                MOVE    TB_KEYS, R0
                MOVE    @R0, R1
                MOVE    @R1, R8
                ADD     1, @R0
                DECRB
                CMP     0xFFFF, R8
                RBRA    TB_KEYS_END, Z
                RET
TB_KEYS_END     MOVE    STR_NO_KEYS, R8
FATAL           SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

                ; the guard of the SD card (sd_guard_test.py): only the flag
SDG$MOUNT       INCRB
                MOVE    SD_CHANGED, R0
                MOVE    0, @R0
                MOVE    VD_SDGEN, R0
                ADD     1, @R0
                MOVE    HANDLE_DEV, R8
                MOVE    1, R9
                SYSCALL(f32_mnt_sd, 1)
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
SDG$BEGIN       RET                             ; no reset of the SD card..
SDG$WAS_RESET   AND     0xFFFB, SR              ; ..controller: sd_guard_test.py
                RET
VD_ACTIVE       RBRA    TB_CARRY_1, 1

                ; F1 and F3 in the file browser, which never opens here
VD_ANY_DIRTY
SDG$LOST        RET

VD_MNT_ST_OTH   AND     0xFFFB, SR
                RET

CRTROM_M_GI
UNLOAD_CRTROM
CRTROM_CSR_W
CRTROM_HAS_CSR
HANDLE_CRTROM_M HALT                            ; only for ROMs
OPTM_SET
OPTM_SHOW
_OPTM_GK_MNT
VD_MNT_ST_SET
SCR$CLRINNER
SCR$SCROLLINNER
SCR$PRINTSTR
SCR$PRINTSTRXY
SCR$GOTOXY
SCR$OSM_O_ON
SCR$OSM_M_ON
SCR$OSM_OFF
SCR$ATTR_FILL
FRAME_FULLSCR
WORD2HEXSTR
WAIT333MS
WAIT1SEC
HANDLE_IO
SAVE_OLD_DISK                                   ; mount_wait_test.py
VD_CAD_READ
KEYB$SCAN
KEYB$SCAN_ACC
SAVE_DEVSEL
RESTORE_DEVSEL
RMB$CD_PATH
RMB$NXT_DIR
RMB$NOTE
RMB$FORGET
RMB$TELL_DUE    RET

EXT_D64         .ASCII_W ".D64"
EXT_D81         .ASCII_W ".D81"
STR_NEXT        .ASCII_W "NEXT "
STR_STROBE      .ASCII_W "STROBE "
STR_BLANK       .ASCII_W " "
STR_CONTEXT     .ASCII_W "WRONG CONTEXT OR GROUP\n"
STR_NO_KEYS     .ASCII_W "ONE KEY TOO FEW"
TB_NO_KEYS      .DW     0xFFFF

HNDL_VD_FILES   .DW     TB_HANDLE_0, TB_HANDLE_1
VDRIVES_BUFS    .DW     0x0100, 0x0101
VDRIVES_NUM     .DW     2
CRTROM_MAN_DEV
CRTROM_MAN_4KS
CRTROM_MAN_LDF
CRTROM_MAN_NUM
HNDL_RM_FILES
OPTM_SCOUNT     .DW     0

; ----------------------------------------------------------------------------
; Code under test, the generated events and the variables
; ----------------------------------------------------------------------------

OPTM_KEY_SELALT .EQU    5
HEAP_SIZE       .EQU    8192
B_STACK_SIZE    .EQU    768

#include "../selectfile.asm"
#include "../dirbrowse.asm"
#include "../strings.asm"
#include "next_disk_code.asm"
#include "next_disk_events.asm"

#include "../dirbrowse_vars.asm"
TB_VARS         .BLOCK 1
HANDLE_DEV      .BLOCK FAT32$DEV_STRUCT_SIZE
TB_HANDLE_0     .BLOCK FAT32$FDH_STRUCT_SIZE
TB_HANDLE_1     .BLOCK FAT32$FDH_STRUCT_SIZE
SD_ACTIVE       .BLOCK 1
SD_CHANGED      .BLOCK 1
SF_CONTEXT      .BLOCK 1
SF_CONTEXT_DATA .BLOCK 1
FB_HEAP         .BLOCK 1
FB_STACK        .BLOCK 1
FB_STACK_INIT   .BLOCK 1
FB_MAINSTACK    .BLOCK 1
FB_HEAD         .BLOCK 1
FB_LASTCALLER   .BLOCK 1
OPTM_DIRECT     .BLOCK 1
HM_PRESELECT    .BLOCK 1
HM_KEYREAD      .BLOCK 1
VD_SDGEN        .BLOCK 1
VD_NXT_INFO     .BLOCK 8                        ; two drives
OPTM_HEAP       .BLOCK 1
SCR$OSM_O_DX    .BLOCK 1
SCR$OSM_M_DX    .BLOCK 1
SCR$OSM_M_DY    .BLOCK 1
SCR$OSM_M_X     .BLOCK 1
SCR$OSM_M_Y     .BLOCK 1
SCR$ILX         .BLOCK 1
SCR$CUR_Y       .BLOCK 1
SCRATCH_HEX     .BLOCK 5
SCRATCH_DWORD   .BLOCK 2
LOAD_IMAGE_TYPE .BLOCK 1
LOAD_IMAGE_NAME .BLOCK 1
TB_KEYBOARD     .BLOCK 1                        ; instead of M2M$KEYBOARD
TB_CSR          .BLOCK 1                        ; instead of M2M$CSR
TB_KEYS         .BLOCK 1                        ; next key
TB_GROUP        .BLOCK 1                        ; menu group of the drive
TB_MOUNTED      .BLOCK 2                        ; not 0: drive is mounted
TB_UNSAVED      .BLOCK 1                        ; 1: unsaved data
TB_NAMES        .BLOCK 100                      ; names for the menu lines
TB_VARS_END     .BLOCK 1
HEAP            .BLOCK 1
