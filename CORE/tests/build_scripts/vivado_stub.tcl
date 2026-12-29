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
    run:impl_1,STATUS       "write_bitstream Complete!"
    run:impl_1,STATS.WNS    0.312
    run:impl_1,STATS.WHS    0.036
}

# The objects of the design. "name count": get_cells and get_pins find the exact
# name of a constraint file that many times. "name period" for the clocks, in ns.
# test_build_tcl.py fills both from the constraint files.
array set found {}
array set clocks {}

# The text of report_bus_skew
set bus_skew "Bus Skew Report\n\nNo bus skew constraints\n"

# ---------------------------------------------------------------------------
# The stubs
# ---------------------------------------------------------------------------

rename source tcl_source
proc source {args} {
    uplevel 1 [list tcl_source [lindex $args end]]
}

foreach command {
    open_project close_project reset_run launch_runs wait_on_run open_run
} {
    proc $command {args} "note $command {*}\$args"
}

proc get_runs {name} { return run:$name }

proc get_objects {args} {
    set name [lindex $args end]
    note look $name
    if {![info exists ::found($name)]} { return {} }
    return [lrepeat $::found($name) $name]
}
foreach command {get_cells get_pins} {
    interp alias {} $command {} get_objects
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
    if {[lsearch $args -return_string] >= 0} { return $::bus_skew }
}

proc get_property {name object} {
    if {![info exists ::prop($object,$name)]} {
        error "stub: no property $name of '$object'"
    }
    return $::prop($object,$name)
}

tcl_source $scenario
tcl_source $argv0
