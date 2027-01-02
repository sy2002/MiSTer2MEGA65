; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; HDMI filters: how the scaler (ascal) makes a large picture out of the small
; one of the core
;
; The file filters.asm needs the environment of shell.asm.
;
; done by sy2002 in 2022 - 2026 and licensed under GPL v3
; ****************************************************************************

; ----------------------------------------------------------------------------
; Tables of coefficients
; ----------------------------------------------------------------------------

; Most filters need two tables, one for the horizontal and one for the vertical
; direction. A table has 64 lines with 4 signed 10-bit integers, i.e. 256 data
; points. ../video_filters/README.md explains the tables and how to make one.
ASCAL_FILTER_LEN    .EQU 0x0100

; The tables are not in the ROM of the firmware but in a block RAM of their own
; (device M2M$VFILTERS), which has eight slots. ../tools/make_filter_rom.sh fills
; them in this order.
M2M$VF_LANCZOS      .EQU 0x0000     ; lanczos2_12
M2M$VF_SCAN_BR      .EQU 0x0001     ; Scan_Br_110_80
M2M$VF_GS_SHARP     .EQU 0x0002     ; GS_Sharpness_050
M2M$VF_SVIDEO_H     .EQU 0x0003     ; CRT_Sim_SVideo_H
M2M$VF_COMPOSITE_H  .EQU 0x0004     ; CRT_Sim_Composite_H
M2M$VF_CORE         .EQU 0x0005     ; first of three slots for the core, see
                                    ; CORE/m2m-rom/make_rom.sh
M2M$VF_SLOTS        .EQU 0x0008     ; number of slots

; ----------------------------------------------------------------------------
; The eight HDMI filters
; ----------------------------------------------------------------------------

; Numbers of the filters for M2M$SET_FILTER and M2M$SET_FLT_MENU
M2M$FLT_NONE        .EQU 0x0000     ; No Filter
M2M$FLT_SHARP       .EQU 0x0001     ; Sharp Bilinear
M2M$FLT_BICUBIC     .EQU 0x0002     ; Bicubic
M2M$FLT_SMOOTH      .EQU 0x0003     ; Smooth
M2M$FLT_LANCZOS     .EQU 0x0004     ; Lanczos
M2M$FLT_SCANLINES   .EQU 0x0005     ; Scanlines
M2M$FLT_SVIDEO      .EQU 0x0006     ; CRT (S-Video)
M2M$FLT_COMPOSITE   .EQU 0x0007     ; CRT (Composite)

; The filter to use when no line of the menu is selected: Lanczos. The assembler
; does not accept a name behind .EQU, so this has to be the number.
M2M$FLT_DEFAULT     .EQU 0x0004

; End of the list of M2M$SET_FLT_MENU
M2M$FLT_END         .EQU 0xFFFF

; What each filter needs, in the order of the numbers above: the mode of the
; scaler, the horizontal and the vertical table. The first three are built into
; the scaler and use no tables.
;
; Both CRT filters use the vertical table of Scanlines. The vertical tables
; that MiSTer has for them (CRT_Sim_*_V) need a gamma correction and a shadow
; mask, which M2M does not have. Without these the picture is much too dark.
_M2M$FLT_TAB    .DW M2M$ASCAL_NEAREST,   0,                  0
                .DW M2M$ASCAL_SBILINEAR, 0,                  0
                .DW M2M$ASCAL_BICUBIC,   0,                  0
                .DW M2M$ASCAL_POLYPHASE, M2M$VF_GS_SHARP,    M2M$VF_GS_SHARP
                .DW M2M$ASCAL_POLYPHASE, M2M$VF_LANCZOS,     M2M$VF_LANCZOS
                .DW M2M$ASCAL_POLYPHASE, M2M$VF_LANCZOS,     M2M$VF_SCAN_BR
                .DW M2M$ASCAL_POLYPHASE, M2M$VF_SVIDEO_H,    M2M$VF_SCAN_BR
                .DW M2M$ASCAL_POLYPHASE, M2M$VF_COMPOSITE_H, M2M$VF_SCAN_BR

; ----------------------------------------------------------------------------
; M2M$SET_FILTER
;
; Switches to one of the eight HDMI filters. The new filter is visible at once
; and the core keeps running.
;
; The routine sets the mode of the scaler. When ASCAL_USAGE is 2 in config.vhd,
; the mode comes from the core and this routine cannot change it.
;
; Input:  R8 = number of the filter (M2M$FLT_*). A number that does not exist
;              counts as M2M$FLT_DEFAULT
; Output: none, all registers are kept, but the device selection changes
; ----------------------------------------------------------------------------

M2M$SET_FILTER  SYSCALL(enter, 1)

                CMP     R8, M2M$FLT_COMPOSITE   ; the last filter
                RBRA    _M2M$SETFLT_0, !N
                MOVE    M2M$FLT_DEFAULT, R8

_M2M$SETFLT_0   MOVE    _M2M$FLT_TAB, R0        ; R0: row of the filter
                ADD     R8, R0
                ADD     R8, R0
                ADD     R8, R0
                MOVE    @R0++, R1               ; R1: mode of the scaler
                MOVE    @R0++, R8               ; R8: horizontal table
                MOVE    @R0, R9                 ; R9: vertical table

                ; Load the tables before the scaler starts to use them
                CMP     M2M$ASCAL_POLYPHASE, R1
                RBRA    _M2M$SETFLT_1, !Z       ; built-in filter
                RSUB    M2M$LOAD_POLYPHASE, 1

_M2M$SETFLT_1   MOVE    M2M$ASCAL_MODE, R0
                MOVE    R1, @R0

                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; M2M$SET_FLT_MENU
;
; Switches to the HDMI filter that is selected in the menu. The core has a list
; that tells which menu line stands for which filter:
;
;   HDMI_FILTERS    .DW OSM_FLT_NONE,    M2M$FLT_NONE
;                   .DW OSM_FLT_LANCZOS, M2M$FLT_LANCZOS
;                   .DW M2M$FLT_END
;
; The order does not matter, and a core can leave filters out. Call the routine
; at two places in m2m-rom.asm: in PREP_START for the settings that were loaded
; from the SD card, and in OSM_SEL_POST when R8 is the menu group of the
; filters.
;
; If none of the lines is selected, then M2M$FLT_DEFAULT is used.
;
; Input:  R8 = pointer to the list
; Output: none, all registers are kept, but the device selection changes
; ----------------------------------------------------------------------------

M2M$SET_FLT_MENU SYSCALL(enter, 1)

                MOVE    R8, R0                  ; R0: current row of the list
_M2M$SFM_LOOP   CMP     M2M$FLT_END, @R0
                RBRA    _M2M$SFM_DEFLT, Z
                MOVE    @R0++, R8               ; is this line selected?
                RSUB    M2M$GET_SETTING, 1
                MOVE    @R0++, R8               ; R8: filter of this line
                CMP     0, R9
                RBRA    _M2M$SFM_LOOP, Z        ; no: next row
                RBRA    _M2M$SFM_SET, 1

_M2M$SFM_DEFLT  MOVE    M2M$FLT_DEFAULT, R8
_M2M$SFM_SET    RSUB    M2M$SET_FILTER, 1

                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Load the tables that are active after the start of the core: Lanczos2_12
; horizontally and Scan_Br_110_80 vertically. ASCAL_INIT calls this once.
;
; It is the pair for a core with only one menu line, such as "CRT emulation",
; that switches between M2M$ASCAL_NEAREST and M2M$ASCAL_POLYPHASE. A core with a
; menu of filters calls M2M$SET_FLT_MENU, which runs later and therefore has the
; last word.
; ----------------------------------------------------------------------------

LOAD_ASCAL_FLT  SYSCALL(enter, 1)
                MOVE    M2M$VF_LANCZOS, R8
                MOVE    M2M$VF_SCAN_BR, R9
                RSUB    M2M$LOAD_POLYPHASE, 1
                SYSCALL(leave, 1)
                RET
