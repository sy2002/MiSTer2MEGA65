; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Keyboard controller (expects low-active keys in the QNICE register)
;
; The basic idea is: A key first has to be released until it can be counted
; as pressed again.
;
; The exception are cursor up and cursor down: They repeat while they are
; held down (typematic repeat). The repeat is timed with the cycle counter of
; QNICE, so its speed does not depend on how fast the caller loops.
;
; originally made for gbc4mega65 by sy2002 in 2021
; adpoted for MiSTer2MEGA65 by sy2002 in 2021 and licensed under GPL v3
; ****************************************************************************

; ----------------------------------------------------------------------------
; Repeat profiles for the typematic repeat
;
; First word: amount of intervals, then the intervals. Interval 1 is the time
; from the key press to the first repeat, interval 2 the time to the second
; repeat and so on. The last interval is used for all further repeats.
;
; Unit: one count of IO$CYC_MID = 65536 cycles of 50 MHz = 1.31 ms
; ----------------------------------------------------------------------------

; Menus (KEYB$SCAN): first repeat after 0.3 s, then 20 repeats per second
KEYB_REP_STD    .DW     2
                .DW     229, 38

; File browser (KEYB$SCAN_ACC): starts like KEYB_REP_STD. After 1.5 s (24
; intervals of 38) the speed doubles every 0.75 s until it reaches 76 repeats
; per second after 2.9 s. Interval k of this phase is round(1 / (v x 1.31 ms))
; with v = 20.08 x 2 ^ (t / 0.75) and t = sum of the intervals of the phase
; before k in seconds, so it starts with one more 38. The phase ends before
; the first interval that would be 10 or less, and 10 is the last interval.
KEYB_REP_ACC    .DW     83
                .DW     229
                .DW     38, 38, 38, 38, 38, 38, 38, 38, 38, 38, 38, 38
                .DW     38, 38, 38, 38, 38, 38, 38, 38, 38, 38, 38, 38
                .DW     38, 36, 35, 33, 32, 31, 30, 29, 28, 27, 26, 25
                .DW     24, 24, 23, 22, 22, 21, 21, 20, 20, 19, 19, 18
                .DW     18, 17, 17, 17, 16, 16, 16, 16, 15, 15, 15, 14
                .DW     14, 14, 14, 13, 13, 13, 13, 13, 12, 12, 12, 12
                .DW     12, 12, 11, 11, 11, 11, 11, 11, 11, 10

; call this before working with this library
KEYB$INIT       INCRB
                MOVE    KEYB_PRESSED, R0        ; high active: all keys count
                MOVE    0xFFFF, @R0             ; as pressed, so that a key..
                MOVE    KEYB_NEWKEYS, R0        ; ..held right now is not new
                MOVE    0, @R0                  ; high active, i.e. no keys
                MOVE    KEYB_CDN_T, R0
                MOVE    0, @R0++
                MOVE    0, @R0++
                MOVE    0, @R0++
                MOVE    0, @R0
                DECRB
                RET

; perform one scan iteration; meant to be called repeatedly
;
; KEYB$SCAN:     cursor up/down repeat with KEYB_REP_STD (constant speed)
; KEYB$SCAN_ACC: cursor up/down repeat with KEYB_REP_ACC (accelerates)
;
; The profile belongs to the call and not to the key: A key that stays held
; while the caller changes repeats with the profile of the new caller.
;
; Input/Output: none; all registers stay unchanged
KEYB$SCAN       INCRB
                MOVE    KEYB_REP_STD, R7        ; R7: repeat profile
                RBRA    _KEYB_SCAN, 1

KEYB$SCAN_ACC   INCRB
                MOVE    KEYB_REP_ACC, R7        ; R7: repeat profile

_KEYB_SCAN      MOVE    M2M$KEYBOARD, R0        ; R0: keyboard status
                MOVE    @R0, R0
                NOT     R0, R0                  ; convert to high-active

                MOVE    KEYB_PRESSED, R1        ; R1 points to PRESSED
                MOVE    KEYB_NEWKEYS, R2        ; R2 points to NEWKEYS

                ; keys need to be released first to count as new keys again
                NOT     @R1, R3
                AND     R0, R3
                OR      R3, @R2

                ; store currently pressed keys
                MOVE    R0, @R1

                ; typematic repeat for up/down cursor keys
                ; (only inside QNICE as the core does its own thing)
                MOVE    M2M$KEY_DOWN, R4        ; handle cursor down
                MOVE    KEYB_CDN_T, R5
                RSUB    _KEYB_TYPEMATIC, 1
                MOVE    M2M$KEY_UP, R4          ; handle cursor up
                MOVE    KEYB_CUP_T, R5
                RSUB    _KEYB_TYPEMATIC, 1

                DECRB
                RET

; returns new key in R8
KEYB$GETKEY     INCRB

                MOVE    1, R0                   ; R0: key scanner
                MOVE    KEYB_NEWKEYS, R1        ; R1: list of new keys

_KEYB_GK_LOOP   MOVE    @R1, R2                 ; scan at current R0 pos.
                AND     R0, R2
                RBRA    _KEYBGK_RET_R2, !Z      ; key found? return it
                AND     0xFFFD, SR              ; no: clear X-flag, shift in 0
                SHL     1, R0                   ; move "scanner"
                RBRA    _KEYB_GK_LOOP, !Z       ; loop if not yet done
                RBRA    _KEYBGK_RET_0, 1        ; return 0, if nothing found

_KEYBGK_RET_R2  MOVE    R2, R8                  ; return new key
                NOT     R2, R2
                AND     R2, @R1                 ; unmark this key as new
                RBRA    _KEYBGK_RET, 1

_KEYBGK_RET_0   MOVE    0, R8
_KEYBGK_RET     DECRB
                RET

; internal helper function for typematic repeat; it works in the register
; bank of _KEYB_SCAN
; R0: currently pressed keys (high-active)
; R2: pointer to NEWKEYS
; R4: key code of key that shall be handled
; R5: pointer to the _T variable of the key (its _N variable follows)
; R7: repeat profile
; changes R1, R3 and R6
_KEYB_TYPEMATIC MOVE    R5, R6
                ADD     1, R6                   ; R6: pointer to _N
                MOVE    R0, R3
                AND     R4, R3                  ; to-be-handled key pressed?
                RBRA    _KEYB_TYPEM_P, !Z       ; yes
                MOVE    0, @R6                  ; no: key is not held
                RET

_KEYB_TYPEM_P   MOVE    IO$CYC_MID, R3
                MOVE    @R3, R3                 ; R3: now
                MOVE    @R6, R1                 ; R1: number of the interval
                RBRA    _KEYB_TYPEM_W, !Z       ; an interval is running
                MOVE    1, @R6                  ; key went down: interval 1..
                MOVE    R3, @R5                 ; ..starts now
                RET

_KEYB_TYPEM_W   CMP     R1, @R7                 ; number > amount of intervals?
                RBRA    _KEYB_TYPEM_I, !N       ; no
                MOVE    @R7, R1                 ; yes: use the last interval
_KEYB_TYPEM_I   ADD     R7, R1                  ; R1: pointer to the interval
                SUB     @R5, R3                 ; R3: time since the last step
                CMP     @R1, R3                 ; interval > time?
                RBRA    _KEYB_TYPEM_RET, N      ; yes: not yet

                OR      R4, @R2                 ; no: key counts as new again
                ADD     R3, @R5                 ; this step happened now
                CMP     @R7, @R6                ; amount of intervals > number?
                RBRA    _KEYB_TYPEM_RET, !N     ; no: stay at this interval
                ADD     1, @R6                  ; yes: next interval

_KEYB_TYPEM_RET RET
