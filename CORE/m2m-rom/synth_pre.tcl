# Vivado runs this before every synthesis: it is the hook "PreStepTclHook" of the
# run synth_1 in the four projects.
#
# It builds the firmware of QNICE, and a firmware that does not build stops the
# synthesis here. Then it hides warnings that are known to be harmless.
#
# done by MJoergen and sy2002 in 2022 - 2026 and licensed under GPL v3

# ---------------------------------------------------------------------------
# Firmware
# ---------------------------------------------------------------------------

set cur_dir [exec pwd]
# ../../CORE/CORE-R3.runs/synth_1/

cd ../../../CORE/m2m-rom/
exec ./make_rom.sh <@stdin >@stdout 2>@stderr
cd $cur_dir

# ---------------------------------------------------------------------------
# Messages that the log does not show
#
# Vivado prints each message number about 100 times and is silent afterwards. So
# many harmless warnings can use up a number, and a real one that comes later is
# lost. set_msg_config changes only what the log shows, never the netlist. Each
# rule has a -string, so the number stays visible for the rest of the design.
# Delete a rule to see its messages again.
# ---------------------------------------------------------------------------

# [Synth 8-7129] Unconnected ports inside the FIFO macro of Xilinx
# (xpm_memory_base in xpm_fifo_axis, used by M2M/vhdl/memory/axi_fifo.vhd): the
# macro ties off the features that it does not use.
set_msg_config -id {Synth 8-7129} -string {{xpm_memory_base}} -suppress

# [Synth 8-6014] "Unused sequential element removed" in M2M/vhdl/av_pipeline
# (vga_osm.vhd, video_overlay.vhd, audio_out.v): the stages of these pipelines
# copy whole records every clock, and the synthesis removes the fields that
# nobody reads.
set_msg_config -id {Synth 8-6014} -string {av_pipeline} -suppress

# [Constraints 18-4570] 11 registers of the HyperRAM, its output enables, CS and
# RESET, have IOB TRUE (M2M/common.xdc) and are inside of the placement block
# pblock_i_hyperram (M2M/MEGA65-R?.xdc). The IOB wins, and that is what we want:
# a fixed delay from the clock to the pin (hyperram_tx.vhd).
set_msg_config -id {Constraints 18-4570} -string {i_hyperram} -suppress

# [Designutils 20-1567] The synthesis does not repair hold times, so it ignores
# the set_multicycle_path -hold for the divider of QNICE in M2M/common.xdc. The
# implementation reads the file again and applies it.
set_msg_config -id {Designutils 20-1567} -string {common.xdc} -suppress

# The MiSTer sources of a core often bring many messages about their coding style.
# Look at them in the log, and if they are harmless, hide them with a rule that
# names the folder of these sources and nothing else. The C64 core does it for its
# submodule C64_MiSTerMEGA65, here for "used before its declaration":
#
#   set_msg_config -id {Synth 8-6901} -string {{C64_MiSTerMEGA65}} -suppress
