## hadamard_fpga_top.xdc - timing + pin template for the UNCHANGED baseline
## board wrapper (purely combinational: sw -> 24-bit Hadamard -> led).
## A max-delay constraint gives a real propagation-delay figure for the report
## (the submitted runs were completely unconstrained: WNS = inf).
set_max_delay 20.000 -from [get_ports {sw[*]}] -to [get_ports {led[*]}]
set_property CFGBVS VCCO        [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[0]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[1]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[0]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[1]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[2]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[3]}]
