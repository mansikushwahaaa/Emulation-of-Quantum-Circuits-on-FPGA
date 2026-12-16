# =============================================================================
# run_all_sims.tcl - Vivado xsim regression of every self-checking testbench
#   vivado -mode batch -source scripts/run_all_sims.tcl
# Logs -> results/vivado_sim/<tb>.log, summary -> results/vivado_sim/summary.txt
# (the same regression runs with Icarus: bash scripts/run_iverilog.sh)
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
open_project [file join $root vivado hstp1_hadamard_v2.xpr]
set out [file join $root results vivado_sim]
file mkdir $out
# Hadamard IP v2.0 + corrected baseline testbenches (default parameters;
# the full parameter sweep runs with Icarus: bash scripts/run_iverilog.sh)
set tbs {
    tb_hadamard_core tb_hadamard_legacy tb_hadamard_wht tb_hadamard_axi tb_hadamard_v2_fpga_top
    tb_baseline_stages tb_teleport_fsm_fixed tb_hadamard_fpga_top tb_hadamard_ip_bd
    top_level_integration_tb_fixed
}
if {[llength [get_files -quiet qsv_engine.v]]} {
    lappend tbs tb_qgate_core tb_qgate_axis tb_full_adder_pipe tb_bell_state_pipe tb_ghz_state_pipe \
                tb_probability_pipe tb_teleport_fsm_v2 tb_qsv_engine tb_qemu_fpga_top
}
set sum [open [file join $out summary.txt] w]
set sim [get_filesets sim_1]
foreach tb $tbs {
    set_property top $tb $sim
    update_compile_order -fileset sim_1
    if {[catch {launch_simulation -simset sim_1 -mode behavioral} msg]} {
        puts $sum "FAIL  $tb (launch: $msg)"; continue
    }
    run all
    set dir [get_property DIRECTORY [current_project]]
    set log [file join $dir hstp1_hadamard_v2.sim sim_1 behav xsim simulate.log]
    close_sim -force
    set txt ""
    if {[file exists $log]} {
        file copy -force $log [file join $out $tb.log]
        set fh [open $log]; set txt [read $fh]; close $fh
    }
    if {[string match "*RESULT: PASS*" $txt] && ![string match "*RESULT: FAIL*" $txt]} {
        puts $sum "PASS  $tb"
    } else {
        puts $sum "FAIL  $tb"
    }
}
close $sum
puts [read [open [file join $out summary.txt]]]
