# Verification report (HSTP1 QEMU v2)

Simulator: Icarus Verilog 12.0 (`bash scripts/run_iverilog.sh`). The same testbenches run in Vivado
xsim through `scripts/run_all_sims.tcl`. Lint: Verilator 5.020 `--lint-only -Wall` (only intentional
width truncations remain). Golden model: `python/qemu/fixedpoint.py`, which was itself checked
against Qiskit's gate matrices (`check_model_vs_qiskit.py`, 24/24 OK).

## Regression: 23 / 23 PASS (`results/iverilog/summary.txt`)
| Group | Test | What is checked | Result |
|---|---|---|---|
| IP core | qgate_core ×10 configs | 4,000 golden vectors each: all 13 opcodes, normalised, basis and full-range values. Phase 1 at full rate (1 result/cycle verified); phase 2 with random valid gaps and back-pressure; order, data and overflow are bit-exact. Configs: PIPE 0–3 (W16), W8, W16 with round 1/2 and wrap, W24 with round 0/1 | 40,000 / 40,000 |
| IP | qgate_axis | AXI-Lite ID/CONFIG/INV/U reset; 1,500 streamed vectors with tlast/tag; 60 generic-U vectors programmed over AXI-Lite; opcode override; counters and clear | 1,573 / 1,573 |
| Stages v2 | full_adder_pipe | 1-bit 8/8, 4-bit pipelined ripple 512/512, back-to-back | PASS |
| | bell_state_pipe | Φ+, Φ−, Ψ+, (−)Ψ− streamed | PASS |
| | ghz_state_pipe | GHZ± for N = 3 and N = 5 | PASS |
| | probability_pipe | truncate 8191 vs round 8192, complex amplitudes, Σ P = 1.0 | 10 / 10 |
| | teleport_fsm_v2 | 4 outcomes, corr_op, done held until ack, Pauli frame, overrun, counter | 40 / 40 |
| Baseline (unchanged RTL) | baseline_stages | full adder vs A+B+Cin, Bell/GHZ incl. imaginary parts, 4 probability cases, H\|0⟩/H\|1⟩/H(i\|0⟩) at 8/16/24 bit | 18 / 18 |
| | baseline_fsm | apply_x/apply_z **and done** for 4 cases | 8 / 8 |
| | baseline_fpga_top | LED table 0000/0011/1011/0001 | 4 / 4 |
| | baseline_ip_bd | real **and** imaginary paths of IP v1.0 | 6 / 6 |
| | baseline_integration | original integration TB with fixed label | 6 / 6 |
| System | qsv_engine | 16 programs compiled from Qiskit (8 benchmarks + 8 random): all 16 amplitudes bit-exact, gate count, overflow, **exact cycle count**, **1000-shot histogram bit-exact**, illegal-instruction trap | 17 / 17 |
| Board | qemu_fpga_top | button → ROM program → engine → 200 shots → UART; TB decodes the serial stream and compares states (Bell, teleport, Grover) | 54 / 54 |

## Engine accuracy vs Qiskit (16-bit, truncation, global phase removed)
| Circuit | Gates | Cycles | Time @100 MHz | max\|err\| | Fidelity |
|---|---|---|---|---|---|
| Bell | 2 | 36 | 0.36 µs | 1.45e-5 | 0.99996 |
| GHZ-3 | 3 | 51 | 0.51 µs | 1.45e-5 | 0.99996 |
| Full adder 1+1+1 | 7 | 111 | 1.11 µs | 0 | 1.000000 |
| Teleportation T·RY(1.1)\|0⟩ | 8 | 150 | 1.50 µs | 6.28e-5 | 0.99978 |
| QFT-3 on \|5⟩ | 11 | 171 | 1.71 µs | 9.88e-5 | 0.99993 |
| Grover-2 (\|11⟩) | 12 | 186 | 1.86 µs | 2.44e-4 | 0.99951 |
| Deutsch–Jozsa-3 | 11 | 171 | 1.71 µs | 3.20e-4 | 0.99918 |
| RY/CRZ/RX (generic U) | 5 | 153 | 1.53 µs | 1.20e-4 | 0.99976 |
| 8 random circuits | 14–41 | 279–1029 | — | ≤ 7.3e-4 | ≥ 0.9985 |
Grover gives \|11⟩ in 1000/1000 hardware shots, and the full adder gives \|1101⟩ in 1000/1000.

## Precision study (`python/tools/precision_study.py`, `python/results/`)
- Max error over the 8 benchmarks falls about 4× per 2 extra bits (W=8: 8.2e-2 → W=24: 7.2e-7, truncation).
- At 16 bits, round-half-up is **3.7× more accurate** than truncation (8.6e-5 vs 3.2e-4).
- Depth study (300 layers, 16 bit): truncation error grows fastest (6.6e-3). Rounding reduces it (4.3e-3).
  The state norm drifts (0.98) in **all** modes because the 1/√2 constant itself is quantised low.
  This is a research finding that motivates periodic renormalisation (future work).
- The 24-bit nearest constant (2965821) is 6× more accurate than the baseline value (2965822).

## Not verified here (needs Vivado and a board)
Vivado synthesis/implementation numbers and Fmax (run `build.tcl` and `sweep_qgate.tcl`), the
bitstream (needs the board's pins), and on-board measurement.

---

# Hadamard IP v2.0 verification (added with v2.0 of the Hadamard IP)

Run: `bash scripts/run_iverilog.sh` → `results/iverilog/summary.txt` (65 / 65 PASS, of which 42 Hadamard IP)

| Testbench | What it proves | Configurations | Result |
|---|---|---|---|
| `tb_hadamard_core` | every output word, overflow flag, op/user/last sideband and ordering equal the Python golden model; random stalls on both handshakes | W/F ∈ {8/6, 16/14, 24/22} × rounding {0,1,2} × saturate {0,1} (7 formats) × MULT_STYLE {DSP, CSD} × PIPE {0,3}; PIPE {1,2} × LANES {1,4}; PIPE 3 × LANES 4 | 33 runs, 132,000 butterfly checks, 0 errors |
| `tb_hadamard_legacy` | v2.0 legacy configuration ≡ submitted v1.0 (unchanged source) | W = 8, 16, 24; 65,536 corner-grid + 100,000 random inputs | 1,986,432 words, 0 mismatches |
| `tb_hadamard_wht` | transform engine: all amplitudes, m_index, m_last, overflow, exact cycle count, done pulse, counter; random stalls | PIPE 0–3 × round {1}, PIPE 3 × round {0}; MAX_QUBITS 8 with n up to 8 and convergent rounding; all 4 normalisations, random masks, saturation case | 6 runs, 413 transforms, 0 errors |
| `tb_hadamard_axi` | packaged IP: ID/CONFIG/INV_SQRT2, pair mode (op from TUSER and from CTRL), counters, CLEAR, mode switch, transform mode incl. WHT_CYCLES, done/irq, W1C, WHT_COUNT, back to pair mode | W16 P3 | 4,816 checks, 0 errors |
| `tb_hadamard_v2_fpga_top` | board demo: LEDs and decoded UART text for H⊗⁴\|x⟩ in EXACT and SCALED modes | x = 5, 10, 15 | 57 checks, 0 errors |

The golden model (`python/qemu/hadamard.py`) is checked independently against Qiskit `Operator`
and numpy Kronecker products (`python/tools/check_hadamard_model.py`: 288 transforms, all 4
normalisations, worst error 2.9e-11). Lint: Verilator `-Wall` is clean apart from width-extension notes.
