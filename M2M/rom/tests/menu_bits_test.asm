; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for the register that holds the bits of the menu, one per line:
; 512 bits in 32 banks (M2M$CFM_ADDR and M2M$CFM_DATA in sysdef.asm).
;
; The emulator does not have this register. So this program is a complete ROM
; with the Monitor, like the firmware of a core. It runs in a simulation of the
; real CPU and the real qnice.vhd. The code under test are M2M$GET_SETTING and
; M2M$SET_SETTING of tools.asm and ROSM_REM_OLD, ROSM_CHANGES, ROSM_SAVE and
; the loop of HELP_MENU that loads the settings file (TB_LOAD) of options.asm.
; The settings file is a buffer in RAM.
;
; The result goes to the general purpose register M2M$CFD_DATA, which
; menu_bits_tb.vhd reads: 0x600D means that everything is right, otherwise it
; is 0xBAD0 plus the number of the step that went wrong, or 0xBADF if the
; program ended in FATAL.
;
; menu_bits_test.py generates the code, starts the simulation and judges it:
;    python3 M2M/rom/tests/menu_bits_test.py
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
                MOVE    CONFIG_FILE, R0         ; not null: ROSM_* are active
                MOVE    1, @R0
                MOVE    ROSM_FORCE, R0          ; save without a change
                MOVE    1, @R0
                MOVE    M2M$CFM_ADDR, R10       ; R10: bank selector
                MOVE    M2M$CFM_DATA, R11       ; R11: 16-bit window

                ; step 1: the bank selector stores 5 bits (0..31)
                MOVE    1, R12                  ; R12: current step
                MOVE    31, @R10
                CMP     31, @R10
                RBRA    TB_FAIL, !Z
                MOVE    32, @R10                ; bit 5 is not stored
                CMP     0, @R10
                RBRA    TB_FAIL, !Z

                ; step 2: all 32 banks are distinct registers: tag every bank
                ; with its number, then read all tags back
                MOVE    2, R12
                XOR     R1, R1
_TB_TAGW        MOVE    R1, @R10
                MOVE    R1, R2
                ADD     0xA500, R2
                MOVE    R2, @R11
                ADD     1, R1
                CMP     M2M$CFM_BANKS, R1
                RBRA    _TB_TAGW, !Z
                XOR     R1, R1
_TB_TAGR        MOVE    R1, @R10
                MOVE    R1, R2
                ADD     0xA500, R2
                CMP     R2, @R11
                RBRA    TB_FAIL, !Z
                ADD     1, R1
                CMP     M2M$CFM_BANKS, R1
                RBRA    _TB_TAGR, !Z

                ; steps 11 to 15: settings files of some sizes, the last one
                ; has 512 bytes. They are here because step 3 clears all banks
                MOVE    TB_SIZES, R7            ; R7: next size
_TB_FILE        MOVE    @R7++, R0               ; R0: lines of the menu
                RBRA    _TB_STEP3, Z
                MOVE    OPTM_ICOUNT, R1
                MOVE    R0, @R1
                XOR     R1, R1                  ; clear all banks
_TB_FILE_1      MOVE    R1, @R10
                MOVE    0, @R11
                ADD     1, R1
                CMP     M2M$CFM_BANKS, R1
                RBRA    _TB_FILE_1, !Z

                MOVE    11, R12                 ; step 11: one byte per line
                MOVE    TB_POS, R1              ; is read
                MOVE    0, @R1
                RSUB    TB_LOAD, 1
                MOVE    TB_POS, R1
                CMP     R0, @R1
                RBRA    TB_FAIL, !Z

                MOVE    12, R12                 ; step 12: each line has the
                XOR     R8, R8                  ; bit of its byte
                MOVE    TB_BYTES, R2
_TB_FILE_2      RSUB    M2M$GET_SETTING, 1
                CMP     R9, @R2++
                RBRA    TB_FAIL, !Z
                ADD     1, R8
                CMP     R0, R8
                RBRA    _TB_FILE_2, !Z

                MOVE    13, R12                 ; step 13: saving writes one
                MOVE    TB_SAVED, R1            ; byte per line, ..
                MOVE    513, R2
_TB_FILE_3      MOVE    0x7777, @R1++
                SUB     1, R2
                RBRA    _TB_FILE_3, !Z
                RSUB    ROSM_SAVE, 1
                MOVE    TB_POS, R1
                CMP     R0, @R1
                RBRA    TB_FAIL, !Z
                MOVE    14, R12                 ; step 14: .. the same bytes
                MOVE    TB_SAVED, R1
                MOVE    TB_BYTES, R2
                MOVE    R0, R3
_TB_FILE_4      CMP     @R1++, @R2++
                RBRA    TB_FAIL, !Z
                SUB     1, R3
                RBRA    _TB_FILE_4, !Z
                MOVE    15, R12                 ; step 15: .. and nothing else
                CMP     0x7777, @R1
                RBRA    TB_FAIL, !Z
                RBRA    _TB_FILE, 1

                ; step 3: clear all banks, then set the bits in TB_IDX via
                ; M2M$SET_SETTING
_TB_STEP3       MOVE    3, R12
                XOR     R1, R1
_TB_CLR         MOVE    R1, @R10
                MOVE    0, @R11
                ADD     1, R1
                CMP     M2M$CFM_BANKS, R1
                RBRA    _TB_CLR, !Z
                MOVE    TB_IDX, R1
_TB_SET         MOVE    @R1++, R8
                CMP     0xFFFF, R8
                RBRA    _TB_GET, Z
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                RBRA    _TB_SET, 1

                ; step 4: M2M$GET_SETTING returns 1 exactly for the indices in
                ; TB_IDX, for all 512 menu items
_TB_GET         MOVE    4, R12
                XOR     R8, R8                  ; R8: menu item index
_TB_GET_1       RSUB    M2M$GET_SETTING, 1      ; R9: value of the setting
                XOR     R2, R2                  ; R2: expected value
                MOVE    TB_IDX, R1
_TB_GET_2       MOVE    @R1++, R3
                CMP     0xFFFF, R3
                RBRA    _TB_GET_3, Z
                CMP     R3, R8
                RBRA    _TB_GET_2, !Z
                MOVE    1, R2
_TB_GET_3       CMP     R2, R9
                RBRA    TB_FAIL, !Z
                ADD     1, R8
                CMP     512, R8
                RBRA    _TB_GET_1, !Z

                ; step 5: ROSM_REM_OLD copies all 32 banks into OLD_SETTINGS
                ; (shell_vars.asm), which must be large enough: the variable
                ; right behind it must not change
                MOVE    5, R12
                MOVE    INITIAL_SD, R0
                MOVE    0x5A5A, @R0
                RSUB    ROSM_REM_OLD, 1
                CMP     0x5A5A, @R0
                RBRA    TB_FAIL, !Z

                ; step 6 to 10: ROSM_CHANGES compares all 32 banks with that
                ; copy: no change, then a change in the last bank (item 511)
                ; and in the middle (item 256)
                MOVE    6, R12
                RSUB    ROSM_CHANGES, 1
                RBRA    TB_FAIL, C              ; nothing changed yet
                MOVE    7, R12
                MOVE    511, R8
                XOR     R9, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    ROSM_CHANGES, 1
                RBRA    TB_FAIL, !C             ; item 511 changed
                MOVE    8, R12
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    ROSM_CHANGES, 1
                RBRA    TB_FAIL, C              ; restored: no change
                MOVE    9, R12
                MOVE    256, R8
                XOR     R9, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    ROSM_CHANGES, 1
                RBRA    TB_FAIL, !C             ; item 256 changed
                MOVE    10, R12
                MOVE    1, R9
                RSUB    M2M$SET_SETTING, 1
                RSUB    ROSM_CHANGES, 1
                RBRA    TB_FAIL, C              ; restored: no change

                MOVE    0x600D, R0              ; all steps passed
                RBRA    TB_END, 1

TB_FAIL         MOVE    0xBAD0, R0              ; 0xBAD0 + failing step
                ADD     R12, R0
TB_END          MOVE    M2M$CFD_ADDR, R1
                MOVE    0, @R1
                MOVE    M2M$CFD_DATA, R1
                MOVE    R0, @R1
                HALT

; The settings file: it is read from TB_BYTES and written to TB_SAVED
TB_FSEEK        INCRB
                MOVE    TB_POS, R0
                MOVE    0, @R0
                XOR     R9, R9
                DECRB
                RET

TB_FREAD        INCRB
                MOVE    TB_POS, R0
                MOVE    TB_BYTES, R1
                ADD     @R0, R1
                ADD     1, @R0
                MOVE    @R1, R9
                XOR     R10, R10
                DECRB
                RET

TB_FWRITE       INCRB
                MOVE    TB_POS, R0
                MOVE    TB_SAVED, R1
                ADD     @R0, R1
                ADD     1, @R0
                MOVE    R9, @R1
                XOR     R9, R9
                DECRB
                RET

TB_FFLUSH       XOR     R9, R9
                RET

RMB$DIRTY                                       ; there are no remembered files
VD_ACTIVE       AND     0xFFFB, SR              ; and no virtual drives
RMB$WRITE
RMB$SAVED
SC$SAVE_LATER
VD_DRV_READ     RET
SDG$BEGIN       RET                             ; see sd_guard_test.py
SDG_F_SAVE      .EQU 0x0020

; the routines under test need FATAL and their strings
FATAL           MOVE    0xBADF, R0
                RBRA    TB_END, 1
OPTM_FLAGS      .EQU 0                          ; the menu has 512 lines
OPTM_ACTION     .EQU 0x0800                     ; the tables of config.vhd are
                                                ; all 0: every line is a setting
ERR_FATAL_TG    .ASCII_W "M2M$GET_SETTING: Illegal index"
ERR_FATAL_TS    .ASCII_W "M2M$SET_SETTING: Illegal index"
ERR_FATAL_ROSMR .DW     0
ERR_FATAL_ROSMC .DW     0
ERR_FATAL_ROSMS .DW     0
ERR_FATAL_ROSMW .DW     0
ERR_FATAL_ROSMF .DW     0
LOG_STR_CFG_NO  .DW     0
LOG_STR_CFG_REM .DW     0

; menu items that are set: at the edges of the banks, and the very last item
TB_IDX          .DW     0, 15, 16, 255, 256, 300, 511, 0xFFFF

; ----------------------------------------------------------------------------
; Code under test, the settings file (TB_SIZES, TB_BYTES) and the variables
; ----------------------------------------------------------------------------

#include "menu_bits_code.asm"

                .ORG    0x8000

OPTM_ICOUNT     .BLOCK 1
ROSM_FORCE      .BLOCK 1
SDG_FLAGS       .BLOCK 1
TB_POS          .BLOCK 1                        ; position in the settings file
TB_SAVED        .BLOCK 513                      ; what ROSM_SAVE writes
#include "menu_bits_vars.asm"

                .ORG    0xFEE0
#include "../main_vars.asm"
