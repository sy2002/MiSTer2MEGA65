; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Warning windows
;
; A warning window explains the side effects of a setting before it is
; applied. To go on, the user presses Cursor left, right, up and down one
; after the other, so that nobody does it by accident. Space, Run/Stop and
; Enter go back and nothing changes. F13 and then Enter ticks the box
; "Do not show this warning again".
;
; This file is the machinery. The core decides in OSM_SEL_PRE (m2m-rom.asm)
; which selection needs a warning. CORE/m2m-rom/warning_windows.asm shows how:
; it calls WARN$CONFIRM with the text. WARN$CONFIRM consists of these steps,
; and a core that needs more, for example a text with several parts, can take
; them one by one:
;
;   1. WARN$OPEN        Switches the OSM off and draws an empty window
;   2. SCR$PRINTSTR     Prints the text: first "\n", then the title (line 2,
;                       colored by WARN$OPEN), then the lines 4 to 17
;   3. WARN$ASK         Prints the instructions, shows the window and waits
;
; WARN$WAIT is a window of its own: a virtual drive loses its unsaved data when
; the machine is reset, so it waits until everything is on the SD card.
; HANDLE_MOUNTING (shell.asm) uses it, too, before it loads a cartridge or ROM
; or another disk image.
; All windows call HANDLE_IO while they wait, so the drives keep working.
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

; The window fills the screen and needs at least WARN_DX x WARN_DY characters
; including the frame: that is VGA_DX/16 x VGA_DY/16 in globals.vhd. If your
; screen is smaller, then change the positions here and the texts at the end of
; this file. WARN$OPEN stops the core if the screen is too small.
WARN_DX         .EQU 45
WARN_DY         .EQU 33

; Lines of the window, counted like the cursor (SCR$GOTOXY). The text keeps
; one empty character away from the frame and from the separator: the columns 1
; and 43 and the lines 1, 18, 20 and 31 stay empty.
WARN_Y_TITLE    .EQU 2                          ; title
WARN_Y_LINE     .EQU 19                         ; separator line
WARN_Y_ASK      .EQU 21                         ; first line of WRN_ASK
WARN_Y_KEYS     .EQU 24                         ; names of the four keys
WARN_Y_BOX      .EQU 29                         ; "Do not show again"
WARN_Y_HINT     .EQU 30                         ; how to tick the box
WARN_X_BOX      .EQU 3                          ; inside of the brackets

WARN_T_DONE     .EQU 229                        ; IO$CYC_MID: 0.3 seconds

; The four keys in the order in which they need to be pressed: key code, start
; column and length of the part that is highlighted in the line WARN_Y_KEYS of
; WRN_ASK: the name of the key with a space on both sides
WARN_KEYS       .DW     M2M$KEY_LEFT,   5, 6
                .DW     M2M$KEY_RIGHT, 14, 7
                .DW     M2M$KEY_UP,    24, 4
                .DW     M2M$KEY_DOWN,  31, 6
WARN_KEYS_NUM   .EQU 4
WARN_CRSR_MASK  .EQU 0x000F                     ; bits of the cursor keys in
                                                ; M2M$KEYBOARD

WARN_BOX_OFF    .DW     0x0020, 0               ; content of the box: space
WARN_BOX_ON     .DW     251, 0                  ; check mark of the font

; ----------------------------------------------------------------------------
; WARN$CONFIRM: Ask the user before a selection in the menu takes effect
;
; Call it from OSM_SEL_PRE. There is no warning if the user has ticked the box
; "Do not show this warning again" before, or if the Shell loads a remembered
; file at the start (remember.asm). The settings do not change before the user
; has confirmed.
;
; If the selection makes the core reset the machine, set R10 to 1: then the user
; also has to wait until all virtual drives have saved their data, with or
; without a warning. The question to the drives is the last thing that happens
; here, and the reset has to follow at once: see the rule at VD_ANY_DIRTY
; (vdrives.asm).
;
; Input:  R8:  text of the window, a string of the string ROM (see WARN$OPEN)
;         R9:  number of the flag that remembers the box: OPTM_FLAG_... of
;              config.vhd
;         R10: 1=the selection resets the machine, else 0
; Output: Carry=0: Go on; if there was a window, then the menu is visible again,
;                  except in the invisible session of a keyboard shortcut
;         Carry=1: The user left a window: OSM_SEL_PRE has to return
;                  OSM_SEL_CANCEL
;         R8..R12: unchanged
; ----------------------------------------------------------------------------

WARN$CONFIRM    SYSCALL(enter, 1)

                MOVE    R8, R0                  ; R0: text
                MOVE    OPTM_ICOUNT, R1         ; the flags follow the menu
                MOVE    @R1, R1
                ADD     R9, R1                  ; R1: flag of the box
                MOVE    R10, R2                 ; R2: 1=reset of the machine
                XOR     R3, R3                  ; R3: 1=there was a window
                XOR     R4, R4                  ; R4: 1=do not show again

                RSUB    RMB$IS_AUTO, 1          ; a remembered file?
                RBRA    _WARNC_WAIT, C
                MOVE    R1, R8
                RSUB    M2M$GET_SETTING, 1
                CMP     1, R9                   ; box ticked before?
                RBRA    _WARNC_WAIT, Z
                RSUB    WARN$OPEN, 1
                MOVE    R0, R8
                RSUB    SCR$PRINTSTR, 1
                RSUB    WARN$ASK, 1
                RBRA    _WARNC_CANCEL, !C
                MOVE    1, R3
                MOVE    R8, R4

_WARNC_WAIT     CMP     0, R2                   ; is there going to be a reset?
                RBRA    _WARNC_SHOW, Z
                RSUB    VD_ANY_DIRTY, 1         ; do the drives need time?
                RBRA    _WARNC_SHOW, !C
                MOVE    WRN_WAIT, R8
                RSUB    WARN$WAIT, 1
                RBRA    _WARNC_CANCEL, !C
                MOVE    1, R3

                ; After a window, show the menu and ask the drives once more:
                ; closing the window and drawing take time (VD_ANY_DIRTY)
_WARNC_SHOW     CMP     0, R3                   ; was there a window?
                RBRA    _WARNC_GO, Z            ; no
                XOR     R3, R3
                MOVE    OPTM_DIRECT, R8         ; invisible session of a..
                CMP     0, @R8                  ; ..keyboard shortcut?
                RBRA    _WARNC_WAIT, !Z         ; yes: no menu
                RSUB    OPTM_SHOW, 1
                RSUB    SCR$OSM_O_ON, 1
                RBRA    _WARNC_WAIT, 1

                ; the selection is valid: remember what the user decided
_WARNC_GO       CMP     0, R4
                RBRA    _WARNC_OK, Z
                MOVE    R1, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1

_WARNC_OK       SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry: go on
                RET

_WARNC_CANCEL   SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry: cancel
                RET

; ----------------------------------------------------------------------------
; WARN$OPEN: Draw an empty warning window
;
; Switches the OSM off, so that the window only becomes visible as a whole
; (WARN$ASK). Afterwards the cursor is in the first line of the window.
;
; Input/Output: None, all registers stay unchanged
; ----------------------------------------------------------------------------

WARN$OPEN       SYSCALL(enter, 1)

                MOVE    SCR$SYS_DX, R9          ; is the screen large enough?
                MOVE    @R9, R9
                CMP     WARN_DX, R9
                RBRA    _WARN_SMALL, N
                MOVE    SCR$SYS_DY, R9
                MOVE    @R9, R9
                CMP     WARN_DY, R9
                RBRA    _WARN_SMALL, N

                RSUB    SCR$OSM_OFF, 1
                RSUB    FRAME_FULLSCR, 1

                MOVE    1, R8                   ; color of the title
                MOVE    WARN_Y_TITLE, R9
                MOVE    SCR$SYS_DX, R10
                MOVE    @R10, R10
                SUB     2, R10
                MOVE    M2M$SA_COL_TTLE, R11
                MOVE    M2M$VRAM_ATTR, R12
                RSUB    _WARN_FILL, 1

                SYSCALL(leave, 1)
                RET

_WARN_SMALL     MOVE    ERR_WARN_SCREEN, R8     ; R9: width or height
                RBRA    FATAL, 1

; ----------------------------------------------------------------------------
; WARN$ASK: Show the window and wait for the decision of the user
;
; Every key of the sequence is highlighted as soon as it is pressed. A wrong
; cursor key starts the sequence again. Pressing the last key once more is
; ignored, because the cursor keys repeat while they are held. After the last
; key of the sequence the window stays until that key is released and for at
; least 0.3 seconds, so that the user sees the feedback and the key does not
; move the cursor of the menu. Any other key that is still held when the window
; closes is no new key for the menu. But cursor up and down repeat: if the user
; leaves the window with Space while one of them is held, it moves the cursor
; of the menu.
;
; Input:  None
; Output: Carry=1: The user wants to go on
;                  R8: 1=do not show this warning again, else 0
;         Carry=0: The user left the window
;                  R8: unchanged; a tick in the box is void
;         R9..R12: unchanged
;         In both cases the OSM is off
; ----------------------------------------------------------------------------

WARN$ASK        SYSCALL(enter, 1)
                RSUB    _WARN_KEYS_INIT, 1

                ; separator line between the text and the instructions
                MOVE    M2M$VRAM_DATA, R12
                XOR     R8, R8
                MOVE    WARN_Y_LINE, R9
                MOVE    1, R10
                MOVE    M2M$NC_VE_LEFT, R11
                RSUB    _WARN_FILL, 1
                MOVE    SCR$SYS_DX, R8
                MOVE    @R8, R8
                SUB     1, R8
                MOVE    M2M$NC_VE_RIGHT, R11
                RSUB    _WARN_FILL, 1
                MOVE    R8, R10
                SUB     1, R10
                MOVE    1, R8
                MOVE    M2M$NC_SH, R11
                RSUB    _WARN_FILL, 1

                MOVE    1, R8                   ; print the instructions
                MOVE    WARN_Y_ASK, R9
                RSUB    SCR$GOTOXY, 1
                MOVE    WRN_ASK, R8
                RSUB    SCR$PRINTSTR, 1

                XOR     R0, R0                  ; R0: keys of the sequence
                XOR     R1, R1                  ; R1: 1=box is ticked
                XOR     R2, R2                  ; R2: 1=F13 was pressed
                RSUB    _WARN_BOX, 1
                RSUB    SCR$OSM_M_ON, 1

                ; wait for a key
_WARNA_KEY      RSUB    HANDLE_IO, 1            ; IO continues to work
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     0, R8                   ; no key?
                RBRA    _WARNA_KEY, Z
                CMP     M2M$KEY_SHIFT, R8       ; Shift is not a key
                RBRA    _WARNA_KEY, Z

                ; F13 and then Enter ticks or unticks the box. Any other key
                ; after F13 does what it always does.
                CMP     M2M$KEY_F13, R8
                RBRA    _WARNA_1, !Z
                MOVE    1, R2
                RSUB    _WARN_BOX, 1
                RBRA    _WARNA_KEY, 1
_WARNA_1        CMP     0, R2                   ; F13 pressed before?
                RBRA    _WARNA_3, Z             ; no
                XOR     R2, R2
                CMP     M2M$KEY_RETURN, R8
                RBRA    _WARNA_2, !Z
                XOR     1, R1                   ; change the box
                RSUB    _WARN_BOX, 1
                RBRA    _WARNA_KEY, 1
_WARNA_2        RSUB    _WARN_BOX, 1            ; show the old hint again

                ; leave the window?
_WARNA_3        RSUB    _WARN_IS_LEAVE, 1
                RBRA    _WARNA_LEAVE, C

                ; the next key of the sequence?
_WARNA_4        MOVE    WARN_KEYS, R3           ; R3: next key: three words..
                ADD     R0, R3                  ; ..per key
                ADD     R0, R3
                ADD     R0, R3
                CMP     @R3, R8
                RBRA    _WARNA_HIT, Z           ; yes
                CMP     0, R0                   ; sequence not started, yet:..
                RBRA    _WARNA_KEY, Z           ; ..ignore the key
                SUB     3, R3
                CMP     @R3, R8                 ; the last key once more?
                RBRA    _WARNA_KEY, Z           ; yes: ignore it
                MOVE    R8, R4                  ; not a cursor key?
                AND     WARN_CRSR_MASK, R4
                RBRA    _WARNA_KEY, Z           ; yes: ignore it
                XOR     R0, R0                  ; wrong key: start again, it..
                RSUB    _WARN_MARKS, 1          ; ..might be the first key
                RBRA    _WARNA_4, 1

_WARNA_HIT      ADD     1, R0
                RSUB    _WARN_MARKS, 1
                CMP     WARN_KEYS_NUM, R0       ; sequence complete?
                RBRA    _WARNA_KEY, !Z          ; no: next key

                ; wait until the last key is released, at least 0.3 seconds
                MOVE    IO$CYC_MID, R3
                MOVE    @R3, R4                 ; R4: start time
_WARNA_DONE     RSUB    HANDLE_IO, 1
                MOVE    M2M$KEYBOARD, R5        ; low active
                MOVE    @R5, R5
                NOT     R5, R5
                AND     WARN_CRSR_MASK, R5      ; cursor key still pressed?
                RBRA    _WARNA_DONE, !Z
                MOVE    @R3, R5
                SUB     R4, R5                  ; R5: elapsed time
                CMP     WARN_T_DONE, R5         ; 0.3 s > elapsed time?
                RBRA    _WARNA_DONE, N

                RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                MOVE    R1, @--SP               ; lift R1 over the leave hump
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                OR      0x0004, SR              ; set Carry: go on
                RET

_WARNA_LEAVE    RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry: leave
                RET

; ----------------------------------------------------------------------------
; WARN$WAIT: Wait until no virtual drive holds unsaved data
;
; Shows a window that explains why the user has to wait. It closes by itself.
; Call it if something is going to reset the machine and VD_ANY_DIRTY
; (vdrives.asm) reports unsaved data.
;
; WARN$WAIT_FOR waits for one drive only: another disk image can be mounted as
; soon as the drive has saved the old one.
;
; Input:  R8: text of the window: WRN_WAIT (a setting resets the machine),
;             WRN_WAIT_LOAD (loading a file resets the machine) or
;             WRN_WAIT_MOUNT (another disk image)
;         R9: only for WARN$WAIT_FOR: number of the virtual drive, or VD_ALL
; Output: Carry=1: Everything was saved when the window closed, or the user knows
;                  that it is lost, because the SD card is gone (SDG$TELL).
;                  Closing the window has taken time, so ask VD_ANY_DIRTY again
;                  before the reset, or VD_DIRTY before the mount
;         Carry=0: The user left the window
;         R8..R12: unchanged
;         In both cases the OSM is off
; ----------------------------------------------------------------------------

WARN$WAIT       SYSCALL(enter, 1)
                MOVE    VD_ALL, R9
                RBRA    _WARNW_START, 1

WARN$WAIT_FOR   SYSCALL(enter, 1)
_WARNW_START    MOVE    R9, R0                  ; R0: drive or VD_ALL
                MOVE    R8, R1                  ; R1: text of the window
_WARNW_OPEN     RSUB    _WARN_KEYS_INIT, 1
                RSUB    WARN$OPEN, 1
                MOVE    R1, R8
                RSUB    SCR$PRINTSTR, 1
                RSUB    SCR$OSM_M_ON, 1

_WARNW_LOOP     RSUB    HANDLE_IO, 1            ; saves the data
                MOVE    R0, R9
                RSUB    SDG$TELL, 1             ; or the SD card is gone: then..
                RBRA    _WARNW_NEXT, !C         ; ..a window has said so, and..
                RSUB    VD_DIRTY, 1             ; ..these drives are empty now
                RBRA    _WARNW_OPEN, C
_WARNW_NEXT     RSUB    VD_DIRTY, 1
                RBRA    _WARNW_DONE, !C
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                RSUB    _WARN_IS_LEAVE, 1
                RBRA    _WARNW_LOOP, !C

                RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry: leave
                RET

_WARNW_DONE     RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry: saved
                RET

; ----------------------------------------------------------------------------
; Internal helper functions
; ----------------------------------------------------------------------------

; Prepare the keyboard: keys that were pressed before the window opened do not
; count. HM_KEYREAD (shell_vars.asm) tells the invisible session of a keyboard
; shortcut that the user pressed a key that needs to be kept away from the core.
_WARN_KEYS_INIT INCRB
                MOVE    KEYB_NEWKEYS, R0
                MOVE    0, @R0
                MOVE    HM_KEYREAD, R0
                MOVE    1, @R0
                DECRB
                RET

; Keys that are held when the window closes or that were pressed after the
; last scan do not count for the menu or the file browser that comes next: a
; scan marks the held keys as pressed, and the new keys are discarded. Cursor up
; and down repeat all the same as long as they are held.
; Output: All registers stay unchanged, the flags do not
_WARN_KEYS_DONE INCRB
                RSUB    KEYB$SCAN, 1
                MOVE    KEYB_NEWKEYS, R0
                MOVE    0, @R0
                DECRB
                RET

; Is the key in R8 one of those that leave a window?
; Output: Carry=1: yes; all registers stay unchanged
_WARN_IS_LEAVE  CMP     M2M$KEY_SPACE, R8
                RBRA    _WARN_IL_C1, Z
                CMP     M2M$KEY_RUNSTOP, R8
                RBRA    _WARN_IL_C1, Z
                CMP     M2M$KEY_RETURN, R8
                RBRA    _WARN_IL_C1, Z
                AND     0xFFFB, SR              ; clear Carry
                RET
_WARN_IL_C1     OR      0x0004, SR              ; set Carry
                RET

; Highlight the names of the first R0 keys of the sequence and show the others
; in the standard color. Works in the register bank of WARN$ASK: changes R5 to
; R7 and R9 to R12, but not R8
_WARN_MARKS     MOVE    R8, R7                  ; R7: save R8
                MOVE    WARN_KEYS, R5           ; R5: list of keys
                XOR     R6, R6                  ; R6: number of the key
                MOVE    WARN_Y_KEYS, R9
                MOVE    M2M$VRAM_ATTR, R12
_WARN_MARKS_1   ADD     1, R5                   ; skip the key code
                MOVE    @R5++, R8               ; start column
                MOVE    @R5++, R10              ; length
                MOVE    M2M$SA_COL_STD_INV, R11
                CMP     R0, R6                  ; R0 > R6: already pressed?
                RBRA    _WARN_MARKS_2, N        ; yes
                MOVE    M2M$SA_COL_STD, R11
_WARN_MARKS_2   RSUB    _WARN_FILL, 1
                ADD     1, R6
                CMP     WARN_KEYS_NUM, R6
                RBRA    _WARN_MARKS_1, !Z
                MOVE    R7, R8
                RET

; Show the state of the box (R1) and the next step to change it (R2). Works in
; the register bank of WARN$ASK: changes R7, R9 and R10, but not R8
_WARN_BOX       MOVE    R8, R7                  ; R7: save R8
                MOVE    WARN_BOX_OFF, R8
                CMP     0, R1
                RBRA    _WARN_BOX_1, Z
                MOVE    WARN_BOX_ON, R8
_WARN_BOX_1     MOVE    WARN_X_BOX, R9
                MOVE    WARN_Y_BOX, R10
                RSUB    SCR$PRINTSTRXY, 1

                MOVE    1, R9
                MOVE    WARN_Y_HINT, R10
                CMP     0, R2
                RBRA    _WARN_BOX_2, !Z
                MOVE    WRN_HINT_F13, R8
                RSUB    SCR$PRINTSTRXY, 1
                RBRA    _WARN_BOX_3, 1
_WARN_BOX_2     MOVE    WRN_HINT_ENTER, R8
                RSUB    SCR$PRINTSTRXY, 1
_WARN_BOX_3     MOVE    R7, R8
                RET

; Fill a part of a line of the screen with the same value
;
; Input:  R8/R9: start x/y coordinates
;         R10:   amount of characters, at least one
;         R11:   value: character or attribute
;         R12:   device: M2M$VRAM_DATA (characters) or M2M$VRAM_ATTR
; Output: None, all registers stay unchanged
;         The device and the 4k window 0 are selected
_WARN_FILL      SYSCALL(enter, 1)
                MOVE    R8, R0                  ; R0: x
                MOVE    R10, R1                 ; R1: amount
                MOVE    R11, R2                 ; R2: value
                MOVE    SCR$SYS_DX, R8
                MOVE    @R8, R8
                SYSCALL(mulu, 1)                ; R10: y times screen width
                ADD     R0, R10
                ADD     M2M$RAMROM_DATA, R10
                MOVE    M2M$RAMROM_DEV, R3
                MOVE    R12, @R3
                MOVE    M2M$RAMROM_4KWIN, R3
                MOVE    0, @R3
_WARN_FILL_1    MOVE    R2, @R10++
                SUB     1, R1
                RBRA    _WARN_FILL_1, !Z
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Strings
; ----------------------------------------------------------------------------

; make_rom.sh stores these strings in the string ROM (see strrom.asm): their
; labels are handles, so pass them only to SCR$PRINTSTR or SCR$PRINTSTRXY.
; A line has at most 42 characters. The position of the names of the four keys
; is defined in WARN_KEYS, and WRN_ASK starts in line WARN_Y_ASK.
;STRROM_BEGIN
WRN_ASK         .ASCII_P " To continue, press these cursor keys one\n"
                .ASCII_P " after the other:\n\n"
                .ASCII_P "     Left     Right     Up     Down\n\n"
                .ASCII_P " Space, Run/Stop or Enter: Go back without\n"
                .ASCII_P " changing anything.\n\n"
                .ASCII_W " [ ] Do not show this warning again"
WRN_HINT_F13    .ASCII_W "     (press F13 and then Enter)"
WRN_HINT_ENTER  .ASCII_W "     (now press Enter)         "
WRN_WAIT        .ASCII_P "\n Please wait\n\n"
                .ASCII_P " This setting resets the machine, but a\n"
                .ASCII_P " drive is still saving its disk image to\n"
                .ASCII_P " the SD card. A reset is only possible\n"
                .ASCII_P " when everything is saved.\n\n"
                .ASCII_P " This takes a few seconds. The setting is\n"
                .ASCII_P " changed as soon as it is done.\n\n"
                .ASCII_P " Space, Run/Stop or Enter: Go back without\n"
                .ASCII_W " changing anything."
WRN_WAIT_LOAD   .ASCII_P "\n Please wait\n\n"
                .ASCII_P " Loading this file resets the machine, but\n"
                .ASCII_P " a drive is still saving its disk image to\n"
                .ASCII_P " the SD card. A reset is only possible\n"
                .ASCII_P " when everything is saved.\n\n"
                .ASCII_P " This takes a few seconds. The file is\n"
                .ASCII_P " loaded as soon as it is done.\n\n"
                .ASCII_P " Space, Run/Stop or Enter: Go back without\n"
                .ASCII_W " loading the file."
WRN_WAIT_MOUNT  .ASCII_P "\n Please wait\n\n"
                .ASCII_P " This drive is still saving its old disk\n"
                .ASCII_P " image to the SD card. The new one can\n"
                .ASCII_P " only be mounted when everything is saved.\n\n"
                .ASCII_P " This takes a few seconds. The new disk\n"
                .ASCII_P " image is mounted as soon as it is done.\n\n"
                .ASCII_P " Space, Run/Stop or Enter: Go back and\n"
                .ASCII_W " keep the old disk image."
WRN_WAIT_CARD   .ASCII_P "\n Please wait\n\n"
                .ASCII_P " A drive is still saving its disk image to\n"
                .ASCII_P " this SD card. The other card can only be\n"
                .ASCII_P " used when everything is saved.\n\n"
                .ASCII_P " This takes a few seconds. The files of\n"
                .ASCII_P " the other card appear as soon as it is\n"
                .ASCII_P " done.\n\n"
                .ASCII_P " Space, Run/Stop or Enter: Go back and\n"
                .ASCII_W " keep this SD card."
WRN_SD_GONE     .ASCII_P "\n Unsaved data is lost\n\n"
                .ASCII_P " The SD card was removed or exchanged, or\n"
                .ASCII_P " it does not work any more, before a drive\n"
                .ASCII_P " had saved everything. The disk image on\n"
                .ASCII_W " the card is not complete:\n\n"
WRN_SD_GONE_2   .ASCII_P "\n The drive is empty now. Never remove a\n"
                .ASCII_P " card while a drive is saving. The line of\n"
                .ASCII_W " the drive in the menu shows it.\n\n "
ERR_WARN_SCREEN .ASCII_P "Warning window: The screen is too small.\n"
                .ASCII_W "See WARN_DX in warnings.asm.\n"
;STRROM_END
