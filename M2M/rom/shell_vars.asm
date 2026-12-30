; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Variables for shell.asm and its direct includes:
; options.asm
;
; done by sy2002 in 2023 and licensed under GPL v3
; ****************************************************************************


#include "dirbrowse_vars.asm"
#include "keyboard_vars.asm"
#include "screen_vars.asm"

#include "menu_vars.asm"
#include "shortcuts_vars.asm"

; reset handling
WELCOME_SHOWN   .BLOCK 1                        ; we need to trust that this
                                                ; is 0 on system coldstart

; option menu
OPTM_ICOUNT     .BLOCK 1                        ; amount of menu items
OPTM_SCOUNT     .BLOCK 1                        ; amount of submenus
OPTM_MAXHT      .BLOCK 1                        ; largest view height (for..
                                                ; ..the check at start-up)
OPTM_START      .BLOCK 1                        ; initially selected menu item
OPTM_SELECTED   .BLOCK 1                        ; last options menu selection
OPTM_MNT_STATUS .BLOCK 1                        ; drive mount status; all drvs
OPTM_DTY_STATUS .BLOCK 1                        ; cache dirty status; all drvs

; OPTM_HEAP is used by the option menu to save the modified filenames of
; disk images used by mounted drives: Filenames need to be abbreviated by
; "..." if they are too long. See also HELP_MENU and HANDLE_MOUNTING.
;
; OPTM_HEAP also stores the replacement strings for %s within submenu
; headlines/entry points and the replacem. strings for %s for CRT/ROM loading
;
; Each reserved memory block for one string is @SCR$OSM_O_DX in size.
;
; Memory map:
;
; VDrive strings:   <amount of virtual drives> x @SCR$OSM_O_DX
; Submenu strings:  <amount of submenus> x @SCR$OSM_O_DX
; CRT/ROM strings:  <amount of manual loadable CRTs/ROMs> x @SCR$OSM_O_DX
; Parking slots:    <amount of virtual drives> x @SCR$OSM_O_DX
;
; OPTM_HEAP_LAST points to the first parking slot. The parking slot of virtual
; drive n (at @OPTM_HEAP_LAST + n x @SCR$OSM_O_DX) holds the text of the line
; of the drive while the cache dirty "Saving" message is shown.
; See also OPTM_CB_SHOW and HELP_MENU.
OPTM_HEAP       .BLOCK 1
OPTM_HEAP_LAST  .BLOCK 1
OPTM_HEAP_SIZE  .BLOCK 1                        ; size of this scratch buffer

; Temporary variables (only to be used in a very narrow local scope)
SCRATCH_HEX     .BLOCK 5
SCRATCH_DWORD   .BLOCK 2
LOAD_IMAGE_TYPE .BLOCK 1                        ; image type while loading
LOAD_IMAGE_NAME .BLOCK 1                        ; file name while loading

; SD card device handle and array of pointers to file handles for disk images
HANDLE_DEV      .BLOCK  FAT32$DEV_STRUCT_SIZE

; Remember configuration handling:
; * We are using a separate device handle because some logic around SD card
;   switching in shell.asm is tied to the status of HANDLE_DEV.
;   Warning: This is not a best practice. If you want to leverage the
;   automatic data corruption prevention built in to the FAT32 library of the
;   monitor, then stick to one device handle per device. Since we are not
;   following this best practice, we need to prevent data corruption by
;   ourselves, for example see the ROSM_SAVE dirty check in options.asm.
;   @TODO: We might want to re-factor the handling of device handles.
; * File-handle for config file (saving/loading OSM settings) is valid (i.e.
;   not null) when SAVE_SETTINGS (config.vhd) is true and when the file
;   specified by CFG_FILE (config.vhd) exists and has exactly the size of
;   OPTM_SIZE + OPTM_FLAGS + RMB_CFG_BYTES (config.vhd). The convention
;   "checking CONFIG_FILE for not null" can be used as a trigger for various
;   actions in the shell.
; * OLD_SETTINGS is used to determine changes in the 512-bit (32-word)
;   M2M$CFM_DATA register so that we can implement a smart saving mechanism:
;   When pressing "Help" to close the on-screen-menu, we only save the
;   settings to the SD card when the settings changed.
; * Initially (upon core start time) active SD card: Used for protecting the
;   data integrity: see comment for ROSM_INTEGRITY in options.asm
CONFIG_DEVH     .BLOCK  FAT32$DEV_STRUCT_SIZE
CONFIG_FILE     .BLOCK  FAT32$FDH_STRUCT_SIZE
OLD_SETTINGS    .BLOCK  M2M$CFM_BANKS
INITIAL_SD      .BLOCK  1

SD_ACTIVE       .BLOCK 1                        ; currently active SD card
SD_CHANGED      .BLOCK 1                        ; 1: the SD card is gone, and
                                                ; no other one is mounted yet
SDG_FLAGS       .BLOCK 1                        ; guard of the SD card, see..
SDG_TIME        .BLOCK 1                        ; ..sdguard.asm: last access

; SD card "stability" workaround
SD_WAIT         .EQU   0x05F6                   ; 2 seconds @ 50 MHz
SD_CYC_MID      .BLOCK 1                        ; cycle counter for SD card..
SD_CYC_HI       .BLOCK 1                        ; .."stability workaround"
SD_WAIT_DONE    .BLOCK 1                        ; initial waiting done

; waiting time until M2M$SYS_CORE_H_FREQ is ready to be read: 2.5 seconds
LOG_HFREQ_WAIT  .EQU   0x0773                   ; 2.5 seconds @ 50 MHz
LOG_HFREQ_FLAG  .BLOCK 1                        ; info has been logged
LOG_CYC_MID     .BLOCK 1
LOG_CYC_HI      .BLOCK 1

LOG_HEAP_SHOWN  .BLOCK 1

; file browser persistent status
FB_HEAP         .BLOCK 1                        ; heap used by file browser
FB_STACK        .BLOCK 1                        ; local stack used by browser
FB_STACK_INIT   .BLOCK 1                        ; initial local browser stack
FB_MAINSTACK    .BLOCK 1                        ; stack of main program
FB_HEAD         .BLOCK 1                        ; lnkd list: curr. disp. head
FB_LASTCALLER   .BLOCK 1                        ; vdrive id/CRTROM id + mode

; context variables (see CTX_* constants in sysdef.asm)
SF_CONTEXT      .BLOCK 1                        ; context for SELECT_FILE
SF_CONTEXT_DATA .BLOCK 1                        ; optional add. data for ctx

; ----------------------------------------------------------------------------
; Virtual drive and manual/automatic CRT/ROM loading system
; ----------------------------------------------------------------------------

; Important: Make sure you have as many ".BLOCK FAT32$FDH_STRUCT_SIZE"
; statements listed one after another as the .EQU VDRIVES_MAX (below) plus
; the .EQU CRTROM_MAN_MAX demands and make sure that the HNDL_VD_FILES
; and HNDL_RM_FILES arrays in shell.asm point to the right amount of them
; as well, i.e. you need to edit shell.asm
; Autogenerated from globals.vhd and included from globals.asm
#include "../../CORE/m2m-rom/shell_fhandles.asm"

#include "../../CORE/m2m-rom/globals.asm"

; Virtual drive system (aka mounting disk/module/tape images):
; VDRIVES_NUM:      Amount of virtual, mountable drives; needs to correlate
;                   with the actual hardware in vdrives.vhd and the menu items
;                   tagged with OPTM_G_MOUNT_DRV in config.vhd
;                   VDRIVES_MAX must be equal or larger than the value stored
;                   in this variable
;                   Variable is initialized in VD_INIT in vdrives.asm
;
; VDRIVES_MAX:      Maximum amount of supported virtual drives.
;                   VD_INIT expects an .EQU and also the assembler does not
;                   allow this value to be a variable. Do not forget to
;                   adjust the file handles (see above) accordingly.
;                   Try to keep small for RAM preservation reasons.
;                   Autogen. from globals.vhd and included from globals.asm
;
; VDRIVES_DEVICE:   Device ID of the IEC bridge in vdrives.vhd
;
; VDRIVES_BUFS:     Array of device IDs of size VDRIVES_NUM that contains the
;                   RAM buffer-devices that will hold the mounted drives
;
; VDRIVES_FLUSH_*:  Array of high/low words of the amount of bytes that still
;                   need to be flushed to ensure that the cache is written
;                   completely to the SD card
;
; VDRIVES_ITERSIZ   Array of amount of bytes stored in one iteration of the
;                   background saving (buffer flushing) process
;
; VDRIVES_FL_*:     Array of current 4k window and offset within window of the
;                   disk image buffer in RAM
VDRIVES_NUM     .BLOCK  1
VDRIVES_DEVICE  .BLOCK  1
VDRIVES_BUFS    .BLOCK  VDRIVES_MAX
VDRIVES_FLUSH_H .BLOCK  VDRIVES_MAX
VDRIVES_FLUSH_L .BLOCK  VDRIVES_MAX
VDRIVES_ITERSIZ .BLOCK  VDRIVES_MAX
VDRIVES_FL_4K   .BLOCK  VDRIVES_MAX
VDRIVES_FL_OFS  .BLOCK  VDRIVES_MAX

; Mount handling, see HANDLE_MOUNTING in shell.asm and VD_NEXT_DISK:
;
; OPTM_DIRECT:      Non-zero: HANDLE_MOUNTING leaves the OSM hidden on every
;                   exit path instead of showing the menu again (keyboard
;                   shortcuts that open the file browser), and so does
;                   HANDLE_HELP after a help page
; HM_PRESELECT:     Non-zero: file name that HANDLE_MOUNTING uses once
;                   instead of running the file browser
; VD_SDGEN:         Incremented each time the SD card is gone or HANDLE_DEV is
;                   (re)mounted. A drive with another number in VD_NXT_INFO
;                   has lost its SD card, see sdguard.asm
; VD_NXT_INFO:      Where the image of each drive lives, for VD_NEXT_DISK
;                   (the image itself is found by the start cluster in its
;                   file handle). Four words per drive, drive 0 first:
;                   0: VD_SDGEN at mount time; 0 means nothing remembered
;                   1: First cluster of the folder of the image: low word
;                   2: First cluster of the folder of the image: high word
;                   3: File browser stack pointer at mount time: it encodes
;                      the depth of the folder (one cursor position per level)
;
; VD_INIT zeroes all of these in one go: keep them consecutive and in order.
OPTM_DIRECT     .BLOCK  1
HM_PRESELECT    .BLOCK  1
VD_SDGEN        .BLOCK  1
VD_NXT_INFO     .BLOCK  VDRIVES_MAX             ; 4 x VDRIVES_MAX words
                .BLOCK  VDRIVES_MAX
                .BLOCK  VDRIVES_MAX
                .BLOCK  VDRIVES_MAX

; HM_KEYREAD:       Non-zero: HANDLE_MOUNTING waited for a key of the user
;                   (file browser, error window), or WHS_SHOW_PAGES did (help
;                   page), or a warning window did (warnings.asm). SC$SESSION
;                   clears it before the invisible menu session of a keyboard
;                   shortcut. At the
;                   end of such a session HELP_MENU waits before it reconnects
;                   the keyboard to the core only if it is set, so that the
;                   last key of the user does not reach the core. Not
;                   initialized: it only matters between SC$SESSION and the
;                   end of HELP_MENU.
HM_KEYREAD      .BLOCK  1

; System to handle manually and automatically loaded cartridges and ROMs
; See also globals.vhd: There are multiple types of "byte streaming devices"
; that are able to receive the CRT/ROM data. A device of the type
; CRTROM_TYPE_DEVICE receives the data in the 4K windows 0x0000..0xFFFE and has
; its control and status registers in the 4K window 0xFFFF. The other types are
; only memory and do not have these registers (CRTROM_HAS_CSR)
; MAX values are autogen. from globals.vhd and included from globals.asm
CRTROM_MAN_NUM  .BLOCK 1                        ; amount of manual CRTs/ROMs
CRTROM_MAN_LDF  .BLOCK CRTROM_MAN_MAX           ; flag: has been loaded
CRTROM_MAN_DEV  .BLOCK CRTROM_MAN_MAX           ; byte streaming device ids
CRTROM_MAN_4KS  .BLOCK CRTROM_MAN_MAX           ; 4K start address within dev.
CRTROM_AUT_NUM  .BLOCK 1                        ; amount of automatic ROMSs
CRTROM_AUT_LDF  .BLOCK CRTROM_AUT_MAX           ; flag: has been loaded
CRTROM_AUT_DEV  .BLOCK CRTROM_AUT_MAX           ; byte streaming device ids
CRTROM_AUT_4KS  .BLOCK CRTROM_AUT_MAX           ; 4K start address within dev.
CRTROM_AUT_MOD  .BLOCK CRTROM_AUT_MAX           ; mode: mandatory or optional
CRTROM_AUT_NAM  .BLOCK CRTROM_AUT_MAX           ; startpos of filenames
CRTROM_AUT_FILE .BLOCK FAT32$FDH_STRUCT_SIZE    ; file handle to autoload ROMs

; Remembered files, see remember.asm. Their buffers need RMB_PATH_SIZE words per
; file plus RMB_PATH_SIZE words
#if defined(RELEASE) && defined(REMEMBER_FILES)
#include "remember_vars.asm"
#endif
