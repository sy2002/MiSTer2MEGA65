#!/usr/bin/env bash

if [ $# -ne 2 ]; then
  echo "MiSTer2MEGA65 - Create empty config file. Usage: make_config.sh <filename> <size|auto>"
  echo "The size is OPTM_SIZE + OPTM_FLAGS (see config.vhd): one byte per menu item and one per invisible setting."
  exit
fi

# value of a "constant <name> : natural := <number>;" in config.vhd
config_constant() {
  sed -n -E "s/^[[:space:]]*constant[[:space:]]+$1[[:space:]]*:[^=]*:=[[:space:]]*([0-9]+)[[:space:]]*;.*/\1/p" "../../CORE/vhdl/config.vhd"
}

if [ "$2" = "auto" ]; then
  OPTM_SIZE=$(config_constant OPTM_SIZE)
  OPTM_FLAGS=$(config_constant OPTM_FLAGS)
  if [[ ! "$OPTM_SIZE" =~ ^[0-9]+$ ]] || [[ ! "$OPTM_FLAGS" =~ ^[0-9]+$ ]]; then
    echo "Error: Could not find OPTM_SIZE and OPTM_FLAGS in ../../CORE/vhdl/config.vhd"
    exit 1
  fi
  SIZE=$((OPTM_SIZE + OPTM_FLAGS))
elif [[ "$2" =~ ^[0-9]+$ ]] && [[ $2 -ge 1 ]]; then
  SIZE=$2
else
  echo "MiSTer2MEGA65 - Create empty config file. Usage: make_config.sh <filename> <size|auto>"
  echo "Error: <size> needs to be an integer which is >= 1 or 'auto'"
  exit 1
fi

configfile=""

for (( i=1; i<= $SIZE; i++ ))
do
    configfile="${configfile}\xff"
done

echo -ne "$configfile" > "$1"
