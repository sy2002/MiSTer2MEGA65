#!/usr/bin/env bash

# Makes the config file, in which the Shell saves the settings of the menu on the SD card (CFG_FILE in
# config.vhd). The firmware can neither create this file nor change its length. All bytes of the new file
# are 0xFF: then the Shell uses the default settings of config.vhd, and saves the settings of the user later.

# sed reads config.vhd byte by byte: a letter in Latin-1 is no error
export LC_ALL=C

usage() {
  echo "MiSTer2MEGA65 - Create empty config file. Usage: make_config.sh <filename> <size|auto>"
  echo "Example: M2M/tools/make_config.sh /Volumes/MEGA65/m2m/m2m-demo-V1.0.cfg auto"
  echo "Write it to the SD card or into a folder outside of the repository, under the name in CFG_FILE (config.vhd)."
  echo "The size is OPTM_SIZE + OPTM_FLAGS + RMB_FILES * RMB_PATH_SIZE (see config.vhd): one byte per menu item, one"
  echo "per setting without a menu line, and the records of the remembered files. \"auto\" calculates it."
}

if [ $# -ne 2 ]; then
  usage
  exit 1
fi

config_vhd="$(dirname "${BASH_SOURCE[0]}")/../../CORE/vhdl/config.vhd"

# value of a "constant <name> : natural := <number>;" in config.vhd
config_constant() {
  sed -n -E "s/^[[:space:]]*constant[[:space:]]+$1[[:space:]]*:[^=]*:=[[:space:]]*([0-9]+)[[:space:]]*;.*/\1/p" "$config_vhd"
}

if [ "$2" = "auto" ]; then
  OPTM_SIZE=$(config_constant OPTM_SIZE)
  OPTM_FLAGS=$(config_constant OPTM_FLAGS)
  RMB_FILES=$(config_constant RMB_FILES)
  RMB_PATH_SIZE=$(config_constant RMB_PATH_SIZE)
  for number in "$OPTM_SIZE" "$OPTM_FLAGS" "$RMB_FILES" "$RMB_PATH_SIZE"; do
    if [[ ! "$number" =~ ^[0-9]+$ ]]; then
      echo "Error: Could not find OPTM_SIZE, OPTM_FLAGS, RMB_FILES and RMB_PATH_SIZE in $config_vhd"
      exit 1
    fi
  done
  SIZE=$((OPTM_SIZE + OPTM_FLAGS + RMB_FILES * RMB_PATH_SIZE))
elif [[ "$2" =~ ^[0-9]+$ ]] && [[ $2 -ge 1 ]]; then
  SIZE=$2
else
  usage
  echo "Error: <size> needs to be an integer which is >= 1 or 'auto'"
  exit 1
fi

configfile=""

for (( i=1; i<= $SIZE; i++ ))
do
    configfile="${configfile}\xff"
done

echo -ne "$configfile" > "$1"
