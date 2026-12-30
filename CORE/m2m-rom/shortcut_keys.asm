; ****************************************************************************
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Keyboard shortcuts: what the keys F9 to F14 do in this core. The machinery
; behind it and the routines SC$... that you can use here are explained in
; M2M/rom/shortcuts.asm.
;
; @PORT-TODO: write the keys of your core here, and change
; M2M/rom/tests/shortcut_keys_test.py together with them. If your core opens the
; menu with F9, F11 or F13 (osm_key_a_o in mega65.vhd), give this key no action,
; neither alone nor with Shift: it opens the menu, so the action never runs.
;
; This is the example of the demo core:
;    F9    select "Drive X" in the menu, so the file browser opens
;    F10   mount the next disk image of the folder in drive X, for games that
;          come on several disks
;    F11   switch "HDMI: Zoom-in" on or off and show a message
;
; The names of the menu lines (OSM_*) and of the menu groups (OPTM_G_*) come
; from the VHDL files, see osm_const.asm.
;
; done by YOURNAME in YEAR and licensed under GPL v3
; ****************************************************************************

; One action per function key; F10, F12 and F14 are F9, F11 and F13 plus Shift
SC_KEY_ACTIONS  .DW     _SCK_MOUNT_X            ; F9
                .DW     _SCK_NEXT_X             ; F10
                .DW     _SCK_ZOOM               ; F11
                .DW     _SCK_NONE               ; F12
                .DW     _SCK_NONE               ; F13
                .DW     _SCK_NONE               ; F14

; SC_KEY callback function:
;
; Called when the user presses one of the keys F9 to F14 while the menu is
; closed.
;
; Input:
;   R8: function key: 0=F9, 1=F10, 2=F11, 3=F12, 4=F13, 5=F14
; Output:
;   Carry: 1=repeat the action while the key is held down, for example for
;          the volume, otherwise 0
;   R8..R12: unchanged
SC_KEY          SYSCALL(enter, 1)
                MOVE    SC_KEY_ACTIONS, R0
                ADD     R8, R0
                MOVE    @R0, R0
                ABRA    R0, 1

_SCK_MOUNT_X    MOVE    OPTM_G_Drive_X, R8      ; same as Return on this line
                RSUB    SC$PRESS, 1
                RBRA    _SCK_NONE, 1

_SCK_NEXT_X     MOVE    SC_NEXT_IN, R8          ; mount it in an invisible menu
                XOR     R9, R9                  ; ..session; R9: virtual drive
                RSUB    SC$SESSION, 1           ; R8: result of VD_NEXT_DISK
                CMP     0, R8
                RBRA    _SCK_NEXT_2, Z          ; the message is ready
                MOVE    SC_S_NO_OTHER, R9
                CMP     2, R8
                RBRA    _SCK_NEXT_1, Z
                MOVE    SC_S_SAVING, R9
                CMP     3, R8
                RBRA    _SCK_NONE, !Z           ; 1, 4: SC_NEXT_IN did the rest
_SCK_NEXT_1     MOVE    SC_S_DRIVE_X, R8
                RSUB    SC$TOAST2, 1
                RBRA    _SCK_NONE, 1
_SCK_NEXT_2     RSUB    SC$MSG_SHOW, 1
                RBRA    _SCK_NONE, 1

_SCK_ZOOM       MOVE    OSM_HDMI_ZOOM, R8       ; toggle the setting
                RSUB    M2M$GET_SETTING, 1
                XOR     1, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    SC$SAVE_LATER, 1        ; and write it to the SD card
                MOVE    SC_S_ON, R0             ; show the new state
                CMP     1, R9
                RBRA    _SCK_ZOOM_1, Z
                MOVE    SC_S_OFF, R0
_SCK_ZOOM_1     MOVE    SC_S_ZOOM, R8
                MOVE    R0, R9
                RSUB    SC$TOAST2, 1

_SCK_NONE       AND     0xFFFB, SR              ; Carry=0: do not repeat
                SYSCALL(leave, 1)
                RET

; Routine for SC$SESSION: mount the next disk image. If there is none in the
; drive or if the SD card was changed, open the file browser instead. The
; message with the name of the image has to be made here, because the name is
; only valid until the next file operation.
;
; Input:  R8: virtual drive
; Output: R8: result of VD_NEXT_DISK
SC_NEXT_IN      SYSCALL(enter, 1)
                RSUB    VD_NEXT_DISK, 1         ; R8: result, R9: file name
                MOVE    R8, R0
                RBRA    _SCNI_1, !Z

                MOVE    SC_S_DRIVE_X, R8        ; "Drive X: <file name>"
                RSUB    SC$MSG_START, 1
                MOVE    R9, R8
                RSUB    SC$MSG_ADD, 1
                RBRA    _SCNI_RET, 1

_SCNI_1         CMP     1, R0                   ; no image in the drive
                RBRA    _SCNI_2, Z
                CMP     4, R0                   ; the SD card was changed
                RBRA    _SCNI_RET, !Z
_SCNI_2         MOVE    OPTM_G_Drive_X, R8
                RSUB    SC$PRESS_IN, 1

_SCNI_RET       MOVE    R0, @--SP               ; bring R0 over "leave"
                SYSCALL(leave, 1)
                MOVE    @SP++, R8
                RET

; SC$MSG_START, SC$MSG_ADD and SC$TOAST copy these texts, so they cannot be in
; the string ROM (M2M/rom/strrom.asm)
SC_S_DRIVE_X    .ASCII_W "Drive X: "
SC_S_NO_OTHER   .ASCII_W "no other disk image"
SC_S_SAVING     .ASCII_W "still saving"
SC_S_ZOOM       .ASCII_W "HDMI zoom-in: "
SC_S_ON         .ASCII_W "on"
SC_S_OFF        .ASCII_W "off"
