# Emulation of Quantum Circuits on FPGA

**Mansi Kushwaha · Dipti Khurge**  
Electronics and Telecommunication Engineering, Pimpri Chinchwad College of Engineering, Pune

[IP datasheet](HSTP1_Hadamard_IP_v2/docs/HADAMARD_IP_V2_DATASHEET.md)

This project uses an Artix-7 FPGA to emulate a quantum circuit with fixed-point arithmetic. The central design is a configurable Hadamard IP. Given two complex amplitudes, it computes their sum and difference and scales each by 1/√2. Repeating that operation across selected pairs applies the gate to a larger state vector.

The design explores a practical question. How much precision can we recover by changing **when** we scale? For two successive Hadamard stages, the two factors of 1/√2 combine into ½. The transform engine can use a binary shift for the pair, with a separate scaling step for an odd stage count.

## IP block designs

[Open the original 24-bit Vivado diagram (PDF)](original/hadamard_ip.pdf) · [Browse the packaged IP](HSTP1_Hadamard_IP_v2/ip_repo)

| Editable Vivado design | What to inspect |
| --- | --- |
| [Hadamard v1.0](HSTP1_Hadamard_IP_v2/vivado/hstp1_hadamard_v2.srcs/sources_1/bd/hadamard_ip/hadamard_ip.bd) | Real and imaginary inputs and outputs for a single amplitude pair |
| [Native core v2.0](HSTP1_Hadamard_IP_v2/vivado/hstp1_hadamard_v2.srcs/sources_1/bd/hadamard_v2_native/hadamard_v2_native.bd) | Pipelining, operation selection, ready/valid handshake and overflow |
| [AXI unit v2.0](HSTP1_Hadamard_IP_v2/vivado/hstp1_hadamard_v2.srcs/sources_1/bd/hadamard_v2_axi/hadamard_v2_axi.bd) | AXI4-Stream data, AXI4-Lite configuration and interrupt output |

```mermaid
flowchart TD
  A["AXI4-Lite registers"] --> B["Mode and transform control"]
  C["AXI4-Stream input"] --> D{"Selected mode"}
  B --> D
  D -->|Pair| E["Shared Hadamard core"]
  D -->|Vector| F["State memory and pair selection"]
  F --> E
  E -->|Write back| F
  E -->|Pair result| G["AXI4-Stream output"]
  F -->|Completed vector| G
```

The diagram shows the logical data flow inside the [AXI unit](HSTP1_Hadamard_IP_v2/rtl/ip_hadamard/hadamard_unit_axi.v). In pair mode a beat carries two complex amplitudes. In transform mode the engine takes one amplitude per beat, stores the vector and reuses the same arithmetic core across stages.

## Results

At 16 bits (Q2.14), applying Hadamard gates to all ten qubits gave the following errors in the [Python precision study](HSTP1_Python_v2/results/hadamard/summary.txt). LSB denotes one step in the fixed-point representation.

| Arithmetic | RMS error (LSB) | Maximum error (LSB) |
| --- | ---: | ---: |
| v1.0 scaling with truncation | 4.790 | 54.12 |
| Scaling with convergent rounding | 1.309 | 4.01 |
| Paired scaling (EXACT) with convergent rounding | 1.100 | 3.41 |

![Precision study across qubit counts](HSTP1_Python_v2/results/hadamard/error_vs_qubits.png)

The [Vivado sweep](HSTP1_Hadamard_IP_v2/results/vivado_hadamard_sweep.csv) reports 364 LUTs, 104 flip-flops and 4 DSPs for the 16-bit, three-stage core with MULT_STYLE=0. Its estimated maximum frequency was 220.1 MHz. The −0.543 ns slack means this configuration missed the 4 ns target. The estimate is derived from timing analysis.

## Run the model

From the repository root, use Python 3 with NumPy for the independent numerical check.

```sh
cd HSTP1_Python_v2
python -m pip install numpy
python tools/check_hadamard_model.py
```

Look for `RESULT: PASS`. Install the [full dependencies](HSTP1_Python_v2/requirements.txt) with `python -m pip install -r requirements.txt` for Qiskit comparisons, plots and serial tools. The [original examples](HSTP1_Python_v2/original) include Bell and GHZ states, a full adder, probability checks and teleportation.

## Open in Vivado

Use a fresh working copy in a short path without spaces. The creation script closes open projects and regenerates the Vivado project with `-force`. Save any edits first. The default part is `xc7a12tcpg238-3`.

1. Open Vivado 2019.1 and change the Tcl Console directory to the cloned project's `HSTP1_Hadamard_IP_v2` folder.
2. Run `source scripts/create_project.tcl`.
3. Under **Sources → Design Sources**, open **hadamard_v2_axi** and double-click **hadamard_unit_0** to inspect the parameters.
4. Close any active simulation before running `source scripts/run_all_sims.tcl`. For board deployment, set the [pin constraints](HSTP1_Hadamard_IP_v2/constraints/hadamard_v2_fpga_top.xdc) for your board first.

[Detailed Vivado steps](HSTP1_Hadamard_IP_v2/HOW_TO_OPEN_IN_VIVADO.md) · [RTL](HSTP1_Hadamard_IP_v2/rtl/ip_hadamard) · [Testbenches](HSTP1_Hadamard_IP_v2/sim/tb_hadamard) · [C drivers](HSTP1_Hadamard_IP_v2/drivers)

## Verification and source files

- The [archived Icarus Verilog regression](HSTP1_Hadamard_IP_v2/results/iverilog/summary.txt) records 65 of 65 tests passing, including 42 Hadamard tests. Run `bash scripts/run_iverilog.sh` from the hardware directory with Icarus Verilog installed.
- The separate [Vivado simulation log](HSTP1_Hadamard_IP_v2/results/vivado_sim/summary.txt) records launch failures from a locked log and an already running simulator. That run did not verify the RTL.
- [Original Vivado project](original) contains the earlier design sources, IP and project file. [Archives](archive) preserve all three supplied ZIPs, including generated files. Use the extracted source folders for development.
