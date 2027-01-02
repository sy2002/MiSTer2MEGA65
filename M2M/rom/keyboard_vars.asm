; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Variables for Keyboard Controller (keyboard.asm): Need to be located in RAM
;
; originally made for gbc4mega65 by sy2002 in 2021
; adpoted for MiSTer2MEGA65 by sy2002 in 2021 and licensed under GPL v3
; ****************************************************************************

; each key represented by one bit in these two words
KEYB_PRESSED    .BLOCK 1                        ; currently pressed
KEYB_NEWKEYS    .BLOCK 1                        ; newly pressed since last..
                                                ; ..call of KEYB_GETKEY

; typematic repeat: one consecutive block of four words starting with
; KEYB_CDN_T, the _N word of a key follows its _T word
;   _T: value of IO$CYC_MID at the last step of the key
;   _N: 0 = key not held, else the running interval of the repeat profile
KEYB_CDN_T      .BLOCK 1                        ; cursor down
KEYB_CDN_N      .BLOCK 1
KEYB_CUP_T      .BLOCK 1                        ; cursor up
KEYB_CUP_N      .BLOCK 1
