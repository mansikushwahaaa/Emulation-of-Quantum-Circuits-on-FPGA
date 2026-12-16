# HSTP1 – Emulation of Quantum Circuits on FPGA — Hadamard IP v2.0

**Honours in Semiconductor Technology · PCCOE Pune · E&TC**
Student: Mansi Kushwaha (123B1E061) · Guide: Dr. D. S. Khurge · Device: Artix-7 xc7a12tcpg238-3 · Vivado 2019.1+

**Start here: [`HOW_TO_OPEN_IN_VIVADO.md`](HOW_TO_OPEN_IN_VIVADO.md)**

This project upgrades the submitted Hadamard IP (`hadamard_stage_configurable` v1.0) into
**Hadamard IP v2.0**: a pipelined, configurable, AXI-connected Hadamard processor with a transform
engine. The submitted design is kept **unchanged** in `baseline/`, and v2.0 in legacy configuration is
proven bit-identical to it.

## Hadamard IP v2.0 at a glance
* Same `(a±b)/√2` butterfly and the same `a_re … out_b_im` port names as v1.0
* 8 run-time operations: H, BYPASS, SUMDIFF, HALF, and the swapped forms (XH = RY(π/2), X)
* 0–3 pipeline stages, valid/ready back-pressure, sideband tag/last, 1–16 parallel lanes
* Truncate / round-half-up / convergent rounding; saturation with overflow flags and counters
* Exact 1/√2 for any precision (v1.0's 24-bit constant was 1 LSB off)
* DSP48 or DSP-free CSD shift-add multiplier
* **Transform engine**: H on any subset of qubits of a 2ⁿ state (H⊗ⁿ, partial layers, WHT) with
  SCALED / **EXACT (constant-free)** / RAW / MEAN normalisation and parity-banked LUT-RAM
* AXI4-Stream + AXI4-Lite + interrupt; packaged in Vivado's IP catalog; C driver
* Board demo: H⊗⁴|x⟩ from switches, LEDs, UART report

Full details: [`docs/HADAMARD_IP_V2_DATASHEET.md`](docs/HADAMARD_IP_V2_DATASHEET.md) ·
Paper plan: [`docs/HADAMARD_RESEARCH_PAPER_GUIDE.md`](docs/HADAMARD_RESEARCH_PAPER_GUIDE.md)

## Results
* **65 / 65** Icarus regressions pass (42 for the Hadamard IP): 132,000 bit-exact butterfly checks
  across 7 number formats × 2 multiplier styles × pipeline depths × lanes; 428 transforms up to 8 qubits;
  AXI system test; UART board test
* Legacy proof: v2.0 legacy configuration vs submitted v1.0, 1,986,432 outputs, **0 mismatches**
* Golden model agrees with Qiskit `Operator` and numpy (288 transforms, worst error 3e-11)
* Accuracy at 10 qubits, W=16: EXACT + convergent has **4.4× lower RMS error and 15.9× lower maximum
  error** than the v1.0 arithmetic
* Complete AXI IP (W=16, 32-amplitude transform) ≈ 960 LUT / 390 FF / 4 DSP (Yosys estimate)

## Folder map
```
HOW_TO_OPEN_IN_VIVADO.md   simple step-by-step instructions
baseline/                  submitted sources, UNCHANGED (rtl, sim, ip v1.0)
rtl/ip_hadamard/           Hadamard IP v2.0: hadamard_core.v, hadamard_wht.v,
                           hadamard_unit_axi.v (packaged IP top), hadamard_v2_fpga_top.v
rtl/top/uart_tx.v          UART used by the board demo
sim/tb_hadamard/           testbenches of the Hadamard IP v2.0
sim/tb_baseline/           corrected self-checking testbenches for the unchanged baseline
sim/vectors/               golden vectors (python/tools/gen_hadamard_vectors.py)
constraints/               hadamard_v2_fpga_top.xdc (100 MHz + pin template)
scripts/                   create_project.tcl, package_ip_hadamard_v2.tcl, create_bd.tcl,
                           run_all_sims.tcl, sweep_hadamard.tcl, build.tcl,
                           run_iverilog.sh, yosys_hadamard.sh
drivers/hadamard_unit.h    C driver
docs/                      datasheet, paper guide, verification, errata
python/                    golden model, vector generators, precision study + figures
results/                   regression logs, resource estimates
--- earlier work, still included and verified ---
rtl/ip_qgate, rtl/engine, rtl/pipelined, rtl/top, sim/tb_v2, docs/earlier_qgate_engine
```

## Commands
| Goal | Command (from this folder) |
|---|---|
| Create the Vivado project | Vivado Tcl console: `source scripts/create_project.tcl` |
| All simulations in Vivado | `source scripts/run_all_sims.tcl` |
| Paper resource/Fmax table | `source scripts/sweep_hadamard.tcl` |
| Synthesis, implementation, bitstream | `source scripts/build.tcl` |
| Free simulator regression | `bash scripts/run_iverilog.sh` |
| Regenerate vectors, figures | `cd python && python run_all.py` |

The Vivado scripts were written for 2019.1+ and pass a Tcl syntax check, but Vivado is not available in
the environment where this was built. The Vivado numbers therefore come from running the scripts on your PC.
