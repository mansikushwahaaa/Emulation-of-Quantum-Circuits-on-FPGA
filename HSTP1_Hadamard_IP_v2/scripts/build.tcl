# =============================================================================
# build.tcl - synthesis, implementation, reports (and bitstream if the pins
# are assigned in constraints/hadamard_v2_fpga_top.xdc)
#   vivado -mode batch -source scripts/build.tcl  [-tclargs <jobs>]
# Reports -> results/vivado/
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set jobs 4
if {$argc > 0} { set jobs [lindex $argv 0] }
open_project [file join $root vivado hstp1_hadamard_v2.xpr]
set out [file join $root results vivado]
file mkdir $out

reset_run synth_1
launch_runs synth_1 -jobs $jobs
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "synthesis failed" }
open_run synth_1 -name synth_1
report_utilization    -hierarchical -file [file join $out synth_utilization_hier.rpt]
report_utilization                  -file [file join $out synth_utilization.rpt]
report_timing_summary -max_paths 10 -file [file join $out synth_timing.rpt]
close_design

launch_runs impl_1 -jobs $jobs
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "implementation failed" }
open_run impl_1
report_utilization    -hierarchical -file [file join $out impl_utilization_hier.rpt]
report_utilization                  -file [file join $out impl_utilization.rpt]
report_timing_summary -max_paths 10 -report_unconstrained -file [file join $out impl_timing.rpt]
report_power                        -file [file join $out impl_power.rpt]
report_drc                          -file [file join $out impl_drc.rpt]

# Fmax from the worst setup slack of the constrained 100 MHz clock
set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set per [get_property PERIOD [get_clocks sys_clk]]
set fmax [expr {1000.0 / ($per - $wns)}]
set fh [open [file join $out summary.txt] w]
puts $fh "part        [get_property PART [current_design]]"
puts $fh "clock       $per ns ([expr {1000.0/$per}] MHz)"
puts $fh "WNS         $wns ns"
puts $fh "Fmax        [format %.1f $fmax] MHz"
foreach {name filt} {LUT {PRIMITIVE_GROUP==LUT} FF {PRIMITIVE_GROUP==FLOP_LATCH} \
                     DSP48E1 {REF_NAME==DSP48E1} CARRY4 {REF_NAME==CARRY4} BRAM {PRIMITIVE_GROUP==BLOCKRAM}} {
    puts $fh [format "%-11s %d" $name [llength [get_cells -hier -quiet -filter $filt]]]
}
close $fh
puts [read [open [file join $out summary.txt]]]

# bitstream only if every port has a package pin
set unplaced [get_ports -quiet -filter {PACKAGE_PIN == ""}]
if {[llength $unplaced] == 0} {
    launch_runs impl_1 -to_step write_bitstream -jobs $jobs
    wait_on_run impl_1
    puts "INFO: bitstream: [glob -nocomplain [file join $root vivado hstp1_hadamard_v2.runs impl_1 *.bit]]"
} else {
    puts "WARNING: no bitstream - assign PACKAGE_PIN for: $unplaced"
    puts "WARNING: edit constraints/hadamard_v2_fpga_top.xdc for your board, then re-run build.tcl"
}
