; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for LOAD_IMAGE in shell.asm, which copies a disk image from the
; SD card into the buffer of a virtual drive, or a ROM into its device.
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
                MOVE    TB_NAME, R8
                MOVE    TB_FILE, @R8
                XOR     R0, R0
TB_TYPE         MOVE    TB_PREP_R8, R1
                MOVE    0, @R1
                MOVE    TB_PREP_R9, R1
                MOVE    R0, @R1
                RSUB    TB_LOAD, 1
                ADD     1, R0
                CMP     4, R0
                RBRA    TB_TYPE, !Z

                ; The core refuses another file: error code and message. The
                ; file handle of the drive still belongs to the first file.
                MOVE    TB_NAME, R8
                MOVE    TB_FILE_BAD, @R8
                MOVE    TB_PREP_R8, R1
                MOVE    0x0017, @R1
                MOVE    TB_PREP_R9, R1
                MOVE    0x4321, @R1
                RSUB    TB_LOAD, 1

                ; The same with a ROM: the core refuses it, then it accepts it
                MOVE    TB_MODE, R1
                MOVE    1, @R1
                RSUB    TB_LOAD, 1
                MOVE    TB_PREP_R8, R1
                MOVE    0, @R1
                MOVE    TB_NAME, R8
                MOVE    TB_FILE, @R8
                RSUB    TB_LOAD, 1

                ; The same for a ROM without a control register
                MOVE    TB_PLAIN, R1
                MOVE    1, @R1
                RSUB    TB_LOAD, 1
                MOVE    TB_PLAIN, R1
                MOVE    0, @R1

                ; A core that has to drop the ROM before it looks at the file:
                ; PREP_LOAD_IMAGE sets the state "loading" itself
                MOVE    TB_PREP_DROP, R1
                MOVE    1, @R1
                MOVE    TB_PREP_R8, R1
                MOVE    0x0017, @R1
                RSUB    TB_LOAD, 1

                SYSCALL(exit, 1)

; Clear the device, load the file and print the results of LOAD_IMAGE, the
; number of characters that arrived in the device, and the size and the position
; in the file handle of the drive
TB_LOAD         SYSCALL(enter, 1)
                MOVE    M2M$RAMROM_DATA, R8
                MOVE    0x1000, R9
                MOVE    0xFFFF, R10
                SYSCALL(memset, 1)

                XOR     R8, R8                  ; drive 0
                MOVE    TB_NAME, R9
                MOVE    @R9, R9
                MOVE    TB_MODE, R10            ; 0 = virtual drive, 1 = ROM
                MOVE    @R10, R10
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

                ; The file handle of the drive: size and position
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    TB_FH, R8
                ADD     FAT32$FDH_SIZE_LO, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    TB_FH, R8
                ADD     FAT32$FDH_ACCESS_LO, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

TB_FILE         .ASCII_W "TEST.IMG"
TB_FILE_BAD     .ASCII_W "BAD.IMG"
TB_BLANK        .ASCII_W " "
TB_CSR          .ASCII_W "CSR "

; ----------------------------------------------------------------------------
; Code under test and what it needs
; ----------------------------------------------------------------------------

#include "load_image.asm"

PREP_LOAD_IMAGE MOVE    TB_PREP_DROP, R9
                CMP     0, @R9
                RBRA    TB_PREP, Z
                MOVE    0x0105, R8              ; the device of the ROM
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    CRTROM_CSR_ST_LDNG, R10
                RSUB    CRTROM_CSR_W, 1
TB_PREP         MOVE    TB_PREP_R9, R9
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
SDG$BEGIN       RET                             ; no reset of the SD card..
SDG$CHECK
SDG$WAS_RESET   AND     0xFFFB, SR              ; ..controller: sd_guard_test.py
                RET

; The control register of a ROM: "CSR <device> <value> <first word in there>"
CRTROM_CSR_W    SYSCALL(enter, 1)
                MOVE    R8, R0
                CMP     CRTROM_CSR_STATUS, R9
                RBRA    FATAL, !Z
                MOVE    TB_CSR, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                MOVE    TB_BLANK, R8
                SYSCALL(puts, 1)
                MOVE    M2M$RAMROM_DATA, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

CRTROM_HAS_CSR  INCRB                           ; Carry=0 for a plain ROM
                MOVE    TB_PLAIN, R0
                CMP     1, @R0
                RBRA    TB_HAS_CSR_0, Z
                OR      0x0004, SR
                RBRA    TB_HAS_CSR_RET, 1
TB_HAS_CSR_0    AND     0xFFFB, SR
TB_HAS_CSR_RET  DECRB
                RET

HANDLE_CRTROM_M XOR     R8, R8                  ; the parser accepts it
                XOR     R9, R9
                RET
FATAL           SYSCALL(puts, 1)
                HALT

ERR_FATAL_FNF   .ASCII_W "file not found\n"
ERR_FATAL_LOAD  .ASCII_W "read error\n"
LOG_STR_LOADOK  .DW 0
LOG_STR_ROMOK   .DW 0

VDRIVES_BUFS    .DW 0x0100
CRTROM_MAN_DEV  .DW 0x0105
CRTROM_MAN_4KS  .DW 0
HNDL_VD_FILES   .DW TB_FH
HNDL_RM_FILES   .DW TB_FH_ROM
SCR$OSM_M_DX    .DW 45
SCR$OSM_M_DY    .DW 36
SF_CONTEXT      .DW 0
SF_CONTEXT_DATA .DW 0

TB_MODE         .BLOCK 1
TB_PLAIN        .BLOCK 1                        ; 1: the ROM has no control register
TB_PREP_DROP    .BLOCK 1
TB_PREP_R8      .BLOCK 1
TB_PREP_R9      .BLOCK 1
TB_NAME         .BLOCK 1                        ; file for LOAD_IMAGE
TB_FH           .BLOCK FAT32$FDH_STRUCT_SIZE
TB_FH_ROM       .BLOCK FAT32$FDH_STRUCT_SIZE
_DIRBR_FH       .BLOCK FAT32$FDH_STRUCT_SIZE
SCRATCH_HEX     .BLOCK 5
SCRATCH_DWORD   .BLOCK 2
LOAD_IMAGE_TYPE .BLOCK 1
LOAD_IMAGE_NAME .BLOCK 1
HANDLE_DEV      .BLOCK FAT32$DEV_STRUCT_SIZE
