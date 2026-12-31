; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Guard of the SD card: a file is only written to the card that it came from
;
; A mounted disk image and the settings file keep a file handle with the place
; of the file on the card. If the user exchanges the card, the handle still
; points to this place, and a write would destroy what the new card has there.
; The hardware does not prevent it: the SD card controller starts a new card
; by itself and repeats the write.
;
; There are two signs of another card:
;
; * The active slot has changed: HANDLE_IO sees it, or the user has pressed F1
;   or F3 in the file browser.
; * The card in the same slot is another one. Nobody can exchange a card within
;   a quarter of a second. So after a longer time without an access to the card,
;   SDG_BLOCK compares a checksum of the card before it does anything else.
;
; When the card is gone, SDG$LOST increments VD_SDGEN and sets SD_CHANGED until
; the next card is mounted (SDG$MOUNT). VD_NXT_INFO remembers the VD_SDGEN of
; each mounted disk image. A drive with an older number has lost its card and
; never writes again. If it has no unsaved data, HANDLE_IO unmounts it. If it has
; some, then SDG$TELL tells the user first.
;
; The checksum contains the sectors "volume id" and "FSInfo" and the first sector
; of the root folder: serial number and size of the volume, amount of free space,
; and the first files with their times. The firmware never writes any of these
; sectors. So the checksum tells two cards apart, and it changes when a computer
; adds, deletes or enlarges a file.
;
; It does not notice everything that a computer can do with the same card. If a
; file in a folder is edited in place, or replaced by another file of the same size
; (all D64 images have the same size), these three sectors can stay as they were.
; Then a drive that still has its disk image writes it over the new content. So the
; rule for the user is: a card that was in a computer needs a new mount.
;
; We do not use the card detection of the slots, because the one below the
; trapdoor does not work on R3.
;
; A core that keeps file handles of its own finds the rule for them at
; HANDLE_CORE_IO in CORE/m2m-rom/m2m-rom.asm.
;
; The guard needs the routines of the Monitor for the SD card. A firmware that
; runs in RAM cannot call them, there only a change of the slot is noticed.
;
; done by sy2002 in 2026 and licensed under GPL v3
; ****************************************************************************

SDG_LIMIT       .EQU 191                        ; IO$CYC_MID: 0.25 seconds
SDG_ERR_CARD    .EQU 0xEE40                     ; error code: another SD card
SDG_ERR_LATE    .EQU 0xEE41                     ; error code: not written, see
                                                ; SDG_BLOCK
SDG_NO_INDEX    .EQU 0x0201                     ; FAT32$FDH_INDEX: behind the..
                                                ; ..sector, see _SDG_DROP

; Flags in SDG_FLAGS
SDG_F_OLD       .EQU 0x0001                     ; the last access is too long ago
SDG_F_DROP      .EQU 0x0002                     ; a sector was not written: the
                                                ; write-back has to start again
SDG_F_CFG       .EQU 0x0004                     ; the card of the settings file
                                                ; is gone
SDG_F_SLOW      .EQU 0x0008                     ; a sector was not written, so..
                                                ; ..FLUSH_CACHE writes complete..
                                                ; ..sectors until it is done
SDG_F_RESET     .EQU 0x0010                     ; the SD card controller got a..
                                                ; ..reset, see SDG$BEGIN
SDG_F_SAVE      .EQU 0x0020                     ; ROSM_SAVE is running, see..
                                                ; ..SDG_BLOCK

; ----------------------------------------------------------------------------
; SDG$BEGIN and SDG$WAS_RESET: Are the bytes from the SD card right?
;
; If the slot changes and comes back at once, for example because somebody touches a
; card, nobody sees the change. But sdmux.vhd resets the SD card controller, and it
; starts the card again. Until it is ready, a command has no effect, and each byte of
; the sector buffer reads as the first one. There is no error. So a part of a file is
; wrong, or an entry of the FAT or of a folder, and then a file is at a wrong place.
;
; The reset clears the registers with the number of the sector, and no file has
; sector 0: this is its trace. The next command overwrites the trace, so SDG_BLOCK
; looks at it before and remembers it in SDG_F_RESET.
;
; Call SDG$BEGIN before you read something that has to be right as a whole, and
; SDG$WAS_RESET when you have used the last byte of it. If there was a reset, start
; again. SDG_BLOCK writes nothing between a reset and the next SDG$BEGIN. If a drive
; is saving while somebody else calls SDG$BEGIN, its write-back starts again.
;
; Output: SDG$WAS_RESET: Carry=1: there was a reset since SDG$BEGIN, else Carry=0
;         All registers stay unchanged
; ----------------------------------------------------------------------------

SDG$BEGIN       SYSCALL(enter, 1)
                RSUB    SDG$WAS_RESET, 1
                RBRA    _SDGBE_1, !C
                MOVE    SDG_FLAGS, R0
                AND     0xFFEF, @R0             ; delete SDG_F_RESET
                OR      SDG_F_DROP, @R0
#ifdef RELEASE
                MOVE    HANDLE_DEV, R11
                CMP     0, @R11                 ; mounted?
                RSUB    _SDG_DROP, !Z
#endif
_SDGBE_1        MOVE    IO$SD_ADDR_HI, R0       ; the next trace can be seen
                MOVE    0xFFFF, @R0
                SYSCALL(leave, 1)
                RET

SDG$WAS_RESET   INCRB
                MOVE    SDG_FLAGS, R0
                RSUB    _SDG_TRACE, 1
                RBRA    _SDGWR_1, !C
                OR      SDG_F_RESET, @R0
_SDGWR_1        MOVE    @R0, R0
                AND     SDG_F_RESET, R0
                RBRA    _SDGTR_C0, Z
_SDGTR_C1       DECRB
                OR      0x0004, SR              ; set Carry
                RET

; Is the trace of a reset there? Behind a mount that has failed it means nothing: the
; mount reads sector 0.
; Output: Carry=1: yes, else Carry=0; all registers stay unchanged
_SDG_TRACE      INCRB
                MOVE    IO$SD_ADDR_LO, R0
                MOVE    IO$SD_ADDR_HI, R1
                MOVE    @R0, R0
                OR      @R1, R0
                RBRA    _SDGTR_C1, Z
_SDGTR_C0       DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET

; ----------------------------------------------------------------------------
; SDG$MOUNT: Mount the SD card in the active slot for the drives, the
; cartridges and ROMs, and the file browser
;
; After an error, HANDLE_DEV counts as not mounted, and nobody can read or write
; through it, although f32_mnt_sd leaves its own functions in there: the guard comes
; back. The old owner of the sector buffer stays, see SDG$AGAIN.
;
; Input:  None
; Output: R8: HANDLE_DEV
;         R9: 0=OK, otherwise error code of f32_mnt_sd
; ----------------------------------------------------------------------------

SDG$MOUNT       INCRB
                MOVE    M2M$CSR, R0             ; this slot from now on
                MOVE    @R0, R0
                AND     M2M$CSR_SD_ACTIVE, R0
                MOVE    SD_ACTIVE, R1
                MOVE    R0, @R1
                MOVE    SD_CHANGED, R0
                MOVE    0, @R0
                MOVE    VD_SDGEN, R0            ; all that is remembered about
                ADD     1, @R0                  ; the former card is void

_SDGM_MOUNT     MOVE    HANDLE_DEV, R8
                MOVE    1, R9                   ; partition #1 hardcoded
                SYSCALL(f32_mnt_sd, 1)
                RSUB    RMB$ROOT, 1             ; path of the root folder
                CMP     0, R9
                RBRA    _SDGM_OK, Z
                MOVE    0, @R8                  ; not mounted
#ifdef RELEASE
                RSUB    _SDG_FUNCTIONS, 1
#endif
                RBRA    _SDGM_RET, 1
_SDGM_OK        RSUB    _SDG_TRACE, 1           ; a reset? then the numbers..
                RBRA    _SDGM_MOUNT, C          ; ..of the volume can be wrong
                RSUB    SDG$INSTALL, 1
#ifdef RELEASE
                ; Is it still the card with the settings file?
                MOVE    CONFIG_FILE, R0
                CMP     0, @R0                  ; no settings file
                RBRA    _SDGM_RET, Z
                MOVE    CONFIG_DEVH, R0
                CMP     @R0, @R8                ; first word of the checksum
                RBRA    _SDGM_CFG, !Z
                ADD     FAT32$DEV_PARTITION, R0 ; and the second one
                MOVE    R8, R1
                ADD     FAT32$DEV_PARTITION, R1
                CMP     @R0, @R1
                RBRA    _SDGM_RET, Z
_SDGM_CFG       MOVE    SDG_FLAGS, R0
                OR      SDG_F_CFG, @R0
#endif
_SDGM_RET       DECRB
                RET

#ifdef RELEASE

; ----------------------------------------------------------------------------
; SDG$AGAIN: Mount the same SD card again
;
; After an error the SD card controller ignores all commands until a mount
; resets it. If the card is still the one from before the error, then nothing has
; changed for the drives and for the settings file. If it is another one, or if
; the slot has changed, this is like SDG$MOUNT.
;
; A card that has just failed may need more time than f32_mnt_sd gives it. Then the
; mount fails, but the card is not lost yet: we keep the old handle, and before the
; next access SDG_BLOCK compares the card. Without this, the drives would have lost
; their card for SDG$HAS_CARD, and FLUSH_CACHE would never write their data.
;
; Call it right after the error, without a HANDLE_IO in between, and take the sector
; buffer away from its owner before (_RMBA_SD in remember.asm): what is in it is
; lost, and FLUSH_CACHE has to notice it after a mount that fails, too. SDG_BLOCK
; would stop these bytes as well, because it has to compare the card before it writes,
; but only at the end of the sector. And it has to compare the card in any case: there
; can be another one in the slot now that is not FAT32.
;
; Input:  None
; Output: R8: HANDLE_DEV
;         R9: 0=OK, otherwise error code of f32_mnt_sd
; ----------------------------------------------------------------------------

SDG$AGAIN       INCRB
                MOVE    HANDLE_DEV, R0
                MOVE    @R0, R1                 ; R1, R2: checksum of the card
                ADD     FAT32$DEV_PARTITION, R0
                MOVE    @R0, R2
                MOVE    VD_SDGEN, R3            ; R3: number of the card: the..
                MOVE    @R3, R3                 ; ..one before the error, see..
                MOVE    SD_CHANGED, R0          ; ..SDG$LOST
                SUB     @R0, R3
                MOVE    SD_ACTIVE, R4
                MOVE    @R4, R4                 ; R4: slot of the card

                RSUB    SDG$MOUNT, 1
                MOVE    SD_ACTIVE, R0           ; in the same slot?
                CMP     @R0, R4
                RBRA    _SDGAG_RET, !Z
                CMP     0, R9
                RBRA    _SDGAG_FAILED, !Z
                CMP     @R8, R1                 ; the same card?
                RBRA    _SDGAG_RET, !Z
                MOVE    R8, R0
                ADD     FAT32$DEV_PARTITION, R0
                CMP     @R0, R2
                RBRA    _SDGAG_RET, !Z
_SDGAG_SAME     MOVE    VD_SDGEN, R0
                MOVE    R3, @R0

                ; The error has closed the settings file, too (SDG$LOST). It may
                ; stay open if it is on this card. Otherwise it is lost, and a
                ; mount that has failed did not look at this.
                MOVE    CONFIG_DEVH, R0
                CMP     @R0, R1
                RBRA    _SDGAG_RET, !Z
                ADD     FAT32$DEV_PARTITION, R0
                CMP     @R0, R2
                RBRA    _SDGAG_RET, !Z
                MOVE    SDG_FLAGS, R0
                AND     0xFFFB, @R0             ; delete SDG_F_CFG
_SDGAG_RET      DECRB
                RET

_SDGAG_FAILED   CMP     0, R1                   ; there was no card before
                RBRA    _SDGAG_RET, Z
                MOVE    R1, @R8                 ; the checksum of the old handle
                MOVE    R8, R0
                ADD     FAT32$DEV_PARTITION, R0
                MOVE    R2, @R0
                MOVE    R8, R0                  ; in the root folder, as after..
                ADD     FAT32$DEV_RD_1STCLUS_LO, R0     ; ..a mount (RMB$ROOT)
                MOVE    R8, R1
                ADD     FAT32$DEV_AD_1STCLUS_LO, R1
                MOVE    @R0++, @R1++
                MOVE    @R0, @R1
                MOVE    SDG_FLAGS, R0           ; compare the card first
                OR      SDG_F_OLD, @R0
                RBRA    _SDGAG_SAME, 1

#endif

; ----------------------------------------------------------------------------
; SDG$REFUSED: The core has refused a file. Was it because of the SD card?
;
; PREP_LOAD_IMAGE reads the file, but it cannot say that the SD card did not answer.
; After such an error the controller ignores all commands until a mount resets it, and
; for SDG_BLOCK the card is gone. Then one file that cannot be read would cost all
; drives their disks. So ask the controller, as _RMB_AUTO does, and mount the card
; again: if it is still the same one, the drives keep their disks.
;
; Call it right behind the refusal, without a HANDLE_IO in between: HANDLE_IO unmounts
; the drives that have lost their card. After an error the active folder is the root
; folder, and the file browser starts anew.
;
; Output: Carry=1: the SD card has failed, else Carry=0; all registers stay unchanged
; ----------------------------------------------------------------------------

SDG$REFUSED     SYSCALL(enter, 1)
#ifdef RELEASE
                RSUB    SD$WAIT_BUSY, 1         ; R8: error of the last command..
                CMP     0, R8                   ; ..or a timeout
                RBRA    _SDGR_NO, Z
                MOVE    HANDLE_DEV, R8          ; the sector buffer belongs to..
                ADD     FAT32$DEV_BUFFERED_FDH, R8      ; ..nobody, see SDG$AGAIN
                MOVE    0, @R8
                RSUB    SDG$AGAIN, 1
                RSUB    FB_RE_INIT, 1
                SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry
                RET
#endif
_SDGR_NO        SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry
                RET

; ----------------------------------------------------------------------------
; SDG$INSTALL: Guard a device handle from now on
;
; The FAT32 library reads and writes all sectors through two function pointers
; in the device handle: SDG_BLOCK takes their place. The checksum of the card
; goes into two words of the handle that the library only needs while it mounts
; the card. The first one is never zero, because the Shell takes a zero there
; for "not mounted".
;
; Input:  R8: device handle that f32_mnt_sd has filled without an error
; Output: All registers stay unchanged
; ----------------------------------------------------------------------------

SDG$INSTALL     SYSCALL(enter, 1)
#ifdef RELEASE
                MOVE    R8, R11
                RSUB    _SDG_SUM, 1             ; after an error this is 1 | 0,
                MOVE    R11, R0                 ; so the next check fails
                MOVE    R8, @R0                 ; FAT32$DEV_RESET
                ADD     FAT32$DEV_PARTITION, R0
                MOVE    R9, @R0
                MOVE    R11, R0                 ; the checksum has used the..
                ADD     FAT32$DEV_BUFFERED_FDH, R0      ; ..sector buffer, so it..
                MOVE    0, @R0                  ; ..belongs to nobody now
                MOVE    R11, R8
                RSUB    _SDG_FUNCTIONS, 1
                RSUB    _SDG_TOUCH, 1
#endif
                SYSCALL(leave, 1)
                RET

#ifdef RELEASE
; The functions of the guard for the device handle R8. All registers stay unchanged
_SDG_FUNCTIONS  INCRB
                MOVE    R8, R0
                ADD     FAT32$DEV_BLOCK_READ, R0
                MOVE    SDG_BLOCK, @R0++
                MOVE    SDG_BLOCK, @R0          ; FAT32$DEV_BLOCK_WRITE
                DECRB
                RET
#endif

; ----------------------------------------------------------------------------
; SDG$LOST: The SD card is gone
;
; Output: All registers stay unchanged
; ----------------------------------------------------------------------------

SDG$LOST        INCRB
                MOVE    SDG_FLAGS, R0           ; also for the settings file
                OR      SDG_F_CFG, @R0
                MOVE    SD_CHANGED, R0
                CMP     0, @R0                  ; known already?
                RBRA    _SDGL_RET, !Z
                MOVE    1, @R0
                MOVE    VD_SDGEN, R0
                ADD     1, @R0
_SDGL_RET       DECRB
                RET

; ----------------------------------------------------------------------------
; SDG$CHECK: Is the SD card of HANDLE_DEV still there?
;
; For the moment before the Shell relies on what it has read from the card a
; while ago, for example on the list of the file browser. If the card is gone,
; this calls SDG$LOST.
;
; Output: Carry=1: yes, else Carry=0; all registers stay unchanged
; ----------------------------------------------------------------------------

SDG$CHECK       SYSCALL(enter, 1)
                MOVE    HANDLE_DEV, R11
                CMP     0, @R11                 ; not mounted: nothing to lose
                RBRA    _SDGC_NO, Z
                RSUB    _SDG_SLOT, 1
                RBRA    _SDGC_GONE, !C
#ifdef RELEASE
                RSUB    SDG$WAS_RESET, 1        ; the check deletes the trace
                RSUB    _SDG_FRESH, 1
                RBRA    _SDGC_OK, C
                RSUB    _SDG_DROP, 1            ; the check needs the buffer
                RSUB    _SDG_SAME, 1
                RBRA    _SDGC_GONE, !C
#endif
_SDGC_OK        SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry
                RET
_SDGC_GONE      RSUB    SDG$LOST, 1
_SDGC_NO        SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry
                RET

; ----------------------------------------------------------------------------
; Parts of HANDLE_IO
; ----------------------------------------------------------------------------

; SDG$POLL: Call it in each round
; Output: All registers stay unchanged
SDG$POLL        SYSCALL(enter, 1)
#ifdef RELEASE
                RSUB    _SDG_FRESH, 1           ; before the counter wraps
#endif
                ; The card with the settings file is gone: they are not saved any
                ; more until the next start. ROSM_SAVE takes the settings file for
                ; missing when the first word of its handle is zero. The flag stays:
                ; right after the mount of another card, _SDG_FRESH would let a core
                ; read from there through CONFIG_DEVH. See SDG_BLOCK.
                MOVE    SDG_FLAGS, R0
                MOVE    @R0, R1
                AND     SDG_F_CFG, R1
                RBRA    _SDGP_RET, Z
                MOVE    CONFIG_FILE, R0
                CMP     0, @R0
                RBRA    _SDGP_RET, Z
                MOVE    0, @R0
                MOVE    LOG_STR_CFG_SDC, R8
                SYSCALL(puts, 1)
_SDGP_RET       SYSCALL(leave, 1)
                RET

; SDG$CORE: Call it behind HANDLE_CORE_IO. All files of HANDLE_DEV share one
; sector buffer, and a check of the card needs it. So if the core has left data of
; its own files there, write it now. The drives do not need this: their data is
; still in the RAM.
; Output: All registers stay unchanged
SDG$CORE        SYSCALL(enter, 1)
#ifdef RELEASE
                MOVE    HANDLE_DEV, R0
                CMP     0, @R0                  ; no SD card mounted
                RBRA    _SDGCO_RET, Z
                ADD     FAT32$DEV_BUFFERED_FDH, R0
                MOVE    @R0, R8                 ; R8: owner of the buffer
                RBRA    _SDGCO_RET, Z
                RSUB    _SDG_IS_DRIVE, 1
                RBRA    _SDGCO_RET, C
                SYSCALL(f32_fflush, 1)          ; does nothing without data
#endif
_SDGCO_RET      SYSCALL(leave, 1)
                RET

; SDG$CLEAN: Unmount the drives that have lost their SD card, so that the machine
; sees empty drives. SDG$TELL does it for the ones that have unsaved data.
; Output: All registers stay unchanged
SDG$CLEAN       SYSCALL(enter, 1)
                XOR     R0, R0                  ; R0: virtual drive
_SDGN_1         MOVE    VDRIVES_NUM, R1
                CMP     @R1, R0
                RBRA    _SDGN_RET, Z
                MOVE    R0, R8
                RSUB    SDG$HAS_CARD, 1
                RBRA    _SDGN_2, C
                MOVE    R0, R9
                RSUB    VD_DIRTY, 1
                RBRA    _SDGN_2, C
                RSUB    _SDG_UNMOUNT, 1
_SDGN_2         ADD     1, R0
                RBRA    _SDGN_1, 1
_SDGN_RET       SYSCALL(leave, 1)
                RET

; SDG$HAS_CARD: May this virtual drive write to the SD card?
; Input:  R8: drive number
; Output: Carry=1: yes, or it is empty
;         Carry=0: a disk image is mounted, but its card is gone
;         All registers stay unchanged
SDG$HAS_CARD    INCRB
                MOVE    R8, R0
                ADD     R0, R0
                ADD     R0, R0
                ADD     VD_NXT_INFO, R0
                CMP     0, @R0                  ; 0: nothing mounted
                RBRA    _SDGH_C1, Z
                MOVE    VD_SDGEN, R1
                CMP     @R1, @R0                ; still the same card?
                RBRA    _SDGH_C1, Z
                RSUB    VD_MOUNTED, 1
                RBRA    _SDGH_C0, C
                MOVE    0, @R0                  ; a reset has unmounted it
_SDGH_C1        DECRB
                OR      0x0004, SR              ; set Carry
                RET
_SDGH_C0        DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET

; Unmount the drive R8, whose SD card is gone. All registers stay unchanged
_SDG_UNMOUNT    SYSCALL(enter, 1)
                MOVE    R8, R0
                XOR     R9, R9                  ; size of the image = 0
                XOR     R10, R10
                XOR     R11, R11
                XOR     R12, R12
                RSUB    VD_STROBE_IM, 1
                MOVE    VD_CACHE_DIRTY, R9      ; there is nothing to save
                RSUB    VD_DRV_WRITE, 1
                MOVE    R0, R1
                ADD     R1, R1
                ADD     R1, R1
                ADD     VD_NXT_INFO, R1
                MOVE    0, @R1
                MOVE    LOG_SDG_GONE, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; SDG$TELL: Tell the user that unsaved data is lost
;
; If drives with unsaved data have lost their SD card, a window says so and waits
; for Space. Then the drives are unmounted. Every loop that waits until the
; drives have saved has to call this, because it would wait forever.
;
; Output: Carry=1: There was a window, or the firmware runs in RAM and has only
;                  unmounted the drives. The OSM is off
;         Carry=0: Nothing to tell
;         All registers stay unchanged
; ----------------------------------------------------------------------------

SDG$TELL        SYSCALL(enter, 1)
                XOR     R0, R0
                RSUB    _SDG_NEXT, 1
                RBRA    _SDGT_NO, !C            ; no such drive

#ifdef RELEASE
                RSUB    _WARN_KEYS_INIT, 1
                RSUB    SCR$OSM_OFF, 1
                RSUB    FRAME_FULLSCR, 1
                RSUB    SCR$CLRINNER, 1
                MOVE    WRN_SD_GONE, R8
                RSUB    SCR$PRINTSTR, 1
_SDGT_NAME      RSUB    _SDG_NAME, 1            ; the menu line of each drive
                ADD     1, R0
                RSUB    _SDG_NEXT, 1
                RBRA    _SDGT_NAME, C
                MOVE    WRN_SD_GONE_2, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    STR_SPACE, R8
                RSUB    SCR$PRINTSTR, 1
                RSUB    SCR$OSM_M_ON, 1
_SDGT_KEY       RSUB    HANDLE_IO, 1
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     M2M$KEY_SPACE, R8
                RBRA    _SDGT_KEY, !Z
                RSUB    _WARN_KEYS_DONE, 1
                RSUB    SCR$OSM_OFF, 1
                XOR     R0, R0
                RSUB    _SDG_NEXT, 1
                RBRA    _SDGT_YES, !C           ; a reset was faster
#endif
_SDGT_UNMOUNT   MOVE    R0, R8
                RSUB    _SDG_UNMOUNT, 1
                RSUB    _SDG_NEXT, 1
                RBRA    _SDGT_UNMOUNT, C

_SDGT_YES       SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry
                RET
_SDGT_NO        SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry
                RET

; Works in the bank of SDG$TELL: the first drive from R0 on that has lost its
; card and has unsaved data. Carry=1: R0 is this drive. Changes R8, R9
_SDG_NEXT       MOVE    VDRIVES_NUM, R8
                CMP     @R8, R0
                RBRA    _SDGX_C0, Z
                MOVE    R0, R8
                RSUB    SDG$HAS_CARD, 1
                RBRA    _SDGX_1, C
                MOVE    R0, R9
                RSUB    VD_DIRTY, 1
                RBRA    _SDGX_1, !C
                RET                             ; Carry=1
_SDGX_1         ADD     1, R0
                RBRA    _SDG_NEXT, 1
_SDGX_C0        AND     0xFFFB, SR
                RET

#ifdef RELEASE
; Works in the bank of SDG$TELL: print the menu line of the drive R0. HELP_MENU
; keeps it on the heap (OPTM_HEAP in shell_vars.asm); while the drive is saving
; it is in the parking slot. Changes R1, R8 to R11
_SDG_NAME       MOVE    OPTM_HEAP, R1
                MOVE    @R1, R1
                RBRA    _SDGNA_RET, Z           ; the menu was never open
                MOVE    R0, R8
                MOVE    SCR$OSM_O_DX, R9
                MOVE    @R9, R9
                SYSCALL(mulu, 1)
                MOVE    R1, R8
                ADD     R10, R8                 ; R8: text of the line
                MOVE    R8, R1
                ADD     R9, R1
                SUB     1, R1
                CMP     2, @R1                  ; "<Saving>"?
                RBRA    _SDGNA_1, !Z
                MOVE    OPTM_HEAP_LAST, R8
                MOVE    @R8, R8
                ADD     R10, R8
_SDGNA_1        RSUB    SCR$PRINTSTR, 1
                MOVE    NEWLINE, R8
                RSUB    SCR$PRINTSTR, 1
_SDGNA_RET      RET
#endif

; SDG$MAIN: Part of the main loop: SDG$TELL while the menu is closed. The window
; needs an invisible menu session, which keeps the keys away from the core.
; Output: All registers stay unchanged
SDG$MAIN        SYSCALL(enter, 1)
                XOR     R0, R0
                RSUB    _SDG_NEXT, 1
                RBRA    _SDGMA_RET, !C
                MOVE    _SDG_SESSION, R8
                XOR     R9, R9
                RSUB    SC$SESSION, 1
_SDGMA_RET      SYSCALL(leave, 1)
                RET
_SDG_SESSION    RSUB    SDG$TELL, 1
                XOR     R8, R8                  ; result of the session
                RET

; ----------------------------------------------------------------------------
; The way to the SD card
; ----------------------------------------------------------------------------

; Is the active slot the one of the device handle R11, and has nobody noticed
; yet that its card is gone?
; Output: Carry=1: yes; all registers stay unchanged
_SDG_SLOT       INCRB
                MOVE    M2M$CSR, R0
                MOVE    @R0, R0
                AND     M2M$CSR_SD_ACTIVE, R0   ; R0: active slot
                CMP     CONFIG_DEVH, R11
                RBRA    _SDGSL_1, !Z
                MOVE    SDG_FLAGS, R1           ; the settings file
                MOVE    @R1, R1
                AND     SDG_F_CFG, R1
                RBRA    _SDGSL_C0, !Z
                MOVE    INITIAL_SD, R1
                RBRA    _SDGSL_2, 1
_SDGSL_1        MOVE    SD_CHANGED, R1          ; everything else
                CMP     0, @R1
                RBRA    _SDGSL_C0, !Z

                ; A core may have a copy of HANDLE_DEV that is older than the
                ; card in the slot. Then its checksum is another one.
                MOVE    HANDLE_DEV, R2
                CMP     0, @R2                  ; no card is mounted
                RBRA    _SDGSL_C0, Z
                CMP     @R2, @R11               ; FAT32$DEV_RESET
                RBRA    _SDGSL_C0, !Z
                ADD     FAT32$DEV_PARTITION, R2
                MOVE    R11, R3
                ADD     FAT32$DEV_PARTITION, R3
                CMP     @R2, @R3
                RBRA    _SDGSL_C0, !Z
                MOVE    SD_ACTIVE, R1
_SDGSL_2        CMP     @R1, R0
                RBRA    _SDGSL_C0, !Z
                DECRB
                OR      0x0004, SR              ; set Carry
                RET
_SDGSL_C0       DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET

#ifdef RELEASE

; ----------------------------------------------------------------------------
; SDG_BLOCK: Read or write a sector, but only on the right SD card
;
; FAT32$CALL_DEV calls it instead of SD$READ_BLOCK and SD$WRITE_BLOCK.
;
; When the last access is too long ago, the card has to be checked first. This
; needs the sector buffer. Before a read this is no problem. A write cannot be
; checked any more, because its data is in the buffer. So the sector is not
; written:
;
; * The data of a virtual drive is still in the RAM. There is no error, and
;   SDG_F_DROP tells FLUSH_CACHE to start the write-back again.
; * All other files belong to the core, and only the core still has the data. The
;   write ends with the error SDG_ERR_LATE. The rules for a core are in the comment
;   of HANDLE_CORE_IO (CORE/m2m-rom/m2m-rom.asm).
; * ROSM_SAVE writes the settings file without a pause, so only the reset below can
;   come in between. Then it is as if the card were gone.
;
; A reset of the controller (SDG$BEGIN) counts as too late as well: the bytes for the
; sector buffer were lost, or the sector has a wrong number, because it was found
; with wrong bytes of the FAT. If the reset hits a read, we read the sector again.
;
; During a write, sdmux.vhd must not switch to the other slot: a card that somebody
; puts in or takes out between the check and the command would send the sector to
; the wrong card. So we take over the choice of the slot for this time. sdmux.vhd
; does not look at the detection of the cards then.
;
; While ROSM_SAVE runs (SDG_F_SAVE), there is no error, because it would stop the
; core. ROSM_SAVE writes into the buffer to its end, nothing reaches the card, and
; then SDG$POLL closes the file. For the case that the library looks for the next
; cluster of the file, the buffer holds entries that a FAT may have: cluster 2.
;
; A core must not open files of its own through CONFIG_DEVH, the comment of PREP_START
; (CORE/m2m-rom/m2m-rom.asm) says why. But if it does, the firmware must not hang.
; So when the card of the settings is gone (SDG_F_CFG), each read of a sector ends with
; an error: SDG_ERR_CARD, or the one of the SD card controller. f32_fopen, f32_fseek
; and f32_fread return it. A write of a sector is dropped without an error, like the one
; of ROSM_SAVE. But f32_fwrite and f32_fseek also read a sector if it is not in the
; buffer yet, and this read ends with the error.
;
; SDG_F_CFG means more than another card. SDG$LOST sets it for all files: after F1 or
; F3 in the file browser, when HANDLE_IO sees that the slot has changed, even if it is
; the old one again a moment later, and after an error of the card. And a write through
; CONFIG_DEVH that is too late sets it, although the card is still there. The flag stays
; until the next start, or until SDG$AGAIN mounts the same card again and it is the one
; of the settings. Then a core can read again, but if SDG$POLL has closed the settings
; file in the meantime, the settings stay off.
;
; Input:  R8 | R9: number of the sector, low and high word
;         R10: FAT32$DEV_BLOCK_READ or FAT32$DEV_BLOCK_WRITE
;         R11: device handle
; Output: R8: 0=OK, otherwise error code
;         R9..R12: unchanged
; ----------------------------------------------------------------------------

SDG_BLOCK       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                RSUB    SDG$WAS_RESET, 1        ; the command deletes the trace
                RSUB    _SDG_SLOT, 1
                RBRA    _SDGB_GONE, !C
                RSUB    _SDG_FRESH, 1
                RBRA    _SDGB_GO, C
                CMP     FAT32$DEV_BLOCK_WRITE, R10
                RBRA    _SDGB_LATE, Z
                RSUB    _SDG_SAME, 1
                RBRA    _SDGB_GONE, !C

_SDGB_GO        MOVE    R0, R8
                CMP     FAT32$DEV_BLOCK_WRITE, R10
                RBRA    _SDGB_WRITE, Z
                RSUB    _SDG_READ, 1
                RBRA    _SDGB_DONE, 1
_SDGB_WRITE     MOVE    M2M$CSR, R6
                MOVE    @R6, R5                 ; R5: the choice of the user
                MOVE    R5, R4
                OR      M2M$CSR_SD_MODE, R4
                OR      M2M$CSR_SD_FORCE, R4
                MOVE    R5, R3
                AND     M2M$CSR_SD_ACTIVE, R3   ; the slot at the back?
                RBRA    _SDGB_HOLD, !Z
                AND     M2M$CSR_UN_SD_FORCE, R4 ; no
_SDGB_HOLD      MOVE    R4, @R6                 ; from now on nothing changes
                RSUB    _SDG_SLOT, 1            ; still the slot of the file?
                RBRA    _SDGB_LEFT, !C
                RSUB    SDG$WAS_RESET, 1
                RBRA    _SDGB_RESET, C
                RSUB    SD$WRITE_BLOCK, 1
                MOVE    R5, @R6
_SDGB_DONE      RSUB    _SDG_TOUCH, 1
                RSUB    _SDG_SLOT, 1            ; still the same slot? A change..
                RBRA    _SDGB_GONE, !C          ; ..stops the controller
                CMP     0, R8                   ; R8: error code of the card
                RBRA    _SDGB_RET, Z
                RBRA    _SDGB_LOST, 1

_SDGB_LEFT      MOVE    R5, @R6
_SDGB_GONE      MOVE    SDG_ERR_CARD, R8
_SDGB_LOST      CMP     CONFIG_DEVH, R11
                RBRA    _SDGB_CFG, Z
                CMP     HANDLE_DEV, R11         ; an old handle of the core says..
                RBRA    _SDGB_RET, !Z           ; ..nothing about the drives
                RSUB    SDG$LOST, 1
_SDGB_RET       MOVE    R1, R9
                DECRB
                RET

_SDGB_RESET     MOVE    R5, @R6
_SDGB_LATE      CMP     CONFIG_DEVH, R11
                RBRA    _SDGB_CFG, Z
                RSUB    _SDG_DROP, 1
                RBRA    _SDGB_LATE_1, !C
                XOR     R8, R8                  ; FLUSH_CACHE writes it again
                RBRA    _SDGB_RET, 1
_SDGB_LATE_1    RSUB    SDG$BEGIN, 1            ; the core has to do it
                MOVE    SDG_ERR_LATE, R8
                RBRA    _SDGB_RET, 1

                ; The card of the settings is gone, or a write through CONFIG_DEVH is
                ; too late. Only a read ends with an error, and not in ROSM_SAVE
_SDGB_CFG       MOVE    SDG_FLAGS, R2
                OR      SDG_F_CFG, @R2
                CMP     FAT32$DEV_BLOCK_WRITE, R10
                RBRA    _SDGB_CFG_1, Z
                MOVE    @R2, R3
                AND     SDG_F_SAVE, R3
                RBRA    _SDGB_RET, Z            ; R8: error code
_SDGB_CFG_1     MOVE    IO$SD_DATA_POS, R2
                MOVE    IO$SD_DATA, R3
                XOR     R4, R4                  ; R4: byte of the buffer
_SDGB_FILL      MOVE    R4, @R2
                XOR     R5, R5
                MOVE    R4, R6
                AND     0x0003, R6              ; four bytes per entry
                RBRA    _SDGB_FILL_1, !Z
                MOVE    2, R5
_SDGB_FILL_1    MOVE    R5, @R3
                ADD     1, R4
                CMP     FAT32$SECTOR_SIZE, R4
                RBRA    _SDGB_FILL, !Z
                XOR     R8, R8
                RBRA    _SDGB_RET, 1

; Read a sector and see each reset of the controller (SDG$BEGIN). The settings file
; is opened with this function, before START_SHELL calls SDG$INSTALL for it.
; Input and output like SD$READ_BLOCK: R8 | R9: number of the sector; R8: error code
_SDG_READ       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                RSUB    SDG$WAS_RESET, 1        ; the command deletes the trace
_SDGRD_AGAIN    MOVE    R0, R8
                MOVE    R1, R9
                RSUB    SD$READ_BLOCK, 1
                CMP     0, R8
                RBRA    _SDGRD_RET, !Z
                RSUB    _SDG_TRACE, 1           ; a reset during the read? Then..
                RBRA    _SDGRD_AGAIN, C         ; ..nothing was read
_SDGRD_RET      MOVE    R1, R9
                DECRB
                RET

; Give up the data in the sector buffer of the device handle R11: the check of the
; card needs the buffer. Nobody owns it afterwards, so the FAT32 library reads the
; sector again when somebody needs it.
;
; A write-back of a drive starts again. A file of the core gets a mark: the next
; f32_fread or f32_fwrite ends with the error FAT32$ERR_CORRUPT_DH, until f32_fseek
; sets a new position. Otherwise the core would write on behind the gap.
;
; Output: Carry=0: this was data of the core, else Carry=1
;         All registers stay unchanged
_SDG_DROP       INCRB
                MOVE    R8, R0
                MOVE    R11, R1
                ADD     FAT32$DEV_BUFFERED_FDH, R1
                MOVE    @R1, R8                 ; R8: owner of the buffer
                RBRA    _SDGD_C1, Z
                MOVE    0, @R1
                MOVE    R8, R1
                ADD     FAT32$FDH_FLAGS, R1
                MOVE    @R1, R2
                AND     FAT32$FDHF_DIRTY, R2
                RBRA    _SDGD_C1, Z             ; there was no data
                XOR     R2, @R1                 ; not dirty any more
                RSUB    _SDG_IS_DRIVE, 1
                RBRA    _SDGD_DRIVE, C
                ADD     FAT32$FDH_INDEX, R8
                MOVE    SDG_NO_INDEX, @R8
                MOVE    R0, R8
                DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET
_SDGD_DRIVE     MOVE    SDG_FLAGS, R1
                OR      SDG_F_DROP, @R1
                OR      SDG_F_SLOW, @R1
_SDGD_C1        MOVE    R0, R8
                DECRB
                OR      0x0004, SR              ; set Carry
                RET

; Is R8 the file handle of a virtual drive?
; Output: Carry=1: yes; all registers stay unchanged
_SDG_IS_DRIVE   INCRB
                MOVE    HNDL_VD_FILES, R0
                MOVE    VDRIVES_NUM, R1
                MOVE    @R1, R1
                RBRA    _SDGID_C0, Z            ; no virtual drives
_SDGID_1        CMP     @R0++, R8
                RBRA    _SDGID_C1, Z
                SUB     1, R1
                RBRA    _SDGID_1, !Z
_SDGID_C0       DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET
_SDGID_C1       DECRB
                OR      0x0004, SR              ; set Carry
                RET

; Was the last access to the SD card just now? Then it is still the same card.
; IO$CYC_MID wraps after 86 seconds, so SDG_F_OLD remembers the answer "no".
; Output: Carry=1: yes; all registers stay unchanged
_SDG_FRESH      INCRB
                MOVE    SDG_FLAGS, R0
                MOVE    @R0, R1
                AND     SDG_F_OLD, R1
                RBRA    _SDGF_C0, !Z
                MOVE    IO$CYC_MID, R1
                MOVE    @R1, R1
                MOVE    SDG_TIME, R2
                SUB     @R2, R1                 ; R1: elapsed time
_SDGF_LIMIT     CMP     SDG_LIMIT, R1           ; limit > elapsed time?
                RBRA    _SDGF_C1, N
                OR      SDG_F_OLD, @R0
_SDGF_C0        DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET
_SDGF_C1        DECRB
                OR      0x0004, SR              ; set Carry
                RET

; An access to the SD card has just ended
; Output: All registers stay unchanged
_SDG_TOUCH      INCRB
                MOVE    IO$CYC_MID, R0
                MOVE    SDG_TIME, R1
                MOVE    @R0, @R1
                MOVE    SDG_FLAGS, R0
                AND     0xFFFE, @R0             ; delete SDG_F_OLD
                DECRB
                RET

; Is the SD card in the slot the one of the device handle R11? Uses the sector
; buffer.
; Output: Carry=1: yes; all registers stay unchanged
_SDG_SAME       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                RSUB    _SDG_SUM, 1
                RBRA    _SDGA_NO, !C
                CMP     @R11, R8                ; FAT32$DEV_RESET
                RBRA    _SDGA_NO, !Z
                MOVE    R11, R2
                ADD     FAT32$DEV_PARTITION, R2
                CMP     @R2, R9
                RBRA    _SDGA_NO, !Z
                RSUB    _SDG_TOUCH, 1
                MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                OR      0x0004, SR              ; set Carry
                RET
_SDGA_NO        MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                AND     0xFFFB, SR              ; clear Carry
                RET

; Checksum of the SD card with the device handle R11
; Output: Carry=1: OK
;         R8 | R9: checksum, or 1 | 0 if the card cannot be read. Bit 0 of R8 is
;         always set.
;         R10..R12: unchanged
_SDG_SUM        SYSCALL(enter, 1)
_SDGS_START     XOR     R2, R2                  ; R2, R3: checksum
                XOR     R3, R3
                XOR     R7, R7                  ; R7: number of the sector

_SDGS_SECTOR    MOVE    R11, R0
                CMP     2, R7
                RBRA    _SDGS_ROOT, Z
                ADD     FAT32$DEV_FS_LO, R0     ; 0: volume id, 1: FSInfo
                MOVE    @R0++, R8
                MOVE    @R0, R9
                ADD     R7, R8
                ADDC    0, R9
                RBRA    _SDGS_READ, 1
_SDGS_ROOT      ADD     FAT32$DEV_RD_1STCLUS_LO, R0
                CMP     2, @R0++                ; 2: the root folder is at the
                RBRA    _SDGS_OK, !Z            ; start of the data area, as on
                CMP     0, @R0                  ; almost every card
                RBRA    _SDGS_OK, !Z
                MOVE    R11, R0
                ADD     FAT32$DEV_CLUSTER_LO, R0
                MOVE    @R0++, R8
                MOVE    @R0, R9
_SDGS_READ      RSUB    SD$READ_BLOCK, 1
                CMP     0, R8
                RBRA    _SDGS_ERROR, !Z

                MOVE    IO$SD_DATA_POS, R4
                MOVE    IO$SD_DATA, R5
                XOR     R6, R6                  ; R6: byte of the sector
_SDGS_BYTE      MOVE    R6, @R4
                ADD     1, R6
                ADD     @R5, R2
                ADD     R2, R3
                CMP     FAT32$SECTOR_SIZE, R6
                RBRA    _SDGS_BYTE, !Z
                RSUB    _SDG_TRACE, 1           ; a reset? once more
                RBRA    _SDGS_START, C

                ADD     1, R7
                CMP     3, R7
                RBRA    _SDGS_SECTOR, !Z

_SDGS_OK        OR      0x0001, R2
                MOVE    R2, @--SP               ; lift them over the leave hump
                MOVE    R3, @--SP
                SYSCALL(leave, 1)
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                OR      0x0004, SR              ; set Carry
                RET
_SDGS_ERROR     SYSCALL(leave, 1)
                MOVE    1, R8
                XOR     R9, R9
                AND     0xFFFB, SR              ; clear Carry
                RET

#endif

; ----------------------------------------------------------------------------
; Strings
; ----------------------------------------------------------------------------

; The text of the window is in warnings.asm
;STRROM_BEGIN
LOG_SDG_GONE    .ASCII_W "The SD card is gone. Unmounted virtual drive # "
;STRROM_END
