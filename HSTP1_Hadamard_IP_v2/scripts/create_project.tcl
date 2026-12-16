# =============================================================================
# create_project.tcl - build the HSTP1 Hadamard IP v2.0 Vivado project
#
#   In the Vivado Tcl console:   cd <folder of this project>
#                                source scripts/create_project.tcl
#   or from a shell:             vivado -mode batch -source scripts/create_project.tcl
#   optional arguments:          -tclargs <part> <with_qgate 0|1>
#
# Creates vivado/hstp1_hadamard_v2.xpr with
#   * baseline RTL + Hadamard IP v1.0 exactly as submitted (+ its block design)
#   * Hadamard IP v2.0: packaged AXI IP (hadamard_unit) and native IP
#     (hadamard_core), their block designs, transform engine, board top
#   * all testbenches + golden test vectors, constraints with timing
#   * with_qgate = 1 additionally adds the QGate unit / state-vector engine
# All paths are relative to this folder. Vivado 2019.1 or newer.
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set part xc7a12tcpg238-3
set with_qgate 0
if {$argc > 0} { set part       [lindex $argv 0] }
if {$argc > 1} { set with_qgate [lindex $argv 1] }
puts "INFO: project root $root, part $part, with_qgate $with_qgate"
# close any project that is open in the GUI (the IPs are packaged in temporary projects)
while {[llength [get_projects -quiet]]} { close_project }

# ---- 1. package the IPs (temporary in-memory projects) -----------------------
source [file join $root scripts package_ip_hadamard_v2.tcl]
if {$with_qgate} { source [file join $root scripts package_ip_v2.tcl] }

# ---- 2. project --------------------------------------------------------------
set proj_dir [file join $root vivado]
create_project hstp1_hadamard_v2 $proj_dir -part $part -force
set_property target_language    Verilog [current_project]
set_property simulator_language Verilog [current_project]
set_property ip_repo_paths [list [file join $root baseline ip] [file join $root ip_repo]] [current_project]
update_ip_catalog -rebuild

# ---- 3. design sources -------------------------------------------------------
add_files -norecurse [glob [file join $root baseline rtl *.v]]
add_files -norecurse [file join $root baseline ip hadamard_stage_configurable hadamard_stage_configurable.v]
add_files -norecurse [glob [file join $root rtl ip_hadamard *.v]]
add_files -norecurse [file join $root rtl top uart_tx.v]
set inc [file join $root rtl common]
if {$with_qgate} {
    add_files -norecurse [list [file join $inc qgate_defs.vh] [file join $inc qpipe_reg.v]]
    foreach d {ip_qgate pipelined engine} { add_files -norecurse [glob [file join $root rtl $d *.v]] }
    add_files -norecurse [glob -nocomplain [file join $root rtl top q*.v] [file join $root rtl top uart_reporter.v]]
    set_property file_type {Verilog Header} [get_files qgate_defs.vh]
    set_property include_dirs [list $inc] [get_filesets sources_1]
}

# ---- 4. constraints ----------------------------------------------------------
add_files -fileset constrs_1 -norecurse [file join $root constraints hadamard_v2_fpga_top.xdc]

# ---- 5. block designs --------------------------------------------------------
source [file join $root scripts create_bd.tcl]
set_property top hadamard_v2_fpga_top [get_filesets sources_1]

# ---- 6. simulation sources ---------------------------------------------------
set sim [get_filesets sim_1]
add_files -fileset sim_1 -norecurse [glob [file join $root sim tb_hadamard *.v]]
add_files -fileset sim_1 -norecurse [glob [file join $root sim tb_baseline *.v]]
add_files -fileset sim_1 -norecurse [glob [file join $root baseline sim *.v]]
if {$with_qgate} { add_files -fileset sim_1 -norecurse [glob [file join $root sim tb_v2 *.v]] }
foreach f [glob [file join $root sim vectors *.hex]] {
    add_files -fileset sim_1 -norecurse $f
    set_property file_type {Memory Initialization Files} [get_files $f]
}
if {$with_qgate} { set_property include_dirs [list $inc] $sim }
set_property verilog_define {USE_BD_WRAPPER} $sim
set_property top tb_hadamard_axi $sim
set_property -name {xsim.simulate.runtime} -value {all} -objects $sim
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "INFO: project created: [file join $proj_dir hstp1_hadamard_v2.xpr]"
puts "INFO: simulate : Flow Navigator > Run Simulation (top tb_hadamard_axi), or"
puts "INFO:            source scripts/run_all_sims.tcl   (all testbenches)"
puts "INFO: paper    : source scripts/sweep_hadamard.tcl (LUT/FF/DSP/Fmax table)"
puts "INFO: board    : add pins to constraints/hadamard_v2_fpga_top.xdc, source scripts/build.tcl"
