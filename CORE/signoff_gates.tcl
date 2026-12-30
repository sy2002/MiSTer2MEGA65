# Sign-off gates: does the finished design still have the constraints that it
# needs? Shared by build_bitstream.tcl and reroll_bitstream.tcl, so that a
# first-pass bitstream and a re-rolled one are checked against the same list.
#
# A constraint that names an object which was renamed constrains nothing, and
# Vivado only warns about it. The design builds, meets timing and then fails on
# the hardware, maybe only now and then. signoff_gates looks up the objects of
# the important lines of M2M/common.xdc, M2M/MEGA65-R?.xdc and CORE.xdc on the
# open design and returns a list of problems (empty: all passed).
#
# signoff_bus_skew checks the bus skew constraints, which need a routed design,
# and signoff_pulse_width the limits of the parts for the speed of their clock.
#
# This list belongs to the stock template. Extend it for your core:
#
#  - Add a gate for each constraint of your own in CORE.xdc whose loss would not
#    show in the timing report: every other clock, set_case_analysis,
#    set_false_path, set_max_delay, set_bus_skew.
#  - When you rename an instance or a signal that a constraint names, update the
#    constraint and this file in the same commit.
#  - A core that switches between several clocks (PAL and NTSC, or the two of
#    "flicker-free") is timed at the fastest of them, which is not always
#    CORE_CLK_SPEED. Write the period of the fastest clock into
#    signoff_main_clk_period. A core with one clock writes "" there and deletes the
#    gate of hr_core_speed below: then its period is compared with CORE_CLK_SPEED of
#    globals.vhd.
#
# CORE/tests/build_scripts compares this file with the constraint files and with
# clk.vhd, in seconds and without Vivado. Run it after each change of a clock.
#
# done by sy2002 in 2026 and licensed under GPL v3

# The period of main_clk in ns, or "" to take it from CORE_CLK_SPEED. The demo core
# has a second clock for "flicker-free" (54.12844 MHz, see clk.vhd), and this is the
# faster one.
# @PORT-TODO: Replace it by the period of the fastest clock of your core, or write "" if
# your core has one clock, and delete the gate of hr_core_speed below in this case.
set signoff_main_clk_period 18.475

# 1: a clock that is too fast for a part of the FPGA fails the build, see
# signoff_pulse_width. That gate has never read the report of a real Vivado. If it
# says "cannot read the output of report_timing_summary", look at the pulse width in
# the timing summary of your build yourself and write 0 here.
set signoff_check_pulse_width 1

# The folder CORE
set signoff_folder [file dirname [file normalize [info script]]]

# CORE_CLK_SPEED of globals.vhd as a period in ns, "" if there is no plain number
proc signoff_core_clk_period {} {
    if {[catch {open [file join $::signoff_folder vhdl globals.vhd]} fh]} { return "" }
    set text [read $fh]
    close $fh
    if {![regexp -line -nocase {^ *constant +CORE_CLK_SPEED *: *natural *:= *([0-9_]+) *;} $text -> hz]} {
        return ""
    }
    # "scan" because Tcl reads a number with a leading 0 as octal
    scan [string map {_ ""} $hz] %d hz
    return [expr {$hz > 0 ? 1e9 / $hz : ""}]
}

proc signoff_gates {} {
    set gate {}

    # The clocks of common.xdc. If one is missing, all constraints that use its
    # name are lost with it. The paths of a renamed MMCM output are still timed,
    # because Vivado then makes up a name of its own for the clock.
    foreach clock {
        clk qnice_clk hr_clk hr_delay_refclk hr_clk_del audio_clk tmds_clk
        hdmi_clk div_clk hr_ck hr_rwds sdcard_clk
    } {
        if {[llength [get_clocks -quiet $clock]] == 0} {
            lappend gate "clock $clock missing (common.xdc)"
        }
    }

    # main_clk. It is missing if CORE.xdc names an MMCM output that does not
    # exist. A wrong period means that Vivado timed the core at another clock than
    # the one that the core is made for. The clocks of a core with several of them
    # can be as close as 0.2 percent, so 0.1 percent is the limit.
    set want $::signoff_main_clk_period
    set origin "signoff_main_clk_period"
    if {$want eq ""} {
        set want [signoff_core_clk_period]
        set origin "CORE_CLK_SPEED of globals.vhd"
    }
    set mc [get_clocks -quiet main_clk]
    if {[llength $mc] == 0} {
        lappend gate "clock main_clk missing (CORE.xdc names a pin that does not exist)"
    } elseif {$want eq ""} {
        lappend gate "main_clk: $origin is not a plain number, so set signoff_main_clk_period in signoff_gates.tcl"
    } elseif {abs([get_property PERIOD $mc] - $want) > 0.001 * $want} {
        lappend gate "main_clk has a period of [get_property PERIOD $mc] ns (clk.vhd, CORE.xdc), but $origin says [format %.3f $want] ns, see signoff_gates.tcl"
    }

    # set_case_analysis on the register that selects one of the two clocks of the
    # core (CORE.xdc): Vivado has to time the core with the faster one.
    set pin {CORE/hr_core_speed_reg/Q}
    if {[llength [get_pins -quiet $pin]] == 0} {
        lappend gate "set_case_analysis pin $pin missing (CORE.xdc)"
    }

    # set_case_analysis on the multiplexer of the HDMI pixel clock (common.xdc):
    # Vivado has to time the output of the MMCM and not the 50 MHz that stand in
    # for it while the MMCM is reprogrammed.
    set pin {i_framework/i_video_out_clock/clk_mux_reg/Q}
    if {[llength [get_pins -quiet $pin]] == 0} {
        lappend gate "set_case_analysis pin $pin missing (common.xdc)"
    }

    # HyperRAM: the controller in its placement block next to the pins
    # (MEGA65-R?.xdc), and the flip-flops and I/O primitives that common.xdc
    # names. Without them the timing of the memory depends on luck.
    foreach {count cell} {
        1 {i_framework/i_hyperram}
        1 {i_framework/i_hyperram/hyperram_tx_inst/hr_rwds_oe_n_reg}
        8 {i_framework/i_hyperram/hyperram_tx_inst/hr_dq_oe_n_reg[*]}
        1 {i_framework/i_hyperram/hyperram_ctrl_inst/hb_csn_o_reg}
        1 {i_framework/i_hyperram/hyperram_ctrl_inst/hb_rstn_o_reg}
        1 {i_framework/i_hyperram/hyperram_ctrl_inst/hb_read_o_reg}
        8 {i_framework/i_hyperram/hyperram_rx_inst/iddr_dq_gen[*].iddr_dq_inst}
    } {
        set n [llength [get_cells -quiet $cell]]
        if {$n != $count} {
            lappend gate "HyperRAM: $cell resolves to $n cells instead of $count"
        }
    }
    set pin {i_framework/i_hyperram/hyperram_rx_inst/delay_rwds_inst/DATAOUT}
    if {[llength [get_pins -quiet $pin]] == 0} {
        lappend gate "HyperRAM: pin $pin missing (common.xdc)"
    }

    # The two clock-crossing buffers of the HDMI scaler: both ends of their
    # set_max_delay lines (common.xdc). The start points exist only as long as
    # ram_style in ascal.vhd keeps the buffers in LUTRAM.
    foreach pins {
        {.*/i_ascal/i_dpram_reg.*/CLK}
        {.*/i_ascal/o_dpram_reg.*/CLK}
    } {
        if {[llength [get_pins -quiet -hierarchical -regexp $pins]] == 0} {
            lappend gate "scaler: no pin $pins, is the buffer still in LUTRAM? (ascal.vhd, common.xdc)"
        }
    }
    foreach cells {
        {.*/i_ascal/avl_dr_reg\[[0-9]+\]}
        {.*/i_ascal/o_dr_reg\[[0-9]+\]}
    } {
        set n [llength [get_cells -quiet -hierarchical -regexp $cells]]
        if {$n != 128} {
            lappend gate "scaler: $cells resolves to $n cells instead of 128 (common.xdc)"
        }
    }

    # The date and time for the core cross as one word in cdc_stable.vhd. The
    # set_max_delay lines for cdc_stable in common.xdc find its bits by the names
    # inside of that file. Without this limit the core can get a wrong date. 57 of
    # the 65 bits can change, Vivado may remove the others, and also the whole
    # crossing if the core does not use main_rtc_i.
    set cell {i_framework/i_qnice2main_rtc}
    set pins {i_framework/i_qnice2main_rtc/cdc_stable_gen.dst_data_d_reg[*]/D}
    set n [llength [get_pins -quiet $pins]]
    if {[llength [get_cells -quiet $cell]] > 0 && $n < 57} {
        lappend gate "date and time: $pins resolves to $n pins instead of 57 to 65 (common.xdc, cdc_stable.vhd)"
    }

    # SDRAM: the controller in its placement block next to the pins
    # (MEGA65-R?.xdc). R3 has no SDRAM and no such pins.
    set cell {i_framework/sdram_gen.sdram_inst}
    if {[llength [get_ports -quiet sdram_clk_o]] > 0 && [llength [get_cells -quiet $cell]] != 1} {
        lappend gate "SDRAM: $cell missing (MEGA65-R?.xdc)"
    }
    return $gate
}

# Bus skew sign-off, for a ROUTED design only. A bus skew violation appears
# neither in WNS nor in WHS and does not fail a build by itself, so we read
# report_bus_skew: no constraint may be violated. The template has none of its
# own, but the Xilinx FIFOs (XPM) bring some with them. Returns a list of
# problems like signoff_gates and prints the numbers, prefixed with $tag.
proc signoff_bus_skew {tag} {
    if {[catch {report_bus_skew -return_string} rpt]} {
        return [list "report_bus_skew failed: $rpt"]
    }
    return [signoff_bus_skew_parse $tag $rpt]
}

# The part of signoff_bus_skew that works on the text of the report (section
# "Bus Skew Report Per Constraint": one block per constraint, starting with a
# line "Id: <n>", followed by the constraint, "Requirement: <r>ns",
# "Endpoints: <n>" and, for the worst endpoint, "Slack (MET|VIOLATED) : <s>ns").
#
# Vivado has a sentence for a design without such constraints, and one for a
# constraint without paths, for example in a FIFO of which only a part is used.
# Both are fine. Everything else that lacks a slack is a report that we do not
# understand, and that is a problem and not a pass.
proc signoff_bus_skew_parse {tag rpt} {
    set gate {}
    set ids {}
    set id ""
    foreach line [split $rpt \n] {
        if {[regexp {^Id: +(\d+) *$} $line -> i]} {
            set id $i
            lappend ids $id
            set blk($id) ""
        } elseif {$id ne ""} {
            append blk($id) $line \n
        }
    }

    if {[llength $ids] == 0} {
        if {[regexp -line -nocase {^ *No bus skew constraints} $rpt]} {
            puts "$tag no constraints in this design, nothing was checked"
        } else {
            lappend gate "bus skew: cannot read the output of report_bus_skew"
        }
        return $gate
    }

    set violated 0
    set empty 0
    foreach id $ids {
        set b $blk($id)
        set what [string range [string trim [lindex [split $b \n] 0]] 0 150]
        set req "?"; set verdict ""; set slack "?"
        regexp -line {^Requirement: +([-0-9.]+)ns} $b -> req
        regexp -line {^Slack \((\w+)\) *: +([-0-9.]+)ns} $b -> verdict slack
        if {$verdict eq "VIOLATED"} {
            incr violated
            lappend gate "bus skew constraint $id is violated: requirement $req ns, slack $slack ns ($what ...)"
        } elseif {$verdict eq "" && [regexp -line -nocase {^ *No bus skew paths found} $b]} {
            incr empty
        } elseif {$verdict ne "MET"} {
            lappend gate "bus skew constraint $id: report_bus_skew shows no slack for it ($what ...)"
        }
    }
    puts "$tag [llength $ids] constraints, $violated violated, $empty without paths"
    return $gate
}

# The clock of a part of the FPGA must not be too fast, and its pulses must not
# be too short: a block RAM, a clock buffer and an MMCM have limits of their own.
# Vivado calls this the pulse width check. A violation appears neither in WNS nor
# in WHS, and no other placement repairs it. Returns a list of problems like
# signoff_gates.
proc signoff_pulse_width {} {
    if {!$::signoff_check_pulse_width} {
        puts "PULSE-WIDTH: nothing was checked, signoff_check_pulse_width is 0 in signoff_gates.tcl"
        return {}
    }
    if {[catch {report_timing_summary -max_paths 1 -return_string} rpt]} {
        return [list "pulse width: report_timing_summary failed: $rpt"]
    }
    return [signoff_pulse_width_parse $rpt]
}

# The part of signoff_pulse_width that works on the text of the report: the first
# table, "Design Timing Summary". Its headline has the names of the columns with
# two or more blanks between them, then comes a line of dashes, and then one row
# of numbers. The column WPWS(ns) is the worst slack, NA if there is no check. If
# a version of Vivado writes another table, the sentence below it counts, which is
# about setup, hold and pulse width together. A build asks when it has met setup and
# hold, so "not met" is about the pulse width there. Before a re-roll it is not.
proc signoff_pulse_width_parse {rpt} {
    set column -1
    foreach line [split $rpt \n] {
        if {$column < 0} {
            set names [regexp -all -inline {\S+(?: \S+)*} $line]
            set column [lsearch -exact $names WPWS(ns)]
        } elseif {![regexp {^[- ]*$} $line]} {
            set values [regexp -all -inline {\S+} $line]
            set slack [lindex $values $column]
            if {[llength $values] != [llength $names]} { break }
            if {$slack eq "NA"} { return {} }
            if {![string is double -strict $slack]} { break }
            if {$slack >= 0} { return {} }
            return [list "pulse width: a clock is too fast for a part of the design, or its pulses are too\
                short: the worst slack is $slack ns. The section Pulse Width Checks of the timing summary names it"]
        }
    }
    if {[regexp -line {^All user specified timing constraints are met\.} $rpt]} { return {} }
    if {[regexp -line {^Timing constraints are not met\.} $rpt]} {
        return [list "pulse width: Vivado says that the timing constraints are not met. If WNS and WHS are fine, a\
            clock is too fast for a part of the design. See the section Pulse Width Checks of the timing summary"]
    }
    return [list "pulse width: cannot read the output of report_timing_summary. Look at the pulse width in the\
        timing summary yourself. If it is fine, set signoff_check_pulse_width to 0 in signoff_gates.tcl"]
}

# The worst slack of the violated bus skew constraints, if $gate has no other
# problem, otherwise "". Such a design has only missed its timing: another
# placement can repair it.
proc signoff_bus_skew_miss {gate} {
    set worst ""
    foreach g $gate {
        if {![regexp {^bus skew constraint \d+ is violated: .*, slack ([-0-9.]+) ns} $g -> slack]} { return "" }
        if {$worst eq "" || $slack < $worst} { set worst $slack }
    }
    return $worst
}
