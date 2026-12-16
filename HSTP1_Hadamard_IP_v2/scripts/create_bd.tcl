# =============================================================================
# create_bd.tcl - block designs (called from create_project.tcl)
#   hadamard_ip        : ORIGINAL submitted block design, IP v1.0 UNCHANGED
#   hadamard_v2_axi    : Hadamard Unit v2.0 (AXI4-Stream / AXI4-Lite / irq)
#   hadamard_v2_native : Hadamard Core v2.0, same port names as hadamard_ip
#   qgate_system       : (only with_qgate = 1) earlier QGate Unit IP
# =============================================================================
proc finish_bd {name} {
    catch { assign_bd_address }
    validate_bd_design
    save_bd_design
    set bd [get_files $name.bd]
    generate_target all $bd
    add_files -norecurse [make_wrapper -files $bd -top]
    close_bd_design [get_bd_designs $name]
}

# ---- 1. baseline block design (unchanged) ------------------------------------
create_bd_design hadamard_ip
create_bd_cell -type ip -vlnv xilinx.com:ip:hadamard_stage_configurable:1.0 hadamard_stage_confi_0
foreach p {a_re a_im b_re b_im out_a_re out_a_im out_b_re out_b_im} {
    make_bd_pins_external [get_bd_pins hadamard_stage_confi_0/$p]
}
finish_bd hadamard_ip

# ---- 2. Hadamard Unit v2.0 (AXI) -----------------------------------------------
create_bd_design hadamard_v2_axi
set u [create_bd_cell -type ip -vlnv pccoe.edu:hstp1:hadamard_unit:2.0 hadamard_unit_0]
set_property -dict [list CONFIG.WIDTH {16} CONFIG.FRAC_BITS {14} CONFIG.PIPE_STAGES {3} \
                         CONFIG.ROUND_MODE {2} CONFIG.SATURATE {1} CONFIG.MULT_STYLE {0} \
                         CONFIG.ENABLE_WHT {1} CONFIG.MAX_QUBITS {5}] $u
foreach bi {s_axis m_axis s_axi} {
    if {[llength [get_bd_intf_pins -quiet hadamard_unit_0/$bi]]} {
        make_bd_intf_pins_external [get_bd_intf_pins hadamard_unit_0/$bi]
    }
}
foreach p {aclk aresetn irq} { make_bd_pins_external [get_bd_pins hadamard_unit_0/$p] }
finish_bd hadamard_v2_axi

# ---- 3. Hadamard Core v2.0 (native, like the original block design) ------------
create_bd_design hadamard_v2_native
set c [create_bd_cell -type ip -vlnv pccoe.edu:hstp1:hadamard_core:2.0 hadamard_core_0]
set_property -dict [list CONFIG.WIDTH {24} CONFIG.FRAC_BITS {22} CONFIG.PIPE_STAGES {3} \
                         CONFIG.ROUND_MODE {2} CONFIG.SATURATE {1}] $c
foreach p [get_bd_pins -of_objects $c] { make_bd_pins_external $p }
finish_bd hadamard_v2_native

# ---- 4. optional: earlier QGate Unit -----------------------------------------
if {[info exists with_qgate] && $with_qgate} {
    create_bd_design qgate_system
    set q [create_bd_cell -type ip -vlnv pccoe.edu:hstp1:qgate_unit:2.0 qgate_unit_0]
    set_property -dict [list CONFIG.WIDTH {16} CONFIG.FRAC_BITS {14} CONFIG.PIPE_STAGES {3} \
                             CONFIG.ROUND_MODE {1} CONFIG.ENABLE_GENERIC_U {1}] $q
    foreach bi {s_axis m_axis s_axi} {
        if {[llength [get_bd_intf_pins -quiet qgate_unit_0/$bi]]} {
            make_bd_intf_pins_external [get_bd_intf_pins qgate_unit_0/$bi]
        }
    }
    make_bd_pins_external [get_bd_pins qgate_unit_0/aclk]
    make_bd_pins_external [get_bd_pins qgate_unit_0/aresetn]
    finish_bd qgate_system
}
