## ============================================================================
## hadamard_v2_fpga_top.xdc - Hadamard IP v2.0 board demonstrator
## Device of the submitted project: xc7a12tcpg238-3 (Artix-7, CPG238)
## ============================================================================
## ---- timing (the submitted project had no clock constraint) ---------------
## 100 MHz system clock. If your board clock differs, change the period here
## AND the CLK_HZ parameter of hadamard_v2_fpga_top (UART baud divider).
create_clock -period 10.000 -name sys_clk -waveform {0.000 5.000} [get_ports clk]

## buttons / switches are asynchronous (synchronised + debounced in RTL)
set_false_path -from [get_ports {btn_rst btn_run sw[*]}]
## LEDs and UART are slow outputs
set_false_path -to   [get_ports {led[*] uart_txd}]

## ---- configuration -------------------------------------------------------
set_property CFGBVS VCCO        [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## ---- pin assignment template ---------------------------------------------
## Fill in the package pins of YOUR board (see its master XDC), uncomment,
## then run scripts/build.tcl - the bitstream is generated automatically once
## every port has a PACKAGE_PIN.
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports clk]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports btn_rst]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports btn_run]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[0]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[1]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[2]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[3]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {sw[4]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[0]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[1]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[2]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports {led[3]}]
#set_property -dict {PACKAGE_PIN <pin> IOSTANDARD LVCMOS33} [get_ports uart_txd]
