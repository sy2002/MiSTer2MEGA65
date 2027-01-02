; ****************************************************************************
; @PORT-TODO: Fill in this head: project, repository, your name and the year.
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Main program that is used to build m2m-rom.rom by make_rom.sh.
; The ROM is loaded by qnice.vhd (QNICE_FIRMWARE in CORE/vhdl/globals.vhd).
;
; The execution starts at the label START_FIRMWARE.
;
; done by YOURNAME in YEAR and licensed under GPL v3
; ****************************************************************************

; If the define RELEASE is defined, then the ROM will be a self-contained and
; self-starting ROM that includes the Monitor (QNICE "operating system") and
; jumps to START_FIRMWARE. In this case it is assumed, that the firmware is
; located in ROM and the variables are located in RAM.
;
; If RELEASE is not defined, then it is assumed that we are in the develop and
; debug mode so that the firmware runs in RAM and can be changed/loaded using
; the standard QNICE Monitor mechanisms such as "M/L" or QTransfer. All strings
; are a part of the firmware then, and there is no room for the warning windows.

#define RELEASE

; ----------------------------------------------------------------------------
; Firmware: M2M system
; ----------------------------------------------------------------------------

; main.asm is the mandatory, so always include it
; It jumps to START_FIRMWARE (see below) after the QNICE "operating system"
; called "Monitor" has been included and initialized
#include "../../M2M/rom/main.asm"

; Only include the Shell, if you want to use the pre-build core automation
; and user experience. If you build your own, then remove this include and
; also remove the include "shell_vars.asm" in the variables section below.
#include "../../M2M/rom/shell.asm"

; ----------------------------------------------------------------------------
; Firmware: Main Code
; ----------------------------------------------------------------------------

                ; Run the Shell: This is where you could put your own system
                ; instead of the shell
START_FIRMWARE  RBRA    START_SHELL, 1

; ----------------------------------------------------------------------------
; Core specific callback functions: Submenus
; ----------------------------------------------------------------------------

; SUBMENU_SUMMARY callback function:
;
; Called when displaying the main menu for every %s that is found in the
; "headline" / starting point of any submenu in config.vhd: You are able to
; change the standard semantics when it comes to summarizing the status of the
; very submenu that is meant by the "headline" / starting point.
;
; Input:
;   R8: pointer to the string that includes the "%s"
;   R9: pointer to the menu item within the M2M$CFG_OPTM_GROUPS structure
;  R10: end-of-menu-marker: if R9 == R10: we reached end of the menu structure
; Output:
;   R8: 0, if no custom SUBMENU_SUMMARY, else:
;       string pointer to completely new headline (do not modify/re-use R8)
;   R9: unchanged. Or, with R8 = 0: a pointer to a line inside of the submenu.
;       Then the Shell looks for the first choice behind this line, and not for
;       the first one of the submenu
;   R10: unchanged
;
; @PORT-TODO: Keep the examples below that fit to the submenus of your core, and
; add your own. Without any, this function consists of two instructions:
; XOR R8, R8 and RET.
; M2M/tools/check_menu.py knows an empty function by these two. Only then it
; reports a submenu with a %s and without a choice as an error, because the Shell
; stops with "No selected menu group item" when the menu opens. With examples it
; is only a note: the script does not know which submenus get their text here.
;
; "HDMI: %s"    The user wants to see the display mode, but the first choice of
;               this submenu is the one between 50 and 60 Hz. So the Shell has
;               to start behind it. It skips the hidden lines, so it finds the
;               list that belongs to the frequency.
; "Volume: %s"  0% is called "Mute": this is a complete new line.

SUBMENU_SUMMARY INCRB
                MOVE    R9, R0
                MOVE    R9, R1
                SUB     M2M$RAMROM_DATA, R1     ; R1: number of the menu line

                CMP     OSM_HDMI_SUBMENU, R1
                RBRA    _SUMM_VOLUME, !Z
                MOVE    M2M$RAMROM_DATA, R9
                ADD     OSM_HDMI_60HZ, R9
                RBRA    _SUMM_DEFAULT, 1

_SUMM_VOLUME    CMP     OSM_VOLUME_SUBMENU, R1
                RBRA    _SUMM_DEFAULT, !Z
                MOVE    OSM_VOLUME_0, R8
                RSUB    M2M$GET_SETTING, 1      ; R9: 1 = 0% is selected
                MOVE    R9, R1
                MOVE    R0, R9
                CMP     1, R1
                RBRA    _SUMM_DEFAULT, !Z
                MOVE    SUMM_MUTE, R8
                DECRB
                RET

_SUMM_DEFAULT   XOR     R8, R8                  ; the Shell fills in the %s
                DECRB
                RET

SUMM_MUTE       .ASCII_W " Volume: Mute"

; ----------------------------------------------------------------------------
; Core specific callback functions: File browsing and disk image mounting
; ----------------------------------------------------------------------------

; FILTER_FILES callback function:
;
; Called by the file- and directory browser. Used to make sure that the 
; browser is only showing valid files and directories.
;
; Input:
;   R8:  Name of the file in capital letters
;   R9:  0=file, 1=directory
;   R10: Context: CTX_MOUNT_DISKIMG or CTX_LOAD_ROM (sysdef.asm)
;   R11: Menu group (as defined in config.vhd) of the line that the user has
;        selected. "Next disk" passes the group of the drive.
; Output:
;   R8: 0=show the file, 1=hide it. Return no other value: the browser hides
;        a file only for 1
FILTER_FILES    XOR     R8, R8                  ; R8 = 0 = do not filter file
                RET

; PREP_LOAD_IMAGE callback function:
;
; Some images need to be parsed, for example to extract configuration data or
; to move the file read pointer to the start position of the actual data.
; Sanity checks ("is this a valid file") can also be implemented here.
; Last but not least: The mount system supports the concept of a 2-bit
; "image type". In case this is used at the core of your choice, make sure
; you return the correct image type.
;
; For a disk image the Shell calls this function more than once, each time with
; a new file handle: first to ask whether you accept the file, and only if you
; do, again to load it. VD_NEXT_DISK also asks for images that it then skips. So
; do not change anything in your core that belongs to the image which is still
; mounted.
;
; Input:
;   R8:  File handle: You are allowed to modify the read pointer of the handle
;   R9:  Context: CTX_MOUNT_DISKIMG or CTX_LOAD_ROM (sysdef.asm)
;   R10: Menu group (as defined in config.vhd) of the line that mounts or loads
;        the file, also for "Next disk" and for a remembered file at the start
; Output:
;   R8: 0=OK, error code otherwise
;   R9: image type if R8=0, otherwise 0 or optional ptr to error msg string
;
; If you return an error message string in R9, then the Shell prints
; "Error code: <R8 in hex>", followed by your string, and then it appends
; its own "Press SPACE to continue." prompt (_HM_SDMOUNTED5S in
; M2M/rom/shell.asm). Therefore do not end your string with such a prompt,
; otherwise the prompt is shown twice. Best practice (see the C64 core):
; start your string with "\n\n" and end it with "\n" so that exactly one
; empty line separates your message from the prompt of the Shell.
;
; VD_NEXT_DISK (vdrives.asm) calls this function for each file that comes into
; question, also for files that it does not mount afterwards. So do not remember
; anything here that is only true for a file that is loaded.
;
; For a cartridge or ROM (OPTM_G_LOAD_ROM) the old file is still loaded while
; this function runs, and it stays loaded if you refuse the new one. But its
; file handle (HNDL_RM_FILES) already belongs to the new file. A core that
; writes changes back into such a file finds in
; doc/upgrading/feature-unload-crtrom.md what it has to do.
;
; @PORT-TODO: Check the files of your core here, in the place of this example. The
; colors of the paddle go into a RAM that cannot refuse a file (C_CRTROMTYPE_PLAIN
; in globals.vhd), so the size is checked here. The device for the picture of the
; ball checks its file itself: demo_rom.vhd. If your core loads no file, this
; function consists of the three instructions XOR R8, R8 and XOR R9, R9 and RET.
PREP_LOAD_IMAGE INCRB
                CMP     OPTM_G_Paddle, R10
                RBRA    _PREP_LI_OK, !Z
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                CMP     100, @R0
                RBRA    _PREP_LI_SIZE, !Z
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_HI, R0
                CMP     0, @R0
                RBRA    _PREP_LI_OK, Z

_PREP_LI_SIZE   MOVE    1, R8                   ; error code
                MOVE    WRN_PADDLE_SIZE, R9
                DECRB
                RET

_PREP_LI_OK     XOR     R8, R8                  ; no errors
                XOR     R9, R9                  ; image type hardcoded to 0
                DECRB
                RET

; An ordinary string: it goes away with the example. In the string ROM (see below)
; it would also need an entry in M2M/rom/tests/strrom_test.py.
WRN_PADDLE_SIZE .ASCII_W "\n\nThe colors of the paddle have 100 bytes.\n"

; UNLOAD_CRTROM callback function:
;
; Called when the user presses Space on the menu line of a cartridge or ROM
; that is loaded (OPTM_G_LOAD_ROM in config.vhd). Your core decides what Space
; does. To unload it, call CRTROM_M_UNLD (crts-and-roms.asm) with the same R8
; and return Carry=1. Your device has to drop the cartridge when QNICE sets
; its status to idle (CRTROM_CSR_ST_IDLE in sysdef.asm). Only your core knows
; what else is necessary: a C64, for example, has to be held in reset while
; its cartridge disappears. A virtual drive loses its unsaved data in such a
; reset, and the Shell does not wait for the drives here. So follow the rule at
; VD_ANY_DIRTY (M2M/rom/vdrives.asm): while it returns Carry=1, do not unload and
; return Carry=1 as well.
;
; If your core has several cartridges or ROMs, CRTROM_G_ID returns the number
; of the one that belongs to a menu group.
;
; Input:
;   R8: number of the cartridge or ROM: the first OPTM_G_LOAD_ROM line in
;       config.vhd is 0
; Output:
;   Carry: 1=Space is handled: the Shell updates the menu line
;          0=Space works like Return and opens the file browser
;   R8, R9: unchanged
;
; @PORT-TODO: Write what Space does in your core. If the menu has no line
; with OPTM_G_LOAD_ROM, this function consists of AND 0xFFFB, SR and RET.
;
; Demo core: Space always unloads. The ball and the paddle then get their old
; look back at once, and nothing else in the core depends on the two files.
UNLOAD_CRTROM   RSUB    CRTROM_M_UNLD, 1        ; unload number R8
                OR      0x0004, SR              ; Carry=1: Space is handled
                RET

; ----------------------------------------------------------------------------
; Core specific callback functions: Custom tasks
; ----------------------------------------------------------------------------

; PREP_START callback function:
;
; Called once at the start of the Shell, after the settings and the ROMs have
; been loaded and after the welcome screen has been closed. RESET_KEEP in
; config.vhd decides what the core does in the meantime:
; * true:  The core is still in reset. It starts right after this callback.
; * false: The core is already running, also behind the welcome screen. If a
;          switch *_AT_RESET in config.vhd is false, then the core sees this
;          device right after this callback (START_CONNECT in shell.asm).
;
; If you read a file of your own, for example a table of the core, open it through
; HANDLE_DEV, also if you never write to it. Do this here, in OSM_SEL_PRE, in
; OSM_SEL_POST or in SC_KEY, because the file browser is closed there. The steps:
;
; * Call SDG$CHECK (sdguard.asm). With Carry=1 the SD card is mounted and still in
;   its slot. With Carry=0 call WAIT_FOR_SD, FB_RE_INIT and SDG$MOUNT, in this order.
;   SDG$MOUNT returns 0 or an error code in R9. FB_RE_INIT is necessary because the
;   list of the file browser belongs to the old card: if the user picks a file from
;   it, the core stops with a fatal error.
; * Call SDG$BEGIN, and open the file with f32_fopen and HANDLE_DEV. Give f32_fopen
;   the complete path, beginning with /. Without it the library looks in the folder
;   that the user has opened last.
; * Read the file to its end in the same call. If you keep it open for a later call,
;   compare VD_SDGEN and call SDG$CHECK there first, as for a file that you write (see
;   HANDLE_CORE_IO below). Otherwise you can read from another card.
; * What you have read can be wrong if somebody has touched a card, and there is no
;   error. So call SDG$WAS_RESET behind the last byte. With Carry=1 begin again with
;   SDG$BEGIN and f32_fopen.
; * Stop at the first error, and go on without the file or show a message. Behind an
;   error the bytes of f32_fread are wrong, and there is not always another error.
;
; In all other callbacks never call SDG$MOUNT or FB_RE_INIT. HANDLE_CORE_IO and
; FILTER_FILES also run while the file browser is open, and PREP_LOAD_IMAGE runs while
; the Shell loads a file. After SDG$MOUNT the Shell does not notice that the list on
; the screen belongs to the old card, and the next file that the user picks stops the
; core. FB_RE_INIT deletes the context, and PREP_LOAD_IMAGE gets a 0 in R9. So only
; call SDG$CHECK there. With Carry=0 give up, and open the file later in one of the
; four callbacks above. In PREP_LOAD_IMAGE also leave out SDG$BEGIN and SDG$WAS_RESET:
; the Shell has called SDG$BEGIN before, and it asks PREP_LOAD_IMAGE again after a
; reset.
;
; Never open a file of your own through CONFIG_DEVH, the device handle of the
; settings file, also not for reading:
;
; * There is one sector buffer for all files, and the FAT32 library only knows for
;   each device handle whose data is in it. While a drive saves through HANDLE_DEV, a
;   read through CONFIG_DEVH overwrites the data of the drive, and then the Shell
;   writes the wrong bytes into the disk image of the user. This destroys a sector,
;   and there is no error.
; * CONFIG_DEVH is of no use any more when the card is gone. A read of a sector then
;   ends with an error (SDG_ERR_CARD, or the one of the SD card controller), mostly
;   until the next start, also if the card comes back. The same happens after F1 or F3
;   in the file browser, when the slot changes for a moment because somebody touches a
;   card, after a read error, and after a write that comes too late.
; * A write through CONFIG_DEVH does not reach the card then, and there is not always
;   an error.
; * Never call f32_mnt_sd for CONFIG_DEVH: it takes the guard out of the handle, and
;   the next save of the settings can destroy a file on the new card.
;
; Input: None
; Output:
;   R8: 0=OK, else pointer to string with error message
;   R9: 0=OK, else error code
PREP_START      INCRB
                MOVE    HDMI_FILTERS, R8        ; the filter from the settings
                RSUB    M2M$SET_FLT_MENU, 1
                XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; OSM_SEL_POST callback function:
;
; Called each time the user selects something in the on-screen-menu (OSM),
; and while the OSM is still visible. This means, that this callback function
; is called on each press of one of the valid selection keys with the
; exception that pressing a selection key while hovering over a submenu entry
; or exit point does not call this function. All the functionality and
; semantics associated with a certain menu item is already handled by the
; framework when OSM_SELECTED is called, so you are not able to change the
; basic semantics but you are able to add core specific additional
; "intelligent" semantics and behaviors.
;
; Input:
;   R8:  menu group (as defined in config.vhd), 0x00FF for "Close Menu"
;   R9:  depends on the kind of the line:
;        choice:   number of the item within its group, counted from 0
;        switch:   1=it is on now, 0=it is off now
;        drive or ROM (OPTM_G_MOUNT_DRV, OPTM_G_LOAD_ROM): 1=it was empty when
;                  the user selected it, 0=it had a file. This does not say what
;                  happened then: the user can leave the file browser, or the
;                  file can be refused. The state behind it is the bit of the
;                  line, which M2M$GET_SETTING returns
;        help page or action (OPTM_G_HELP, OPTM_G_ACTION): always 1
;   R10: OPTM_KEY_SELECT (Return) or OPTM_KEY_SELALT (Space). A keyboard
;        shortcut that selects the line is always OPTM_KEY_SELECT
; Output:
;   R8: 0=OK, else pointer to string with error message
;   R9: 0=OK, else error code
OSM_SEL_POST    INCRB

                ; Keep this call when you write lines of your own. It tells the
                ; Shell that the user has used the switch of a remembered file,
                ; here "Remember Drive X" (remembered_files.asm). Without it,
                ; the file of an empty drive is not forgotten, and nobody tells
                ; the user why a file cannot be remembered. No tool notices it.
                RSUB    RMB_POST, 1             ; keeps all registers

                CMP     OPTM_G_Filter, R8       ; another filter for HDMI?
                RBRA    _OSM_POST_OK, !Z
                MOVE    HDMI_FILTERS, R8        ; its line is selected already
                RSUB    M2M$SET_FLT_MENU, 1

_OSM_POST_OK    XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; OSM_SEL_PRE callback function:
;
; Identical to the OSM_SEL_POST callback function (see above) but it is being
; called before the functionality and semantics associated with a certain
; menu item has been handled by the framework. So R8, R9 and R10 say what the
; user has selected, and M2M$GET_SETTING still returns the old state.
;
; This is the place to refuse a selection: return R8=OSM_SEL_CANCEL and R9=0.
; Then the Shell restores the state from before the selection, draws the menu
; again and does nothing else. In particular it does not call OSM_SEL_POST. The
; core has not seen the new setting. "Close Menu" cannot be refused: the menu
; closes whatever you return.
OSM_SEL_PRE     INCRB

                ; The warning windows come first: nothing is allowed to change
                ; if the user leaves the window
                RSUB    WARN_PRE, 1
                RBRA    _OSM_PRE_GO, !C
                MOVE    OSM_SEL_CANCEL, R8
                XOR     R9, R9
                DECRB
                RET

_OSM_PRE_GO     XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; WARN_PRE and the texts of the warning windows
#include "warning_windows.asm"

; ----------------------------------------------------------------------------
; Core specific callback functions: Background tasks
; ----------------------------------------------------------------------------

; HANDLE_CORE_IO callback function:
;
; Gives your core a time slice for tasks that need to run all the time, for
; example to write changed data back to the SD card or to update a status line
; in the menu. The Shell calls it in every pass of its main loop and also while
; it waits for a key in the menu, in the file browser and on a help screen, and
; in the third of a second after the menu has closed.
;
; Rules:
; * Return quickly. While your code runs, no virtual drive is served and no key
;   is read. Split long tasks into small steps, one per call.
; * Keep all registers: SYSCALL(enter, 1) and SYSCALL(leave, 1) do this.
; * You may change the device selection (M2M$RAMROM_DEV and M2M$RAMROM_4KWIN).
; * Change a menu item with M2M$FORCE_MENU only while OPTM_FOREGROUND is 1, that
;   is while the menu is open and waits for a key. Otherwise remember the change
;   and do it later: while the file browser is open, the Shell would stop with a
;   fatal error. See the comment of M2M$FORCE_MENU (M2M/rom/tools.asm).
; * The first call can come before PREP_START, while the welcome screen is
;   shown. So if you need variables here, initialize them in START_FIRMWARE.
; * Never write to a file that you opened on another SD card. Remember VD_SDGEN
;   when you open the file: the number changes whenever the card is gone or
;   another one is mounted, also when the user presses F1 or F3 in the file
;   browser. Compare it in every call. After one difference give up the file
;   handle and your copy of the device handle for good. The active slot alone is
;   not enough: it can be the old one again, with another card in it.
; * This number does not notice a card that was exchanged in the same slot before
;   somebody uses the card. So call SDG$CHECK (sdguard.asm) at the beginning of
;   each call in which you write. With Carry=0 the card is gone. Then write whole
;   sectors, and call f32_fflush before you return: all files share one sector
;   buffer.
; * If more than a quarter of a second lies between the last access to the SD card
;   and the moment when a sector is written, f32_fwrite, f32_fflush or f32_fseek
;   ends with the error SDG_ERR_LATE. The sector was not written, and only you
;   still have its data. This is not a fatal error: go back with f32_fseek to the
;   beginning of this sector and write it again. This holds for each file handle
;   that you open through HANDLE_DEV, also for a copy of a file handle of the
;   Shell. FAT32$ERR_CORRUPT_DH means the same, if the Shell needed the buffer
;   while your data was still in it. SDG$CHECK at the beginning avoids both. The
;   same error comes once when the SD card controller got a reset, because somebody
;   has touched a card. Your place in the file can be wrong then, so go back in each
;   file that you write, and always call f32_fseek and f32_fwrite in the same call.
;   What you have read can be wrong as well: see SDG$BEGIN (sdguard.asm).
; * The Shell waits for the virtual drives before F1 and F3 switch the SD card. It
;   does not know which data of your own files is not on the card yet. It also
;   switches the card by itself when the file browser finds no file, but not while
;   a drive has a disk image or a ROM from the menu is loaded.
;
; Input/Output: none; all registers are preserved
;
; @PORT-TODO: Decide whether your core shows the time in the first line of the
; menu, as the demo core does. If it does, CLOCK_COLUMN has to be the place of the
; text 00:00:00 in this line of OPTM_ITEMS (config.vhd). If it does not, delete
; CLOCK_SHOW, CLOCK_COLUMN and CLOCK_SECOND, this text and C_MENU_CLOCK
; (mega65.vhd). Then HANDLE_CORE_IO consists of a RET.
HANDLE_CORE_IO  SYSCALL(enter, 1)
                RSUB    CLOCK_SHOW, 1
                SYSCALL(leave, 1)
                RET

; CLOCK_SHOW: Show the time in the first line of the menu
;
; The example of a text that changes while the menu is open (OPTM_LIVE_TEXT in
; M2M/rom/menu.asm). It paints only when the second has changed, otherwise the
; menu would get slow. The menu always opens with the text of config.vhd, so the
; second on the screen is forgotten while it is closed.
;
; The clock is M2M/vhdl/i2c/rtc_controller.vhd. Each of its registers has two
; decimal digits, four bits each.
CLOCK_COLUMN    .EQU 16                         ; place of the time in the line

CLOCK_SHOW      MOVE    CLOCK_SECOND, R0        ; R0: the second on the screen
                MOVE    OPTM_FOREGROUND, R1     ; is the menu visible?
                CMP     0, @R1
                RBRA    _CLOCK_OPEN, !Z
                MOVE    0xFFFF, @R0             ; no: a second never has..
                RET                             ; ..this value

_CLOCK_OPEN     MOVE    M2M$RAMROM_DEV, R1
                MOVE    M2M$RTC, @R1
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    0, @R1
                MOVE    M2M$RAMROM_DATA, R1
                ADD     1, R1                   ; R1: seconds, minutes, hours
                CMP     @R1, @R0
                RBRA    _CLOCK_RET, Z           ; still the same second
                MOVE    @R1, @R0

                ; Write ":hh:mm:ss" on the stack, from the end to the beginning
                SUB     10, SP
                MOVE    SP, R2
                ADD     9, R2
                MOVE    0, @R2                  ; end of the string
                MOVE    3, R3                   ; R3: registers to go
_CLOCK_DIGITS   MOVE    @R1++, R4
                MOVE    R4, R5
                AND     0x000F, R5              ; the ones
                ADD     0x0030, R5
                MOVE    R5, @--R2
                SHR     4, R4                   ; the tens
                AND     0x000F, R4
                ADD     0x0030, R4
                MOVE    R4, @--R2
                MOVE    0x003A, @--R2           ; the colon in front of them
                SUB     1, R3
                RBRA    _CLOCK_DIGITS, !Z

                MOVE    OSM_CLOCK, R8           ; R8: line of the menu
                MOVE    CLOCK_COLUMN, R9        ; R9: first character
                MOVE    R2, R10
                ADD     1, R10                  ; R10: without the first colon
                MOVE    8, R11                  ; R11: characters
                RSUB    OPTM_LIVE_TEXT, 1
                ADD     10, SP

_CLOCK_RET      RET

; ----------------------------------------------------------------------------
; Core specific callback functions: Remembered files
; ----------------------------------------------------------------------------

; The callback functions RMB_SLOT and RMB_SLOT_TEXT
#include "remembered_files.asm"

; ----------------------------------------------------------------------------
; Core specific callback functions: Keyboard shortcuts
; ----------------------------------------------------------------------------

; The callback function SC_KEY and the actions of the keys F9 to F14
#include "shortcut_keys.asm"

; ----------------------------------------------------------------------------
; Core specific callback functions: Custom messages
; ----------------------------------------------------------------------------

; CUSTOM_MSG callback function:
;
; Called in various situations where the Shell needs to output a message
; to the end user. The situations and contexts are described in sysdef.asm
;
; Input:
;   R8: Situation (CMSG_* constants in sysdef.asm)
;   R9: Context   (CTX_* constants in sysdef.asm)
; Output:
;   R8: 0=no custom message available, otherwise pointer to string
;
; As with PREP_LOAD_IMAGE, the Shell appends its own "Press SPACE to continue."
; prompt (_S_NOTHING_1 in M2M/rom/selectfile.asm). So do not end your string
; with such a prompt but with "\n\n", so that there is an empty line in front
; of the prompt of the Shell.
CUSTOM_MSG      XOR     R8, R8
                RET              

; ----------------------------------------------------------------------------
; Core specific constants and strings
; ----------------------------------------------------------------------------

; Names for the menu lines (OSM_*), the menu groups (OPTM_G_*) and the devices
; (DEV_*) of the core: make_rom.sh takes them from the VHDL files. Use them
; instead of numbers, because a new menu line moves all lines behind it.
#include "osm_const.asm"

; The lines of the menu for the filters of HDMI (M2M/rom/filters.asm): the line,
; and the filter that belongs to it
HDMI_FILTERS    .DW     OSM_FLT_NONE,      M2M$FLT_NONE
                .DW     OSM_FLT_SHARP,     M2M$FLT_SHARP
                .DW     OSM_FLT_BICUBIC,   M2M$FLT_BICUBIC
                .DW     OSM_FLT_SMOOTH,    M2M$FLT_SMOOTH
                .DW     OSM_FLT_LANCZOS,   M2M$FLT_LANCZOS
                .DW     OSM_FLT_SCANLINES, M2M$FLT_SCANLINES
                .DW     OSM_FLT_SVIDEO,    M2M$FLT_SVIDEO
                .DW     OSM_FLT_COMPOSITE, M2M$FLT_COMPOSITE
                .DW     M2M$FLT_END

; Add your core specific constants and strings here
;
; A message that is only printed belongs into the string ROM, because each
; character of an ordinary string costs one word of the firmware ROM. Write it
; between two comment lines:
;
;    ;STRROM_BEGIN
;    WRN_WRONG_SIZE  .ASCII_P "\n\nA disk image of this machine must have\n"
;                    .ASCII_W "174848 bytes.\n"
;    ;STRROM_END
;
; The label of such a string is a handle and no pointer: return it to the Shell
; as the message of a callback, or pass it to SYSCALL(puts, 1), LOG_STR,
; SCR$PRINTSTR or FATAL. A string that is read by other code, like the file
; extensions that you compare, stays outside of these two lines. More about it
; is in M2M/rom/strrom.asm.

; This needs to be the last thing before the "Variables" sections starts
END_OF_ROM      .DW 0

; ----------------------------------------------------------------------------
; Variables: Need to be located in RAM
; ----------------------------------------------------------------------------

#ifdef RELEASE
                .ORG    0x8000                  ; RAM starts at 0x8000
#endif

;
; add your own variables here
;

; The second that the clock in the menu shows (CLOCK_SHOW)
CLOCK_SECOND    .BLOCK  1

; M2M Shell variables (only include, if you included "shell.asm" above)
#include "../../M2M/rom/shell_vars.asm"

; ----------------------------------------------------------------------------
; Heap and Stack: Need to be located in RAM after the variables
; ----------------------------------------------------------------------------

; The On-Screen-Menu uses the heap for several data structures. This heap
; is located before the main system heap in memory.
;
; A menu needs this many words:
;    22 + characters of OPTM_ITEMS + 4 x OPTM_SIZE
;       + (2 x virtual drives + submenus + lines that load a ROM) x (OPTM_DX + 2)
; If this is more than MENU_HEAP_SIZE, the Shell stops with an error when the
; menu opens for the first time. M2M/tools/check_menu.py finds it earlier and
; prints how much is free. Every word here is missing in the heap of the file
; browser.
MENU_HEAP_SIZE  .EQU 2176

#ifndef RELEASE

; heap for storing the sorted structure of the current directory entries
; this needs to be the last variable before the monitor variables as it is
; only defined as "BLOCK 1" to avoid a large amount of null-values in
; the ROM file
HEAP_SIZE       .EQU 4992                       ; 7168 - 2176 = 4992
HEAP            .BLOCK 1

; in RELEASE mode: 27,008 words of heap, which leads to a better user experience
; when it comes to folders with a lot of files
#else

HEAP_SIZE       .EQU 27008                      ; 29184 - 2176 = 27008
HEAP            .BLOCK 1

; The monitor variables use 22 words, round to 32 for being safe and subtract
; it from FF00 because this is at the moment the highest address that we
; can use as RAM: 0xFEE0
;
; The stack starts at 0xFEE0 and grows downwards. So this must not be above
; 0xFEE0: HEAP + MENU_HEAP_SIZE + HEAP_SIZE + STACK_SIZE + 2 (START_SHELL pushes
; two words). A new variable moves HEAP up. make_rom.sh prints how many words
; are left, and it stops if the sum is too high. The suite stack-room does the
; same for a firmware in RAM.

                .ORG    0xFEE0                  ; see the calculation above
#endif

; STACK_SIZE: both stacks together. The general stack gets
; STACK_SIZE - B_STACK_SIZE words. Its deepest chains open a file whose name has
; 255 characters from the menu (823 words plus one per menu line) and a
; remembered file in a folder that is 126 levels deep (933 words). So a menu
; with more than 137 lines needs a larger stack.
; STACK_SIZE does not reserve anything: the general stack gets what is left
; between the heap and 0xFEE0, minus B_STACK_SIZE. So when you raise STACK_SIZE
; or MENU_HEAP_SIZE, lower HEAP_SIZE by the same number of words and correct the
; calculation in the comment behind it: M2M/tools/check_menu.py compares them.
; B_STACK_SIZE: the stack of the file browser. It opens a folder whose name has
; 255 characters: 807 words. If you are not using the Shell, then B_STACK_SIZE
; is not used.
; The suite stack-room fails when fewer than 64 words are left in one of them.
STACK_SIZE      .EQU    2048
B_STACK_SIZE    .EQU    1024

#include "../../M2M/rom/main_vars.asm"
