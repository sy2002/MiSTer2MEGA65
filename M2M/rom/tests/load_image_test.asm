; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for LOAD_IMAGE in shell.asm, which copies a disk image from the
; SD card into the buffer of a virtual drive.
;
; The file system is the real one of the Monitor. Behind the address of the
; device window there is plain RAM, and the files are smaller than one window.
; Everything that draws on the screen does nothing.
;
; load_image_test.py cuts LOAD_IMAGE out of shell.asm, builds the SD card, runs
; this program and judges what it prints:
;    python3 M2M/rom/tests/load_image_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                MOVE    HANDLE_DEV, R8          ; mount the SD card
                MOVE    0, @R8
                MOVE    1, R9
                SYSCALL(f32_mnt_sd, 1)
                MOVE    R9, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                ; Load the same file with each image type. The type and the
                ; error code are what PREP_LOAD_IMAGE of the core returns.
                XOR     R0, R0
TB_TYPE         MOVE    TB_PREP_R8, R1
                MOVE    0, @R1
                MOVE    TB_PREP_R9, R1
                MOVE    R0, @R1
                RSUB    TB_LOAD, 1
                ADD     1, R0
                CMP     4, R0
                RBRA    TB_TYPE, !Z

                ; The core refuses the file: error code and message
                MOVE    TB_PREP_R8, R1
                MOVE    0x0017, @R1
                MOVE    TB_PREP_R9, R1
                MOVE    0x4321, @R1
                RSUB    TB_LOAD, 1

                SYSCALL(exit, 1)

; Clear the device, load the file and print the results of LOAD_IMAGE and the
; number of characters that arrived in the device
TB_LOAD         SYSCALL(enter, 1)
                MOVE    M2M$RAMROM_DATA, R8
                MOVE    0x1000, R9
                MOVE    0xFFFF, R10
                SYSCALL(memset, 1)

                XOR     R8, R8                  ; drive 0
                MOVE    TB_FILE, R9
                XOR     R10, R10                ; 0 = virtual drive
                RSUB    LOAD_IMAGE, 1
                MOVE    R9, R0

                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)

                XOR     R8, R8                  ; the file contains 0, 1, ...
                MOVE    M2M$RAMROM_DATA, R1     ; ..255, 0, 1, ...
TB_COUNT        MOVE    R8, R2
                AND     0x00FF, R2
                CMP     R2, @R1++
                RBRA    TB_COUNTED, !Z
                ADD     1, R8
                RBRA    TB_COUNT, 1
TB_COUNTED      SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

TB_FILE         .ASCII_W "TEST.IMG"
TB_BLANK        .ASCII_W " "

; ----------------------------------------------------------------------------
; Code under test and what it needs
; ----------------------------------------------------------------------------

#include "load_image.asm"

PREP_LOAD_IMAGE MOVE    TB_PREP_R9, R9
                MOVE    @R9, R9
                MOVE    TB_PREP_R8, R8
                MOVE    @R8, R8
                RET

SCR$PRINTSTRXY  RET
SCR$PRINTSTR    RET
SCR$GOTOXY      RET
SAVE_DEVSEL     RET
RESTORE_DEVSEL  RET
FRAME_FULLSCR   RET
CRTROM_CSR_W    HALT                            ; only for ROMs
HANDLE_CRTROM_M HALT
FATAL           SYSCALL(puts, 1)
                HALT

ERR_FATAL_FNF   .ASCII_W "file not found\n"
ERR_FATAL_LOAD  .ASCII_W "read error\n"
LOG_STR_LOADOK  .DW 0
LOG_STR_ROMOK   .DW 0

CRTROM_CSR_STATUS  .EQU 0
CRTROM_CSR_ST_LDNG .EQU 0
CRTROM_CSR_ST_ERR  .EQU 0

VDRIVES_BUFS    .DW 0x0100
CRTROM_MAN_DEV  .DW 0
CRTROM_MAN_4KS  .DW 0
HNDL_VD_FILES   .DW TB_FH
HNDL_RM_FILES   .DW 0
SCR$OSM_M_DX    .DW 45
SCR$OSM_M_DY    .DW 36
SF_CONTEXT      .DW 0
SF_CONTEXT_DATA .DW 0

TB_PREP_R8      .BLOCK 1
TB_PREP_R9      .BLOCK 1
TB_FH           .BLOCK FAT32$FDH_STRUCT_SIZE
SCRATCH_HEX     .BLOCK 5
SCRATCH_DWORD   .BLOCK 2
LOAD_IMAGE_TYPE .BLOCK 1
HANDLE_DEV      .BLOCK FAT32$DEV_STRUCT_SIZE
