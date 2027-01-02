; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; String ROM: message strings that are stored outside of the firmware ROM
;
; QNICE needs one 16-bit word per character, and the firmware ROM has only
; 28672 words. So in a release build make_rom.sh moves the strings between
;
;       ;STRROM_BEGIN
;       ...
;       ;STRROM_END
;
; into a block RAM of their own, the device M2M$STRROM, and leaves one word per
; label in the table at the end of this file: the position of the string. The
; label is the address of this word, a handle and not a pointer. STRROM$OPEN
; turns a handle into a pointer. The routines that print (IO$PUTS, LOG_STR,
; SCR$PRINTSTR, FATAL) do this by themselves, everything else needs a pointer.
;
; The string ROM is used in release builds only. If RELEASE is not defined,
; then the firmware runs in RAM and the puts of the QNICE Monitor in ROM does
; not know about handles. The STRROM_TABLE marker below is therefore part of
; release builds only, and without it all strings stay ordinary strings.
;
; Rules for the text between the markers (make_rom.sh stops when one is broken):
;
; * Only labels, .ASCII_W, .ASCII_P, comments and empty lines
; * The last string of a section ends with an .ASCII_W
; * A line has at most 200 characters, and a string with its zero terminator
;   has to fit into one 4k window
; * No backslash in front of a backslash or of a double quote: the assembler
;   has no encoding for that
;
; A handle that ends up in code that needs a pointer (strlen, strcpy, strcmp,
; M2M$CHK_EXT, M2M$RPL_S, OPTM_LIVE_TEXT, SC$MSG_ADD, ...) assembles without an
; error and prints garbage. M2M/rom/tests/strrom_test.py checks each use.
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

; ----------------------------------------------------------------------------
; STRROM$OPEN
;
; If R8 is a handle, select the string ROM and return the address of the
; string in the 4k window. Any other value is returned unchanged (an ordinary
; pointer). The device and the window of the caller are pushed on the stack,
; so each STRROM$OPEN needs exactly one STRROM$CLOSE at the same stack level.
;
; Code that selects another device in between has to select the string ROM
; again before it reads on (SAVE_DEVSEL and RESTORE_DEVSEL).
; The status flags stay unchanged: IO$PUTS needs to preserve Carry and
; Overflow for its caller.
;
; Input:  R8: string pointer or string ROM handle
; Output: R8: string pointer, valid until STRROM$CLOSE
;         Two words are added to the stack
; ----------------------------------------------------------------------------

STRROM$OPEN     INCRB
                MOVE    SR, R4                  ; R4: flags of the caller
                MOVE    @SP++, R0               ; R0: return address

                MOVE    M2M$RAMROM_DEV, R1      ; remember the selection of..
                MOVE    @R1, @--SP              ; ..the caller on the stack
                MOVE    M2M$RAMROM_4KWIN, R2
                MOVE    @R2, @--SP

                CMP     STRROM$TAB, R8          ; handles point into the table
                RBRA    _STRROM$O_RET, N        ; R8 < STRROM$TAB: pointer
                CMP     STRROM$TAB_END, R8
                RBRA    _STRROM$O_RET, !N       ; R8 >= STRROM$TAB_END: ptr.

                MOVE    @R8, R8                 ; R8: position in string ROM
                MOVE    M2M$STRROM, @R1
                MOVE    R8, R3                  ; window = position / 4096
                AND     0xFFFB, SR              ; SHR shifts in the Carry flag
                SHR     12, R3
                MOVE    R3, @R2
                AND     0x0FFF, R8              ; address inside the window
                ADD     M2M$RAMROM_DATA, R8

_STRROM$O_RET   MOVE    R0, @--SP               ; return address
                MOVE    R4, SR                  ; flags as on entry
                DECRB
                RET

; ----------------------------------------------------------------------------
; STRROM$CLOSE
;
; Selects the device and the 4k window that were active when the matching
; STRROM$OPEN was called.
;
; Input:  The two words that STRROM$OPEN added to the stack
; Output: None; no registers are changed, Carry and Overflow are preserved
; ----------------------------------------------------------------------------

STRROM$CLOSE    INCRB
                MOVE    @SP++, R0               ; R0: return address
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    @SP++, @R1
                MOVE    M2M$RAMROM_DEV, R1
                MOVE    @SP++, @R1
                MOVE    R0, @--SP               ; return address
                DECRB
                RET

; ----------------------------------------------------------------------------
; Table of the string ROM strings
;
; make_rom.sh inserts one line per string after the marker comment:
;
;       <label> .DW <position of the string in the string ROM>
;
; Keep the lines below together and in this order.
; ----------------------------------------------------------------------------

STRROM$TAB
#ifdef RELEASE
;STRROM_TABLE
#endif
STRROM$TAB_END
