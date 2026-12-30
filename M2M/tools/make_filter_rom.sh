#!/usr/bin/env bash

##############################################################################
# MiSTer2MEGA65
#
# make_filter_rom.sh: Collect the tables of the HDMI filters in the file for
# the block RAM of the device M2M$VFILTERS
#
# Usage: make_filter_rom.sh <output.rom> [<table.asm> ...]
#
# The block RAM has eight slots of 256 words. The first five belong to the
# tables of ../rom/filters.asm. The core can have three more: these are the
# tables of the command line, made by ../video_filters/convert.py. The slots
# behind the last table are filled with zeros.
#
# One line of the output is one word in 16 binary digits, like qasm2rom writes
# them. CORE/m2m-rom/make_rom.sh calls this script. In case of an error the
# exit code is 1 and the output does not exist.
#
# done by sy2002 in 2026 and licensed under GPL v3
##############################################################################

# The order is the one of the slots M2M$VF_* in ../rom/filters.asm
FILTERS=$(dirname "$0")/../video_filters
TABLES=("$FILTERS/lanczos2_12.asm"
        "$FILTERS/Scan_Br_110_80.asm"
        "$FILTERS/GS_Sharpness_050.asm"
        "$FILTERS/CRT_Sim_SVideo_H.asm"
        "$FILTERS/CRT_Sim_Composite_H.asm")
SLOTS=8

# All tools read the sources byte by byte
export LC_ALL=C

if [ $# -lt 1 ]; then
    echo "MiSTer2MEGA65 - Collect the tables of the HDMI filters for the block RAM."
    echo "Usage: make_filter_rom.sh <output.rom> [<table.asm> ...]"
    exit 1
fi
OUTPUT=$1
shift
TABLES+=("$@")
rm -f "$OUTPUT"

if [ ${#TABLES[@]} -gt $SLOTS ]; then
    echo "ERROR: ${#TABLES[@]} HDMI filter tables, but there is only room for $SLOTS."
    exit 1
fi

for table in "${TABLES[@]}"; do
    if [ ! -f "$table" ]; then
        echo "ERROR: HDMI filter table $table not found."
        exit 1
    fi
done

# Plain POSIX awk: it has no strtonum() and reads 0x0100 as 0. An error is
# printed on stdout, because /dev/stderr may not exist, and reported below.
if ! awk -v slots=$SLOTS '
function binary(text,   i, d, digits) {
    text = toupper(text)
    if (text !~ /^0X[0-9A-F][0-9A-F][0-9A-F][0-9A-F]$/) return ""
    digits = ""
    for (i = 3; i <= 6; i++) {
        d = index("0123456789ABCDEF", substr(text, i, 1)) - 1
        digits = digits int(d / 8) int(d / 4) % 2 int(d / 2) % 2 d % 2
    }
    return digits
}
function complete() {
    if (err == "" && words != 256) err = file " has " words + 0 " coefficients instead of 256."
}
FNR == 1 {
    if (file != "") complete()
    file = FILENAME
    files++
    words = 0
}
{ sub(/\r$/, ""); sub(/;.*/, "") }
err == "" && /^[ \t]*\.DW/ {
    sub(/^[ \t]*\.DW/, "")
    gsub(/[ \t]/, "")
    n = split($0, value, ",")
    for (i = 1; i <= n; i++) {
        word = binary(value[i])
        # The scaler has ten bits per coefficient
        if (word !~ /^000000/) { err = file ": \"" value[i] "\" is not a coefficient."; break }
        print word
        words++
        total++
    }
}
END {
    complete()
    if (err == "" && files != ARGC - 1) err = "a table is an empty file."
    if (err != "") { print "ERROR: " err; exit 1 }
    for (; total < slots * 256; total++) print "0000000000000000"
}' "${TABLES[@]}" > "$OUTPUT.tmp"; then
    grep '^ERROR' "$OUTPUT.tmp"
    rm -f "$OUTPUT.tmp"
    exit 1
fi

if ! mv "$OUTPUT.tmp" "$OUTPUT"; then
    rm -f "$OUTPUT.tmp" "$OUTPUT"
    echo "ERROR: cannot write $OUTPUT."
    exit 1
fi
echo "HDMI filter tables: ${#TABLES[@]}/$SLOTS slots."
