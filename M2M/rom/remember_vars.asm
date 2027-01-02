; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Variables of the remembered files (remember.asm)
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

; RMB$INIT clears the variables from RMB_DIRTY to RMB_PEND in one go: keep
; them together and in this order
RMB_DIRTY       .BLOCK RMB_FILES                ; per slot: 1 = the record in
                                                ; RAM differs from the file
RMB_FLD_ST      .BLOCK 1                        ; RMB_FOLDER is 0: exact,
                                                ; 1: too long, 2: unknown
RMB_FLD_DEEP    .BLOCK 1                        ; too long: levels below the
                                                ; folder in RMB_FOLDER
RMB_AUTO        .BLOCK 1                        ; 1: automatic restore, no
                                                ; warning window (RMB$IS_AUTO)
RMB_PRESEL      .BLOCK 1                        ; file name that the restore
                                                ; gives to HANDLE_MOUNTING
RMB_NOTED       .BLOCK 1                        ; slot + 1 of the last mount
                                                ; or load, bit 15: automatic
RMB_CFG_START   .BLOCK 1                        ; 1: CONFIG_FILE was set when
                                                ; the restore ran
RMB_TOLD_SD     .BLOCK 1                        ; 1: the user knows that the
                                                ; settings are not saved
RMB_PEND        .BLOCK 1                        ; window that RMB$NOTE found
                                                ; due (RMB_W_*) or 0

; The path of the active folder of HANDLE_DEV: "" is the root folder, else
; "/folder/subfolder". And the records of the slots, slot n at the offset
; n times RMB_PATH_SIZE: the path of the file or "" (nothing remembered).
RMB_FOLDER      .BLOCK RMB_PATH_SIZE
RMB_RECORDS     .BLOCK RMB_CFG_BYTES
