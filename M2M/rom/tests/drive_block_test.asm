; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Test program for HANDLE_DRV_RD and HANDLE_DRV_WR in shell.asm, which move a
; block between the disk image in the RAM and the buffer inside of a drive.
;
; The drive is a model here. As in the hardware, it takes over a byte while the
; write enable and the acknowledge signal are both active. The disk image is in
; the plain RAM behind the address of the device window.
;
; drive_block_test.py cuts the two routines out of shell.asm, runs this program
; and judges what it prints:
;    python3 M2M/rom/tests/drive_block_test.py
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"
#include "../sysdef.asm"

                .ORG    0x8000

                ; The core reads a block: image to drive
                MOVE    IMAGE, R8
                MOVE    0x005A, R9
                RSUB    TB_FILL, 1
                XOR     R8, R8                  ; drive 0
                RSUB    HANDLE_DRV_RD, 1
                MOVE    STR_READ, R8
                SYSCALL(puts, 1)
                MOVE    BUFFER, R8
                MOVE    0x005A, R9
                RSUB    TB_COMPARE, 1
                MOVE    STR_WREN, R8
                SYSCALL(puts, 1)
                MOVE    WREN, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                ; The core changes the block and writes it: drive to image
                MOVE    BUFFER, R8
                MOVE    0x00C3, R9
                RSUB    TB_FILL, 1
                XOR     R8, R8
                RSUB    HANDLE_DRV_WR, 1
                MOVE    STR_WRITE, R8
                SYSCALL(puts, 1)
                MOVE    IMAGE, R8
                MOVE    0x00C3, R9
                RSUB    TB_COMPARE, 1
                MOVE    STR_BUFFER, R8          ; the drive keeps the block
                SYSCALL(puts, 1)
                MOVE    BUFFER, R8
                MOVE    0x00C3, R9
                RSUB    TB_COMPARE, 1
                SYSCALL(crlf, 1)
                SYSCALL(exit, 1)

; Fill the block at R8 with a pattern that depends on R9
TB_FILL         INCRB
                XOR     R0, R0
TB_FILL_NEXT    MOVE    R0, R1
                XOR     R9, R1
                MOVE    R1, @R8++
                ADD     1, R0
                CMP     SIZE, R0
                RBRA    TB_FILL_NEXT, !Z
                DECRB
                RET

; Print the number of bytes at R8 that do not have the pattern of R9
TB_COMPARE      INCRB
                XOR     R0, R0
                XOR     R2, R2
TB_COMP_NEXT    MOVE    R0, R1
                XOR     R9, R1
                CMP     @R8++, R1
                RBRA    TB_COMP_OK, Z
                ADD     1, R2
TB_COMP_OK      ADD     1, R0
                CMP     SIZE, R0
                RBRA    TB_COMP_NEXT, !Z
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                DECRB
                RET

SIZE            .EQU    0x0100
OFFSET          .EQU    0x0300
IMAGE           .EQU    0x7300                  ; window + OFFSET

STR_READ        .ASCII_W "READ: WRONG IN DRIVE "
STR_WREN        .ASCII_W " WRITE ENABLE "
STR_WRITE       .ASCII_W "WRITE: WRONG IN IMAGE "
STR_BUFFER      .ASCII_W " WRONG IN DRIVE "

; ----------------------------------------------------------------------------
; The model of the drive instead of the routines of vdrives.asm
; ----------------------------------------------------------------------------

; Write R9 to the control and data register R8
VD_CAD_WRITE    INCRB
                MOVE    ADDRESS, R0
                CMP     VD_B_ADDR, R8
                RBRA    TB_CAD_STORE, Z
                MOVE    DATA, R0
                CMP     VD_B_DOUT, R8
                RBRA    TB_CAD_STORE, Z
                MOVE    WREN, R0
                CMP     VD_B_WREN, R8
                RBRA    TB_CAD_STORE, Z
                HALT
TB_CAD_STORE    MOVE    R9, @R0
                RSUB    TB_HARDWARE, 1
                DECRB
                RET

; Write R10 to the register R9 of the drive
VD_DRV_WRITE    INCRB
                CMP     VD_ACK, R9
                RBRA    TB_DRV_ACK, Z
                HALT
TB_DRV_ACK      MOVE    ACK, R0
                MOVE    R10, @R0
                RSUB    TB_HARDWARE, 1
                DECRB
                RET

; Read the register R9 of the drive
VD_DRV_READ     INCRB
                CMP     VD_B_DIN, R9
                RBRA    TB_DRV_DIN, !Z
                MOVE    ADDRESS, R0
                MOVE    BUFFER, R8
                ADD     @R0, R8
                MOVE    @R8, R8
                RBRA    TB_DRV_RET, 1
TB_DRV_DIN      MOVE    SIZE, R8
                CMP     VD_SIZEB, R9
                RBRA    TB_DRV_RET, Z
                MOVE    OFFSET, R8
                CMP     VD_4K_OFFS, R9
                RBRA    TB_DRV_RET, Z
                XOR     R8, R8                  ; window 0
TB_DRV_RET      DECRB
                RET

; While write enable and acknowledge are active, the drive takes over the data
TB_HARDWARE     INCRB
                MOVE    WREN, R0
                CMP     0, @R0
                RBRA    TB_HW_RET, Z
                MOVE    ACK, R0
                CMP     0, @R0
                RBRA    TB_HW_RET, Z
                MOVE    ADDRESS, R0
                MOVE    BUFFER, R1
                ADD     @R0, R1
                MOVE    DATA, R0
                MOVE    @R0, @R1
TB_HW_RET       DECRB
                RET

; ----------------------------------------------------------------------------
; Code under test and the variables
; ----------------------------------------------------------------------------

#include "drive_block_code.asm"

VDRIVES_BUFS    .DW 0x0100

ADDRESS         .BLOCK 1
DATA            .BLOCK 1
WREN            .BLOCK 1
ACK             .BLOCK 1
BUFFER          .BLOCK 256
