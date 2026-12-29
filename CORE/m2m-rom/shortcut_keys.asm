; ****************************************************************************
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Keyboard shortcuts: what the keys F9 to F14 do in this core. The machinery
; behind it and the routines SC$... that you can use here are explained in
; M2M/rom/shortcuts.asm.
;
; @PORT-TODO: write the keys of your core here, and change
; M2M/rom/tests/shortcut_keys_test.py together with them. If your core opens the
; menu with F9, F11 or F13 (osm_key_a_o in mega65.vhd), give this key no action.
;
; This is the example of the demo core:
;    F9    select "Drive X" in the menu, so the file browser opens
;    F11   switch "HDMI: Zoom-in" on or off and show a message
;
; The names of the menu lines (OSM_*) and of the menu groups (OPTM_G_*) come
; from the VHDL files, see osm_const.asm.
;
; done by YOURNAME in YEAR and licensed under GPL v3
; ****************************************************************************

; One action per function key; F10, F12 and F14 are F9, F11 and F13 plus Shift
SC_KEY_ACTIONS  .DW     _SCK_MOUNT_X            ; F9
                .DW     _SCK_NONE               ; F10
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

SC_S_ZOOM       .ASCII_W "HDMI zoom-in: "
SC_S_ON         .ASCII_W "on"
SC_S_OFF        .ASCII_W "off"
