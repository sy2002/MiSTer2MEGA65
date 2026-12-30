; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Remembered files
;
; With a switch of the menu, the core remembers the file of a slot: the disk
; image of a virtual drive or a manually loaded CRT/ROM. Its path is a record
; of the config file, behind the menu bytes and the flags, and at the next
; start of the core the restore mounts or loads it again, in one invisible
; menu session (SC$SESSION) and through the code of a manual mount. Only the
; user forgets a file: Space on its menu line, "Forget this file" in the
; window that appears when the restore does not work, or a change of its
; switch while the slot is empty. What a reset does to a drive changes nothing
; here.
;
; The core defines the slots in the callback RMB_SLOT and their texts in
; RMB_SLOT_TEXT, see CORE/m2m-rom/remembered_files.asm. The file browser
; changes the folder of HANDLE_DEV step by step and knows no path, so this file
; also keeps the path of that folder.
;
; make_rom.sh defines REMEMBER_FILES if RMB_FILES in config.vhd is not 0. A
; core that remembers nothing gets the stubs at the end of this file, and so
; does a firmware that runs in RAM, which has no room for the buffers.
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#if defined(RELEASE) && defined(REMEMBER_FILES)

; State of the path of the active folder (RMB_FLD_ST)
RMB_ST_EXACT    .EQU 0                          ; RMB_FOLDER is the path
RMB_ST_LONG     .EQU 1                          ; the path does not fit: the
                                                ; folder is RMB_FLD_DEEP
                                                ; levels below RMB_FOLDER
RMB_ST_UNKNOWN  .EQU 2

; Why the restore of a slot did not work (_RMB_AUTO)
RMB_R_OK        .EQU 0
RMB_R_NOTFOUND  .EQU 1                          ; folder or file not found
RMB_R_REJECT    .EQU 2                          ; PREP_LOAD_IMAGE refused it
RMB_R_SD        .EQU 3                          ; error of the FAT32 library
RMB_R_EMPTY     .EQU 4                          ; accepted, but the slot is
                                                ; still empty afterwards

; The answers in the window of _RMB_ASK, in the order of RMB_T_LIST
RMB_A_AGAIN     .EQU 0
RMB_A_OTHER     .EQU 1
RMB_A_NOTNOW    .EQU 2
RMB_A_FORGET    .EQU 3

; The windows of _RMB_TELL: the path is too long, the settings are not saved
RMB_W_LONG      .EQU 1
RMB_W_NOSAVE    .EQU 2

; Lines of the window of _RMB_ASK (the frame uses the lines 0 and 32)
RMB_Y_PATH      .EQU 10                         ; first line of the path
RMB_PATH_LINES  .EQU 7                          ; 7 x 41 characters
RMB_Y_LIST      .EQU 19                         ; first answer

_RMB_ZERO       .DW 0                           ; an empty path

; ----------------------------------------------------------------------------
; RMB$INIT: Initialize the variables (call once at the start of the Shell,
; before HELP_MENU_INIT). Everything empty, the path of the folder unknown.
; ----------------------------------------------------------------------------

RMB$INIT        SYSCALL(enter, 1)
                XOR     R1, R1
                MOVE    RMB_DIRTY, R0           ; RMB_DIRTY .. RMB_PEND
                MOVE    RMB_FILES, R2
                ADD     8, R2
_RMBI_1         MOVE    R1, @R0++
                SUB     1, R2
                RBRA    _RMBI_1, !Z
                MOVE    RMB_FLD_ST, R0
                MOVE    RMB_ST_UNKNOWN, @R0
                MOVE    RMB_FOLDER, R0
                MOVE    R1, @R0
                XOR     R2, R2                  ; R2: slot
_RMBI_2         MOVE    R2, R8
                RSUB    _RMB_REC, 1
                MOVE    R1, @R8
                ADD     1, R2
                CMP     RMB_FILES, R2
                RBRA    _RMBI_2, !Z
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; The config file
; ----------------------------------------------------------------------------

; RMB$READ: Read the records (HELP_MENU_INIT, right behind the menu bytes and
; the flags). A record counts if its switch is on, its first
; byte is "/", it has a zero byte and it does not end with "/". Every other
; record is empty; that is no error, a new config file is all 0xFF.
; Input:  R8: file handle of the config file
; Output: All registers stay unchanged
RMB$READ        SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: file handle
                XOR     R6, R6                  ; R6: slot

_RMBR_SLOT      MOVE    R6, R8
                RSUB    _RMB_REC, 1
                MOVE    R8, R5                  ; R5: record
                MOVE    R8, R4                  ; R4: next byte of it
                MOVE    RMB_PATH_SIZE, R3       ; R3: bytes to read
                XOR     R2, R2                  ; R2: 1 = zero byte seen
                XOR     R1, R1                  ; R1: last byte before it

_RMBR_BYTE      MOVE    R7, R8
                SYSCALL(f32_fread, 1)           ; R9: byte, R10: error
                CMP     0, R10
                RBRA    _RMBR_1, Z
                MOVE    ERR_FATAL_ROSMR, R8     ; as for the menu bytes
                MOVE    R10, R9
                RBRA    FATAL, 1
_RMBR_1         MOVE    R9, @R4++
                CMP     0, R2                   ; behind the zero byte?
                RBRA    _RMBR_2, !Z
                CMP     0, R9
                RBRA    _RMBR_3, !Z
                MOVE    1, R2
                RBRA    _RMBR_2, 1
_RMBR_3         MOVE    R9, R1
_RMBR_2         SUB     1, R3
                RBRA    _RMBR_BYTE, !Z

                CMP     0, R2                   ; no zero byte
                RBRA    _RMBR_EMPTY, Z
                CMP     0x002F, @R5             ; not an absolute path
                RBRA    _RMBR_EMPTY, !Z
                CMP     0x002F, R1              ; no file name
                RBRA    _RMBR_EMPTY, Z
                MOVE    R6, R8
                RSUB    _RMB_SWITCH, 1          ; switch off
                RBRA    _RMBR_NEXT, C
_RMBR_EMPTY     MOVE    0, @R5

_RMBR_NEXT      ADD     1, R6
                CMP     RMB_FILES, R6
                RBRA    _RMBR_SLOT, !Z
                SYSCALL(leave, 1)
                RET

; RMB$WRITE: Write the records (ROSM_SAVE, behind the menu bytes and the
; flags): the path and zero bytes, or only zero bytes if the switch of the slot
; is off.
; Input:  R8: file handle of the config file
; Output: All registers stay unchanged
RMB$WRITE       SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: file handle
                XOR     R6, R6                  ; R6: slot

_RMBW_SLOT      MOVE    R6, R8
                RSUB    _RMB_REC, 1
                MOVE    R8, R5                  ; R5: next character
                MOVE    R6, R8
                RSUB    _RMB_SWITCH, 1
                RBRA    _RMBW_1, C
                MOVE    _RMB_ZERO, R5           ; switch off: empty record
_RMBW_1         MOVE    RMB_PATH_SIZE, R4       ; R4: bytes to write

_RMBW_BYTE      MOVE    @R5, R9                 ; at the end of the path: stay
                RBRA    _RMBW_2, Z              ; there and write zero bytes
                ADD     1, R5
_RMBW_2         MOVE    R7, R8
                SYSCALL(f32_fwrite, 1)          ; R9: error
                CMP     0, R9
                RBRA    _RMBW_3, Z
                MOVE    ERR_FATAL_ROSMW, R8     ; as for the menu bytes
                RBRA    FATAL, 1
_RMBW_3         SUB     1, R4
                RBRA    _RMBW_BYTE, !Z

                ADD     1, R6
                CMP     RMB_FILES, R6
                RBRA    _RMBW_SLOT, !Z
                SYSCALL(leave, 1)
                RET

; RMB$DIRTY: Does a save change the records in the config file? Only a slot
; with its switch on counts: for the others the file gets zero bytes anyway,
; and a changed switch is a change of the menu (ROSM_CHANGES).
; Output: Carry=1: yes; all registers stay unchanged
RMB$DIRTY       SYSCALL(enter, 1)
                XOR     R6, R6                  ; R6: slot
                XOR     R7, R7                  ; R7: result
_RMBD_1         MOVE    RMB_DIRTY, R0
                ADD     R6, R0
                CMP     0, @R0
                RBRA    _RMBD_2, Z
                MOVE    R6, R8
                RSUB    _RMB_SWITCH, 1
                RBRA    _RMBD_2, !C
                MOVE    1, R7
_RMBD_2         ADD     1, R6
                CMP     RMB_FILES, R6
                RBRA    _RMBD_1, !Z
                MOVE    R7, @--SP
                SYSCALL(leave, 1)
                RBRA    _RMB_RET_C, 1

; RMB$SAVED: The records are in the config file (ROSM_SAVE, after the flush)
; Output: All registers stay unchanged
RMB$SAVED       INCRB
                MOVE    RMB_DIRTY, R0
                MOVE    RMB_FILES, R1
_RMBSV_1        MOVE    0, @R0++
                SUB     1, R1
                RBRA    _RMBSV_1, !Z
                DECRB
                RET

; ----------------------------------------------------------------------------
; The path of the active folder of HANDLE_DEV
; ----------------------------------------------------------------------------

; RMB$ROOT: HANDLE_DEV is in the root folder (after f32_mnt_sd)
; Output: All registers stay unchanged
RMB$ROOT        INCRB
                MOVE    RMB_FOLDER, R0
                MOVE    0, @R0
                MOVE    RMB_FLD_ST, R0
                MOVE    RMB_ST_EXACT, @R0
                MOVE    RMB_FLD_DEEP, R0
                MOVE    0, @R0
                DECRB
                RET

; RMB$CD_PATH: Follow a change of the folder by DIRBROWSE_READ (SELECT_FILE).
; Call it before DIRBROWSE_READ, because the name of a subfolder lives in the
; list on the heap, which DIRBROWSE_READ overwrites. If the change fails,
; SELECT_FILE goes to the root folder, which sets the path again.
; Input:  R9: path for f32_cd: absolute, a folder name or ".."
; Output: All registers stay unchanged
RMB$CD_PATH     SYSCALL(enter, 1)
                MOVE    R9, R0                  ; R0: path
                CMP     0x002F, @R0             ; absolute path?
                RBRA    _RMBC_SEG, !Z
                RSUB    RMB$ROOT, 1

                ; one segment after the other, like f32_cd
_RMBC_SEG       CMP     0x002F, @R0             ; skip separators
                RBRA    _RMBC_1, !Z
                ADD     1, R0
                RBRA    _RMBC_SEG, 1
_RMBC_1         CMP     0, @R0                  ; end of the path?
                RBRA    _RMBC_RET, Z
                MOVE    R0, R1                  ; R1: end of the segment
_RMBC_2         CMP     0, @R1
                RBRA    _RMBC_3, Z
                CMP     0x002F, @R1
                RBRA    _RMBC_3, Z
                ADD     1, R1
                RBRA    _RMBC_2, 1
_RMBC_3         MOVE    R1, R2
                SUB     R0, R2                  ; R2: length of the segment
                CMP     0x002E, @R0             ; "." or ".."?
                RBRA    _RMBC_DOWN, !Z
                CMP     1, R2
                RBRA    _RMBC_NEXT, Z           ; ".": stay
                CMP     2, R2
                RBRA    _RMBC_DOWN, !Z
                MOVE    R0, R3
                ADD     1, R3
                CMP     0x002E, @R3
                RBRA    _RMBC_DOWN, !Z
                RSUB    _RMB_UP, 1              ; ".."
                RBRA    _RMBC_NEXT, 1
_RMBC_DOWN      MOVE    R0, R8
                MOVE    R2, R9
                RSUB    _RMB_DOWN, 1
_RMBC_NEXT      MOVE    R1, R0
                RBRA    _RMBC_SEG, 1

_RMBC_RET       SYSCALL(leave, 1)
                RET

; RMB$NXT_DIR: VD_NEXT_DISK jumps into the folder of the image of a drive by
; its start cluster. The record of a mounted drive is the path of its image or
; empty, so the folder part of the record is the path of the folder.
; Input:  R8: drive number
; Output: All registers stay unchanged
RMB$NXT_DIR     SYSCALL(enter, 1)
                MOVE    RMB_FLD_ST, R7
                MOVE    RMB_ST_UNKNOWN, @R7
                XOR     R9, R9                  ; virtual drive
                RSUB    _RMB_FIND, 1            ; R8: slot
                CMP     0xFFFF, R8
                RBRA    _RMBX_RET, Z
                RSUB    _RMB_REC, 1
                CMP     0, @R8
                RBRA    _RMBX_RET, Z
                RSUB    _RMB_SETFLD, 1
_RMBX_RET       SYSCALL(leave, 1)
                RET

; One folder down. Input: R8: name, R9: its length; all registers unchanged
_RMB_DOWN       SYSCALL(enter, 1)
                MOVE    RMB_FLD_ST, R0
                MOVE    RMB_FLD_DEEP, R1
                CMP     RMB_ST_EXACT, @R0
                RBRA    _RMBDN_EXACT, Z
                CMP     RMB_ST_LONG, @R0
                RBRA    _RMBDN_RET, !Z          ; unknown stays unknown
                ADD     1, @R1
                RBRA    _RMBDN_RET, 1

_RMBDN_EXACT    MOVE    R8, R2                  ; R2: name
                MOVE    R9, R3                  ; R3: its length
                MOVE    RMB_FOLDER, R8
                SYSCALL(strlen, 1)
                MOVE    R9, R4                  ; R4: length of the folder
                ADD     R3, R9
                ADD     1, R9                   ; R9: length with "/name"
                CMP     RMB_PATH_SIZE, R9       ; does it fit?
                RBRA    _RMBDN_FITS, N
                MOVE    RMB_ST_LONG, @R0        ; no: one level too deep
                MOVE    1, @R1
                RBRA    _RMBDN_RET, 1
_RMBDN_FITS     MOVE    RMB_FOLDER, R5
                ADD     R4, R5
                MOVE    0x002F, @R5++
                MOVE    R2, R8
                MOVE    R5, R9
                MOVE    R3, R10
                SYSCALL(memcpy, 1)
                ADD     R3, R5
                MOVE    0, @R5

_RMBDN_RET      SYSCALL(leave, 1)
                RET

; One folder up. All registers stay unchanged
_RMB_UP         INCRB
                MOVE    RMB_FLD_ST, R0
                CMP     RMB_ST_EXACT, @R0
                RBRA    _RMBUP_EXACT, Z
                CMP     RMB_ST_LONG, @R0
                RBRA    _RMBUP_RET, !Z          ; unknown stays unknown
                MOVE    RMB_FLD_DEEP, R1
                SUB     1, @R1
                RBRA    _RMBUP_RET, !Z
                MOVE    RMB_ST_EXACT, @R0       ; back in RMB_FOLDER
                RBRA    _RMBUP_RET, 1

_RMBUP_EXACT    MOVE    RMB_FOLDER, R8          ; cut at the last "/"; the
                RSUB    _RMB_LASTSL, 1          ; root folder stays as it is
                MOVE    0, @R8
_RMBUP_RET      DECRB
                RET

; The folder part of the path of a file becomes the path of the folder
; Input: R8: path of a file; all registers stay unchanged
_RMB_SETFLD     SYSCALL(enter, 1)
                MOVE    R8, R0                  ; R0: path
                RSUB    _RMB_LASTSL, 1
                SUB     R0, R8
                MOVE    R8, R10                 ; R10: length of the folder
                MOVE    R0, R8
                MOVE    RMB_FOLDER, R9
                SYSCALL(memcpy, 1)
                ADD     R10, R9
                MOVE    0, @R9
                MOVE    RMB_FLD_ST, R0
                MOVE    RMB_ST_EXACT, @R0
                MOVE    RMB_FLD_DEEP, R0
                MOVE    0, @R0
                SYSCALL(leave, 1)
                RET

; Find the last "/" of a string
; Input:  R8: string
; Output: R8: the last "/", or the zero at the end of a string without "/"
_RMB_LASTSL     INCRB
                MOVE    R8, R0
_RMBLS_1        CMP     0, @R0
                RBRA    _RMBLS_RET, Z
                CMP     0x002F, @R0
                RBRA    _RMBLS_2, !Z
                MOVE    R0, R8
_RMBLS_2        ADD     1, R0
                RBRA    _RMBLS_1, 1
_RMBLS_RET      CMP     0x002F, @R8
                RBRA    _RMBLS_3, Z
                MOVE    R0, R8                  ; no "/" at all
_RMBLS_3        DECRB
                RET

; ----------------------------------------------------------------------------
; What changes a record
; ----------------------------------------------------------------------------

; RMB$NOTE: A mount or a load succeeded (HANDLE_MOUNTING): the new record is
; the path of the active folder plus "/" plus the name of the file. A path
; that is longer than 255 characters or whose folder is not known cannot be
; remembered: the record becomes empty. If the switch of the slot is on and
; the file cannot be remembered, RMB$TELL_DUE says so at the end of the mount:
; a window waits with HANDLE_IO, and now the drive still has the old image.
; Input:  R8: drive or CRT/ROM number
;         R9: mode: 0 = virtual drive, 1 = CRT/ROM
;         R10: name of the file
; Output: All registers stay unchanged
RMB$NOTE        SYSCALL(enter, 1)
                MOVE    R10, R6                 ; R6: name of the file
                MOVE    RMB_PEND, R0            ; no window due so far
                MOVE    0, @R0
                RSUB    _RMB_FIND, 1            ; R8: slot
                CMP     0xFFFF, R8              ; not a slot
                RBRA    _RMBN_RET, Z
                MOVE    R8, R7                  ; R7: slot
                MOVE    R8, R0
                ADD     1, R0                   ; R0: slot + 1 for RMB_NOTED

                ; the file that the restore gave to HANDLE_MOUNTING: its
                ; record is the path already
                MOVE    RMB_PRESEL, R1
                CMP     @R1, R6
                RBRA    _RMBN_USER, !Z
                OR      0x8000, R0
                MOVE    RMB_NOTED, R1
                MOVE    R0, @R1
                RBRA    _RMBN_TELL, 1

_RMBN_USER      MOVE    RMB_NOTED, R1
                MOVE    R0, @R1
                RSUB    _RMB_REC, 1
                MOVE    R8, R5                  ; R5: record
                MOVE    RMB_FLD_ST, R0
                CMP     RMB_ST_EXACT, @R0
                RBRA    _RMBN_NONE, !Z
                MOVE    RMB_FOLDER, R8
                SYSCALL(strlen, 1)
                MOVE    R9, R4                  ; R4: length of the folder
                MOVE    R6, R8
                SYSCALL(strlen, 1)
                ADD     R4, R9
                ADD     1, R9                   ; R9: length of the path
                CMP     RMB_PATH_SIZE, R9       ; does it fit?
                RBRA    _RMBN_NONE, !N

                ; set dirty only if the path really changes: compare the
                ; record with folder, "/" and name
                MOVE    R5, R0
                MOVE    RMB_FOLDER, R1
                MOVE    R4, R2
_RMBN_CMP1      CMP     0, R2
                RBRA    _RMBN_CMP2, Z
                CMP     @R0++, @R1++
                RBRA    _RMBN_NEW, !Z
                SUB     1, R2
                RBRA    _RMBN_CMP1, 1
_RMBN_CMP2      CMP     0x002F, @R0++
                RBRA    _RMBN_NEW, !Z
                MOVE    R0, R8
                MOVE    R6, R9
                SYSCALL(strcmp, 1)              ; R10=0: the same
                CMP     0, R10
                RBRA    _RMBN_TELL, Z

_RMBN_NEW       MOVE    RMB_FOLDER, R8
                MOVE    R5, R9
                SYSCALL(strcpy, 1)
                MOVE    R5, R0
                ADD     R4, R0
                MOVE    0x002F, @R0++
                MOVE    R6, R8
                MOVE    R0, R9
                SYSCALL(strcpy, 1)
                MOVE    RMB_DIRTY, R0
                ADD     R7, R0
                MOVE    1, @R0
                RBRA    _RMBN_TELL, 1

_RMBN_NONE      MOVE    R7, R8                  ; cannot be remembered
                RSUB    _RMB_DROP, 1

_RMBN_TELL      MOVE    R7, R8
                RSUB    _RMB_WHY, 1             ; R8: window or 0
                MOVE    RMB_PEND, R0
                MOVE    R8, @R0

_RMBN_RET       SYSCALL(leave, 1)
                RET

; RMB$TELL_DUE: Show the window that RMB$NOTE found due, if any.
; HANDLE_MOUNTING calls it at its end, when the drive has its new image
; (VD_STROBE_IM) or the CRT/ROM is loaded. The full-screen window of the load
; is hidden already.
; Output: All registers stay unchanged
RMB$TELL_DUE    SYSCALL(enter, 1)
                MOVE    RMB_PEND, R0
                MOVE    @R0, R8
                RBRA    _RMBTD_RET, Z
                MOVE    0, @R0                  ; only once
                RSUB    _RMB_TELL_FS, 1
_RMBTD_RET      SYSCALL(leave, 1)
                RET

; RMB$FORGET: The user unmounted or unloaded the file of a slot with Space
; Input:  R8: drive or CRT/ROM number
;         R9: mode: 0 = virtual drive, 1 = CRT/ROM
; Output: All registers stay unchanged
RMB$FORGET      SYSCALL(enter, 1)
                RSUB    _RMB_FIND, 1            ; R8: slot
                CMP     0xFFFF, R8
                RBRA    _RMBF_RET, Z
                RSUB    _RMB_DROP, 1
_RMBF_RET       SYSCALL(leave, 1)
                RET

; RMB$SWITCH: The user switched the switch of a slot (OSM_SEL_POST of the
; core). If the slot is empty, its record is dropped, on or off, so that the
; next start does not bring back a file that is not there. If it is filled,
; the record stays, and when switched on and the file cannot be remembered, a
; window says so, and then the menu is shown again.
; Input:  R8: slot
;         R9: 1 = switched on, 0 = switched off
; Output: All registers stay unchanged
RMB$SWITCH      SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                RSUB    _RMB_FILLED, 1
                RBRA    _RMBSW_FULL, C
                RSUB    _RMB_DROP, 1            ; empty: forget
                RBRA    _RMBSW_RET, 1
_RMBSW_FULL     CMP     0, R9
                RBRA    _RMBSW_RET, Z           ; off and filled: keep it
                RSUB    _RMB_WHY, 1             ; R8: window or 0
                CMP     0, R8
                RBRA    _RMBSW_RET, Z
                RSUB    _RMB_TELL_FS, 1
                MOVE    OPTM_DIRECT, R0         ; invisible session?
                CMP     0, @R0
                RBRA    _RMBSW_RET, !Z
                RSUB    OPTM_SHOW, 1
                RSUB    SCR$OSM_O_ON, 1
_RMBSW_RET      SYSCALL(leave, 1)
                RET

; Empty the record of a slot; dirty if it was not empty
; Input: R8: slot; all registers stay unchanged
_RMB_DROP       INCRB
                MOVE    R8, R1                  ; R1: slot
                RSUB    _RMB_REC, 1
                CMP     0, @R8
                RBRA    _RMBDR_RET, Z
                MOVE    0, @R8
                MOVE    RMB_DIRTY, R0
                ADD     R1, R0
                MOVE    1, @R0
_RMBDR_RET      MOVE    R1, R8
                DECRB
                RET

; Which window does a filled slot need? None if its switch is off. If its
; record is empty, the path cannot be remembered (RMB_W_LONG). If the
; settings are not saved any more, because the SD card was changed
; (ROSM_INTEGRITY), RMB_W_NOSAVE, but only once per start of the core.
; Input:  R8: slot
; Output: R8: window (RMB_W_*) or 0
_RMB_WHY        SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                XOR     R6, R6                  ; R6: window
                RSUB    _RMB_SWITCH, 1
                RBRA    _RMBY_RET, !C
                RSUB    _RMB_REC, 1
                MOVE    RMB_W_LONG, R6
                CMP     0, @R8
                RBRA    _RMBY_RET, Z
                XOR     R6, R6
                MOVE    RMB_CFG_START, R0       ; was there a config file?
                CMP     0, @R0
                RBRA    _RMBY_RET, Z
                MOVE    CONFIG_FILE, R0         ; still saving?
                CMP     0, @R0
                RBRA    _RMBY_RET, !Z
                MOVE    RMB_TOLD_SD, R0
                CMP     0, @R0
                RBRA    _RMBY_RET, !Z
                MOVE    1, @R0
                MOVE    RMB_W_NOSAVE, R6
_RMBY_RET       MOVE    R6, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                RET

; Show a window of _RMB_WHY in a full-screen window of its own and wait for
; Space; the OSM is off afterwards
; Input: R8: window (RMB_W_*); all registers stay unchanged
_RMB_TELL_FS    RSUB    SCR$OSM_OFF, 1
                RSUB    FRAME_FULLSCR, 1
                RSUB    SCR$OSM_M_ON, 1
                RSUB    _RMB_TELL, 1
                RBRA    SCR$OSM_OFF, 1

; Show a window of _RMB_WHY in the full-screen window and wait for Space
; Input: R8: window (RMB_W_*); all registers stay unchanged
_RMB_TELL       SYSCALL(enter, 1)
                RSUB    _WARN_KEYS_INIT, 1      ; also sets HM_KEYREAD
                RSUB    _WARN_KEYS_DONE, 1      ; a held key is no new key
                MOVE    R8, R0
                RSUB    SCR$CLRINNER, 1
                CMP     RMB_W_LONG, R0
                RBRA    _RMBTL_1, !Z
                MOVE    RMB_T_LONG, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    _RMBTL_2, 1
_RMBTL_1        MOVE    RMB_T_NOSAVE, R8
                RSUB    SCR$PRINTSTR, 1
_RMBTL_2        MOVE    STR_SPACE, R8           ; and the shared SPACE prompt
                RSUB    SCR$PRINTSTR, 1
_RMBTL_KEY      RSUB    HANDLE_IO, 1
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     M2M$KEY_SPACE, R8
                RBRA    _RMBTL_KEY, !Z
                RSUB    _WARN_KEYS_DONE, 1
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; The restore at the start of the core
; ----------------------------------------------------------------------------

; RMB$RESTORE: Mount and load the remembered files (START_SHELL, right before
; the main loop: the core runs, keyboard and joysticks are connected). If
; nothing is to be restored, nothing happens at all. Run/Stop held down skips
; the restore: a file that stops the Shell with a fatal error while it is
; loaded would otherwise stop the core at every start. The selection of the
; device window is kept: the main loop starts with the one of START_SHELL.
; Output: All registers stay unchanged
RMB$RESTORE     SYSCALL(enter, 1)
                SUB     2, SP                   ; the device selection
                MOVE    SP, R8
                RSUB    SAVE_DEVSEL, 1
                MOVE    CONFIG_FILE, R0         ; no config file: nothing
                CMP     0, @R0                  ; is remembered
                RBRA    _RMBRS_RET, Z
                MOVE    RMB_CFG_START, R0       ; CONFIG_FILE is still set:
                MOVE    1, @R0                  ; same SD card as at start

                XOR     R1, R1                  ; R1: slot
_RMBRS_ANY      MOVE    R1, R8
                RSUB    _RMB_WANTED, 1
                RBRA    _RMBRS_GO, C
                ADD     1, R1
                CMP     RMB_FILES, R1
                RBRA    _RMBRS_ANY, !Z
                RBRA    _RMBRS_RET, 1

_RMBRS_GO       MOVE    M2M$KEYBOARD, R0        ; Run/Stop held? (low active)
                MOVE    @R0, R0
                AND     M2M$KEY_RUNSTOP, R0
                RBRA    _RMBRS_SESS, !Z
                MOVE    LOG_RMB_SKIP, R8
                SYSCALL(puts, 1)
                RBRA    _RMBRS_RET, 1

_RMBRS_SESS     MOVE    _RMB_SESSION, R8
                XOR     R9, R9
                RSUB    SC$SESSION, 1

_RMBRS_RET      MOVE    SP, R8
                RSUB    RESTORE_DEVSEL, 1
                ADD     2, SP
                SYSCALL(leave, 1)
                RET

; RMB$IS_AUTO: Does the restore mount or load a file right now? Then a warning
; window makes no sense (WARN$CONFIRM): the user has seen it when he loaded the
; file the first time.
; Output: Carry=1: yes; all registers stay unchanged
RMB$IS_AUTO     INCRB
                MOVE    RMB_AUTO, R0
                MOVE    @R0, R0
                DECRB
                RBRA    _RMB_CLR_C, Z           ; the flags are not banked
                OR      0x0004, SR              ; set Carry
                RET

; Runs in the invisible menu session of the restore: every slot that is to be
; restored, in the steps of the core (RMB_SLOT), inside a step in the order of
; the slots
_RMB_SESSION    SYSCALL(enter, 1)
                MOVE    1, R7                   ; R7: step
_RMBSS_STEP     XOR     R6, R6                  ; R6: slot
_RMBSS_SLOT     MOVE    R6, R8
                RSUB    _RMB_WANTED, 1
                RBRA    _RMBSS_NEXT, !C
                MOVE    R6, R8
                RSUB    RMB_SLOT, 1             ; R12: step of the slot
                CMP     R7, R12
                RBRA    _RMBSS_NEXT, !Z
                MOVE    R6, R8
                RSUB    _RMB_TRY, 1
_RMBSS_NEXT     ADD     1, R6
                CMP     RMB_FILES, R6
                RBRA    _RMBSS_SLOT, !Z
                ADD     1, R7
                CMP     4, R7
                RBRA    _RMBSS_STEP, !Z
                SYSCALL(leave, 1)
                XOR     R8, R8                  ; result of the session
                RET

; Is a slot to be restored? Its switch is on, it has a record and its device
; is there.
; Input:  R8: slot
; Output: Carry=1: yes; all registers stay unchanged
_RMB_WANTED     SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                XOR     R6, R6                  ; R6: result
                RSUB    _RMB_SWITCH, 1
                RBRA    _RMBWT_RET, !C
                RSUB    _RMB_REC, 1
                CMP     0, @R8
                RBRA    _RMBWT_RET, Z
                MOVE    R7, R8
                RSUB    RMB_SLOT, 1             ; R11: the device is there
                MOVE    R11, R6
_RMBWT_RET      MOVE    R6, @--SP
                SYSCALL(leave, 1)
                RBRA    _RMB_RET_C, 1

; Restore one slot; if it does not work, ask the user what to do. An empty
; record has nothing left to restore, so _RMB_AUTO never gets one.
; Input: R8: slot; all registers stay unchanged
_RMB_TRY        SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                RSUB    _RMB_GROUP, 1
                MOVE    R8, R6                  ; R6: group of the menu line

_RMBT_AGAIN     MOVE    R7, R8
                RSUB    _RMB_AUTO, 1            ; R8: reason, R9: error code
                CMP     RMB_R_OK, R8
                RBRA    _RMBT_RET, Z
                MOVE    R8, R4                  ; R4: reason
                MOVE    R9, R5                  ; R5: error code

_RMBT_ASK       MOVE    R7, R8                  ; record empty: nothing to
                RSUB    _RMB_REC, 1             ; restore any more
                CMP     0, @R8
                RBRA    _RMBT_RET, Z
                MOVE    R7, R8
                MOVE    R4, R9
                MOVE    R5, R10
                RSUB    _RMB_ASK, 1             ; R8: answer
                CMP     RMB_A_AGAIN, R8
                RBRA    _RMBT_AGAIN, Z
                CMP     RMB_A_FORGET, R8
                RBRA    _RMBT_FORGET, Z
                CMP     RMB_A_OTHER, R8
                RBRA    _RMBT_RET, !Z           ; not now: record stays

                ; another file: a manual load in the file browser of the
                ; menu line, with the warning windows; if the slot is still
                ; empty afterwards, the window comes back. If the core
                ; accepted a file of the user, it names that file:
                ; RMB_R_EMPTY.
                MOVE    RMB_NOTED, R0
                MOVE    0, @R0
                MOVE    R6, R8
                RSUB    SC$PRESS_IN, 1
                MOVE    R7, R8
                RSUB    _RMB_DONE, 1
                RBRA    _RMBT_RET, C
                MOVE    RMB_NOTED, R0           ; RMB$NOTE for this slot?
                MOVE    @R0, R0
                AND     0x00FF, R0
                MOVE    R7, R1
                ADD     1, R1
                CMP     R0, R1
                RBRA    _RMBT_ASK, !Z           ; no: the browser was left
                MOVE    RMB_R_EMPTY, R4
                XOR     R5, R5
                RBRA    _RMBT_ASK, 1

_RMBT_FORGET    MOVE    R7, R8
                RSUB    _RMB_DROP, 1
_RMBT_RET       SYSCALL(leave, 1)
                RET

; Restore one slot automatically: SD card, folder, check of the file as in
; VD_NEXT_DISK, then the mount or load with HM_PRESELECT. HANDLE_MOUNTING has
; to find the card mounted and SD_CHANGED clear: with a preselected file its
; own mount would lose the folder. Before a CRT/ROM it calls HANDLE_IO and maybe
; WARN$WAIT itself, but only after HM_PRESELECT is used up: a new card found
; there opens the file browser. And LOAD_IMAGE stops with a fatal error if it
; cannot open the file, so everything that we can catch is caught here.
; Input:  R8: slot, its record is not empty
; Output: R8: reason (RMB_R_*), RMB_R_OK if the slot is filled
;         R9: error code of the FAT32 library for RMB_R_SD
_RMB_AUTO       SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                XOR     R5, R5                  ; R5: error code

                ; the SD card, as _HM_SDCHANGED and _HM_SDUNMOUNTED do it
                MOVE    HANDLE_DEV, R0
                CMP     0, @R0
                RBRA    _RMBA_MNT, Z
                MOVE    SD_CHANGED, R0
                CMP     0, @R0
                RBRA    _RMBA_FLD, Z
_RMBA_MNT       MOVE    HANDLE_DEV, R8
                MOVE    0, @R8
                RSUB    FB_RE_INIT, 1
                MOVE    SD_CHANGED, R0
                MOVE    0, @R0
                MOVE    1, R9                   ; partition #1 hardcoded
                SYSCALL(f32_mnt_sd, 1)          ; R9: error code
                MOVE    VD_SDGEN, R0            ; folders remembered for
                ADD     1, @R0                  ; VD_NEXT_DISK are void
                RSUB    RMB$ROOT, 1
                MOVE    R9, R5
                CMP     0, R9
                RBRA    _RMBA_FLD, Z
                RBRA    _RMBA_SD, 1

                ; the folder: f32_cd with the folder part of the record. The
                ; file browser starts anew, its list would belong to another
                ; folder.
_RMBA_FLD       RSUB    FB_RE_INIT, 1
                MOVE    R7, R8
                RSUB    _RMB_REC, 1
                MOVE    R8, R4                  ; R4: record
                RSUB    _RMB_LASTSL, 1
                MOVE    R8, R3                  ; R3: its last "/"
                MOVE    FN_ROOT_DIR, R9
                CMP     R3, R4                  ; a file in the root folder?
                RBRA    _RMBA_CD, Z
                MOVE    0, @R3                  ; no: cut off the name
                MOVE    R4, R9
_RMBA_CD        MOVE    HANDLE_DEV, R8
                XOR     R10, R10                ; separator "/"
                SYSCALL(f32_cd, 1)              ; R9: error code
                MOVE    0x002F, @R3             ; the name again
                MOVE    R9, R5
                CMP     0, R9
                RBRA    _RMBA_CDOK, Z
                CMP     FAT32$ERR_DIRNOTFOUND, R9
                RBRA    _RMBA_NF, Z
                RBRA    _RMBA_SD, 1
_RMBA_CDOK      MOVE    R4, R8
                RSUB    _RMB_SETFLD, 1

                ; the file: open it and ask PREP_LOAD_IMAGE
                MOVE    R3, R2
                ADD     1, R2                   ; R2: name of the file
                MOVE    HANDLE_DEV, R8
                MOVE    _DIRBR_FH, R9           ; scratch file handle
                MOVE    R2, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)           ; R10: error code
                MOVE    R10, R5
                CMP     0, R10
                RBRA    _RMBA_OPEN, Z
                CMP     FAT32$ERR_FILENOTFOUND, R10
                RBRA    _RMBA_NF, Z
                RBRA    _RMBA_SD, 1
_RMBA_OPEN      XOR     R5, R5
                MOVE    R7, R8
                RSUB    RMB_SLOT, 1             ; R8: mode
                MOVE    CTX_MOUNT_DISKIMG, R1   ; R1: context
                CMP     0, R8
                RBRA    _RMBA_CTX, Z
                MOVE    CTX_LOAD_ROM, R1
_RMBA_CTX       MOVE    R7, R8
                RSUB    _RMB_GROUP, 1
                MOVE    R8, R0                  ; R0: group of the menu line
                MOVE    _DIRBR_FH, R8
                MOVE    R1, R9
                MOVE    R0, R10
                RSUB    PREP_LOAD_IMAGE, 1
                MOVE    R8, R6                  ; R6: 0=accepted

                ; PREP_LOAD_IMAGE reads the file, but it cannot say that the SD
                ; card did not answer. So ask the controller: 0, the error of
                ; the last command, or a timeout if it never ended.
                RSUB    SD$WAIT_BUSY, 1
                MOVE    R8, R5
                RBRA    _RMBA_SD, !Z
                CMP     0, R6
                RBRA    _RMBA_REJ, !Z

                ; mount or load it as the user would, but with this file
                ; instead of the file browser and without a warning window
                ; (RMB$IS_AUTO); the wait for the drives before a CRT/ROM stays
                MOVE    HM_PRESELECT, R1
                MOVE    R2, @R1
                MOVE    RMB_PRESEL, R1
                MOVE    R2, @R1
                MOVE    RMB_AUTO, R1
                MOVE    1, @R1
                MOVE    RMB_NOTED, R1
                MOVE    0, @R1
                MOVE    R0, R8
                RSUB    SC$PRESS_IN, 1
                XOR     R1, R1
                MOVE    RMB_AUTO, R0
                MOVE    R1, @R0
                MOVE    RMB_PRESEL, R0
                MOVE    R1, @R0
                MOVE    HM_PRESELECT, R0        ; not used, e.g. the write
                MOVE    R1, @R0                 ; cache of the drive is dirty
                MOVE    R7, R8
                RSUB    _RMB_DONE, 1
                RBRA    _RMBA_EMPTY, !C

                ; "Next disk" needs the file browser stack that belongs to
                ; the folder (word 3 of VD_NXT_INFO): one level per "/" of
                ; the path, the root folder is one level
                MOVE    RMB_NOTED, R0           ; the file of the record?
                MOVE    @R0, R0
                AND     0x8000, R0
                RBRA    _RMBA_OK, Z
                MOVE    R7, R8
                RSUB    RMB_SLOT, 1             ; R8: mode, R9: drive
                CMP     0, R8
                RBRA    _RMBA_OK, !Z
                MOVE    FB_STACK_INIT, R0
                MOVE    @R0, R0
                ADD     2, R0                   ; R0: bottom of the stack
                MOVE    R4, R1                  ; R1: record
_RMBA_LVL       MOVE    @R1++, R2
                RBRA    _RMBA_LVL2, Z
                CMP     0x002F, R2
                RBRA    _RMBA_LVL, !Z
                SUB     1, R0
                RBRA    _RMBA_LVL, 1
_RMBA_LVL2      MOVE    R9, R1
                ADD     R1, R1
                ADD     R1, R1
                ADD     VD_NXT_INFO, R1
                ADD     3, R1
                MOVE    R0, @R1

_RMBA_OK        MOVE    RMB_R_OK, R8
                RBRA    _RMBA_RET, 1
_RMBA_NF        MOVE    RMB_R_NOTFOUND, R8
                RBRA    _RMBA_RET, 1
_RMBA_REJ       MOVE    RMB_R_REJECT, R8
                RBRA    _RMBA_RET, 1

                ; After an error the SD card controller ignores all commands
                ; until it gets a reset, and only a mount sends one. Without
                ; it, no answer in the window works, and the settings cannot be
                ; saved any more. The error can also come from a drive that is
                ; being saved: f32_cd and f32_fopen first write what it has in
                ; the sector buffer. The mount drops this data, and FLUSH_CACHE
                ; notices it and saves the image again. It has to notice it
                ; after a failed mount, too: a slow card is still busy then, or
                ; it delivers the partition table into the buffer later. So the
                ; buffer gets free here, and not only by a mount that works.
_RMBA_SD        MOVE    HANDLE_DEV, R8
                ADD     FAT32$DEV_BUFFERED_FDH, R8
                MOVE    0, @R8
                MOVE    HANDLE_DEV, R8
                MOVE    0, @R8
                MOVE    1, R9                   ; partition #1 hardcoded
                SYSCALL(f32_mnt_sd, 1)          ; R9: error code
                RSUB    RMB$ROOT, 1
                CMP     0, R9
                RBRA    _RMBA_SD_1, Z
                MOVE    0, @R8                  ; the next try mounts again
_RMBA_SD_1      MOVE    RMB_R_SD, R8
                RBRA    _RMBA_RET, 1

_RMBA_EMPTY     MOVE    RMB_R_EMPTY, R8
_RMBA_RET       MOVE    R8, @--SP
                MOVE    R5, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

; Did the last mount or load fill this slot? RMB$NOTE was called for it, and
; the slot is filled now: vdrives.vhd ignores the strobe of a mount while the
; core is in reset (the reset button was pressed meanwhile), and then the drive
; is empty after the note. A note of an earlier attempt of the same slot that
; is left in RMB_NOTED does no harm: that slot is still empty.
; Input:  R8: slot
; Output: Carry=1: yes; all registers stay unchanged
_RMB_DONE       SYSCALL(enter, 1)
                XOR     R6, R6                  ; R6: result
                MOVE    R8, R0
                ADD     1, R0
                MOVE    RMB_NOTED, R1
                MOVE    @R1, R1
                AND     0x00FF, R1
                CMP     R0, R1
                RBRA    _RMBDO_RET, !Z
                RSUB    _RMB_FILLED, 1
                RBRA    _RMBDO_RET, !C
                MOVE    1, R6
_RMBDO_RET      MOVE    R6, @--SP
                SYSCALL(leave, 1)
                RBRA    _RMB_RET_C, 1

; The window when a remembered file cannot be restored: which slot, why, the
; full path, and four answers to choose with Cursor up, down and Return.
; Run/Stop means "Not now". Keys that were pressed before the window opened
; do not count.
; Input:  R8: slot
;         R9: reason (RMB_R_*)
;         R10: error code for RMB_R_SD
; Output: R8: answer (RMB_A_*)
_RMB_ASK        SYSCALL(enter, 1)
                MOVE    R8, R7                  ; R7: slot
                MOVE    R9, R6                  ; R6: reason
                MOVE    R10, R5                 ; R5: error code
                RSUB    _WARN_KEYS_INIT, 1      ; also sets HM_KEYREAD
                RSUB    WARN$OPEN, 1            ; frame and title line

                MOVE    R7, R8                  ; the title
                XOR     R9, R9
                RSUB    RMB_SLOT_TEXT, 1
                MOVE    RMB_T_INTRO1, R8        ; what the core does
                RSUB    SCR$PRINTSTR, 1
                MOVE    R7, R8
                MOVE    1, R9
                RSUB    RMB_SLOT_TEXT, 1
                MOVE    RMB_T_INTRO2, R8
                RSUB    SCR$PRINTSTR, 1

                CMP     RMB_R_NOTFOUND, R6      ; the reason
                RBRA    _RMBK_W1, !Z
                MOVE    RMB_T_NOTFOUND, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    _RMBK_PATH, 1
_RMBK_W1        CMP     RMB_R_REJECT, R6
                RBRA    _RMBK_W2, !Z
                MOVE    R7, R8
                MOVE    2, R9
                RSUB    RMB_SLOT_TEXT, 1
                RBRA    _RMBK_PATH, 1
_RMBK_W2        CMP     RMB_R_SD, R6
                RBRA    _RMBK_W3, !Z
                MOVE    RMB_T_SD1, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    R5, R8
                MOVE    SCRATCH_HEX, R9
                RSUB    WORD2HEXSTR, 1
                MOVE    R9, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    RMB_T_SD2, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    _RMBK_PATH, 1
_RMBK_W3        MOVE    RMB_T_EMPTY, R8
                RSUB    SCR$PRINTSTR, 1

_RMBK_PATH      MOVE    R7, R8                  ; the path
                RSUB    _RMB_REC, 1
                RSUB    _RMB_SHOWPATH, 1

                MOVE    RMB_T_LIST, R8          ; the answers and the keys
                MOVE    1, R9
                MOVE    RMB_Y_LIST, R10
                RSUB    SCR$PRINTSTRXY, 1

                XOR     R0, R0                  ; R0: highlighted answer
                MOVE    M2M$SA_COL_STD_INV, R9
                RSUB    _RMB_MARK, 1
                RSUB    SCR$OSM_M_ON, 1

                ; A key that is held since before the window opened is no new
                ; key. Cursor up and down even repeat while they are held, so
                ; wait until both are up, then scan once and drop what the
                ; keyboard has seen meanwhile.
                MOVE    M2M$KEY_UP, R2          ; R2: both cursor keys
                OR      M2M$KEY_DOWN, R2
_RMBK_HELD      RSUB    HANDLE_IO, 1
                MOVE    M2M$KEYBOARD, R1        ; low active
                MOVE    @R1, R1
                NOT     R1, R1
                AND     R2, R1
                RBRA    _RMBK_HELD, !Z
                RSUB    _WARN_KEYS_DONE, 1

_RMBK_KEY       RSUB    HANDLE_IO, 1
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     M2M$KEY_RETURN, R8
                RBRA    _RMBK_DONE, Z
                CMP     M2M$KEY_RUNSTOP, R8
                RBRA    _RMBK_STOP, Z
                MOVE    R0, R1                  ; R1: answer below the cursor
                CMP     M2M$KEY_UP, R8
                RBRA    _RMBK_DOWN, !Z
                CMP     0, R0
                RBRA    _RMBK_KEY, Z
                SUB     1, R1
                RBRA    _RMBK_MOVE, 1
_RMBK_DOWN      CMP     M2M$KEY_DOWN, R8
                RBRA    _RMBK_KEY, !Z
                CMP     RMB_A_FORGET, R0
                RBRA    _RMBK_KEY, Z
                ADD     1, R1
_RMBK_MOVE      MOVE    M2M$SA_COL_STD, R9
                RSUB    _RMB_MARK, 1
                MOVE    R1, R0
                MOVE    M2M$SA_COL_STD_INV, R9
                RSUB    _RMB_MARK, 1
                RBRA    _RMBK_KEY, 1

_RMBK_STOP      MOVE    RMB_A_NOTNOW, R0
_RMBK_DONE      RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                MOVE    R0, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                RET

; Color the line of answer R0 with R9 (works in the bank of _RMB_ASK)
_RMB_MARK       MOVE    R0, R8
                ADD     RMB_Y_LIST, R8
                SUB     1, R8                   ; SELECT_LINE counts from the
                RBRA    SELECT_LINE, 1          ; first line inside the frame

; Print a path as it is, wrapped at the width of the window: SCR$PRINTSTR
; would interpret some of the characters, and a path can have any of them.
; Input: R8: path; all registers stay unchanged
_RMB_SHOWPATH   SYSCALL(enter, 1)
                MOVE    R8, R0                  ; R0: next character
                MOVE    RMB_Y_PATH, R1          ; R1: line
                MOVE    RMB_PATH_LINES, R2      ; R2: lines left
_RMBSP_LINE     CMP     0, @R0
                RBRA    _RMBSP_RET, Z
                MOVE    R1, R8
                MOVE    SCR$SYS_DX, R9
                MOVE    @R9, R9
                SYSCALL(mulu, 1)                ; R10: line times width
                ADD     M2M$RAMROM_DATA, R10
                ADD     2, R10                  ; one space after the frame
                MOVE    R9, R3
                SUB     4, R3                   ; R3: characters per line
                MOVE    M2M$RAMROM_DEV, R4
                MOVE    M2M$VRAM_DATA, @R4
                MOVE    M2M$RAMROM_4KWIN, R4
                MOVE    0, @R4
_RMBSP_CHAR     MOVE    @R0, R8
                RBRA    _RMBSP_RET, Z
                MOVE    R8, @R10++
                ADD     1, R0
                SUB     1, R3
                RBRA    _RMBSP_CHAR, !Z
                ADD     1, R1
                SUB     1, R2
                RBRA    _RMBSP_LINE, !Z
_RMBSP_RET      SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Helpers
; ----------------------------------------------------------------------------

; The record of a slot. Input: R8: slot; Output: R8: record
_RMB_REC        INCRB
                MOVE    RMB_RECORDS, R0
_RMBRC_1        CMP     0, R8
                RBRA    _RMBRC_2, Z
                ADD     RMB_PATH_SIZE, R0
                SUB     1, R8
                RBRA    _RMBRC_1, 1
_RMBRC_2        MOVE    R0, R8
                DECRB
                RET

; The slot of a drive or CRT/ROM
; Input:  R8: drive or CRT/ROM number, R9: mode (0 = drive, 1 = CRT/ROM)
; Output: R8: slot, 0xFFFF if none; R9..R12 stay unchanged
_RMB_FIND       SYSCALL(enter, 1)
                MOVE    R8, R0                  ; R0: number
                MOVE    R9, R1                  ; R1: mode
                XOR     R2, R2                  ; R2: slot
_RMBFD_1        MOVE    R2, R8
                RSUB    RMB_SLOT, 1             ; R8: mode, R9: number
                CMP     R1, R8
                RBRA    _RMBFD_2, !Z
                CMP     R0, R9
                RBRA    _RMBFD_RET, Z
_RMBFD_2        ADD     1, R2
                CMP     RMB_FILES, R2
                RBRA    _RMBFD_1, !Z
                MOVE    0xFFFF, R2
_RMBFD_RET      MOVE    R2, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                RET

; Is the switch of a slot on?
; Input: R8: slot; Output: Carry=1: yes; all registers stay unchanged
_RMB_SWITCH     SYSCALL(enter, 1)
                RSUB    RMB_SLOT, 1             ; R10: menu line of the switch
                MOVE    R10, R8
                RSUB    M2M$GET_SETTING, 1      ; R9: 1 = on
                MOVE    R9, @--SP
                SYSCALL(leave, 1)
                RBRA    _RMB_RET_C, 1

; Is a slot filled? A drive: a disk image is mounted. A CRT/ROM: it is loaded
; and its parser, if it has one, accepted it (after a parser error,
; CRTROM_MAN_LDF and the CSR status say "loaded" all the same).
; Input: R8: slot; Output: Carry=1: yes; all registers stay unchanged
_RMB_FILLED     SYSCALL(enter, 1)
                XOR     R7, R7                  ; R7: result
                RSUB    RMB_SLOT, 1             ; R8: mode, R9: number
                CMP     0, R8
                RBRA    _RMBFL_CRT, !Z
                MOVE    R9, R8
                RSUB    VD_MOUNTED, 1
                RBRA    _RMBFL_RET, !C
                MOVE    1, R7
                RBRA    _RMBFL_RET, 1
_RMBFL_CRT      MOVE    CRTROM_MAN_LDF, R0
                ADD     R9, R0
                CMP     1, @R0
                RBRA    _RMBFL_RET, !Z
                MOVE    1, R7
                MOVE    R9, R8
                RSUB    CRTROM_HAS_CSR, 1       ; no parser?
                RBRA    _RMBFL_RET, !C          ; then it is filled
                XOR     R7, R7
                MOVE    CRTROM_MAN_DEV, R8
                ADD     R9, R8
                MOVE    @R8, R8                 ; R8: device
                MOVE    CRTROM_CSR_PARSEST, R9
                RSUB    CRTROM_CSR_R, 1         ; R10: parse status
                CMP     CRTROM_CSR_PT_OK, R10
                RBRA    _RMBFL_RET, !Z
                MOVE    1, R7
_RMBFL_RET      MOVE    R7, @--SP
                SYSCALL(leave, 1)
                RBRA    _RMB_RET_C, 1

; The menu group of the mount or load line of a slot (without flags)
; Input: R8: slot; Output: R8: group; R9..R12 stay unchanged
_RMB_GROUP      SYSCALL(enter, 1)
                RSUB    RMB_SLOT, 1             ; R8: mode, R9: number
                MOVE    R8, R0
                MOVE    R9, R8
                CMP     0, R0
                RBRA    _RMBG_CRT, !Z
                RSUB    VD_MENGRP, 1            ; R8: group with flags
                RBRA    _RMBG_RET, 1
_RMBG_CRT       RSUB    CRTROM_M_GI, 1          ; R8: group with flags
_RMBG_RET       AND     0x00FF, R8
                MOVE    R8, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                RET

; End of a routine that pushed a result (0 or 1) and left its frame: return
; with Carry = the result
_RMB_RET_C      CMP     0, @SP++
                RBRA    _RMB_RET_C1, !Z
_RMB_CLR_C      AND     0xFFFB, SR              ; clear Carry
                RET
_RMB_RET_C1     OR      0x0004, SR              ; set Carry
                RET

; ----------------------------------------------------------------------------
; Strings
; ----------------------------------------------------------------------------

; make_rom.sh stores these strings in the string ROM (see strrom.asm): their
; labels are handles, so pass them only to SCR$PRINTSTR, SCR$PRINTSTRXY or
; SYSCALL(puts, 1). A line has at most 42 characters.
;STRROM_BEGIN
RMB_T_INTRO1    .ASCII_W "\n\n The core remembers this "
RMB_T_INTRO2    .ASCII_P " it when it starts, but this time\n"
                .ASCII_W " it did not work:\n\n"
RMB_T_NOTFOUND  .ASCII_W " The file was not found."
RMB_T_EMPTY     .ASCII_W " The file was found but could not be used."
RMB_T_SD1       .ASCII_W " The SD card cannot be read (error "
RMB_T_SD2       .ASCII_W ")."
RMB_T_LIST      .ASCII_P " Try again\n"
                .ASCII_P " Select another file\n"
                .ASCII_P " Not now (ask again at the next start)\n"
                .ASCII_P " Forget this file\n\n"
                .ASCII_P " Cursor up/down and Return: choose\n"
                .ASCII_W " Run/Stop: Not now"
RMB_T_LONG      .ASCII_P "\n This file cannot be remembered: the core\n"
                .ASCII_P " does not know its full path, or the path\n"
                .ASCII_W " is longer than 255 characters.\n\n "
RMB_T_NOSAVE    .ASCII_P "\n This file cannot be remembered: the SD\n"
                .ASCII_P " card was changed after the core started.\n"
                .ASCII_P " To protect your files, the core does not\n"
                .ASCII_W " save its settings until the next start.\n\n "
LOG_RMB_SKIP    .ASCII_W "Remembered files: Run/Stop held, no restore\n"
;STRROM_END

#else

; Nothing is remembered. If config.vhd has records (firmware in RAM), then they
; are neither read nor written.
RMB$INIT        RET
RMB$READ        RET
RMB$WRITE       RET
RMB$DIRTY       AND     0xFFFB, SR              ; clear Carry: not dirty
                RET
RMB$SAVED       RET
RMB$ROOT        RET
RMB$CD_PATH     RET
RMB$NXT_DIR     RET
RMB$NOTE        RET
RMB$TELL_DUE    RET
RMB$FORGET      RET
RMB$SWITCH      RET
RMB$RESTORE     RET
RMB$IS_AUTO     AND     0xFFFB, SR              ; clear Carry: no restore
                RET

#endif
