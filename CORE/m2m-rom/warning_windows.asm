; ****************************************************************************
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Warning windows: which selection in the menu needs a warning, and the texts.
; The window itself, its keys and the box "Do not show this warning again" are
; in M2M/rom/warnings.asm.
;
; This is the example of the demo core: "Item A.4" shows a window. The box is
; the flag OPTM_FLAG_WARN_A4 in config.vhd.
;
; @PORT-TODO: Replace the example by the warnings of your core, or remove it:
; then delete the call of WARN_PRE in OSM_SEL_PRE (m2m-rom.asm), the #include of
; this file and the flag in config.vhd.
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

                CMP     OPTM_G_Demo_A, R8       ; "Item A.4" is the item 3 of..
                RBRA    _WARN_PRE_GO, !Z        ; ..its group
                CMP     3, R9
                RBRA    _WARN_PRE_GO, !Z

                MOVE    WRN_ITEM_A4, R8         ; R8: text
                MOVE    OPTM_FLAG_WARN_A4, R9   ; R9: flag of the box
                XOR     R10, R10                ; R10: this does not reset
                RSUB    WARN$CONFIRM, 1         ; ..the machine
                RBRA    _WARN_PRE_CNCL, C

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
WRN_ITEM_A4     .ASCII_P "\n Demo Item A.4\n\n"
                .ASCII_P " This is the example of a warning window.\n"
                .ASCII_P " A core shows it before a setting with\n"
                .ASCII_P " side effects is switched on.\n\n"
                .ASCII_P " Nothing has changed until now: The menu\n"
                .ASCII_P " waits for your decision, and the core is\n"
                .ASCII_P " still running.\n\n"
                .ASCII_P " In the demo core, this item does nothing\n"
                .ASCII_W " at all.\n"
;STRROM_END

#endif
