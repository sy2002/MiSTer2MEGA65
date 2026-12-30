; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Shell: User interface and core automation
;
; The Shell provides a uniform user interface and core automation
; for all MiSTer2MEGA65 projects.
;
; done by sy2002 in 2023 and licensed under GPL v3
; ****************************************************************************

; Switches for the C preprocessor that make_rom.sh takes from config.vhd
#include "../../CORE/m2m-rom/shell_switches.asm"

; ----------------------------------------------------------------------------
; Main Program
;
; START_SHELL is called from m2m-rom.asm as the main entry point to the Shell.
; The call is performed doing an RBRA not an RSUB, so the main program is
; not supposed to return to the caller.
; ----------------------------------------------------------------------------
     
                ; log to serial terminal (not visible to end user)
START_SHELL     MOVE    LOG_M2M, R8             ; M2M start message
                SYSCALL(puts, 1)
                RSUB    LOG_CORENAME, 1         ; core name from config.vhd

                ; ------------------------------------------------------------
                ; More robust SD card reading
                ; ------------------------------------------------------------

                ; Workaround that stabilizes the SD card handling: After a
                ; reset or a power-on: Wait a while. This is obviously neither
                ; a great nor a robust solution, but it increases the amount
                ; of readable SD cards greatly. It seems like the more used
                ; an SD card gets, the longer the initial startup sequence
                ; seems to last.

                ; Remember cycle counter for SD Card "stabilization" via
                ; waiting at least two seconds before allowing to mount it
                ; IO$CYC_MID updates with 50 MHz / 65535 = 763 Hz
                ; 2 seconds are 1526 updates of IO$CYC_MID (1526 = 0x05F6)
                MOVE    SD_WAIT_DONE, R8        ; set boolean flag to false
                MOVE    0, @R8                            
                MOVE    SD_CYC_MID, R8
                MOVE    IO$CYC_MID, R9          ; "mid-word" of sys. cyc. cntr
                MOVE    @R9, @R8
                MOVE    SD_CYC_HI, R8
                MOVE    IO$CYC_HI, R9           ; "hi-word" of sys. cyc. cntr
                MOVE    @R9, @R8

                ; ------------------------------------------------------------
                ; Initialize stack, heap, variables, libraries and IO
                ; ------------------------------------------------------------

                ; FAT32 subsystem: initialize SD card device handles for the
                ; vdrive and CRT/ROM loader (HANDLE_DEV) and for the config
                ; file (CONFIG_DEVH) and initialize the config file and the
                ; ROM auto-load filehandle.
                ; It is important that these handles are initialized to zero
                ; as parts of the code use this as a flag.
                MOVE    HANDLE_DEV, R8
                MOVE    0, @R8
                MOVE    CONFIG_DEVH, R8
                MOVE    0, @R8
                MOVE    CONFIG_FILE, R8
                MOVE    0, @R8
                MOVE    CRTROM_AUT_FILE, R8
                MOVE    0, @R8

                ; initialize file browser persistence variables
                MOVE    M2M$CSR, R8             ; get active SD card
                MOVE    @R8, R8
                AND     M2M$CSR_SD_ACTIVE, R8
                MOVE    SD_ACTIVE, R9
                MOVE    R8, @R9
                MOVE    SD_CHANGED, R9
                MOVE    0, @R9
                MOVE    SDG_FLAGS, R9
                MOVE    0, @R9
                MOVE    INITIAL_SD, R9
                MOVE    R8, @R9
                MOVE    FB_LASTCALLER, R8
                MOVE    0xFFFF, @R8
                RSUB    FB_INIT, 1              ; init persistence variables
                MOVE    FB_HEAP, R8             ; heap for file browsing
                MOVE    HEAP, @R8                 
                ADD     MENU_HEAP_SIZE, @R8

                ; The file browser remembers the cursor position of all nested
                ; directories so that when we climb up the directory tree, the
                ; cursor selects the correct item on the screen. We assume to
                ; be two levels deep at the beginning. This is why we push two
                ; 0 on the stack and remove one of them, inside SELECT_FILE
                ; in case we revert back to the root folder.
                MOVE    0, @--SP
                MOVE    0, @--SP
                MOVE    FB_STACK_INIT, R8       ; used to restore FB_STACK
                MOVE    SP, @R8
                MOVE    FB_STACK, R8
                MOVE    SP, @R8                
                SUB     B_STACK_SIZE, SP        ; reserve memory on the stack

                ; default = no context
                MOVE    SF_CONTEXT, R8
                MOVE    0, @R8
                MOVE    SF_CONTEXT_DATA, R8
                MOVE    0, @R8

                ; Initialize libraries: The order in which these libraries are
                ; initialized matters and the initialization needs to happen
                ; before RP_SYSTEM_START is called.
                RSUB    SCR$INIT, 1             ; retrieve visual constants
                RSUB    FRAME_FULLSCR, 1        ; draw fullscreen frame
                RSUB    VD_INIT, 1              ; virtual drive system
                RSUB    CRTROM_INIT, 1          ; CRT/ROM loader system
                RSUB    KEYB$INIT, 1            ; keyboard library
                RSUB    SC$INIT, 1              ; keyboard shortcuts
                RSUB    RMB$INIT, 1             ; remembered files
                RSUB    HELP_MENU_INIT, 1       ; menu library
                RSUB    CRTROM_AUTOLOAD, 1      ; auto-load ROMs

                ; From now on, the settings are only saved to this SD card
                MOVE    CONFIG_FILE, R8         ; is there a settings file?
                CMP     0, @R8
                RBRA    START_RESET, Z
                MOVE    CONFIG_DEVH, R8
                RSUB    SDG$INSTALL, 1

                ; ------------------------------------------------------------
                ; Reset management
                ; ------------------------------------------------------------

                ; The reset management should be executed after HELP_MENU_INIT
                ; so that option menu default settings that affect clock
                ; speeds are already set in the M2M$CFM_DATA register and
                ; therefore influencing the core directly after reset.
                ; The core has been in reset since power-on. RESET_KEEP in
                ; config.vhd decides if RP_SYSTEM_START releases it or if it
                ; stays in reset until START_CONNECT.
START_RESET     RSUB    RP_SYSTEM_START, 1

                ; ------------------------------------------------------------
                ; Welcome screen
                ; ------------------------------------------------------------

                ; Show welcome screen at all?
                RSUB    RP_WELCOME, 1
                RBRA    PREP_CONNECT, !C
                RSUB    SHOW_WELCOME, 1

                ; At this point the settings are loaded (if the core uses
                ; settings). PREP_START is the place for the tasks of the core
                ; that need to be done before the core starts (RESET_KEEP in
                ; config.vhd is true) or at least before the keyboard and the
                ; joysticks are connected (RESET_KEEP is false: the core is
                ; already running).
PREP_CONNECT    RSUB    PREP_START, 1
                CMP     0, R8
                RBRA    START_CONNECT, Z        ; R8=0: ready to start core
                RBRA    FATAL, 1                ; else fatal and R8/R9 are set
                                                ; by PREP_START

                ; Release the reset, if RESET_KEEP has kept the core in reset.
                ; Connect keyboard and joysticks, if RP_SYSTEM_START has
                ; disconnected them. Wait 0.3 seconds first, so that the key
                ; that closed the welcome screen (if any) does not reach the
                ; core.
START_CONNECT   RSUB    WAIT333MS, 1
                MOVE    M2M$CSR, R0
                AND     M2M$CSR_UN_RESET, @R0
                OR      M2M$CSR_KBD_JOY, @R0

                ; As soon as the core is un-reset and up and running:
                ; Reset timer variables for the log timer
                RSUB    LOG_PREP, 1

                ; Mount and load the remembered files. This has to wait until
                ; the core has left its reset: vdrives.vhd ignores a mount
                ; before that.
                RSUB    RMB$RESTORE, 1

                ; ------------------------------------------------------------
                ; Main loop:
                ;
                ; The core is running and QNICE is waiting for triggers to
                ; react. Such triggers could be for example the "Help" button
                ; which is meant to open the options menu but also triggers
                ; from the core such as data requests from the IO subsystem
                ; (for example from virtual disk drives).
                ;
                ; The latter one could also be done via interrupts, but we
                ; will try to keep it simple and only increase complexity by
                ; using interrupts if neccessary.
                ; ------------------------------------------------------------

MAIN_LOOP       RSUB    HANDLE_IO, 1            ; IO handling (e.g. vdrives)
                RSUB    SDG$MAIN, 1             ; unsaved data, but no SD card

                RSUB    KEYB$SCAN, 1            ; scan for single key presses
                RSUB    KEYB$GETKEY, 1

                RSUB    CHECK_DEBUG, 1          ; (Run/Stop+Cursor Up) + Help
                RSUB    SC$MAIN, 1              ; keyboard shortcuts F9..F14
                RSUB    HELP_MENU, 1            ; check/manage help menu
                RSUB    LOG_COREINFO, 1         ; once: log core info

                RBRA    MAIN_LOOP, 1

                ; The main loop is an infinite loop therefore we do not need
                ; to restore the stack by adding back BROWSE_DEPTH to the
                ; stack pointer.

; ----------------------------------------------------------------------------
; SD card, virtual drive mount handling & CRT/ROM loading
; ----------------------------------------------------------------------------

; arrays of pointers to all the file handles for the virtual drives
; (needs to be in line with VDRIVES_MAX) and for the CRT/ROM loading mechanism
; (needs to be in line with CRTROM_MAN_MAX, both in shell_vars.asm)
#include "../../CORE/m2m-rom/shell_fh_ptrs.asm"

; Handle mounting of virtual drives and manual loading of CRTs/ROMs
;
; Input:
;   R8 contains the drive or CRT/ROM number
;   R9 is the key that selected the menu item:
;   R9=OPTM_KEY_SELECT:
;      Virtual drives: Just replace the disk image, if it has been mounted
;      before without unmounting the drive (aka without
;      resetting the drive/"switching the drive on/off")
;      CRTs/ROMs: Load a CRT/ROM
;   R9=OPTM_KEY_SELALT:
;      Virtual drives: Unmount the drive (aka "switch the drive off")
;      CRTs/ROMs: If the CRT/ROM is loaded, then the core decides via the
;      UNLOAD_CRTROM callback (m2m-rom.asm) if Space unloads it; otherwise
;      (and if nothing is loaded) Space loads a CRT/ROM just like Return
;  R10=Mode selector:
;      0: Virtual drives
;      1: Manually loadable CRTs/ROMs
;
; OPTM_DIRECT and HM_KEYREAD (shell_vars.asm) serve the keyboard shortcuts:
; If OPTM_DIRECT is not zero, the menu stays hidden at the end, but its data is
; updated as always. HM_KEYREAD tells whether we waited for a key of the user.
; HM_PRESELECT serves VD_NEXT_DISK and the restore of the remembered files: the
; file browser is skipped once and the file name that HM_PRESELECT points to is
; used instead.
HANDLE_MOUNTING SYSCALL(enter, 1)

                MOVE    R8, R7                  ; R7: drive or CRT/ROM number
                MOVE    R9, R6                  ; R6: key to trigger mounting
                MOVE    R10, R5                 ; R5: mount mode

                ; Unsaved data, but no SD card: a window tells the user, and
                ; then the drive is empty. If he has pressed Space, this is
                ; what he wanted: do not go on with an empty drive.
                RSUB    SDG$TELL, 1
                RBRA    _HM_TOLD, !C            ; no such drive
                CMP     0, R5                   ; virtual drive?
                RBRA    _HM_TOLD, !Z
                CMP     OPTM_KEY_SELALT, R6     ; Space?
                RBRA    _HM_TOLD, !Z
                RSUB    VD_MOUNTED, 1           ; R8: drive
                RBRA    _HM_SDMOUNTED2E, !C     ; back to the menu

_HM_TOLD        CMP     1, R5                   ; CRT/ROM mode?
                RBRA    _HM_VDRIVE, !Z          ; no: virtual drive

                ; CRT/ROM mode: Space on a loaded CRT/ROM may unload it
                CMP     OPTM_KEY_SELALT, R6     ; Space?
                RBRA    _HM_START_MOUNT, !Z     ; no: browse and load
                MOVE    CRTROM_MAN_LDF, R8      ; is the CRT/ROM loaded?
                ADD     R7, R8
                CMP     1, @R8
                RBRA    _HM_START_MOUNT, !Z     ; no: browse and load
                MOVE    R7, R8                  ; the core decides whether..
                RSUB    UNLOAD_CRTROM, 1        ; ..Space unloads it
                RBRA    _HM_START_MOUNT, !C     ; no: browse and load

                ; Space was handled by UNLOAD_CRTROM: menu.asm has already
                ; flipped the item, so show the real load status and redraw.
                ; Leave without _HM_RET (VD_MNT_ST_SET): if the core resets
                ; itself for this, it may unmount drives, and OPT_MENU_GETKEY
                ; needs to see this change in VD_MNT_ST_GET.
                MOVE    R7, R8                  ; R8: CRT/ROM number
                RSUB    CRTROM_M_GI, 1          ; R9: menu index
                RBRA    _HM_UNLOADED, C
                MOVE    ERR_FATAL_INST, R8
                MOVE    ERR_FATAL_INSTD, R9
                RBRA    FATAL, 1
_HM_UNLOADED    MOVE    R9, R8                  ; R8: menu index
                MOVE    CRTROM_MAN_LDF, R9      ; R9: load status
                ADD     R7, R9
                MOVE    @R9, R9
                RSUB    OPTM_SET, 1
                RSUB    _HM_FORGET, 1           ; unloaded: forget the file
                MOVE    OPTM_DIRECT, R8         ; an invisible session..
                CMP     0, @R8
                RBRA    _HM_UNLOADED_1, !Z      ; ..stays invisible
                RSUB    OPTM_SHOW, 1            ; redraw the menu
                RSUB    SCR$OSM_O_ON, 1
_HM_UNLOADED_1  SYSCALL(leave, 1)
                RET

                ; we treat already mounted drives differently
_HM_VDRIVE      RSUB    VD_MOUNTED, 1           ; C=1: the given drive in R8..
                RBRA    _HM_MOUNTED, C          ; ..is already mounted

                ; Drive in R8 is not yet mounted:
                ; 1. Hide OSM to enable the full-screen window
                ; 2. If the SD card is not yet mounted: mount it and handle
                ;    errors, allow re-tries, etc.
                ; 3. As soon as the SD card is mounted: Show the file browser
                ;    and let the user select a disk image
                ; 4. Copy the disk image into the mount buffer and hide
                ;    the fullscreen OSM afterwards
                ; 5. Notify MiSTer using the "SD" protocol (see vdrives.vhd)
                ; 6. Redraw and show the OSM, including the disk images
                ;    of the mounted drives

                ; Step #1 - Hide OSM and show full-screen window
_HM_START_MOUNT RSUB    SCR$OSM_OFF, 1
_HM_RETRY_MOUNT RSUB    FRAME_FULLSCR, 1
                MOVE    1, R8
                MOVE    1, R9
                RSUB    SCR$GOTOXY, 1
                RSUB    SCR$OSM_M_ON, 1

                ; Step #2 - Mount SD card
                MOVE    HANDLE_DEV, R8          ; device handle
                CMP     0, @R8
                RBRA    _HM_SDMOUNTED1, !Z

_HM_SDUNMOUNTED RSUB    SDG$MOUNT, 1
                CMP     0, R9                   ; R9=error code; 0=OK
                RBRA    _HM_SDMOUNTED2, Z

                ; Mounting did not work - offer retry
                RSUB    SCR$CLRINNER, 1
                MOVE    ERR_MOUNT, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    R9, R8
                MOVE    SCRATCH_HEX, R9
                RSUB    WORD2HEXSTR, 1
                MOVE    R9, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    ERR_MOUNT_RET, R8
                RSUB    SCR$PRINTSTR, 1
                RSUB    WAIT333MS, 1
                MOVE    HM_KEYREAD, R8          ; Return is read below (see
                MOVE    1, @R8                  ; shell_vars.asm)
_HM_KEYLOOP     RSUB    HANDLE_IO, 1
                MOVE    M2M$KEYBOARD, R8
                AND     M2M$KEY_RETURN, @R8
                RBRA    _HM_KEYLOOP, !Z         ; wait for return; low-active
                MOVE    HANDLE_DEV, R8
                MOVE    0, @R8 
                RBRA    _HM_RETRY_MOUNT, 1

                ; SD card already mounted, but is it still the same card?
_HM_SDMOUNTED1  RSUB    SDG$CHECK, 1
                RBRA    _HM_SDCHANGED, !C       ; no, re-init and re-mount

                ; SD card freshly mounted or already mounted and still
                ; the same card:
                ;
                ; Step #3: Show the file browser & let user select disk image
                ;
                ; Run file- and directory browser. Returns:
                ;   R8: pointer to filename string
                ;   R9: status- and error code (see selectfile.asm)
                ;
                ; The status of the device handle HANDLE_DEV will be at the
                ; subdirectory that has been selected so that a subsequent
                ; file open can be directly done.
                ;
                ; The idea of FB_LASTCALLER is all about ensuring that
                ; when the user switches between potentially different file
                ; types (for example disk images and different types of
                ; manually loadbale CRTs/ROMs), the file browser is being 
                ; reset so that the directory can be reloaded with the new
                ; file filters.
_HM_SDMOUNTED2  XOR     R8, R8                  ; remember last caller by..
                MOVE    R7, R9                  ; combining the ID of the..
                AND     0x00FF, R9              ; vdrive or CRT/ROM with the..
                OR      R9, R8                  ; mode
                SWAP    R8, R8
                MOVE    R5, R9
                AND     0x00FF, R9
                OR      R9, R8
                MOVE    R8, R9

                MOVE    FB_LASTCALLER, R8       ; first call?
                CMP     0xFFFF, @R8
                RBRA    _HM_SDMOUNTEDXA, !Z     ; no
                MOVE    R9, @R8                 ; yes: remember last caller..
                RBRA    _HM_SDMOUNTEDXS, 1      ; ..begin browsing

_HM_SDMOUNTEDXA CMP     R9, @R8                 ; same caller als last time?
                RBRA    _HM_SDMOUNTEDXS, Z      ; yes; browse where we were
                MOVE    R9, @R8                 ; no: remember last caller..
                RSUB    FB_RE_INIT, 1           ; ..and reset file browser

_HM_SDMOUNTEDXS MOVE    SF_CONTEXT, R8
                CMP     0, R5                   ; virtual drive mode?
                RBRA    _HM_SDMOUNTEDX1, !Z
                MOVE    CTX_MOUNT_DISKIMG, @R8
                RBRA    _HM_SDMOUNTEDX2, 1
_HM_SDMOUNTEDX1 MOVE    CTX_LOAD_ROM, @R8 
_HM_SDMOUNTEDX2 MOVE    HM_PRESELECT, R9        ; file preselected?
                MOVE    @R9, R8                 ; R8: its name
                RBRA    _HM_PRESEL, !Z          ; yes: skip the file browser
                MOVE    HM_KEYREAD, R9          ; the file browser reads keys
                MOVE    1, @R9                  ; (see shell_vars.asm)
                XOR     R4, R4                  ; R4=0: the user has browsed
                RSUB    SELECT_FILE, 1

                ; No error and no special status
                CMP     0, R9
                RBRA    _HM_SDMOUNTED3, Z

                ; Handle SD card change during file-browsing
                CMP     1, R9                   ; SD card changed?
                RBRA    _HM_SDMOUNTED2A, !Z     ; no

_HM_SDCHANGED   MOVE    LOG_STR_SD, R8
                SYSCALL(puts, 1)
                MOVE    HANDLE_DEV, R8          ; reset device handle
                MOVE    0, @R8
                RSUB    FB_RE_INIT, 1           ; reset file browser
                RSUB    SDG$TELL, 1             ; unsaved data of a drive?
                RBRA    _HM_SDUNMOUNTED, !C     ; re-mount, re-browse files
                RBRA    _HM_RETRY_MOUNT, 1      ; and draw the window again

                ; preselected file: use it only once (a retry after an error
                ; goes to the file browser)
_HM_PRESEL      XOR     @R9, @R9
                MOVE    1, R4                   ; R4=1: no browsing
                RBRA    _HM_SDMOUNTED3, 1

                ; Cancelled via Run/Stop
_HM_SDMOUNTED2A CMP     2, R9                   ; Run/Stop?
                RBRA    _HM_SDMOUNTED2C, !Z     ; no            
_HM_SDMOUNTED2E RSUB    SCR$OSM_OFF, 1          ; hide the big window
                MOVE    R7, R8                  ; vdrive or CRT/ROM number
                CMP     1, R5                   ; CRT/ROM mode?
                RBRA    _HM_SDMOUNTED2F, Z      ; yes

                RSUB    VD_MENGRP, 1            ; get index of vdrive in R9
                RBRA    _HM_SDMOUNTED2B, C      ; success: continue
                RBRA    _HM_SDMOUNTED2G, 1      ; failure: fatal

_HM_SDMOUNTED2F RSUB    CRTROM_M_GI, 1          ; get index of CRT/ROM in R9
                RBRA    _HM_SDMOUNTED2B, C      ; success: continue

_HM_SDMOUNTED2G MOVE    ERR_FATAL_INST, R8
                MOVE    ERR_FATAL_INST3, R9
                RBRA    FATAL, 1 

_HM_SDMOUNTED2B MOVE    R9, R10                 ; menu index

                CMP     1, R5                   ; CRT/ROM mode?
                RBRA    _HM_SDMOUNTED2V, Z      ; yes

                ; VDrive mode: check if drive is mounted: R9=1 means yes
                MOVE    R7, R8
                RSUB    VD_MOUNTED, 1           ; carry contains mount status
                MOVE    SR, R9
                SHR     2, R9
                AND     1, R9                   ; R9 contains mount status
                RBRA    _HM_SDMOUNTED2W, 1

                ; CRT/ROM mode: check if ROM is loaded
_HM_SDMOUNTED2V MOVE    CRTROM_MAN_LDF, R9
                ADD     R7, R9                  ; R7: CRT/ROM number
                MOVE    @R9, R9

                ; set or unset VDRIVE or CRT/ROM menu item
_HM_SDMOUNTED2W MOVE    R10, R8                 ; menu index
                RSUB    OPTM_SET, 1             ; see comment at _HM_MOUNTED
                RBRA    _HM_SDMOUNTED7, 1       ; return to OSM

                ; Everything filtered, see CMSG_BROWSENOTHING in sysdef.asm
_HM_SDMOUNTED2C CMP     3, R9                   ; CMSG_BROWSENOTHING situation
                RBRA    _HM_SDMOUNTED2D, !Z     ; no
                RSUB    FB_RE_INIT, 1           ; reset file browser

                ; Set the SD card back to auto-detect, so that the user is not
                ; caught in a slot where he sees no files and cannot press F1
                ; or F3. But this can change the slot, and then all drives lose
                ; their SD card. So keep the slot while a drive has a disk
                ; image: the browser shows files when it is opened for this
                ; drive, and there F1 and F3 work. The same for a ROM from the
                ; menu: a core may write to its file (HANDLE_CORE_IO).
                RSUB    VD_ACTIVE, 1            ; any virtual drives at all?
                RBRA    _HM_SDMOUNTED2X, !C
                MOVE    VD_DRV_MOUNT, R8
                RSUB    VD_CAD_READ, 1          ; R8: one bit per drive
                CMP     0, R8
                RBRA    _HM_SDMOUNTED2E, !Z     ; keep the slot
_HM_SDMOUNTED2X MOVE    CRTROM_MAN_NUM, R9
                MOVE    @R9, R9                 ; R9: ROMs in the menu
                MOVE    CRTROM_MAN_LDF, R8
_HM_SDMOUNTED2Y CMP     0, R9
                RBRA    _HM_SDMOUNTED2Z, Z
                CMP     0, @R8++                ; is this one loaded?
                RBRA    _HM_SDMOUNTED2E, !Z     ; yes: keep the slot
                SUB     1, R9
                RBRA    _HM_SDMOUNTED2Y, 1
_HM_SDMOUNTED2Z MOVE    M2M$CSR, R8
                AND     M2M$CSR_UN_SD_MODE, @R8
                RBRA    _HM_SDMOUNTED2E, 1      ; continue like Run/Stop

                ; Unknown error / fatal
_HM_SDMOUNTED2D MOVE    ERR_BROWSE_UNKN, R8     ; and R9 contains error code
                RBRA    FATAL, 1                

                ; Step #4: Copy the disk image into the mount buffer
_HM_SDMOUNTED3  MOVE    R8, R0                  ; R8: selected file name
                MOVE    LOG_STR_FILE, R8        ; log to UART
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puts, 1)
                SYSCALL(crlf, 1)
                MOVE    R8, R2                  ; R2: file name

                ; The machine has been running while the user was browsing, and
                ; it may have written to a drive. Wait until this is saved:
                ; * A new disk image overwrites the buffer with the old one, so
                ;   its drive must not have unsaved data. A write-back that is
                ;   running would even go on with the new file.
                ; * A cartridge or ROM resets the machine when it is loaded:
                ;   either the core does so in PREP_LOAD_IMAGE, or the device
                ;   when it has parsed the file. Every drive that holds unsaved
                ;   data would lose it.
                ; After the window is drawn, ask once more: see the rule at
                ; VD_ANY_DIRTY.
                ;
                ; From here to the end of LOAD_IMAGE nobody calls HANDLE_IO: no
                ; drive gets the answer that a block was taken and then loses
                ; it. But the machine runs on while we open and copy the file,
                ; so a drive can still hand in a block. A block of an old disk
                ; is not lost: SAVE_OLD_DISK writes it into the old file. When a
                ; cartridge or ROM is loaded, the reset takes it away.
                ;
                ; A preselected disk image does not wait here: _HM_MOUNTED has
                ; just asked the drive.
_HM_SDMOUNTED3Q MOVE    VD_ALL, R9              ; R9: the drives to wait for
                CMP     1, R5                   ; CRT/ROM mode?
                RBRA    _HM_SDMOUNTED3D, Z      ; yes: all drives
                CMP     1, R4                   ; preselected disk image?
                RBRA    _HM_SDMOUNTED3L, Z
                MOVE    R7, R9                  ; only this drive
_HM_SDMOUNTED3D RSUB    HANDLE_IO, 1            ; also looks at the SD card
                RSUB    VD_DIRTY, 1
                RBRA    _HM_SDMOUNTED3S, !C     ; everything is saved
#ifdef RELEASE
                MOVE    WRN_WAIT_LOAD, R8
                CMP     1, R5
                RBRA    _HM_SDMOUNTED3E, Z
                MOVE    WRN_WAIT_MOUNT, R8
_HM_SDMOUNTED3E RSUB    WARN$WAIT_FOR, 1
                RBRA    _HM_SDMOUNTED2E, !C     ; user left: like Run/Stop
                RSUB    FRAME_FULLSCR, 1        ; empty window for the..
                RSUB    SCR$OSM_M_ON, 1         ; ..progress bar
                RBRA    _HM_SDMOUNTED3Q, 1      ; ask once more
#else
                ; firmware in RAM: it has no windows (RELEASE in m2m-rom.asm)
_HM_SDMOUNTED3W RSUB    HANDLE_IO, 1
                RSUB    SDG$TELL, 1             ; without the SD card a drive..
                RSUB    VD_DIRTY, 1             ; ..never saves
                RBRA    _HM_SDMOUNTED3W, C
#endif

                ; Is the SD card still there? Otherwise the file name in R2
                ; belongs to the old card: mount the new one and browse.
_HM_SDMOUNTED3S RSUB    SDG$CHECK, 1
                RBRA    _HM_SDCHANGED, !C

                ; load the disk image to the mount buffer
_HM_SDMOUNTED3L MOVE    SP, R6                  ; remember stack pointer
                MOVE    R7, R8                  ; R8: drive ID to be mounted
                MOVE    R2, R9                  ; R9: file name of disk image
                MOVE    R5, R10                 ; R10: mode: vdrive or CRT/ROM
                RSUB    LOAD_IMAGE, 1           ; copy disk img to mount buf.
                CMP     0, R8                   ; everything OK?
                RBRA    _HM_SDMOUNTED6A, Z      ; yes

                ; loading the disk image did not work
                ; none of the errors that LOAD_IMAGE returns is fatal, so we
                ; will show an error message to the user and then we will
                ; let him chose another file
                RSUB    SDG$REFUSED, 1          ; was it the SD card?
                RSUB    SCR$CLRINNER, 1         ; print error message
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    HM_KEYREAD, R8          ; Space is read below (see
                MOVE    1, @R8                  ; shell_vars.asm)
                MOVE    ERR_CODE, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    R0, R8
                MOVE    SCRATCH_HEX, R9
                RSUB    WORD2HEXSTR, 1
                MOVE    R9, R8
                RSUB    SCR$PRINTSTR, 1
                CMP     0, R1
                RBRA    _HM_SDMOUNTED5A, Z
                MOVE    NEWLINE, R8
                RSUB    SCR$PRINTSTR, 1
                
                ; retrieve error string from CRT/ROM device and put it
                ; temporarily on the stack so that we can print the
                ; error message on screen
                CMP     1, R5                   ; CRT/ROM: switch device..
                RBRA    _HM_SDMOUNTED5S, !Z     ; ..to make string visible

                ; The error string of the CRT/ROM device is at one address,
                ; see HANDLE_CRTROM_M. Every other message comes from
                ; PREP_LOAD_IMAGE and is printed directly: a handle of the
                ; string ROM, a string of the firmware or one in the RAM.
                CMP     CRTROM_CSR_ERR_STRT, R1
                RBRA    _HM_SDMOUNTED5S, !Z

                ; The parser of the device has found the error: the device has
                ; this file now, not the one before, and it counts as loaded
                ; (see HANDLE_CRTROM_M). So the menu line shows its name.
                ; R1 holds the address of the message, and _HM_NAME changes it.
                MOVE    R1, @--SP
                RSUB    _HM_NAME, 1
                MOVE    @SP++, R1

                MOVE    SCRATCH_HEX, R8         ; save screen device
                RSUB    SAVE_DEVSEL, 1
                MOVE    M2M$RAMROM_DEV, R12     ; switch to CRT/ROM device
                MOVE    CRTROM_MAN_DEV, R11
                ADD     R7, R11
                MOVE    @R11, @R12
                MOVE    M2M$RAMROM_4KWIN, R12
                MOVE    CRTROM_CSR_4KWIN, @R12

                MOVE    R1, R8                  ; R12: string length
                SYSCALL(strlen, 1)
                SUB     R9, SP                  ; reserve space on stack
                SUB     1, SP                   ; incl zero terminator
                MOVE    SP, R9                  ; R9: strcpy target
                MOVE    R1, R8                  ; R8: strcpy source
                SYSCALL(strcpy, 1)
                MOVE    R9, R1

                MOVE    SCRATCH_HEX, R8         ; restore screen device
                RSUB    RESTORE_DEVSEL, 1

_HM_SDMOUNTED5S MOVE    R1, R8                  ; output optional error string
                RSUB    SCR$PRINTSTR, 1
                MOVE    NEWLINE, R8
                RSUB    SCR$PRINTSTR, 1

                ; the Shell owns the press-Space prompt: core-provided error
                ; strings from PREP_LOAD_IMAGE must not contain one themselves
                ; (see the PREP_LOAD_IMAGE docs in CORE/m2m-rom/m2m-rom.asm)
                MOVE    STR_SPACE, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    R6, SP                  ; restore SP

_HM_SDMOUNTED5A RSUB    HANDLE_IO, 1            ; wait for Space to be pressed
                RSUB    KEYB$SCAN, 1
                RSUB    KEYB$GETKEY, 1
                CMP     M2M$KEY_SPACE, R8
                RBRA    _HM_SDMOUNTED5A, !Z
                RSUB    SCR$CLRINNER, 1         ; next try
                RBRA    _HM_SDMOUNTED2, 1

_HM_SDMOUNTED6A MOVE    R9, R6                  ; R6: disk image type

                ; the core may remember the file of this drive or CRT/ROM:
                ; R8 to R12 are not used again before they are set
                MOVE    R7, R8                  ; drive or CRT/ROM number
                MOVE    R5, R9                  ; mode
                MOVE    R2, R10                 ; file name
                RSUB    RMB$NOTE, 1

                CMP     1, R5                   ; name for the menu line; a..
                RSUB    _HM_NAME, Z             ; ..drive gets it further down
                RBRA    _HM_SDMOUNTED6N, 1

                ; remember the file name (R2) for displaying it in the OSM
                ; (subroutine: uses R2, R5, R7, changes R0, R1, R8 to R11)
                ;
                ; Only after LOAD_IMAGE: a file that PREP_LOAD_IMAGE rejects
                ; leaves the drive or CRT/ROM as it was, and so does its menu
                ; line. R2 is still valid, LOAD_IMAGE does not browse.
                ;
                ; the convention for the position in the @OPTM_HEAP is:
                ; a) for vdrives: vdrive number times @SCR$OSM_O_DX
                ; b) for CRTs/ROMs: (#vdrives+#submenus+crt/rom id)
                ;    times @SCR$OSM_O_DX
_HM_NAME        MOVE    OPTM_HEAP, R0
                MOVE    @R0, R0
                RBRA    _HM_SDMOUNTED3A, !Z     ; OPTM_HEAP is ready
                MOVE    ERR_FATAL_INST, R8
                MOVE    ERR_FATAL_INST7, R9
                RBRA    FATAL, 1

_HM_SDMOUNTED3A XOR     R8, R8
                CMP     1, R5                   ; case (b)?
                RBRA    _HM_SDMOUNTED3B, !Z     ; no, case (a)
                MOVE    VDRIVES_NUM, R9
                ADD     @R9, R8
                MOVE    OPTM_SCOUNT, R9
                ADD     @R9, R8

_HM_SDMOUNTED3B ADD     R7, R8
                MOVE    SCR$OSM_O_DX, R9
                MOVE    @R9, R9
                SYSCALL(mulu, 1)
                ADD     R10, R0                 ; R0: string ptr for file name
                MOVE    R9, R1                  ; R1: maximum string length
                SUB     2, R1                   ; minus 2 because of frame

                ; if the length of the name is <= the maximum size then just
                ; copy as is; otherwise copy maximum size + 1 so that the
                ; ellipsis is triggered (see _OPTM_CBS_REPL in options.asm)
                MOVE    R2, R8
                SYSCALL(strlen, 1)
                CMP     R9, R1                  ; strlen(name) > maximum?
                RBRA    _HM_SDMOUNTED4, N       ; yes
                MOVE    R2, R8
                MOVE    R0, R9
                SYSCALL(strcpy, 1)
                RBRA    _HM_SDMOUNTED5, 1

                ; strlen(name) > maximum: copy maximum + 1 to trigger ellipsis
_HM_SDMOUNTED4  MOVE    R2, R8
                MOVE    R0, R9
                MOVE    R1, R10
                ADD     1, R10
                SYSCALL(memcpy, 1)
                ADD     R10, R9                 ; add zero terminator
                MOVE    0, @R9

                ; set "%s is replaced" flag for filename string to zero                
_HM_SDMOUNTED5  MOVE    SCR$OSM_O_DX, R8        ; set "%s is replaced" flag
                MOVE    @R8, R8
                SUB     1, R8
                ADD     R0, R8
                MOVE    0, @R8
                RET

_HM_SDMOUNTED6N RSUB    SCR$OSM_OFF, 1          ; hide the big window

                ; Step #5: Notify MiSTer using the "SD" protocol, if we
                ; are in virtual drive mode, otherwise skip
                CMP     0, R5                   ; vdrive mode?
                RBRA    _HM_SDMOUNTED6B, !Z     ; no

                ; Blocks that the drive has handed in while we copied the new
                ; image belong to the old disk
                MOVE    R7, R8                  ; yes: R8: drive number
                RSUB    VD_MOUNTED, 1           ; is there an old disk?
                MOVE    SR, R4
                AND     0x0004, R4              ; R4: Carry
                MOVE    R4, R9
                RSUB    SAVE_OLD_DISK, 1

                MOVE    HNDL_VD_FILES, R9
                ADD     R7, R9
                MOVE    @R9, R9
                MOVE    R9, R10
                ADD     FAT32$FDH_SIZE_LO, R9
                MOVE    @R9, R9                 ; R9: file size: low word
                ADD     FAT32$FDH_SIZE_HI, R10
                MOVE    @R10, R10               ; R10: file size: high word
                XOR     R11, R11                ; 0=read/write disk
                MOVE    R6, R12                 ; R12: disk image type
                RSUB    VD_STROBE_IM, 1         ; notify MiSTer

                ; A block that has come between the last question and the
                ; strobe belongs to the old disk as well: the drive has not
                ; seen a single byte of the new one yet.
                MOVE    R4, R9
                RSUB    SAVE_OLD_DISK, 1

                ; The name for the menu line. If a block of the old disk could
                ; not be saved, the line keeps the old name: SDG$TELL prints it
                ; to say which disk image on the SD card is not complete.
                RSUB    _HM_NAME, !C

                ; remember the folder of the image for VD_NEXT_DISK in the
                ; four words of VD_NXT_INFO for this drive. The first word also
                ; tells SDG$HAS_CARD to which SD card the drive may write. If
                ; this card is gone since we have read the image, then its
                ; number is the one before (see SDG$LOST).
                MOVE    R7, R1
                ADD     R1, R1
                ADD     R1, R1
                ADD     VD_NXT_INFO, R1
                MOVE    VD_SDGEN, R0
                MOVE    @R0, @R1                ; current SD card mount
                MOVE    SD_CHANGED, R0
                SUB     @R0, @R1++
                MOVE    HANDLE_DEV, R0          ; active directory = folder
                ADD     FAT32$DEV_AD_1STCLUS_LO, R0
                MOVE    @R0++, @R1++            ; first cluster: low word
                MOVE    @R0, @R1++              ; first cluster: high word
                MOVE    FB_STACK, R0
                MOVE    @R0, @R1                ; depth of the folder

                MOVE    LOG_STR_MOUNT, R8
                SYSCALL(puts, 1)
                MOVE    R7, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    _HM_SDMOUNTED7, 1

                ; We successfully loaded a manually loadable CRT/ROM and need
                ; to ensure that the menu items stays selected. This
                ; situation is similar to the one described in _HM_MOUNTED_S.
_HM_SDMOUNTED6B MOVE    R7, R8
                RSUB    CRTROM_M_GI, 1          ; convert rom id to menu idx
                RBRA    _HM_SDMOUNTED6C, C      ; OK: continue
                MOVE    ERR_FATAL_INST, R8      ; Not OK: fatal
                MOVE    ERR_FATAL_INSTA, R9
                RBRA    FATAL, 1
_HM_SDMOUNTED6C MOVE    R9, R8                  ; R8: menu index
                MOVE    1, R9                   ; R9=1: set menu item
                RSUB    OPTM_SET, 1

                ; Some CRT/ROM load actions are unmounting drives, so we need
                ; to we need to check for that and act accordingly
                RSUB    _OPTM_GK_MNT, 1

                ; 6. Redraw and show the OSM; all exits but _HM_UNLOADED pass
                ; this point. In an invisible session (OPTM_DIRECT) hide it
                ; instead. This also hides the full-screen window of the file
                ; browser.
                ; Before that comes the window that says that a file cannot be
                ; remembered, if RMB$NOTE wants one: only now, because it waits
                ; with HANDLE_IO.
                ; And another drive may be empty now, because its SD card is
                ; gone: _HM_RET would hide this from OPT_MENU_GETKEY.
_HM_SDMOUNTED7  RSUB    RMB$TELL_DUE, 1
                MOVE    VD_ALL, R8
                CMP     1, R5                   ; CRT/ROM mode?
                RBRA    _HM_SDMOUNTED7A, Z
                MOVE    R7, R8                  ; not this drive
_HM_SDMOUNTED7A RSUB    VD_MNT_ST_OTH, 1
                RSUB    _OPTM_GK_MNT, C
                MOVE    OPTM_DIRECT, R8
                MOVE    @R8, R8
                RBRA    _HM_DIRECT, !Z
                RSUB    OPTM_SHOW, 1
                RSUB    SCR$OSM_O_ON, 1
                RBRA    _HM_RET, 1

                ; Virtual drive (number in R8) is already mounted

                ; Unsaved data? Prevent any unmount/remount, see the rule at
                ; VD_ANY_DIRTY. The rule covers a drive that is switched off:
                ; here with Space, elsewhere by a reset after a warning window
                ; or by a load that resets the machine, also the load of a
                ; remembered file. A disk that is replaced by another one
                ; (Return, "Next disk") needs more: the file browser and the
                ; load of the new image come behind this question and take
                ; time. So _HM_SDMOUNTED3D asks again behind the browser, and
                ; SAVE_OLD_DISK saves what the drive hands in after that.
_HM_MOUNTED     MOVE    R7, R9
                RSUB    VD_DIRTY, 1
                RBRA    _HM_MOUNTED_C, !C       ; everything is saved: continue

                ; unsaved data: make sure the menu items mounted-marker is not
                ; deleted and then do nothing else and return
                MOVE    R7, R8                  ; R7: virtual drive number
                RSUB    VD_MENGRP, 1            ; get index of menu item
                RBRA    _HM_MOUNTED_F, !C       ; unsuccessful? fatal!
                MOVE    R9, R8                  ; OK! set menu index
                MOVE    1, R9                   ; set as "mounted"
                RSUB    OPTM_SET, 1
                RBRA    _HM_SDMOUNTED7, 1       ; redraw menu and exit

                ; unmount the whole drive?
_HM_MOUNTED_C   CMP     OPTM_KEY_SELALT, R6
                RBRA    _HM_MOUNTED_S, !Z       ; no

                ; Unmount the whole drive by stobing the image mount signal
                ; while setting the image size to zero
                MOVE    R7, R8                  ; virtual drive number
                XOR     R9, R9                  ; low word of image size
                XOR     R10, R10                ; high word of image size
                XOR     R11, R11                ; 0=read/write disk
                XOR     R12, R12
                RSUB    VD_STROBE_IM, 1
                RSUB    _HM_FORGET, 1           ; R9=0: forget the file
                RBRA    _HM_SDMOUNTED7, 1       ; redraw menu and exit

                ; Make sure the current drive stays selected in M2M$CFM_DATA.
                ; The standard semantics of menu.asm is that single-select
                ; menu items are toggle-items, so a second drive mount is
                ; toggling the single-select item to OFF. We are re-setting
                ; the OPTM_IR_STDSEL data structure to make sure that
                ; M2M$CFM_DATA is correctly treated inside OPTM_CB_SEL in
                ; options.asm. It is actually options.asm that adds drive
                ; mounting semantics to the rather generic menu.asm.
                ; This also makes sure that re-opening the menu shows the
                ; visual representation of "successfuly mounted".
                ;
                ; But menu.asm already has deleted the visual representation
                ; at this point, so we need to hack the visual representation
                ; of the currently open menu and actually print it.
_HM_MOUNTED_S   MOVE    R7, R8                  ; R7: virtual drive number
                RSUB    VD_MENGRP, 1            ; get index of menu item
                RBRA    _HM_MOUNTED_1, C

_HM_MOUNTED_F   MOVE    ERR_FATAL_INST, R8
                MOVE    ERR_FATAL_INST2, R9
                RBRA    FATAL, 1 

_HM_MOUNTED_1   MOVE    R9, R8                  ; menu index
                MOVE    1, R9                   ; set as "mounted"
                RSUB    OPTM_SET, 1
                RBRA    _HM_START_MOUNT, 1      ; show browser and mount

_HM_DIRECT      RSUB    SCR$OSM_OFF, 1          ; direct mode: OSM stays off
_HM_RET         RSUB    VD_MNT_ST_SET, 1        ; remember mount status
                SYSCALL(leave, 1)
                RET

                ; The user emptied the drive or CRT/ROM R7 of mode R5 with
                ; Space: if R9 is 0 (nothing loaded any more), the core
                ; forgets its file. All registers stay unchanged.
_HM_FORGET      CMP     0, R9
                RBRA    _HM_FORGET_RET, !Z
                MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R7, R8
                MOVE    R5, R9
                RSUB    RMB$FORGET, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
_HM_FORGET_RET  RET

; Load a disk or CRT/ROM image to the device as configured in globals.vhd
;
; Shows a progress bar while doing so, i.e. it is expected that the large
; window is open before LOAD_IMAGE is called.
;
; Input:
;   R8: drive or CRT/ROM number
;   R9: file name of disk image
;  R10: mode selector: 0=virtual drives 1=manually loadable CRTs/ROMs
;
; And HANDLE_DEV needs to be fully initialized and the status needs to be
; such, that the directory where R9 resides is active
;
; Output:
;   R8: 0=OK, error code otherwise
;   R9: image type if R8=0, otherwise 0 or optional ptr to  error msg string
LOAD_IMAGE      SYSCALL(enter, 1)

                MOVE    R8, R1                  ; R1: drive or CRT/ROM number
                MOVE    R8, R12                 ; R12: dito
                MOVE    R9, R2                  ; R2: file name
                MOVE    R10, R4                 ; R4: mode (0=vdrv, 1=crt/rom)
                MOVE    LOAD_IMAGE_NAME, R3
                MOVE    R2, @R3
                XOR     R3, R3                  ; R3: 0 until the copy begins

                CMP     0, R4                   ; mode = vdrives?
                RBRA    _LI_CRTROM, !Z          ; no

                ; Case 0: virtual drives
                MOVE    VDRIVES_BUFS, R0
                ADD     R1, R0
                MOVE    @R0, R0                 ; R0: device number            

                ; Check the file with PREP_LOAD_IMAGE before it is opened with
                ; the file handle of the drive. FLUSH_CACHE writes back
                ; through this handle, so after a rejected file it must still
                ; point to the mounted image, or the next save overwrites the
                ; rejected file. The scratch handle of dirbrowse.asm is free.
_LI_ASK         RSUB    SDG$BEGIN, 1
                MOVE    HANDLE_DEV, R8          ; R8: sd card device handle
                MOVE    _DIRBR_FH, R9           ; R9: scratch file handle
                MOVE    R2, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                CMP     0, R10                  ; R10=error code; 0=OK
                RBRA    _LI_ASK_OK, Z
                RSUB    SDG$WAS_RESET, 1        ; wrong bytes in the folder?
                RBRA    _LI_ASK, C              ; yes: once more
                RBRA    _LI_OPENFATAL, 1
_LI_ASK_OK      MOVE    R9, R8                  ; R8: scratch file handle
                MOVE    SF_CONTEXT, R9
                MOVE    @R9, R9
                MOVE    SF_CONTEXT_DATA, R10
                MOVE    @R10, R10
                RSUB    PREP_LOAD_IMAGE, 1

                ; After a reset of the SD card controller the core has seen wrong
                ; bytes: ask once more. But not if the card is gone, also after a
                ; read error (SDG$LOST): the file could not be opened again.
                RSUB    SDG$WAS_RESET, 1
                RBRA    _LI_ASKED, !C
                RSUB    SDG$CHECK, 1
                RBRA    _LI_ASK, C
_LI_ASKED       MOVE    R8, R6                  ; R6: error code=0 (means OK)
                MOVE    R9, R7                  ; R7: img type or error msg
                CMP     0, R6                   ; rejected?
                RBRA    _LI_FREAD_RET, !Z       ; yes: drive stays untouched

                ; From now on the scratch handle keeps the old file of the
                ; drive, see SAVE_OLD_DISK
                MOVE    HNDL_VD_FILES, R8
                ADD     R1, R8
                MOVE    @R8, R8
                MOVE    _DIRBR_FH, R9
                MOVE    FAT32$FDH_STRUCT_SIZE, R10
                SYSCALL(memcpy, 1)
                ADD     FAT32$FDH_FLAGS, R9     ; never dirty: the sector..
                MOVE    0, @R9                  ; ..buffer may be another one

                MOVE    HNDL_VD_FILES, R9
                RBRA    _LI_OPENFILE, 1

                ; Case 1: CRTs/ROMs
_LI_CRTROM      MOVE    CRTROM_MAN_DEV, R0
                ADD     R1, R0
                MOVE    @R0, R0                 ; R0: device number
                MOVE    HNDL_RM_FILES, R9

                ; Open file. SDG$BEGIN: if the SD card controller gets a reset
                ; from here to the end of the copy, some bytes are wrong, and a
                ; drive would save them with the next save. Then _LI_AGAIN opens
                ; and copies the file once more.
                ; One case stays: a reset in the few microseconds between the
                ; read of a FAT entry and its use. The wrong entry mostly names a
                ; cluster that the card does not have. Then the read fails, for
                ; the guard the card is gone (SDG$LOST), and the file cannot be
                ; opened again: the core stops with a fatal error, and what the
                ; other drives have not saved yet is lost.
_LI_OPENFILE    RSUB    SDG$BEGIN, 1
                MOVE    HANDLE_DEV, R8          ; R8: sd card device handle
                ADD     R1, R9
                MOVE    @R9, R9                 ; R9: file handle
                MOVE    R9, R5                  ; R5: remember file handle
                MOVE    R2, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                CMP     0, R10                  ; R10=error code; 0=OK
                RBRA    _LI_FOPEN_OK, Z
                RSUB    SDG$WAS_RESET, 1
                RBRA    _LI_AGAIN, C
                CMP     0, R4
                RBRA    _LI_OPENFATAL, Z
                MOVE    CRTROM_CSR_ST_ERR, R9
                RSUB    _LI_CSR_STATUS, 1
_LI_OPENFATAL   MOVE    ERR_FATAL_FNF, R8
                MOVE    R10, R9
                RBRA    FATAL, 1

                ; Callback function that can handle headers, sanity check
                ; the disk image, determine the type of the disk image, etc.
_LI_FOPEN_OK    MOVE    R5, R8
                MOVE    SF_CONTEXT, R9
                MOVE    @R9, R9
                MOVE    SF_CONTEXT_DATA, R10
                MOVE    @R10, R10
                RSUB    PREP_LOAD_IMAGE, 1
                RSUB    SDG$WAS_RESET, 1        ; wrong bytes? See _LI_ASK_OK
                RBRA    _LI_ANSWER, !C
                RSUB    SDG$CHECK, 1
                RBRA    _LI_AGAIN, C
_LI_ANSWER      MOVE    R8, R6                  ; R6: error code=0 (means OK)
                MOVE    R9, R7                  ; R7: img type or error msg
                CMP     0, R6                   ; everything OK?
                RBRA    _LI_ACCEPTED, Z         ; yes
                CMP     0, R4                   ; disk image mode?
                RBRA    _LI_FREAD_RET, !Z       ; no

                ; A moment ago the core has accepted this disk image, so the SD
                ; card has failed now. The drive keeps its old disk, and it has
                ; to get the handle of the old file back. Otherwise the next save
                ; writes the old disk over the new file.
                ; But if the copy had begun before _LI_AGAIN, the buffer has bytes
                ; of the new image, and they must not get into the old file. So
                ; this ends like a read error in the middle of the copy.
                MOVE    R6, R10
                CMP     0, R3
                RBRA    _LI_COPYFATAL, !Z
                MOVE    _DIRBR_FH, R8
                MOVE    R5, R9
                MOVE    FAT32$FDH_STRUCT_SIZE, R10
                SYSCALL(memcpy, 1)
                RBRA    _LI_FREAD_RET, 1

_LI_ACCEPTED    MOVE    LOAD_IMAGE_TYPE, R8
                MOVE    R9, @R8                 ; R7 will be used as a counter

                ; CRT/ROM: set the CSR to "loading" only now, right before the
                ; file overwrites the device memory. A rejected file (e.g.
                ; one that is too large) must not touch the device: the loaded
                ; cartridge keeps running and can still be unloaded.
                CMP     1, R4                   ; CRT/ROM mode?
                RBRA    _LI_PROGRESS, !Z        ; no
                MOVE    CRTROM_CSR_ST_LDNG, R9
                RSUB    _LI_CSR_STATUS, 1

                ; For showing a progress bar: Take the remaining size of the
                ; file, which is filesize minus current read position after
                ; PREP_LOAD_IMAGE and divide it by the amount of printable
                ; "progress bar characters" to obtain the target of a counter
                ; that equals one progress step in the progress bar
_LI_PROGRESS    MOVE    SCRATCH_HEX, R8
                MOVE    R5, R1
                ADD     FAT32$FDH_ACCESS_LO, R1
                MOVE    @R1, @R8++
                MOVE    R5, R1
                ADD     FAT32$FDH_ACCESS_HI, R1
                MOVE    @R1, @R8++
                MOVE    R5, R1
                ADD     FAT32$FDH_SIZE_LO, R1
                MOVE    @R1, @R8++
                MOVE    R5, R1
                ADD     FAT32$FDH_SIZE_HI, R1
                MOVE    @R1, @R8++
                MOVE    SCRATCH_HEX, R8
                MOVE    R8, R9
                ADD     2, R9
                SUB     @R8++, @R9++            ; lo/hi of remaining file size
                SUBC    @R8, @R9

                MOVE    SCR$OSM_M_DX, R10       ; R10: width of progress bar
                MOVE    @R10, R10
                SUB     6, R10
                XOR     R11, R11                ; R11: high word of width
                MOVE    SCRATCH_HEX, R1
                ADD     2, R1
                MOVE    @R1++, R8               ; R8: low of remaining file sz
                MOVE    @R1, R9                 ; R9: ditto high
                SYSCALL(divu32, 1)
                MOVE    R8, R6                  ; R6: progress counter low
                MOVE    R9, R7                  ; R7: ditto high
                MOVE    SCRATCH_DWORD, R1
                MOVE    R6, @R1++
                MOVE    R7, @R1

                ; Build a string that represents the space in the main window
                ; where we will print the progress bar
                MOVE    SP, R2                  ; save SP
                MOVE    SCR$OSM_M_DX, R10       ; reserve space on the stack
                MOVE    @R10, R10
                SUB     R10, SP
                MOVE    SP, R11
                SUB     6, R10
                MOVE    R11, R8
                MOVE    M2M$FC_HE_LEFT, @R8++
                MOVE    R10, R9
                MOVE    M2M$LD_SPACE, R10
                SYSCALL(memset, 1)
                ADD     R9, R8
                MOVE    M2M$FC_HE_RIGHT, @R8++
                MOVE    0, @R8
                MOVE    R11, R8
                MOVE    2, R9
                MOVE    SCR$OSM_M_DY, R10
                MOVE    @R10, R10
                SUB     1, R10
                MOVE    M2M$RAMROM_DEV, R1      ; activate the video ram
                MOVE    M2M$VRAM_DATA, @R1
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    0, @R1           
                RSUB    SCR$PRINTSTRXY, 1
                MOVE    3, R8
                MOVE    R10, R9
                RSUB    SCR$GOTOXY, 1
                MOVE    R2, SP                  ; restore SP
                MOVE    SCRATCH_HEX, R8         ; SCRATCH_HEX: progress char..
                MOVE    M2M$LD_PROGRESS, @R8++  ; ..plus zero terminator
                MOVE    0, @R8

                ; ------------------------------------------------------------
                ; Load disk image into buffer RAM
                ; ------------------------------------------------------------

                XOR     R1, R1                  ; R1=window: start from 0
                CMP     0, R4                   ; mode=disk image?
                RBRA    _LI_FREAD_S, Z          ; yes
                MOVE    CRTROM_MAN_4KS, R1      ; no: 4k win frpm globals.vhd
                ADD     R12, R1
                MOVE    @R1, R1

_LI_FREAD_S     XOR     R2, R2                  ; R2=start address in window
                ADD     M2M$RAMROM_DATA, R2
                MOVE    M2M$RAMROM_DATA, R3     ; R3=end of 4k page, never 0
                ADD     0x1000, R3

                MOVE    M2M$RAMROM_DEV, R8
                MOVE    R0, @R8                 ; mount buffer device handle
_LI_FREAD_NXTWN MOVE    M2M$RAMROM_4KWIN, R8    ; set 4k window
                MOVE    R1, @R8

                ; Read next byte
_LI_FREAD_NXTB  MOVE    R5, R8                  ; read next byte to R9
                SYSCALL(f32_fread, 1)
                CMP     FAT32$EOF, R10
                RBRA    _LI_FREAD_EOF, Z
                CMP     0, R10
                RBRA    _LI_FREAD_CONT, Z
                RSUB    SDG$WAS_RESET, 1
                RBRA    _LI_AGAIN, C
_LI_COPYFATAL   MOVE    ERR_FATAL_LOAD, R8
                MOVE    R10, R9
                RBRA    FATAL, 1

                ; Write byte to mount buffer
_LI_FREAD_CONT  MOVE    R9, @R2++

                ; Progress bar handling
                MOVE    SCRATCH_DWORD, R8       ; next progress char?
                MOVE    @R8++, R9
                MOVE    @R8, R8
                SUB     1, R9                   ; 16-bit decremebt by 1
                SUBC    0, R8
                MOVE    SCRATCH_DWORD, R11      ; remember new value
                MOVE    R9, @R11++
                MOVE    R8, @R11
                CMP     0, R8                   ; if not zero: continue
                RBRA    _LI_FREAD_CONT2, !Z
                CMP     0, R9
                RBRA    _LI_FREAD_CONT2, !Z
                MOVE    SCRATCH_DWORD, R11      ; if zero: progress
                MOVE    R6, @R11++              ; restore original value
                MOVE    R7, @R11
                MOVE    SCRATCH_HEX, R8         ; behind the progress char..
                ADD     2, R8                   ; .. is memory we can use
                RSUB    SAVE_DEVSEL, 1          ; save target device selection
                MOVE    M2M$RAMROM_DEV, R8      ; activate the video ram
                MOVE    M2M$VRAM_DATA, @R8
                MOVE    M2M$RAMROM_4KWIN, R8
                MOVE    0, @R8
                MOVE    SCRATCH_HEX, R8
                RSUB    SCR$PRINTSTR, 1         ; print next progress char
                MOVE    SCRATCH_HEX, R8
                ADD     2, R8
                RSUB    RESTORE_DEVSEL, 1       ; restore target dev. sel.

                ; 4k page handling
_LI_FREAD_CONT2 CMP     R3, R2                  ; end of 4k page reached?
                RBRA    _LI_FREAD_NXTB, !Z      ; no: read next byte
                ADD     1, R1                   ; inc. window counter
                MOVE    M2M$RAMROM_DATA, R2     ; start at beginning of window
                RBRA    _LI_FREAD_NXTWN, 1      ; set next window

                ; The file has to be opened and copied again. R0 and R4 are still
                ; the ones from the beginning
_LI_AGAIN       MOVE    R12, R1                 ; R1: drive or CRT/ROM number
                MOVE    LOAD_IMAGE_NAME, R2
                MOVE    @R2, R2                 ; R2: file name
                MOVE    HNDL_VD_FILES, R9
                CMP     0, R4
                RBRA    _LI_OPENFILE, Z
                MOVE    HNDL_RM_FILES, R9
                RBRA    _LI_OPENFILE, 1

                ; End of file reached
_LI_FREAD_EOF   RSUB    SDG$WAS_RESET, 1        ; are all bytes right?
                RBRA    _LI_AGAIN, C            ; no
                XOR     R6, R6                  ; 0 means all good
                XOR     R7, R7                  ; default image type/error msg
                CMP     0, R4                   ; disk image mode?
                RBRA    _LI_FREAD_PM, !Z        ; no
                MOVE    LOAD_IMAGE_TYPE, R8
                MOVE    @R8, R7                 ; restore disk image type
                MOVE    LOG_STR_LOADOK, R8      ; yes
                SYSCALL(puts, 1)
                RBRA    _LI_FREAD_RET, 1

                ; ------------------------------------------------------------
                ; Parse cartridge
                ; ------------------------------------------------------------

_LI_FREAD_PM    MOVE    LOG_STR_ROMOK, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8                  ; R8: CRT/ROM device id
                MOVE    R12, R9                 ; R9: CRT/ROM id
                MOVE    HNDL_RM_FILES, R10      ; R10: file handle
                ADD     R12, R10
                MOVE    @R10, R10
                RSUB    HANDLE_CRTROM_M, 1
                MOVE    R8, R6                  ; R6: 0=ok, else error code
                MOVE    R9, R7                  ; R7: error string: only valid
                                                ; if correct device is active

                CMP     0, R6                   ; in case of errors: redraw..
                RSUB    FRAME_FULLSCR, !Z       ; ..the frame: del. prgrs bar

_LI_FREAD_RET   MOVE    R6, @--SP               ; lift return codes over ...
                MOVE    R7, @--SP               ; the "leave hump"
                SYSCALL(leave, 1)
                MOVE    @SP++, R9               ; R9: image type
                MOVE    @SP++, R8               ; R8: status/error code
                RET

                ; subroutine: set the status of the CRT/ROM R12 with the
                ; device R0 to R9, if the device has the register for it;
                ; changes R8 and R9
_LI_CSR_STATUS  MOVE    R12, R8
                RSUB    CRTROM_HAS_CSR, 1
                RBRA    _LI_CSR_RET, !C
                MOVE    R10, @--SP
                MOVE    R9, R10
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    R0, R8
                RSUB    CRTROM_CSR_W, 1
                MOVE    @SP++, R10
_LI_CSR_RET     RET

; ----------------------------------------------------------------------------
; IO Handler:
; Meant to be polled in the main loop and while waiting for keys in the OSM
; ----------------------------------------------------------------------------

HANDLE_IO       SYSCALL(enter, 1)

                ; Ensure data integrity by preventing random writes to random
                ; SD cards when remembering on-screen-menu settings
                RSUB    ROSM_INTEGRITY, 1

                ; Detect SD card changes to be handled in drive mounting
                ; mechanisms and in the filebrowser
                MOVE    SD_CHANGED, R2
                CMP     1, @R2                  ; "changed" flag alread true?
                RBRA    _HANDLE_IO_0, Z         ; yes: do not allow reset here
                MOVE    SD_ACTIVE, R0           ; no: check status
                MOVE    M2M$CSR, R1             ; extract currently active SD
                MOVE    @R1, R1
                AND     M2M$CSR_SD_ACTIVE, R1
                CMP     @R0, R1                 ; did the card change?
                RBRA    _HANDLE_IO_0, Z         ; no: proceed
                MOVE    R1, @R0                 ; remember new status
                RSUB    SDG$LOST, 1             ; set "changed" flag
_HANDLE_IO_0    RSUB    SDG$POLL, 1

                ; HANDLE_CORE_IO: callback of the core that gets a time slice
                ; in every call of HANDLE_IO, i.e. in the main loop and in the
                ; wait loops of the OSM, the file browser and the help screens.
                ; Contract: keep all registers and return quickly; it may
                ; change the device selection. SD_CHANGED and VD_SDGEN are up
                ; to date at this point.
                RSUB    HANDLE_CORE_IO, 1
                RSUB    SDG$CORE, 1             ; what it left in the buffer

                ; Loop through all VDRIVES (if any) and check for requests
                XOR     R0, R0                  ; R0: number of virtual drive
                MOVE    VDRIVES_NUM, R1
                MOVE    @R1, R1                 ; R1: amount of vdrives
                RBRA    _HANDLE_IO_RET, Z       ; skip, if no VDRIVES

                ; read request pending?
_HANDLE_IO_1    MOVE    R0, R8
                MOVE    VD_RD, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; read request?
                RBRA    _HANDLE_IO_NXT, !Z      ; no: next drive, if any

                ; handle read request
                MOVE    R0, R8
                RSUB    HANDLE_DRV_RD, 1

                ; next drive, if applicable
_HANDLE_IO_NXT  ADD     1, R0                   ; next drive
                CMP     R0, R1                  ; done?
                RBRA    _HANDLE_IO_1, !Z        ; no, continue

                ; write request pending?
                XOR     R0, R0                  ; R0: number of virtual drive
_HANDLE_IO_2    MOVE    R0, R8
                MOVE    VD_WR, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; write request?
                RBRA    _HANDLE_IO_NXT2, !Z     ; no: next drive, if any

                ; handle write request
                MOVE    R0, R8
                RSUB    HANDLE_DRV_WR, 1

                ; next drive, if applicable
_HANDLE_IO_NXT2 ADD     1, R0                   ; next drive
                CMP     R0, R1                  ; done?
                RBRA    _HANDLE_IO_2, !Z        ; no, continue

                RSUB    SDG$CLEAN, 1            ; drives without their SD card

                ; Any cache dirty => handle background writing, but only for
                ; one drive. All drives share the 512-byte sector buffer of
                ; the FAT32 library. If two drives took turns, each change
                ; would cost a write and a read of a complete sector: about
                ; five times the traffic on the SD card, and longer waiting
                ; times for the read and write requests of the core.
                ;
                ; A drive that is already flushing goes first. When it is done,
                ; or when the core writes to it again (vdrives.vhd then clears
                ; its flushing flag), the next drive gets its turn.
                XOR     R0, R0                  ; R0: number of virtual drive
_HANDLE_IO_3    MOVE    R0, R8
                MOVE    VD_CACHE_DIRTY, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; cache dirty?
                RBRA    _HANDLE_IO_NXT3, !Z     ; no: next drive, if any
                MOVE    R0, R8
                MOVE    VD_CACHE_FLUSHING, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; flushing already in progress?
                RBRA    _HANDLE_IO_FLSH, Z      ; yes: continue with this drive

_HANDLE_IO_NXT3 ADD     1, R0                   ; next drive
                CMP     R0, R1                  ; done?
                RBRA    _HANDLE_IO_3, !Z        ; no, continue

                ; No drive is currently flushing: start the first one whose
                ; anti-thrashing delay is over
                XOR     R0, R0                  ; R0: number of virtual drive
_HANDLE_IO_4    MOVE    R0, R8
                MOVE    VD_CACHE_DIRTY, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; cache dirty?
                RBRA    _HANDLE_IO_NXT4, !Z     ; no: next drive, if any
                MOVE    R0, R8
                MOVE    VD_CACHE_FLUSH_ST, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; allowed to start flushing?
                RBRA    _HANDLE_IO_FLSH, Z      ; yes: start with this drive

_HANDLE_IO_NXT4 ADD     1, R0                   ; next drive
                CMP     R0, R1                  ; done?
                RBRA    _HANDLE_IO_4, !Z        ; no, continue
                RBRA    _HANDLE_IO_RET, 1       ; nothing to flush at all

                ; handle dirty cache and background writing (aka flushing)
_HANDLE_IO_FLSH MOVE    R0, R8
                RSUB    FLUSH_CACHE, 1

_HANDLE_IO_RET  SYSCALL(leave, 1)
                RET

; Handle read request from drive number in R8:
;
; Transfer the data requested by the core from the linear disk image buffer
; to the internal buffer inside the core
;
; @TODO: Sanity check as described in vdrives.vhd protocol comment (3)
HANDLE_DRV_RD   SYSCALL(enter, 1)

                MOVE    R8, R11                 ; R11: virtual drive ID

                MOVE    VD_SIZEB, R9            ; virtual drive ID still in R8
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R0                  ; R0=# bytes to be transmitted
                MOVE    R11, R8
                MOVE    VD_4K_WIN, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R1                  ; R1=start 4k win of transmis.
                MOVE    R11, R8
                MOVE    VD_4K_OFFS, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R2                  ; R2=start offs in 4k win

                ; transmit data to internal buffer of drive
                MOVE    R11, R8
                MOVE    VD_ACK, R9              ; ackknowledge sd_rd_i
                MOVE    1, R10
                RSUB    VD_DRV_WRITE, 1

                MOVE    M2M$RAMROM_DEV, R3      ; R3=device selector
                MOVE    M2M$RAMROM_4KWIN, R4    ; R4=window selector
                MOVE    M2M$RAMROM_DATA, R5     ; R5=data window
                ADD     R2, R5                  ; start offset within window
                XOR     R6, R6                  ; R6=# transmitted bytes
                MOVE    M2M$RAMROM_DATA, R7     ; R7=end of window marker
                ADD     0x1000, R7

_HDR_SEND_LOOP  CMP     R6, R0                  ; transmission done?
                RBRA    _HDR_SEND_DONE, Z       ; yes

                MOVE    VDRIVES_BUFS, R9        ; array of buf RAM device IDs
                ADD     R11, R9                 ; select right ID for vdrive
                MOVE    @R9, @R3                ; select device
                MOVE    R1, @R4                 ; select window in RAM
                MOVE    @R5++, R12              ; R12=next byte from disk img

                MOVE    VD_B_ADDR, R8           ; write buffer: address
                MOVE    R6, R9
                RSUB    VD_CAD_WRITE, 1

                MOVE    VD_B_DOUT, R8           ; write buffer: data out
                MOVE    R12, R9
                RSUB    VD_CAD_WRITE, 1

                MOVE    VD_B_WREN, R8           ; strobe write enable
                MOVE    1, R9
                RSUB    VD_CAD_WRITE, 1
                XOR     R9, R9                  ; release it, otherwise the ACK
                                                ; in HANDLE_DRV_WR writes into
                                                ; the buffer of the drive
                RSUB    VD_CAD_WRITE, 1

                ADD     1, R6                   ; next byte

                CMP     R5, R7                  ; window boundary reached?
                RBRA    _HDR_SEND_LOOP, !Z      ; no
                ADD     1, R1                   ; next window
                MOVE    M2M$RAMROM_DATA, R5     ; byte zero in next window
                RBRA    _HDR_SEND_LOOP, 1

                ; unassert ACK
_HDR_SEND_DONE  MOVE    R11, R8                 ; virtual drive ID
                MOVE    VD_ACK, R9              ; unassert ACK
                XOR     R10, R10
                RSUB    VD_DRV_WRITE, 1

                SYSCALL(leave, 1)
                RET

; Handle write request from drive number in R8:
;
; Transfer the data provided by the core to the linear disk image buffer.
; This is something like a RAM disk and provides persistence until the next
; reset or power off.
;
; Caveat: The QNICE SD card system is too slow for some MiSTer cores (for
; example, the C64 core) which expect certain timing characteristics while
; writing. This is why we went for the slightly more complicated
; cached/buffered solution that does the physical writing at a later stage.
HANDLE_DRV_WR   SYSCALL(enter, 1)

                MOVE    R8, R0                  ; R0: drive number

                ; target write address in bytes HI/LO
                MOVE    R0, R8
                MOVE    VD_BYTES_H, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R1                  ; R1: target bytes hi

                MOVE    R0, R8
                MOVE    VD_BYTES_L, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R2                  ; R2: target bytes lo

                ; to-be-written block-size in bytes
                MOVE    R0, R8
                MOVE    VD_SIZEB, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R3                  ; R3: to-be-written amt bytes

                ; 4k window and offset in disk mount buffer
                MOVE    R0, R8
                MOVE    VD_4K_WIN, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R4                  ; R4: 4k window
                MOVE    R0, R8
                MOVE    VD_4K_OFFS, R9
                RSUB    VD_DRV_READ, 1
                MOVE    M2M$RAMROM_DATA, R5
                ADD     R8, R5                  ; R5: offset in 4k window

                ; A reset can end the request at any time, and then the address
                ; may be another one. So the drive still has to wait now.
                MOVE    R0, R8
                MOVE    VD_WR, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8
                RBRA    _HDW_RET, !Z

                XOR     R6, R6                  ; R6: transmitted bytes
                MOVE    M2M$RAMROM_DATA, R7     ; R7=end of window marker
                ADD     0x1000, R7

                ; read next to-be-written byte from disks internal buffer
_HDW_NEXT_BYTE  MOVE    VD_B_ADDR, R8           ; set address within buffer
                MOVE    R6, R9                  ; R6: transm. bytes = address
                RSUB    VD_CAD_WRITE, 1
                MOVE    R0, R8
                MOVE    VD_B_DIN, R9            ; read byte from above addr
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R12                 ; R12: next byte from int. buf

                ; prepare disk image buffer to store next byte
                MOVE    M2M$RAMROM_DEV, R8
                MOVE    VDRIVES_BUFS, R9        ; array of buf RAM device IDs
                ADD     R0, R9                  ; select right ID for vdrive
                MOVE    @R9, @R8
                MOVE    M2M$RAMROM_4KWIN, R8
                MOVE    R4, @R8

                ; write next byte to disk image buffer
                MOVE    R12, @R5++              ; write byte to RAM buffer
                ADD     1, R6                   ; one more byte transmitted
                CMP     R3, R6                  ; done?
                RBRA    _HDW_DONE, Z            ; yes

                ; handle 4k window boundary
                CMP     R5, R7                  ; 4k boundary reached?
                RBRA    _HDW_NEXT_BYTE, !Z      ; no: next byte
                MOVE    M2M$RAMROM_DATA, R5     ; yes: reset offset
                ADD     1, R4                   ; next 4k window
                RBRA    _HDW_NEXT_BYTE, 1

                ; ackknowledge sd_wr_i, if the drive is still waiting for it
_HDW_DONE       MOVE    R0, R8
                MOVE    VD_ACK, R9
                MOVE    VD_ACK_WR, R10
                RSUB    VD_DRV_WRITE, 1

                ; unassert ACK
                MOVE    R0, R8
                MOVE    VD_ACK, R9
                XOR     R10, R10
                RSUB    VD_DRV_WRITE, 1

_HDW_RET        SYSCALL(leave, 1)
                RET

; Save the blocks of a drive that belong to its old disk image:
;
; While LOAD_IMAGE copies a new disk image, nobody serves the drive. A block that
; it hands in meanwhile belongs to the old disk, but the buffer holds the new image
; already. Everything else of the old disk is on the SD card (HANDLE_MOUNTING has
; waited for that). So write the block into the old file, without the buffer.
; LOAD_IMAGE keeps the old file handle in _DIRBR_FH.
;
; If this does not work, SDG$LOST is called, and the block stays where it is. Then
; the new image has lost its SD card as well. So nothing of it is saved, and
; SDG$TELL says that data is lost.
;
; The same happens if the same block comes SOD_ROUNDS times: a drive that keeps its
; request after the acknowledge would never let us go on, and HANDLE_IO would put the
; block into the new image. All drives lose their card then, not only this one. A
; drive that hands in one block after the other, for example a hard disk that the
; machine is filling, may take as long as it needs.
;
; Input:  R8: drive number
;         R9: 0=there was no disk image: the blocks belong to nothing
; Output: Carry=1: a block of the old disk is not saved, else Carry=0
;         All registers remain unchanged
SOD_ROUNDS      .EQU    0x0100
SAVE_OLD_DISK   SYSCALL(enter, 1)

                MOVE    R8, R0                  ; R0: drive number
                MOVE    R9, R1                  ; R1: is there an old file?
                MOVE    SOD_ROUNDS, R5          ; R5: limit for one block

_SOD_BLOCK      MOVE    R0, R8
                MOVE    VD_WR, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8                   ; does a block wait?
                RBRA    _SOD_RET, !Z            ; no: done

                MOVE    R6, R2                  ; the place of the last block
                MOVE    R7, R3
                MOVE    R0, R8                  ; R6, R7: place of this one
                MOVE    VD_BYTES_L, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R6
                MOVE    R0, R8
                MOVE    VD_BYTES_H, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R7
                CMP     R2, R6
                RBRA    _SOD_OTHER, !Z
                CMP     R3, R7
                RBRA    _SOD_COUNT, Z
_SOD_OTHER      MOVE    SOD_ROUNDS, R5          ; another block: count anew
_SOD_COUNT      SUB     1, R5
                RBRA    _SOD_LOST, Z
                CMP     0, R1
                RBRA    _SOD_ACK, Z
                MOVE    R0, R8
                RSUB    SDG$HAS_CARD, 1
                RBRA    _SOD_NOT_SAVED, !C

                ; If the user has picked the same file again, the block belongs
                ; to the new image as well: HANDLE_IO takes it as always
                MOVE    HNDL_VD_FILES, R8
                ADD     R0, R8
                MOVE    @R8, R8
                ADD     FAT32$FDH_START_CLUS_LO, R8
                MOVE    _DIRBR_FH, R9
                ADD     FAT32$FDH_START_CLUS_LO, R9
                CMP     @R8++, @R9++            ; FDH_START_CLUS_HI follows
                RBRA    _SOD_WRITE, !Z
                CMP     @R8, @R9
                RBRA    _SOD_RET, Z

                ; place in the file and size of the block
_SOD_WRITE      MOVE    R0, R8
                MOVE    VD_BYTES_H, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R10                 ; R10: place: high word
                MOVE    R0, R8
                MOVE    VD_SIZEB, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R3                  ; R3: amount of bytes
                MOVE    R0, R8
                MOVE    VD_BYTES_L, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R4                  ; R4: place: low word

                MOVE    R0, R8                  ; the drive still has to wait
                MOVE    VD_WR, R9               ; now, see HANDLE_DRV_WR
                RSUB    VD_DRV_READ, 1
                CMP     1, R8
                RBRA    _SOD_RET, !Z

                RSUB    SDG$BEGIN, 1
                MOVE    R4, R9
                MOVE    _DIRBR_FH, R8
                SYSCALL(f32_fseek, 1)
                CMP     0, R9
                RBRA    _SOD_ERROR, !Z

                XOR     R4, R4                  ; R4: bytes written
_SOD_BYTE       MOVE    VD_B_ADDR, R8           ; read the next byte from the..
                MOVE    R4, R9                  ; ..buffer of the drive
                RSUB    VD_CAD_WRITE, 1
                MOVE    R0, R8
                MOVE    VD_B_DIN, R9
                RSUB    VD_DRV_READ, 1
                MOVE    R8, R9
                MOVE    _DIRBR_FH, R8
                SYSCALL(f32_fwrite, 1)
                CMP     0, R9
                RBRA    _SOD_ERROR, !Z
                ADD     1, R4
                CMP     R3, R4                  ; done?
                RBRA    _SOD_BYTE, !Z

_SOD_FLUSH      MOVE    _DIRBR_FH, R8
                SYSCALL(f32_fflush, 1)
                CMP     0, R9
                RBRA    _SOD_NO_FLUSH, !Z

                ; Now the drive may go on. The acknowledge makes its cache dirty,
                ; but the cache is the one of the new disk image.
_SOD_ACK        MOVE    R0, R8
                MOVE    VD_ACK, R9
                MOVE    VD_ACK_WR, R10
                RSUB    VD_DRV_WRITE, 1
                XOR     R10, R10
                RSUB    VD_DRV_WRITE, 1
                MOVE    VD_CACHE_DIRTY, R9
                RSUB    VD_DRV_WRITE, 1
                RBRA    _SOD_BLOCK, 1           ; maybe one more

                ; A reset of the SD card controller: the end of the file and any
                ; other error can come from wrong bytes in the FAT. Once more.
_SOD_ERROR      RSUB    SDG$WAS_RESET, 1
                RBRA    _SOD_BLOCK, C

                ; What is behind the end of the file has no place there. This
                ; is the same as in FLUSH_CACHE.
                CMP     FAT32$EOF, R9
                RBRA    _SOD_FLUSH, Z
                CMP     FAT23$ERR_SEEKTOOLARGE, R9
                RBRA    _SOD_ACK, Z
_SOD_NO_FLUSH   CMP     SDG_ERR_LATE, R9        ; not written: once more
                RBRA    _SOD_BLOCK, Z
_SOD_LOST       RSUB    SDG$LOST, 1
                CMP     0, R1                   ; no old disk
                RBRA    _SOD_RET, Z
_SOD_NOT_SAVED  SYSCALL(leave, 1)
                OR      0x0004, SR              ; set Carry
                RET

_SOD_RET        SYSCALL(leave, 1)
                AND     0xFFFB, SR              ; clear Carry
                RET

; ----------------------------------------------------------------------------
; Disk image cache flushing:
;
; 1. Any write (i.e. any sd_wr_i for the current drive) resets the flushing
;    process because the cache is dirty again and we need to prevent
;    inconsistencies. To "reset" means to "restart at the appropriate time".
; 
; 2. We only start flushing, if for the last two seconds there were no writes.
;    Reason: The drives tend to perform multiple writes to the virtual drive
;    in a row and this would lead to "trashing" when it comes to flushing the
;    cache as each write restarts the whole flushing process.
; 
;    The logic of waiting at least two seconds before we can start flushing
;    and the logic to reset the flushing when a new write comes in is
;    implemented in hardware in vdrives.vhd.
;
; 3. We work in iterations (amount defined in config.vhd): Only a very small
;    amount of bytes is written per iteration to make sure we do not
;    time-out the core: Some cores are very strict when it comes to the
;    intervals between sd_wr_i and sd_ack_o.
;
; 4. The state between iterations is saved in VDRIVES_* variables.
;
; 5. Only one drive is flushed at a time, see HANDLE_IO.
;
; 6. A drive only writes to the SD card that its disk image came from, see
;    sdguard.asm. If the card is gone, nothing happens here: SDG$TELL tells the
;    user and unmounts the drive.
;
; 7. If the iterations of a sector take too long together, SDG_BLOCK does not
;    write it, and the process starts again. From then on until the end of the
;    process, each iteration writes a complete sector. So it comes to an end, no
;    matter how rarely we are called.
; ----------------------------------------------------------------------------

; FLUSH_CACHE
; Input:   R8 virtual drive number
; Output:  none, registers remain unchanged
FLUSH_CACHE     SYSCALL(enter, 1)

                MOVE    R8, R0                  ; R0: virtual drive number
                MOVE    HNDL_VD_FILES, R1
                ADD     R0, R1
                MOVE    @R1, R1                 ; R1: image-file handle

                RSUB    SDG$HAS_CARD, 1         ; same SD card?
                RBRA    _FC_RET, !C             ; no: do not write

                ; A drive that has lost its SD card is empty now, but it still
                ; has the file handle of its last disk image. If the machine
                ; writes to it all the same, there is no place for the data.
                MOVE    R0, R2
                ADD     R2, R2
                ADD     R2, R2
                ADD     VD_NXT_INFO, R2
                CMP     0, @R2                  ; no disk image remembered
                RBRA    _FC_MINE, !Z
                CMP     0, @R1                  ; file handle: see _FC_BEGIN
                RBRA    _FC_DONE, !Z            ; forget the data

                ; has the flushing already begun earlier?
_FC_MINE        MOVE    VD_CACHE_FLUSHING, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8
                RBRA    _FC_CONT, Z             ; yes: continue

                ; flushing has not begun, yet: can we start because the
                ; minimum delay is over?
                MOVE    R0, R8
                MOVE    VD_CACHE_FLUSH_ST, R9
                RSUB    VD_DRV_READ, 1
                CMP     1, R8  
                RBRA    _FC_RET, !Z             ; no: return from FLUSH_CACHE

                ; Prepare the flushing process: we also come here when a
                ; process has to start again

                ; check for valid file handle
_FC_BEGIN       CMP     0, @R1
                RBRA    _FC_PREP, !Z
                MOVE    ERR_FATAL_FZERO, R8
                XOR     R9, R9
                RBRA    FATAL, 1

                ; the size of the image file is equal to the size of the
                ; RAM cache: determine size and store as counter that
                ; will decrement to zero as we are flushing the buffer
                ; (aka amount of bytes still to be written)
_FC_PREP        RSUB    SDG$BEGIN, 1
                MOVE    R1, R8
                ADD     FAT32$FDH_SIZE_LO, R8
                MOVE    VDRIVES_FLUSH_L, R9
                ADD     R0, R9
                MOVE    @R8, @R9
                MOVE    R1, R8
                ADD     FAT32$FDH_SIZE_HI, R8
                MOVE    VDRIVES_FLUSH_H, R9
                ADD     R0, R9
                MOVE    @R8, @R9

                ; reset 4K window and offset
                MOVE    VDRIVES_FL_4K, R8
                ADD     R0, R8
                MOVE    0, @R8
                MOVE    VDRIVES_FL_OFS, R8
                ADD     R0, R8
                MOVE    0, @R8

                ; Seek to position 0 within the image file. What an earlier
                ; process has left in the sector buffer is void.
                MOVE    R1, R8
                ADD     FAT32$FDH_FLAGS, R8
                MOVE    FAT32$FDHF_DIRTY, R9
                NOT     R9, R9
                AND     R9, @R8
                MOVE    R1, R8
                XOR     R9, R9
                XOR     R10, R10
                SYSCALL(f32_fseek, 1)
                CMP     0, R9                   ; seek worked?
                RBRA    _FC_START, Z            ; yes
                MOVE    ERR_FATAL_SEEK, R8      ; no, R9 contains err. no.
                RBRA    _FC_ERROR, 1

                ; set the flag that signals: flushing in progress
_FC_START       MOVE    SDG_FLAGS, R8           ; nothing dropped so far
                AND     0xFFFD, @R8             ; delete SDG_F_DROP
                MOVE    R0, R8
                MOVE    VD_CACHE_FLUSHING, R9
                MOVE    1, R10
                RSUB    VD_DRV_WRITE, 1
                RBRA    _FC_RET, 1

                ; Continue with a flushing process that alrady begun earlier

                ; If a sector was dropped, then the process starts again: the
                ; last access to the SD card was too long ago (SDG_BLOCK)
_FC_CONT        MOVE    SDG_FLAGS, R8
                MOVE    @R8, R8
                AND     SDG_F_DROP, R8
                RBRA    _FC_BEGIN, !Z

                ; All files share the sector buffer of the FAT32 library, and
                ; a mount of the SD card drops its content, for example the
                ; mount after an error in _RMB_AUTO (remember.asm). If there
                ; were bytes of this drive in the buffer, its file handle is
                ; still marked as dirty, but it does not own the buffer any
                ; more. These bytes are not on the card, so start again: the
                ; disk image in the RAM is complete.
                MOVE    R1, R8
                ADD     FAT32$FDH_FLAGS, R8
                MOVE    @R8, R8
                AND     FAT32$FDHF_DIRTY, R8
                RBRA    _FC_CONT_1, Z           ; nothing in the buffer
                MOVE    R1, R8
                ADD     FAT32$FDH_DEVICE, R8
                MOVE    @R8, R8
                ADD     FAT32$DEV_BUFFERED_FDH, R8
                CMP     @R8, R1                 ; still our buffer?
                RBRA    _FC_PREP, !Z            ; no

                ; retrieve 4K window and offset and retrieve amount of
                ; bytes that still need to be written
_FC_CONT_1      XOR     R3, R3                  ; R3: bytes wrtn. in this itr.
                MOVE    VDRIVES_ITERSIZ, R2
                ADD     R0, R2
                MOVE    @R2, R2                 ; R2: size of this iteration
                MOVE    VDRIVES_FL_4K, R4
                ADD     R0, R4
                MOVE    @R4, R4                 ; R4: 4k win
                MOVE    VDRIVES_FL_OFS, R5
                ADD     R0, R5
                MOVE    @R5, R5                 ; R5: offset in win
                MOVE    VDRIVES_FLUSH_L, R6
                ADD     R0, R6
                MOVE    @R6, R6                 ; R6: bytes to-be-written lo
                MOVE    VDRIVES_FLUSH_H, R7
                ADD     R0, R7
                MOVE    @R7, R7                 ; R7: bytes to-be-written hi

                ; Complete sectors? Check the SD card now, because at the end
                ; of the sector it is too late, and go on to the end of the
                ; sector.
                MOVE    SDG_FLAGS, R8
                MOVE    @R8, R8
                AND     SDG_F_SLOW, R8
                RBRA    _FC_FL, Z
                RSUB    SDG$CHECK, 1
                RBRA    _FC_RET, !C             ; the card is gone
                MOVE    R5, R8
                AND     0x01FF, R8
                MOVE    0x0200, R2              ; size of a sector
                SUB     R8, R2

                ; access cache RAM: select device and 4k window
_FC_FL          MOVE    M2M$RAMROM_DEV, R8
                MOVE    VDRIVES_BUFS, R9        ; array of buf RAM device IDs
                ADD     R0, R9
                MOVE    @R9, @R8
                MOVE    M2M$RAMROM_4KWIN, R8
                MOVE    R4, @R8
                MOVE    M2M$RAMROM_DATA, R8
                ADD     R5, R8
                MOVE    @R8, R9                 ; R9: next byte to be written

                ; write next byte to SD card
                MOVE    R1, R8                  ; R1: file handle
                SYSCALL(f32_fwrite, 1)          ; write R9 to the SD card
                CMP     0, R9                   ; write successful?
                RBRA    _FC_1, Z                ; yes
                MOVE    ERR_FATAL_WRITE, R8     ; no, R9 contains err. no.
                RBRA    _FC_ERROR, 1

                ; one more byte was written: handle various counters
_FC_1           ADD     1, R3                   ; +1 in current iteration
                ADD     1, R5                   ; +1 in current 4k win. offs.
                SUB     1, R6                   ; 16-bit -1 for tbw counter
                SUBC    0, R7

                ; 16-bit check, if complete buffer was written
                CMP     0, R6
                RBRA    _FC_2, !Z
                CMP     0, R7
                RBRA    _FC_2, !Z

                ; we are done: complete buffer was written
                ; flush SD card internal buffer
_FC_LAST        MOVE    R1, R8
                SYSCALL(f32_fflush, 1)
                CMP     0, R9                   ; successful?
                RBRA    _FC_FLUSHED, Z          ; yes
_FC_FLSH_ERR    MOVE    ERR_FATAL_FLUSH, R8     ; no, R9 contains err. no

                ; Were there wrong bytes in the FAT, because the SD card
                ; controller got a reset? Then the process starts again. Is the SD
                ; card gone? Otherwise show the error message and halt the core
_FC_ERROR       RSUB    SDG$WAS_RESET, 1
                RBRA    _FC_CARD, !C
                MOVE    SDG_FLAGS, R8
                OR      SDG_F_DROP, @R8
                RBRA    _FC_RET, 1
_FC_CARD        MOVE    SD_CHANGED, R10
                CMP     0, @R10
                RBRA    FATAL, Z
                RBRA    _FC_RET, 1

                ; done: mark cache as clean and return from subroutine
_FC_FLUSHED     MOVE    SDG_FLAGS, R8           ; was a sector dropped?
                MOVE    @R8, R8
                AND     SDG_F_DROP, R8
                RBRA    _FC_BEGIN, !Z           ; yes: once more
_FC_DONE        MOVE    SDG_FLAGS, R8
                AND     0xFFF7, @R8             ; delete SDG_F_SLOW
                MOVE    R0, R8
                MOVE    VD_CACHE_DIRTY, R9
                MOVE    0, R10
                RSUB    VD_DRV_WRITE, 1
                RBRA    _FC_RET, 1

                ; not done: did the increase of the offs. lead to new 4k win.?
_FC_2           CMP     0x1000, R5
                RBRA    _FC_3, !Z
                XOR     R5, R5                  ; reset offset within window
                ADD     1, R4                   ; next window

                ; iteration complete?
_FC_3           CMP     R3, R2
                RBRA    _FC_FL, !Z              ; no: continue with iteration

                ; complete sector: write it while the check still counts
                MOVE    SDG_FLAGS, R8
                MOVE    @R8, R8
                AND     SDG_F_SLOW, R8
                RBRA    _FC_4, Z
                MOVE    R1, R8
                SYSCALL(f32_fflush, 1)
                CMP     0, R9
                RBRA    _FC_FLSH_ERR, !Z

                ; iteration complete: remember next valid 4k window and offset
                ; and remember 16-bit to-be-written (tbw) counter
_FC_4           MOVE    VDRIVES_FL_4K, R8
                ADD     R0, R8
                MOVE    R4, @R8
                MOVE    VDRIVES_FL_OFS, R8
                ADD     R0, R8
                MOVE    R5, @R8
                MOVE    VDRIVES_FLUSH_L, R8
                ADD     R0, R8
                MOVE    R6, @R8
                MOVE    VDRIVES_FLUSH_H, R8
                ADD     R0, R8
                MOVE    R7, @R8

_FC_RET         SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Debug mode:
; Hold "Run/Stop" + "Cursor Up" and then while holding these, press "Help"
; ----------------------------------------------------------------------------

                ; Debug mode: Exits the main loop and starts the QNICE
                ; Monitor which can be used to debug via UART and a
                ; terminal program. You can return to the Shell by using
                ; the Monitor C/R command while entering an address shown
                ; in the terminal.
CHECK_DEBUG     INCRB
                MOVE    M2M$KEY_UP, R0
                OR      M2M$KEY_RUNSTOP, R0
                OR      M2M$KEY_HELP, R0
                MOVE    M2M$KEYBOARD, R1        ; read keyboard status
                MOVE    @R1, R2
                NOT     R2, R2                  ; convert low active to hi
                AND     R0, R2
                CMP     R0, R2                  ; key combi pressed?
                DECRB
                RBRA    START_MONITOR, Z        ; yes: enter debug mode
                RET                             ; no: return to main loop
                
                ; print info message via UART that shows how to return back
                ; to the shell (either main loop or restart)
                ; in RELEASE mode, you can also return to where you left off
                ; else you can only restart the Shell
START_MONITOR   MOVE    DBG_START1, R8
                SYSCALL(puts, 1)

#ifdef RELEASE
                MOVE    _START_MON_GO, R8 
                SYSCALL(puthex, 1)
                MOVE    DBG_START2, R8
                SYSCALL(puts, 1)
                MOVE    START_SHELL, R8
                SYSCALL(puthex, 1)
                MOVE    DBG_START3, R8
                SYSCALL(puts, 1)

                ; enter the QNICE Monitor without allowing the QNICE Monitor
                ; to tamper the stack or to reset the status register
                INCRB
                RBRA    QMON$SOFTMON, 1
_START_MON_GO   DECRB
                RET
#else
                MOVE    START_SHELL, R8
                SYSCALL(puthex, 1)
                MOVE    DBG_START2, R8
                SYSCALL(puts, 1)

                SYSCALL(exit, 1)                ; small/irrelevant stack leak
#endif

; ----------------------------------------------------------------------------
; Fatal error:
;
; Output message to the screen and to the serial terminal and then quit to the
; QNICE Monitor. This is invisible to end users but might be helpful for
; debugging purposes, if you are able to connect a JTAG interface.
;
; FATAL_IDX is the variant for errors in config.vhd: The error code is the index
; of the wrong menu item, and the line "Item index = error code." follows after
; the message. So do not repeat this line inside of the message.
;
; R8: Pointer to error message
; R9: Error code for additional debugging info; FATAL does not show a zero
; ----------------------------------------------------------------------------

FATAL_IDX       MOVE    ERR_ITEMIDX, R1         ; line behind the message
                RBRA    _FATAL_START, 1

FATAL           XOR     R1, R1                  ; no additional line

                ; (we can use R0 and R1 of the caller: we never return)
_FATAL_START    MOVE    R8, R0

                ; make sure we have a large window where we can print
                ; the error message
                RSUB    SCR$OSM_OFF, 1          ; hide opt. menu just in case
                RSUB    SCR$OSM_M_ON, 1
                RSUB    SCR$CLR, 1
                MOVE    SCR$ILX, R8             ; keep 1 space left margin
                MOVE    1, @R8

                ; output error message
                MOVE    ERR_FATAL, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)
                MOVE    R0, R8                  ; actual error message
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)

                CMP     0, R1                   ; additional line?
                RBRA    _FATAL_NOIDX, Z
                MOVE    R1, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)
                RBRA    _FATAL_CODE, 1          ; an index can be zero

_FATAL_NOIDX    CMP     0, R9
                RBRA    _FATAL_END, Z
_FATAL_CODE     MOVE    ERR_CODE, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)
                MOVE    R9, R8
                MOVE    SCRATCH_HEX, R9
                RSUB    WORD2HEXSTR, 1
                MOVE    R9, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)

_FATAL_END      MOVE    NEWLINE, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(crlf, 1)

                MOVE    ERR_FATAL_STOP, R8
                RSUB    SCR$PRINTSTR, 1
                SYSCALL(puts, 1)

                SYSCALL(exit, 1)

; ----------------------------------------------------------------------------
; Screen handling
; ----------------------------------------------------------------------------

; Fill the whole screen with the main window
FRAME_FULLSCR   SYSCALL(enter, 1)
                RSUB    SCR$CLR, 1              ; clear screen                                
                MOVE    SCR$OSM_M_X, R8         ; retrieve frame coordinates
                MOVE    @R8, R8
                MOVE    SCR$OSM_M_Y, R9
                MOVE    @R9, R9
                MOVE    SCR$OSM_M_DX, R10
                MOVE    @R10, R10
                MOVE    SCR$OSM_M_DY, R11
                MOVE    @R11, R11
                RSUB    SCR$PRINTFRAME, 1       ; draw frame
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; Strings and Libraries
; ----------------------------------------------------------------------------

; "Outsourced" code from shell.asm, i.e. this code directly accesses the
; shell.asm environment incl. all variables
#include "coreinfo.asm"
#include "crts-and-roms.asm"
#include "filters.asm"
#include "gencfg.asm"
#include "options.asm"
#include "selectfile.asm"
#include "shortcuts.asm"
#include "strings.asm"
#include "vdrives.asm"
#include "whs.asm"
#include "remember.asm"
#include "sdguard.asm"

; only in a release build: there is no room for the warning windows and their
; texts if the firmware runs in RAM
#ifdef RELEASE
#include "warnings.asm"
#endif

; framework libraries
#include "dirbrowse.asm"
#include "keyboard.asm"
#include "menu.asm"
#include "screen.asm"
#include "tools.asm"
