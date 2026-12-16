# =============================================================================
# package_ip_hadamard_v2.tcl - package the Hadamard IP v2.0 for IP Integrator
#   pccoe.edu:hstp1:hadamard_unit:2.0  (hadamard_unit_axi: AXI4-Stream data,
#        AXI4-Lite control, pair mode + transform mode, irq)
#        -> ip_repo/hadamard_unit_v2_0
#   pccoe.edu:hstp1:hadamard_core:2.0  (hadamard_core: native ports a_re ...
#        out_b_im like v1.0 + clk / valid / ready / op)
#        -> ip_repo/hadamard_core_v2_0
# Called by create_project.tcl, or stand-alone:
#   vivado -mode batch -source scripts/package_ip_hadamard_v2.tcl
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
if {![info exists part]} { set part xc7a12tcpg238-3 }
set hip [file join $root rtl ip_hadamard]

proc had_package {name top srcs dispname desc params ranges {busifs {}} {clk aclk}} {
    global root part
    set ipdir [file join $root ip_repo ${name}_v2_0]
    set tmp   [file join $root build pkg_$name]
    file delete -force $ipdir $tmp
    file mkdir $ipdir
    create_project -force pkg_$name $tmp -part $part
    add_files -norecurse $srcs
    set_property top $top [current_fileset]
    update_compile_order -fileset sources_1
    ipx::package_project -root_dir $ipdir -vendor pccoe.edu -library hstp1 \
        -taxonomy /HSTP1_Quantum -import_files -set_current true
    set core [ipx::current_core]
    set_property name                $name     $core
    set_property version             2.0       $core
    set_property display_name        $dispname $core
    set_property description         $desc     $core
    set_property vendor_display_name {PCCOE E&TC - HSTP1} $core
    set_property core_revision       1 $core
    set_property supported_families  {artix7 Production kintex7 Production virtex7 Production spartan7 Production zynq Production} $core
    foreach {p lo hi} $ranges {
        set up [ipx::get_user_parameters $p -of_objects $core]
        catch {
            set_property value_validation_type          range_long $up
            set_property value_validation_range_minimum $lo $up
            set_property value_validation_range_maximum $hi $up
        }
    }
    foreach {p txt} $params {
        catch { set_property display_name $txt [ipgui::get_guiparamspec -name $p -component $core] }
    }
    foreach bi $busifs { catch { ipx::associate_bus_interfaces -busif $bi -clock $clk $core } }
    ipx::create_xgui_files $core
    ipx::update_checksums $core
    catch { ipx::check_integrity $core }
    ipx::save_core $core
    close_project
    file delete -force $tmp
    puts "INFO: packaged pccoe.edu:hstp1:$name:2.0 -> $ipdir"
}

set common_params {
    WIDTH         {Word length W (bits, Q2.F)}
    FRAC_BITS     {Fractional bits F (1 .. W-2)}
    PIPE_STAGES   {Pipeline stages (0 = combinational like v1.0, 3 = full)}
    ROUND_MODE    {Rounding: 0 truncate (v1.0), 1 half-up, 2 convergent}
    SATURATE      {Saturate on overflow (0 = wrap like v1.0)}
    MULT_STYLE    {Multiplier: 0 DSP48, 1 multiplier-less CSD shift-add}
    INV_SQRT2_OVR {1/sqrt2 constant override (0 = exact, automatic)}
}
set common_ranges {WIDTH 8 32 FRAC_BITS 1 30 PIPE_STAGES 0 3 ROUND_MODE 0 2 SATURATE 0 1 MULT_STYLE 0 1}

# ---- 1. AXI IP: Hadamard Unit ------------------------------------------------
had_package hadamard_unit hadamard_unit_axi \
    [list [file join $hip hadamard_core.v] [file join $hip hadamard_wht.v] [file join $hip hadamard_unit_axi.v]] \
    {Hadamard Unit v2.0 - pipelined Hadamard butterfly and transform engine} \
    {Pipelined complex fixed-point Hadamard IP. Pair mode: one butterfly per clock (H, bypass, sum/diff, half, optional output swap). Transform mode: Hadamard on any qubit subset of a 2^n state vector / fast Walsh-Hadamard transform with SCALED, EXACT (constant-free), RAW and MEAN normalisation. Configurable Q2.F width, rounding, saturation, 0-3 pipeline stages, DSP or multiplier-less CSD datapath. AXI4-Stream data, AXI4-Lite control/status, interrupt. HSTP1, PCCOE Pune.} \
    [concat $common_params {ENABLE_WHT {Enable transform mode (H on qubit subsets / WHT)} MAX_QUBITS {Transform memory: 2^MAX_QUBITS amplitudes}}] \
    [concat $common_ranges {ENABLE_WHT 0 1 MAX_QUBITS 2 10}] \
    {s_axis m_axis s_axi} aclk

# ---- 2. native IP: Hadamard Core (drop-in successor of v1.0) ----------------
had_package hadamard_core hadamard_core [list [file join $hip hadamard_core.v]] \
    {Hadamard Core v2.0 - native ports (successor of hadamard_stage_configurable v1.0)} \
    {Same a_re/a_im/b_re/b_im -> out_* ports as v1.0, plus clock, valid/ready, run-time op (H, bypass, sum/diff, half, swap), LANES parallel butterflies, rounding, saturation, 0-3 pipeline stages, DSP or CSD multiplier-less. PIPE_STAGES=0, ROUND_MODE=0, SATURATE=0, INV_SQRT2_OVR=v1 constant is bit-identical to v1.0.} \
    [concat $common_params {LANES {Parallel butterflies per clock} USER_W {Sideband tag width}}] \
    [concat $common_ranges {LANES 1 16 USER_W 1 32}]
