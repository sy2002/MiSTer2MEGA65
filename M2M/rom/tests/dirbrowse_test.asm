; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Directory Browser: Test program and development testbed
;
; Mounts the SD card, asks for a path and whether to hide .TXT files, and
; prints the sorted directory: one line per entry, which starts with the
; directory flag (0000 = file, 0001 = directory). It also says when words
; behind the heap have changed. dirbrowse_test.py builds the SD card and judges
; the output.
;
; done by sy2002 in 2021 - 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

                .ORG    0x8000                  ; start at 0x8000

                MOVE    TITLE_STR, R8           ; output title string
                SYSCALL(puts, 1)

                ; mount sd card
                MOVE    SD_DEVHANDLE, R8        ; reset device handle
                MOVE    0, @R8
                MOVE    1, R9                   ; partition 1
                SYSCALL(f32_mnt_sd, 1)          ; mount SD card
                CMP     0, R9                   ; mounting worked?
                RBRA    MOUNT_OK, Z             ; yes: continue
                MOVE    ERR_MNT_STR, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8                  ; print error code
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    END, 1                  ; end program

MOUNT_OK        MOVE    STARTPATH_STR, R8       ; user enters start path
                SYSCALL(puts, 1)
                MOVE    INPUTBUFFER, R8
                MOVE    INPUTBUF_SIZE, R9
                SYSCALL(gets_s, 1)
                SYSCALL(crlf, 1)

                MOVE    FILTER_STR, R8          ; filter function: y or n
                SYSCALL(puts, 1)
                MOVE    FILTERBUFFER, R8
                MOVE    FILTERBUF_SIZE, R9
                SYSCALL(gets_s, 1)
                SYSCALL(crlf, 1)
                XOR     R12, R12                ; R12: 0 = no filter function
                CMP     0x0079, @R8             ; ASCII of "y"
                RBRA    READ_DIR, !Z
                MOVE    HIDE_TXT, R12

                ; dirbrowse.asm hands these two over to the filter function
                MOVE    SF_CONTEXT, R8
                MOVE    CONTEXT, @R8
                MOVE    SF_CONTEXT_DATA, R8
                MOVE    CONTEXT_DATA, @R8

                ; load sorted directory list into memory
READ_DIR        RSUB    GUARD_SET, 1
                MOVE    INPUTBUFFER, R9         ; start path
                MOVE    HEAP, R10               ; start address of heap   
                MOVE    HEAP_SIZE, R11          ; maximum memory available
                                                ; for storing the linked list
                MOVE    SD_DEVHANDLE, R8        ; pointer to device handle
                RSUB    DIRBROWSE_READ, 1       ; read directory content
                RSUB    GUARD_CHECK, 1          ; all registers stay as they are
                CMP     0, R11                  ; errors?
                RBRA    LOAD_OK, Z              ; no
                CMP     1, R11                  ; error: path not found
                RBRA    ERR_PNF, Z
                CMP     2, R11                  ; max files? (only warn)
                RBRA    WRN_MAX, Z
                RBRA    ERR_UNKNOWN, 1

                ; Output sorted directory listing
LOAD_OK         MOVE    R10, R0
                ADD     SLL$NEXT, R0                
                MOVE    R10, R1
                ADD     SLL$DATA, R1
                MOVE    R1, R8                  ; the directory flag is..
                SYSCALL(strlen, 1)              ; ..behind the zero terminator
                ADD     R9, R8
                ADD     1, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    SPACE_STR, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                CMP     0, @R0
                RBRA    END, Z
                MOVE    @R0, R10
                RBRA    LOAD_OK, 1

END             SYSCALL(exit, 1)

WRN_MAX         MOVE    WRN_MAX_STR, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    LOAD_OK, 1

ERR_PNF         MOVE    ERR_PATH_STR, R8
                SYSCALL(puts, 1)
                MOVE    INPUTBUFFER, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                RBRA    END, 1

ERR_UNKNOWN     MOVE    ERR_UNKNOWN_STR, R8
                SYSCALL(puts, 1)
                RBRA    END, 1                

; ----------------------------------------------------------------------------
; The words behind the heap: nobody may write there
; ----------------------------------------------------------------------------

GUARD_SIZE      .EQU 16
GUARD_VALUE     .EQU 0xCA5E

GUARD_SET       SYSCALL(enter, 1)
                MOVE    HEAP, R8
                ADD     HEAP_SIZE, R8
                MOVE    GUARD_SIZE, R9
                MOVE    GUARD_VALUE, R10
                SYSCALL(memset, 1)
                SYSCALL(leave, 1)
                RET

GUARD_CHECK     SYSCALL(enter, 1)
                MOVE    HEAP, R0
                ADD     HEAP_SIZE, R0
                MOVE    GUARD_SIZE, R1
                XOR     R2, R2                  ; R2: words that changed
_GUARD_LOOP     CMP     GUARD_VALUE, @R0++
                RBRA    _GUARD_NEXT, Z
                ADD     1, R2
_GUARD_NEXT     SUB     1, R1
                RBRA    _GUARD_LOOP, !Z
                CMP     0, R2
                RBRA    _GUARD_RET, Z
                MOVE    ERR_GUARD_STR, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
_GUARD_RET      SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Filter function: hide files (and not folders) with .TXT in their name
; Input:
;   R8: name in upper case
;   R9: 0 = file, 1 = directory
;  R10: SF_CONTEXT
;  R11: SF_CONTEXT_DATA
; Output:
;   R8: 1 = hide the entry, 0 = show it
; ----------------------------------------------------------------------------

CONTEXT         .EQU 0x1234
CONTEXT_DATA    .EQU 0x5678

HIDE_TXT        INCRB
                MOVE    1, R0                   ; hide everything if the..
                CMP     CONTEXT, R10            ; ..context is wrong
                RBRA    _HIDE_TXT_RET, !Z
                CMP     CONTEXT_DATA, R11
                RBRA    _HIDE_TXT_RET, !Z

                XOR     R0, R0
                CMP     0, R9                   ; file?
                RBRA    _HIDE_TXT_RET, !Z       ; no: show it
                MOVE    TXT_STR, R9
                SYSCALL(strstr, 1)
                CMP     0, R10
                RBRA    _HIDE_TXT_RET, Z
                MOVE    1, R0

_HIDE_TXT_RET   MOVE    R0, R8
                DECRB
                RET

; ----------------------------------------------------------------------------
; Strings
; ----------------------------------------------------------------------------

TITLE_STR       .ASCII_W "Directory Browser Development Testbed done by sy2002 in February 2021\n\n"
STARTPATH_STR   .ASCII_W "Enter start path: "
FILTER_STR      .ASCII_W "Hide .TXT files (y/n): "
TXT_STR         .ASCII_W ".TXT"
SPACE_STR       .ASCII_W " "
ERR_MNT_STR     .ASCII_W "Error mounting device: SD Card. Error code: "
ERR_PATH_STR    .ASCII_W "Path not found: "
ERR_UNKNOWN_STR .ASCII_W "Unknown error.\n"
ERR_GUARD_STR   .ASCII_W "Words written behind the end of the heap (in hex): "
WRN_MAX_STR     .ASCII_W "Warning: More files in this path than memory permits.\nAmount of read file names (in hex): "

; ----------------------------------------------------------------------------
; Variables 
; ----------------------------------------------------------------------------

INPUTBUFFER    .BLOCK  161
INPUTBUF_SIZE  .EQU 161
FILTERBUFFER   .BLOCK  8
FILTERBUF_SIZE .EQU 8
SD_DEVHANDLE   .BLOCK  FAT32$DEV_STRUCT_SIZE   ; SD card device handle

#include "../dirbrowse_vars.asm"

; variables of the Shell that dirbrowse.asm needs
SF_CONTEXT      .BLOCK 1
SF_CONTEXT_DATA .BLOCK 1

; ----------------------------------------------------------------------------
; Directory browser including heap for storing the sorted structure
; ----------------------------------------------------------------------------

#include "../dirbrowse.asm"

HEAP_SIZE      .EQU 4096        
HEAP           .BLOCK 1
