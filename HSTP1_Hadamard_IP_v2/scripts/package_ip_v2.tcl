# =============================================================================
# package_ip_v2.tcl - package "QGate Unit" v2.0 (rtl/ip_qgate/qgate_axis.v)
# as a Vivado IP: pccoe.edu:hstp1:qgate_unit:2.0  ->  ip_repo/qgate_unit_v2_0
# Interfaces s_axis / m_axis (AXI4-Stream) and s_axi (AXI4-Lite) are inferred
# from the port names. Called by create_project.tcl, or stand-alone:
#   vivado -mode batch -source scripts/package_ip_v2.tcl
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
if {![info exists part]} { set part xc7a12tcpg238-3 }
set ipdir [file join $root ip_repo qgate_unit_v2_0]
file delete -force $ipdir
file mkdir $ipdir

set tmp [file join $root build ip_pkg]
file delete -force $tmp
create_project -force qgate_pkg $tmp -part $part
set srcs [list \
    [file join $root rtl common qgate_defs.vh] \
    [file join $root rtl common qpipe_reg.v] \
    [file join $root rtl ip_qgate qgate_core.v] \
    [file join $root rtl ip_qgate qgate_axis.v] ]
add_files -norecurse $srcs
set_property file_type {Verilog Header} [get_files qgate_defs.vh]
set_property include_dirs [list [file join $root rtl common]] [current_fileset]
set_property top qgate_axis [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ipdir -vendor pccoe.edu -library hstp1 \
    -taxonomy /HSTP1_Quantum -import_files -set_current true
set core [ipx::current_core]
set_property name                qgate_unit $core
set_property version             2.0 $core
set_property display_name        {QGate Unit v2.0 - pipelined single-qubit gate processor} $core
set_property description         {11 run-time selectable quantum gates (I X Y Z H S Sdg T Tdg SX SXdg) plus a programmable 2x2 complex unitary, configurable Q2.F precision, rounding and saturation, 0-3 pipeline stages, AXI4-Stream data path and AXI4-Lite control/status. HSTP1, PCCOE Pune.} $core
set_property vendor_display_name {PCCOE E&TC - HSTP1} $core
set_property core_revision       1 $core
set_property supported_families  {artix7 Production kintex7 Production virtex7 Production spartan7 Production zynq Production} $core

# parameter ranges shown in the customisation GUI
foreach {p lo hi} {WIDTH 8 32 FRAC_BITS 1 30 PIPE_STAGES 0 3 ROUND_MODE 0 2 SATURATE 0 1 \
                   ENABLE_GENERIC_U 0 1 TAG_W 1 16} {
    set up [ipx::get_user_parameters $p -of_objects $core]
    catch {
        set_property value_validation_type          range_long $up
        set_property value_validation_range_minimum $lo $up
        set_property value_validation_range_maximum $hi $up
    }
}
foreach {p txt} {
    WIDTH            {Word length (bits, Q2.F)}
    FRAC_BITS        {Fractional bits F (<= WIDTH-2)}
    PIPE_STAGES      {Pipeline stages (latency, 0 = combinational)}
    ROUND_MODE       {Rounding: 0 truncate, 1 half-up, 2 convergent}
    SATURATE         {Saturate on overflow (else wrap)}
    ENABLE_GENERIC_U {Enable generic 2x2 unitary (opcode 15, +16 multipliers)}
    TAG_W            {Tag width carried in TUSER}
    INV_SQRT2_OVR    {Override 1/sqrt2 constant (0 = auto, nearest integer)}
} {
    catch { set_property display_name $txt [ipgui::get_guiparamspec -name $p -component $core] }
}
foreach bi {s_axis m_axis s_axi} {
    catch { ipx::associate_bus_interfaces -busif $bi -clock aclk $core }
}
ipx::create_xgui_files $core
ipx::update_checksums $core
catch { ipx::check_integrity $core }
ipx::save_core $core
close_project
file delete -force $tmp
puts "INFO: packaged pccoe.edu:hstp1:qgate_unit:2.0 into $ipdir"
