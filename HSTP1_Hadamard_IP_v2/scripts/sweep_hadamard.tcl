# =============================================================================
# sweep_hadamard.tcl - design-space exploration of the Hadamard IP for the
# paper (Vivado non-project mode, out-of-context synth + place & route).
# I/O are constrained to the same clock so combinational (v1.0, PIPE=0) and
# pipelined variants are compared fairly.
#   vivado -mode batch -source scripts/sweep_hadamard.tcl [-tclargs <period_ns> <quick>]
#   quick = 1 -> synthesis only (faster, less accurate timing)
# Result: results/vivado_hadamard_sweep.csv
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set part xc7a12tcpg238-3
set period 4.0
set quick 0
if {$argc > 0} { set period [lindex $argv 0] }
if {$argc > 1} { set quick  [lindex $argv 1] }
set out [file join $root results]
file mkdir $out
set csv [open [file join $out vivado_hadamard_sweep.csv] w]
puts $csv "design,WIDTH,PIPE,MULT_STYLE,LANES,MAX_QUBITS,LUT,LUTRAM,FF,DSP,CARRY4,WNS_ns,Fmax_MHz,latency_cyc,pairs_per_clk"

proc run_one {label top files generics} {
    global part period quick csv
    close_project -quiet
    create_project -in_memory -part $part
    foreach f $files { read_verilog $f }
    set gargs {}
    foreach {k v} $generics { lappend gargs -generic "$k=$v" }
    synth_design -top $top -part $part -mode out_of_context {*}$gargs
    set ck [get_ports -quiet -filter {NAME == clk || NAME == aclk}]
    if {[llength $ck]} { create_clock -period $period -name clk $ck } else { create_clock -period $period -name clk }
    set ins  [get_ports -quiet -filter {DIRECTION == IN && NAME != clk && NAME != aclk}]
    set outs [get_ports -quiet -filter {DIRECTION == OUT}]
    if {[llength $ins]}  { set_input_delay  -clock clk 0 $ins }
    if {[llength $outs]} { set_output_delay -clock clk 0 $outs }
    if {!$quick} { opt_design; place_design; route_design }
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
    if {$wns eq ""} { set wns 0 }
    set fmax [format %.1f [expr {1000.0 / ($period - $wns)}]]
    set lut  [llength [get_cells -hier -quiet -filter {PRIMITIVE_GROUP==LUT}]]
    set lram [llength [get_cells -hier -quiet -filter {PRIMITIVE_GROUP==DMEM}]]
    set ff   [llength [get_cells -hier -quiet -filter {PRIMITIVE_GROUP==FLOP_LATCH}]]
    set dsp  [llength [get_cells -hier -quiet -filter {REF_NAME==DSP48E1}]]
    set c4   [llength [get_cells -hier -quiet -filter {REF_NAME==CARRY4}]]
    array set g {WIDTH - PIPE_STAGES 0 MULT_STYLE 0 LANES 1 MAX_QUBITS -}
    array set g $generics
    set lanes $g(LANES)
    puts $csv "$label,$g(WIDTH),$g(PIPE_STAGES),$g(MULT_STYLE),$lanes,$g(MAX_QUBITS),$lut,$lram,$ff,$dsp,$c4,$wns,$fmax,$g(PIPE_STAGES),$lanes"
    flush $csv
    puts "SWEEP $label $generics -> LUT $lut LUTRAM $lram FF $ff DSP $dsp WNS $wns Fmax $fmax"
    close_project
}

set hip  [file join $root rtl ip_hadamard]
set v1   [file join $root baseline ip hadamard_stage_configurable hadamard_stage_configurable.v]
set core [list [file join $hip hadamard_core.v]]
set wht  [list [file join $hip hadamard_core.v] [file join $hip hadamard_wht.v]]
set axi  [concat $wht [list [file join $hip hadamard_unit_axi.v]]]

# 1. submitted v1.0 (combinational, H only)
foreach {w f k} {8 6 45 16 14 11585 24 22 2965822} {
    run_one v1.0_hadamard_stage hadamard_stage_configurable [list $v1] [list WIDTH $w FRAC_BITS $f INV_SQRT2 $k]
}
# 2. v2.0 core: width x pipeline depth x multiplier style
foreach w {8 12 16 20 24} {
    foreach p {0 1 2 3} {
        foreach m {0 1} {
            run_one v2.0_hadamard_core hadamard_core $core [list WIDTH $w FRAC_BITS [expr {$w-2}] PIPE_STAGES $p MULT_STYLE $m ROUND_MODE 2]
        }
    }
}
# 3. throughput scaling with parallel lanes
foreach l {1 2 4 8} {
    run_one v2.0_hadamard_core_lanes hadamard_core $core [list WIDTH 16 FRAC_BITS 14 PIPE_STAGES 3 LANES $l ROUND_MODE 2]
}
# 4. transform engine memory scaling
foreach q {3 4 5 6 7 8} {
    run_one v2.0_hadamard_wht hadamard_wht $wht [list WIDTH 16 FRAC_BITS 14 PIPE_STAGES 3 MAX_QUBITS $q ROUND_MODE 2]
}
# 5. complete AXI IP
run_one v2.0_hadamard_unit_axi hadamard_unit_axi $axi [list WIDTH 16 FRAC_BITS 14 PIPE_STAGES 3 MAX_QUBITS 5 ENABLE_WHT 1]
run_one v2.0_hadamard_unit_axi_paironly hadamard_unit_axi $axi [list WIDTH 16 FRAC_BITS 14 PIPE_STAGES 3 ENABLE_WHT 0]
close $csv
puts "INFO: results/vivado_hadamard_sweep.csv written"
