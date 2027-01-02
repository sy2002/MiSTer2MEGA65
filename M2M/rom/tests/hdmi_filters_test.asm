; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the HDMI filters: M2M$SET_FILTER and M2M$SET_FLT_MENU of
; filters.asm, M2M$LOAD_POLYPHASE of tools.asm, and ASCAL_INIT of gencfg.asm,
; together with the block RAM that holds the tables.
;
; The emulator has neither the devices of QNICE nor the register with the mode
; of the scaler. So this program is a complete ROM with the Monitor, like the
; firmware of a core. It runs in a simulation of the real CPU.
;
; After each step the program writes the number of the step to the general
; purpose register M2M$CFD_DATA. Then hdmi_filters_tb.vhd prints the mode and
; the tables that have arrived at the scaler. 0x600D means the end. 0xBAD0 means
; that a routine has changed a register, 0xBADF that the program ended in FATAL.
;
; hdmi_filters_test.py generates the code, starts the simulation and judges it:
;    python3 M2M/rom/tests/hdmi_filters_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#define RELEASE
#include "../main.asm"

                ; In the simulation the registers have no value at the start,
                ; so clear R0 to R7 in all 64 banks, from the last bank to
                ; the first one, and R8 to R12
START_FIRMWARE  MOVE    64, R8
_TB_RB          SUB     1, R8                   ; R8: bank 63 .. 0
                MOVE    R8, R9
                SWAP    R9, R9                  ; bank number to the high byte
                AND     0x00FF, SR              ; select the bank
                OR      R9, SR
                MOVE    0, R0
                MOVE    0, R1
                MOVE    0, R2
                MOVE    0, R3
                MOVE    0, R4
                MOVE    0, R5
                MOVE    0, R6
                MOVE    0, R7
                CMP     0, R8
                RBRA    _TB_RB, !Z
                MOVE    0, R9
                MOVE    0, R10
                MOVE    0, R11
                MOVE    0, R12
                MOVE    OPTM_ICOUNT, R0         ; a menu of the maximum size
                MOVE    512, @R0
                MOVE    0x1234, R4              ; R4: second argument
                XOR     R7, R7                  ; R7: number of the step

                ; Start of the Shell
                RSUB    ASCAL_INIT, 1
                RSUB    TB_REPORT, 1

                ; Every filter, called with its number
                MOVE    TB_FILTERS, R0
_TB_FILTER      MOVE    @R0++, R1               ; R1: number of the filter
                CMP     0xFFFF, R1
                RBRA    _TB_MENU, Z
                MOVE    M2M$SET_FILTER, R2
                RSUB    TB_CALL, 1
                RBRA    _TB_FILTER, 1

                ; Lines of the menu: select one, call, deselect it
_TB_MENU        MOVE    TB_LINES, R0
_TB_LINE        MOVE    @R0++, R3               ; R3: line
                CMP     0xFFFF, R3
                RBRA    _TB_NOLINE, Z
                MOVE    R3, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                MOVE    TB_LIST, R1
                MOVE    M2M$SET_FLT_MENU, R2
                RSUB    TB_CALL, 1
                MOVE    R3, R8
                MOVE    0, R9
                RSUB    M2M$SET_SETTING, 1
                RBRA    _TB_LINE, 1

                ; No line of the list is selected, but the one behind it is
_TB_NOLINE      MOVE    TB_OTHER_LINE, R8
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                MOVE    TB_LIST, R1
                MOVE    M2M$SET_FLT_MENU, R2
                RSUB    TB_CALL, 1

                ; A table in the memory of QNICE and one of the core in the block
                ; RAM, and the other way round
                MOVE    M2M$LOAD_POLYPHASE, R2
                MOVE    TB_TABLE, R1
                MOVE    M2M$VF_CORE, R4
                RSUB    TB_CALL, 1
                MOVE    M2M$VF_CORE, R1
                ADD     2, R1
                MOVE    TB_TABLE, R4
                RSUB    TB_CALL, 1

                ; The core controls the mode of the scaler (ASCAL_USAGE is 2):
                ; the tables arrive, but the mode is the one of the core
                MOVE    M2M$CSR, R8
                OR      M2M$CSR_ASCAL_AUTO, @R8
                MOVE    M2M$FLT_SCANLINES, R1
                MOVE    M2M$SET_FILTER, R2
                RSUB    TB_CALL, 1

                MOVE    0x600D, R8
                RBRA    TB_END, 1

; ----------------------------------------------------------------------------
; Helpers
; ----------------------------------------------------------------------------

; Call the routine in R2 with R8 = R1 and R9 = R4 and make sure that it keeps
; R8 to R12
TB_CALL         MOVE    R1, R8
                MOVE    R4, R9
                MOVE    0x5678, R10
                MOVE    0x9ABC, R11
                MOVE    0xDEF0, R12
                ASUB    R2, 1
                CMP     R1, R8
                RBRA    TB_BAD, !Z
                CMP     R4, R9
                RBRA    TB_BAD, !Z
                CMP     0x5678, R10
                RBRA    TB_BAD, !Z
                CMP     0x9ABC, R11
                RBRA    TB_BAD, !Z
                CMP     0xDEF0, R12
                RBRA    TB_BAD, !Z

; Tell the testbench that a step is done
TB_REPORT       ADD     1, R7
                MOVE    M2M$CFD_DATA, R8
                MOVE    R7, @R8
                RET

TB_BAD          MOVE    0xBAD0, R8
                RBRA    TB_END, 1
FATAL           MOVE    0xBADF, R8
TB_END          MOVE    M2M$CFD_DATA, R9
                MOVE    R8, @R9
                HALT

; Every filter at least once, with and without tables in front of it, and two
; numbers that do not exist
TB_FILTERS      .DW M2M$FLT_COMPOSITE, M2M$FLT_NONE,    M2M$FLT_SMOOTH
                .DW M2M$FLT_SHARP,     M2M$FLT_LANCZOS, M2M$FLT_SCANLINES
                .DW M2M$FLT_BICUBIC,   M2M$FLT_SVIDEO,  M2M$FLT_LANCZOS
                .DW M2M$FLT_NONE,      0x0008
                .DW M2M$FLT_SCANLINES, 0xFFFE
                .DW 0xFFFF

; The filters of a core with a menu: not all of them and not in the usual order
TB_LIST         .DW 300, M2M$FLT_SVIDEO
                .DW 17,  M2M$FLT_NONE
                .DW 16,  M2M$FLT_SMOOTH
                .DW 511, M2M$FLT_BICUBIC
                .DW M2M$FLT_END
TB_LINES        .DW 511, 300, 17, 16, 0xFFFF
TB_OTHER_LINE   .EQU 18

; ----------------------------------------------------------------------------
; Code under test and what it needs
; ----------------------------------------------------------------------------

#include "../filters.asm"
#include "hdmi_filters_code.asm"

; A table that is not in the block RAM
TB_TABLE
#include "../../video_filters/Scanlines_80.asm"

OPTM_FLAGS      .EQU 0
ERR_FATAL_TS    .DW 0
ERR_FATAL_TG    .DW 0

                .ORG    0x8000
OPTM_ICOUNT     .BLOCK 1

                .ORG    0xFEE0
#include "../main_vars.asm"
