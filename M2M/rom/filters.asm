; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; MiSTer filter management
;
; The file filter.asm needs the environment of shell.asm.
;
; done by sy2002 in 2022 and licensed under GPL v3
; ****************************************************************************

; more details: see ../vhdl/av_pipeline/video_filters/README.md
#include "../video_filters/lanczos2_12.asm"
#include "../video_filters/Scan_Br_110_80.asm"

; currently, we only support filters with 4 signed 10-bit integers per line,
; 64 lines, i.e. 256 data points
ASCAL_FILTER_LEN    .EQU 0x0100

; Load the filter pair that is active after the start of the core: Lanczos2_12
; horizontally and Scan_Br_110_80 vertically. ASCAL_INIT calls this once.
;
; A core that wants another pair, or a menu with several pairs, calls
; M2M$LOAD_POLYPHASE from its callbacks PREP_START and OSM_SEL_POST. Both run
; after this routine, so that the core has the last word.

LOAD_ASCAL_FLT  SYSCALL(enter, 1)
                MOVE    LANCZOS2_12,    R8
                MOVE    SCAN_BR_110_80, R9
                RSUB    M2M$LOAD_POLYPHASE, 1
                SYSCALL(leave, 1)
                RET
