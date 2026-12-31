; ****************************************************************************
; @PORT-TODO: Fill in this head: project, repository, your name and the year.
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Remembered files: which disk images, cartridges and ROMs the core brings back
; when it starts. Each of them is a "slot". The machinery is explained in
; M2M/rom/remember.asm.
;
; This is the example of the demo core. It has one slot: the disk image of
; drive X. The menu line "Remember Drive X" switches it on.
;
; @PORT-TODO: Describe the slots of your core. RMB_FILES in config.vhd is their
; number, and each one needs a single-select line in the menu as its switch.
; If your core remembers nothing: RMB_FILES = 0. Then nothing of this file gets
; into the firmware, and you can delete the menu line of the switch. For good
; you delete this file, its #include and the call of RMB_POST in m2m-rom.asm.
;
; done by YOURNAME in YEAR and licensed under GPL v3
; ****************************************************************************

; make_rom.sh defines REMEMBER_FILES if RMB_FILES is not 0
#ifdef REMEMBER_FILES

; ----------------------------------------------------------------------------
; RMB_SLOT callback: What is in a slot?
;
; R12 is the order at the start: first all slots with 1, then 2, then 3. It
; matters when loading a cartridge or ROM resets the machine, because a reset
; unmounts the virtual drives (reset_core_i of vdrives.vhd). Then the cartridge
; needs a smaller number than the drives.
;
; The Shell selects the menu line that mounts the drive or loads the cartridge
; or ROM, without showing the menu. So this line has to be in the main menu, not
; in a submenu, and it must not be hidden while R11 is 1. Otherwise a window says
; at every start that the file could not be used.
;
; Input:  R8: slot (0 .. RMB_FILES - 1)
; Output: R8: 0 = virtual drive, 1 = cartridge or ROM (OPTM_G_LOAD_ROM)
;         R9: number of the drive or of the cartridge or ROM
;         R10: menu line of the switch of the slot
;         R11: 1 = the device is there. 0 = not now, for example because the
;              user has switched off the drive: nothing is restored
;         R12: when its turn comes at the start (1, 2 or 3)
; ----------------------------------------------------------------------------

RMB_SLOT        XOR     R8, R8                  ; the only slot: drive X
                XOR     R9, R9
                MOVE    OSM_REMEMBER_X, R10
                MOVE    1, R11
                MOVE    1, R12
                RET

; ----------------------------------------------------------------------------
; RMB_SLOT_TEXT callback: Print a text for the window that appears when the
; file of a slot cannot be mounted or loaded again (SCR$PRINTSTR at the cursor).
;
; Input:  R8: slot
;         R9: 0 = the title: "\n" and the line of the title
;             1 = the words for the file and for what the core does with it, in
;                 the middle of "The core remembers this ... it when it starts"
;             2 = why PREP_LOAD_IMAGE refused the file
; Output: All registers stay unchanged
; ----------------------------------------------------------------------------

RMB_SLOT_TEXT   SYSCALL(enter, 1)
                CMP     1, R9
                RBRA    _RMB_TXT_1, Z
                CMP     2, R9
                RBRA    _RMB_TXT_2, Z
                MOVE    RMB_T_TITLE_X, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    _RMB_TXT_RET, 1
_RMB_TXT_1      MOVE    RMB_T_WORDS_X, R8
                RSUB    SCR$PRINTSTR, 1
                RBRA    _RMB_TXT_RET, 1
_RMB_TXT_2      MOVE    RMB_T_REJECT_X, R8
                RSUB    SCR$PRINTSTR, 1
_RMB_TXT_RET    SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; RMB_POST: OSM_SEL_POST calls it. The Shell needs to know when the user uses
; the switch of a slot: it forgets the file of an empty slot, or it says that
; the file in the slot cannot be remembered.
;
; Input:  R8, R9: as in OSM_SEL_POST
; Output: All registers stay unchanged
; ----------------------------------------------------------------------------

RMB_POST        INCRB
                MOVE    R8, R0
                CMP     OPTM_G_Remember_X, R0
                RBRA    _RMB_POST_RET, !Z
                XOR     R8, R8                  ; R8: slot, R9: 1=on, 0=off
                RSUB    RMB$SWITCH, 1
_RMB_POST_RET   MOVE    R0, R8
                DECRB
                RET

; ----------------------------------------------------------------------------
; Texts: a line has at most 42 characters including the space at its beginning
; ----------------------------------------------------------------------------

;STRROM_BEGIN
RMB_T_TITLE_X   .ASCII_W "\n Cannot mount the disk image of drive X"
RMB_T_WORDS_X   .ASCII_W "disk image and\n mounts"
RMB_T_REJECT_X  .ASCII_W " The file is not a valid disk image."
;STRROM_END

#else

RMB_POST        RET                             ; there is no switch

#endif
