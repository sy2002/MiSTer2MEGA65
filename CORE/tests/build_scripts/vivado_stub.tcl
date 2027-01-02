# Runs one of the Vivado scripts of CORE in a plain tclsh:
#
#   tclsh vivado_stub.tcl <scenario.tcl> <script.tcl> [tclargs ...]
#
# The Vivado commands that the scripts use are replaced by stubs. A stub writes
# its call to calls.txt and answers with what the scenario file says. So this
# shows that a script takes the right way through its own code. It does not
# show that Vivado accepts the commands.
#
# done by sy2002 in 2026 and licensed under GPL v3

set argv0 [lindex $argv 1]
set scenario [lindex $argv 0]
set argv [lrange $argv 2 end]
set argc [llength $argv]

proc note {args} {
    set fh [open calls.txt a]
    puts $fh [join $args " "]
    close $fh
}

# ---------------------------------------------------------------------------
# What the scenario can change. This is a build without any problem.
# ---------------------------------------------------------------------------

# Properties of the runs
array set prop {
    run:synth_1,PROGRESS    100%
    run:synth_1,STATUS      "synth_design Complete!"
    run:synth_1,STEPS.SYNTH_DESIGN.ARGS.ASSERT      1
    run:impl_1,STATUS       "write_bitstream Complete!"
    run:impl_1,STATS.WNS    0.312
    run:impl_1,STATS.WHS    0.036
    run:impl_1,STEPS.PLACE_DESIGN.ARGS.DIRECTIVE    Explore
    run:impl_1,STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE    Explore
}

# The objects of the design. "name count": get_cells, get_pins and get_ports find the
# exact name of a constraint file that many times. "name period" for the clocks, in ns.
# test_build_tcl.py fills both from the constraint files.
array set found {}
array set clocks {}

# The full names of the objects that a search with -hierarchical -regexp looks at
set objects {}

# The texts of report_bus_skew: one each time the script asks, the last one stays
set bus_skew {{Bus Skew Report

No bus skew constraints
}}

# The table in the text of report_timing_summary, as Vivado 2018 to 2025 write it
set timing_summary {
------------------------------------------------------------------------------------------------
| Design Timing Summary
| ---------------------
------------------------------------------------------------------------------------------------

    WNS(ns)      TNS(ns)  TNS Failing Endpoints  TNS Total Endpoints      WHS(ns)      THS(ns)  THS Failing Endpoints  THS Total Endpoints     WPWS(ns)     TPWS(ns)  TPWS Failing Endpoints  TPWS Total Endpoints
    -------      -------  ---------------------  -------------------      -------      -------  ---------------------  -------------------     --------     --------  ----------------------  --------------------
      0.312        0.000                      0               104013        0.036        0.000                      0               104013        0.264        0.000                       0                 48271


All user specified timing constraints are met.
}

# {setup hold} slacks of a re-roll: one pair each time the script looks at the
# timing, the last pair stays
set slacks {{0.312 0.036}}

# ---------------------------------------------------------------------------
# The stubs
# ---------------------------------------------------------------------------

rename source tcl_source
proc source {args} {
    uplevel 1 [list tcl_source [lindex $args end]]
}

foreach command {
    open_project close_project reset_run launch_runs wait_on_run open_run
    open_checkpoint close_design set_param set_msg_config
    place_design phys_opt_design route_design
} {
    proc $command {args} "note $command {*}\$args"
}

# These write the file that their last argument names.
foreach command {
    write_checkpoint write_mem_info write_bitstream
} {
    proc $command {args} "note $command {*}\$args; write_file $command \[lindex \$args end\]"
}

proc write_file {command name} {
    set fh [open $name w]
    puts $fh "written by $command"
    close $fh
}

proc get_timing_paths {args} {
    if {[lsearch $args -setup] >= 0} {
        set ::prop(path,SLACK) [lindex $::slacks 0 0]
    } else {
        set ::prop(path,SLACK) [lindex $::slacks 0 1]
        if {[llength $::slacks] > 1} { set ::slacks [lrange $::slacks 1 end] }
    }
    return path
}

proc get_runs {name} { return run:$name }

proc get_objects {word args} {
    set name [lindex $args end]
    if {[lsearch $args -regexp] >= 0} {
        note search $name
        return [lsearch -all -inline -regexp $::objects "^(?:$name)\$"]
    }
    note $word $name
    if {![info exists ::found($name)]} { return {} }
    return [lrepeat $::found($name) $name]
}
foreach {command word} {get_cells look get_pins look get_ports port} {
    interp alias {} $command {} get_objects $word
}

proc get_clocks {args} {
    set name [lindex $args end]
    note clock $name
    if {![info exists ::clocks($name)]} { return {} }
    set ::prop(clock:$name,PERIOD) $::clocks($name)
    return clock:$name
}

proc report_bus_skew {args} {
    note report_bus_skew {*}$args
    if {[lsearch $args -return_string] < 0} { return [write_file report_bus_skew [lindex $args end]] }
    set text [lindex $::bus_skew 0]
    if {[llength $::bus_skew] > 1} { set ::bus_skew [lrange $::bus_skew 1 end] }
    return $text
}

proc report_timing_summary {args} {
    note report_timing_summary {*}$args
    if {[lsearch $args -return_string] >= 0} { return $::timing_summary }
    write_file report_timing_summary [lindex $args end]
}

proc get_property {name object} {
    if {![info exists ::prop($object,$name)]} {
        error "stub: no property $name of '$object'"
    }
    return $::prop($object,$name)
}

# A property that the stub does not know is an error in both directions.
proc set_property {name value object} {
    get_property $name $object
    note set_property $name $value $object
    set ::prop($object,$name) $value
}

tcl_source $scenario
tcl_source $argv0
