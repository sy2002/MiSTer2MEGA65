; ****************************************************************************
; YOUR-PROJECT-NAME (GITHUB-REPO-SHORTNAME) QNICE ROM
;
; Main program that is used to build m2m-rom.rom by make_rom.sh.
; The ROM is loaded by TODO-ADD-NAME-OF-VHDL-FILE-HERE.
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
;   R9, R10: unchanged

SUBMENU_SUMMARY XOR     R8, R8                  ; R8 = 0 = no custom string
                RET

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
PREP_LOAD_IMAGE XOR     R8, R8                  ; no errors
                XOR     R9, R9                  ; image type hardcoded to 0
                RET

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
; Demo core: Space always unloads. The ball then gets its old picture back at
; once, and nothing else in the core depends on the ROM.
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
; Input: None
; Output:
;   R8: 0=OK, else pointer to string with error message
;   R9: 0=OK, else error code
PREP_START      INCRB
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
                XOR     R8, R8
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
HANDLE_CORE_IO  RET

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
MENU_HEAP_SIZE  .EQU 1280

#ifndef RELEASE

; heap for storing the sorted structure of the current directory entries
; this needs to be the last variable before the monitor variables as it is
; only defined as "BLOCK 1" to avoid a large amount of null-values in
; the ROM file
HEAP_SIZE       .EQU 5888                       ; 7168 - 1280 = 5888
HEAP            .BLOCK 1

; in RELEASE mode: about 28k of heap which leads to a better user experience
; when it comes to folders with a lot of files
#else

HEAP_SIZE       .EQU 27904                      ; 29184 - 1280 = 27904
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

                .ORG    0xFEE0                  ; TODO: automate calculation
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
