# =============================================================================
# sweep_qgate.tcl - design-space exploration for the paper (non-project mode)
# Out-of-context synthesis + place & route of each configuration with a
# clock constraint; I/O are constrained to the same clock, so combinational
# (PIPE=0 / baseline) and pipelined variants are compared fairly.
#   vivado -mode batch -source scripts/sweep_qgate.tcl [-tclargs <period_ns> <quick>]
#   quick = 1 -> synthesis only (faster, less accurate timing)
# Result: results/vivado_sweep.csv
#   module, WIDTH, PIPE, ROUND, GENERIC, LUT, FF, DSP, CARRY4, WNS, Fmax_MHz
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set part xc7a12tcpg238-3
set period 4.0
set quick 0
if {$argc > 0} { set period [lindex $argv 0] }
if {$argc > 1} { set quick  [lindex $argv 1] }
set inc [file join $root rtl common]
set out [file join $root results]
file mkdir $out
set csv [open [file join $out vivado_sweep.csv] w]
puts $csv "module,WIDTH,PIPE,ROUND,GENERIC,LUT,FF,DSP,CARRY4,WNS_ns,Fmax_MHz"

proc run_one {top files generics label} {
    global part period quick inc csv
    close_project -quiet
    create_project -in_memory -part $part
    foreach f $files { read_verilog $f }
    set gargs {}
    foreach {k v} $generics { lappend gargs -generic "$k=$v" }
    synth_design -top $top -part $part -mode out_of_context -include_dirs $inc {*}$gargs
    if {[llength [get_ports -quiet clk]]} {
        create_clock -period $period -name clk [get_ports clk]
    } else {
        create_clock -period $period -name clk          ;# virtual clock (combinational module)
    }
    set ins  [get_ports -quiet -filter {DIRECTION == IN && NAME != clk}]
    set outs [get_ports -quiet -filter {DIRECTION == OUT}]
    if {[llength $ins]}  { set_input_delay  -clock clk 0 $ins }
    if {[llength $outs]} { set_output_delay -clock clk 0 $outs }
    if {!$quick} { opt_design; place_design; route_design }
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
    if {$wns eq ""} { set wns 0 }
    set fmax [format %.1f [expr {1000.0 / ($period - $wns)}]]
    set lut [llength [get_cells -hier -quiet -filter {PRIMITIVE_GROUP==LUT}]]
    set ff  [llength [get_cells -hier -quiet -filter {PRIMITIVE_GROUP==FLOP_LATCH}]]
    set dsp [llength [get_cells -hier -quiet -filter {REF_NAME==DSP48E1}]]
    set c4  [llength [get_cells -hier -quiet -filter {REF_NAME==CARRY4}]]
    array set g $generics
    foreach k {WIDTH PIPE_STAGES ROUND_MODE ENABLE_GENERIC_U} { if {![info exists g($k)]} { set g($k) - } }
    puts $csv "$label,$g(WIDTH),$g(PIPE_STAGES),$g(ROUND_MODE),$g(ENABLE_GENERIC_U),$lut,$ff,$dsp,$c4,$wns,$fmax"
    flush $csv
    puts "SWEEP $label $generics -> LUT $lut FF $ff DSP $dsp WNS $wns Fmax $fmax"
    close_project
}

set core [list [file join $root rtl common qpipe_reg.v] [file join $root rtl ip_qgate qgate_core.v]]
set base [file join $root baseline ip hadamard_stage_configurable hadamard_stage_configurable.v]

# baseline Hadamard stage (combinational, H only) for reference
foreach {w f k} {8 6 45 16 14 11585 24 22 2965822} {
    run_one hadamard_stage_configurable [list $base] [list WIDTH $w FRAC_BITS $f INV_SQRT2 $k] baseline_hadamard
}
# enhanced gate unit: width x pipeline depth x generic-U, plus rounding cost
foreach w {8 12 16 20 24} {
    foreach p {0 1 2 3} {
        foreach g {0 1} {
            run_one qgate_core $core [list WIDTH $w FRAC_BITS [expr {$w-2}] PIPE_STAGES $p ROUND_MODE 0 ENABLE_GENERIC_U $g] qgate_core
        }
    }
    run_one qgate_core $core [list WIDTH $w FRAC_BITS [expr {$w-2}] PIPE_STAGES 3 ROUND_MODE 1 ENABLE_GENERIC_U 0] qgate_core
}
# engine scalability: number of qubits
set eng [concat $core [list [file join $root rtl engine qsv_engine.v]]]
foreach n {2 3 4 5 6} {
    run_one qsv_engine $eng [list N_QUBITS $n WIDTH 16 FRAC_BITS 14 PIPE_STAGES 3] qsv_engine_N$n
}
close $csv
puts "INFO: results/vivado_sweep.csv written"
