# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"
  #Adding Page
  set Page_0 [ipgui::add_page $IPINST -name "Page 0"]
  ipgui::add_param $IPINST -name "C_S_AXI_ADDR_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "ENABLE_WHT" -parent ${Page_0}
  ipgui::add_param $IPINST -name "FRAC_BITS" -parent ${Page_0}
  ipgui::add_param $IPINST -name "INV_SQRT2_OVR" -parent ${Page_0}
  ipgui::add_param $IPINST -name "MAX_QUBITS" -parent ${Page_0}
  ipgui::add_param $IPINST -name "MULT_STYLE" -parent ${Page_0}
  ipgui::add_param $IPINST -name "PIPE_STAGES" -parent ${Page_0}
  ipgui::add_param $IPINST -name "ROUND_MODE" -parent ${Page_0}
  ipgui::add_param $IPINST -name "SATURATE" -parent ${Page_0}
  ipgui::add_param $IPINST -name "WIDTH" -parent ${Page_0}


}

proc update_PARAM_VALUE.C_S_AXI_ADDR_WIDTH { PARAM_VALUE.C_S_AXI_ADDR_WIDTH } {
	# Procedure called to update C_S_AXI_ADDR_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.C_S_AXI_ADDR_WIDTH { PARAM_VALUE.C_S_AXI_ADDR_WIDTH } {
	# Procedure called to validate C_S_AXI_ADDR_WIDTH
	return true
}

proc update_PARAM_VALUE.ENABLE_WHT { PARAM_VALUE.ENABLE_WHT } {
	# Procedure called to update ENABLE_WHT when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.ENABLE_WHT { PARAM_VALUE.ENABLE_WHT } {
	# Procedure called to validate ENABLE_WHT
	return true
}

proc update_PARAM_VALUE.FRAC_BITS { PARAM_VALUE.FRAC_BITS } {
	# Procedure called to update FRAC_BITS when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.FRAC_BITS { PARAM_VALUE.FRAC_BITS } {
	# Procedure called to validate FRAC_BITS
	return true
}

proc update_PARAM_VALUE.INV_SQRT2_OVR { PARAM_VALUE.INV_SQRT2_OVR } {
	# Procedure called to update INV_SQRT2_OVR when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.INV_SQRT2_OVR { PARAM_VALUE.INV_SQRT2_OVR } {
	# Procedure called to validate INV_SQRT2_OVR
	return true
}

proc update_PARAM_VALUE.MAX_QUBITS { PARAM_VALUE.MAX_QUBITS } {
	# Procedure called to update MAX_QUBITS when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.MAX_QUBITS { PARAM_VALUE.MAX_QUBITS } {
	# Procedure called to validate MAX_QUBITS
	return true
}

proc update_PARAM_VALUE.MULT_STYLE { PARAM_VALUE.MULT_STYLE } {
	# Procedure called to update MULT_STYLE when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.MULT_STYLE { PARAM_VALUE.MULT_STYLE } {
	# Procedure called to validate MULT_STYLE
	return true
}

proc update_PARAM_VALUE.PIPE_STAGES { PARAM_VALUE.PIPE_STAGES } {
	# Procedure called to update PIPE_STAGES when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.PIPE_STAGES { PARAM_VALUE.PIPE_STAGES } {
	# Procedure called to validate PIPE_STAGES
	return true
}

proc update_PARAM_VALUE.ROUND_MODE { PARAM_VALUE.ROUND_MODE } {
	# Procedure called to update ROUND_MODE when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.ROUND_MODE { PARAM_VALUE.ROUND_MODE } {
	# Procedure called to validate ROUND_MODE
	return true
}

proc update_PARAM_VALUE.SATURATE { PARAM_VALUE.SATURATE } {
	# Procedure called to update SATURATE when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.SATURATE { PARAM_VALUE.SATURATE } {
	# Procedure called to validate SATURATE
	return true
}

proc update_PARAM_VALUE.WIDTH { PARAM_VALUE.WIDTH } {
	# Procedure called to update WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.WIDTH { PARAM_VALUE.WIDTH } {
	# Procedure called to validate WIDTH
	return true
}


proc update_MODELPARAM_VALUE.WIDTH { MODELPARAM_VALUE.WIDTH PARAM_VALUE.WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.WIDTH}] ${MODELPARAM_VALUE.WIDTH}
}

proc update_MODELPARAM_VALUE.FRAC_BITS { MODELPARAM_VALUE.FRAC_BITS PARAM_VALUE.FRAC_BITS } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.FRAC_BITS}] ${MODELPARAM_VALUE.FRAC_BITS}
}

proc update_MODELPARAM_VALUE.PIPE_STAGES { MODELPARAM_VALUE.PIPE_STAGES PARAM_VALUE.PIPE_STAGES } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.PIPE_STAGES}] ${MODELPARAM_VALUE.PIPE_STAGES}
}

proc update_MODELPARAM_VALUE.ROUND_MODE { MODELPARAM_VALUE.ROUND_MODE PARAM_VALUE.ROUND_MODE } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.ROUND_MODE}] ${MODELPARAM_VALUE.ROUND_MODE}
}

proc update_MODELPARAM_VALUE.SATURATE { MODELPARAM_VALUE.SATURATE PARAM_VALUE.SATURATE } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.SATURATE}] ${MODELPARAM_VALUE.SATURATE}
}

proc update_MODELPARAM_VALUE.MULT_STYLE { MODELPARAM_VALUE.MULT_STYLE PARAM_VALUE.MULT_STYLE } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.MULT_STYLE}] ${MODELPARAM_VALUE.MULT_STYLE}
}

proc update_MODELPARAM_VALUE.ENABLE_WHT { MODELPARAM_VALUE.ENABLE_WHT PARAM_VALUE.ENABLE_WHT } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.ENABLE_WHT}] ${MODELPARAM_VALUE.ENABLE_WHT}
}

proc update_MODELPARAM_VALUE.MAX_QUBITS { MODELPARAM_VALUE.MAX_QUBITS PARAM_VALUE.MAX_QUBITS } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.MAX_QUBITS}] ${MODELPARAM_VALUE.MAX_QUBITS}
}

proc update_MODELPARAM_VALUE.INV_SQRT2_OVR { MODELPARAM_VALUE.INV_SQRT2_OVR PARAM_VALUE.INV_SQRT2_OVR } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.INV_SQRT2_OVR}] ${MODELPARAM_VALUE.INV_SQRT2_OVR}
}

proc update_MODELPARAM_VALUE.C_S_AXI_ADDR_WIDTH { MODELPARAM_VALUE.C_S_AXI_ADDR_WIDTH PARAM_VALUE.C_S_AXI_ADDR_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.C_S_AXI_ADDR_WIDTH}] ${MODELPARAM_VALUE.C_S_AXI_ADDR_WIDTH}
}

