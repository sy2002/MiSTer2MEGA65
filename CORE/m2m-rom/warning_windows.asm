; ****************************************************************************
; @PORT-TODO: Fill in this head: project, repository, your name and the year.
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Warning windows: which selection in the menu needs a warning, and the texts.
; The window itself, its keys and the box "Do not show this warning again" are
; in M2M/rom/warnings.asm.
;
; These are the examples of the demo core:
; "Sync: Raw"   A window asks before the selection takes effect. The box is the
;               flag OPTM_FLAG_WARN_RAW in config.vhd.
; "White ball"  is refused while the ball has its picture from the ROM. A window
;               says why.
;
; @PORT-TODO: Replace the examples by the warnings of your core. "White ball" goes
; away with its line in the menu: delete the first two instructions behind
; SYSCALL(enter, 1), the part from _WARN_PRE_BALL to the line before
; _WARN_PRE_GO, and the text WRN_BALL. The firmware does not build without this.
; "Sync: Raw" is for every core that has this line: write its frame rate into the
; text. A core without any warning deletes the call of WARN_PRE in OSM_SEL_PRE
; (m2m-rom.asm), the #include of this file and the flag in config.vhd.
;
; done by YOURNAME in YEAR and licensed under GPL v3
; ****************************************************************************

#ifndef RELEASE

; A firmware that runs in RAM (see RELEASE in m2m-rom.asm) has no room for the
; windows: each selection takes effect right away
WARN_PRE        AND     0xFFFB, SR              ; clear Carry: go on
                RET

#else

; ----------------------------------------------------------------------------
; WARN_PRE: Show a warning window if the selection in the menu needs one
;
; OSM_SEL_PRE calls it before anything else happens.
;
; Show a window only when a setting is switched on, not when it is switched off.
; For a line of a group this is easy, because the menu ignores the line that is
; selected already. For a single line, look at R9: 1 means that it is switched
; on.
;
; Input:  R8, R9, R10: as in OSM_SEL_PRE
; Output: Carry=1: The user left the window: cancel the selection
;         Carry=0: Go on
;         R8..R12: unchanged
; ----------------------------------------------------------------------------

WARN_PRE        SYSCALL(enter, 1)

                CMP     OPTM_G_White_Ball, R8
                RBRA    _WARN_PRE_BALL, Z
                CMP     OPTM_G_Sync, R8         ; "Sync: Raw" is the item 2..
                RBRA    _WARN_PRE_GO, !Z        ; ..of its group
                CMP     2, R9
                RBRA    _WARN_PRE_GO, !Z

                MOVE    WRN_RAW, R8             ; R8: text
                MOVE    OPTM_FLAG_WARN_RAW, R9  ; R9: flag of the box
                XOR     R10, R10                ; R10: this does not reset
                RSUB    WARN$CONFIRM, 1         ; ..the machine
                RBRA    _WARN_PRE_CNCL, C
                RBRA    _WARN_PRE_GO, 1

                ; Refuse a selection, and tell the user the reason: the menu
                ; would only show the old state again
_WARN_PRE_BALL  MOVE    OSM_ROM, R8
                RSUB    M2M$GET_SETTING, 1      ; R9: 1=a ROM is loaded
                CMP     1, R9
                RBRA    _WARN_PRE_GO, !Z

                RSUB    WARN$OPEN, 1
                MOVE    WRN_BALL, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    STR_SPACE, R8           ; the prompt of the Shell
                RSUB    SCR$PRINTSTR, 1
                RSUB    SCR$OSM_M_ON, 1
_WARN_PRE_KEY   RSUB    HANDLE_IO, 1            ; the drives go on working
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     M2M$KEY_SPACE, R8
                RBRA    _WARN_PRE_KEY, !Z
                RSUB    SCR$OSM_OFF, 1          ; the Shell shows the menu
                RBRA    _WARN_PRE_CNCL, 1

_WARN_PRE_GO    SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry: go on
                RET

_WARN_PRE_CNCL  SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry: cancel
                RET

; ----------------------------------------------------------------------------
; Texts
;
; Line 2 is the title, line 4 to 17 the text. A line has at most 42 characters
; including the space at its beginning. The suite warnings checks this.
; ----------------------------------------------------------------------------

;STRROM_BEGIN
WRN_RAW         .ASCII_P "\n HDMI Sync: Raw\n\n"
                .ASCII_P " Raw sends the picture with the frame rate\n"
                .ASCII_P " of the demo core: 49.92 Hz.\n"
                .ASCII_P " Not every TV or monitor can show this.\n"
                .ASCII_P " The screen might stay black, and then you\n"
                .ASCII_P " do not see this menu either.\n\n"
                .ASCII_P " If it is still black after five seconds,\n"
                .ASCII_P " press these two keys:\n\n"
                .ASCII_P "     Cursor up and then Enter\n\n"
                .ASCII_P " This switches back to Flicker-free. Do it\n"
                .ASCII_P " before you close the menu: Closing it\n"
                .ASCII_W " saves the setting in the config file.\n"
WRN_BALL        .ASCII_P "\n White ball\n\n"
                .ASCII_P " The ball has the colors of the picture\n"
                .ASCII_P " that you have loaded with ROM.\n\n"
                .ASCII_P " To choose the color of the ball, unload\n"
                .ASCII_P " the picture: Go to the line ROM of the\n"
                .ASCII_W " menu and press Space.\n\n "
;STRROM_END

#endif
