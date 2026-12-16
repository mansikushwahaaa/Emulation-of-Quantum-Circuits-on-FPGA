# Emulation of Quantum Circuits on FPGA

A fixed-point Hadamard gate implemented in Verilog for the Xilinx Artix-7 FPGA. The Python model checks how word length and rounding affect the accuracy of the circuit.

[Verilog](HSTP1_Hadamard_IP_v2/rtl/ip_hadamard) · [Python](HSTP1_Python_v2) · [Vivado block designs](HSTP1_Hadamard_IP_v2/vivado/hstp1_hadamard_v2.srcs/sources_1/bd) · [IP diagram](original/hadamard_ip.pdf)

## Run

- **Vivado** — From `HSTP1_Hadamard_IP_v2`, run `source scripts/create_project.tcl` in the Tcl console.
- **Python** — With NumPy installed, run `python HSTP1_Python_v2/tools/check_hadamard_model.py` from the repository root.
