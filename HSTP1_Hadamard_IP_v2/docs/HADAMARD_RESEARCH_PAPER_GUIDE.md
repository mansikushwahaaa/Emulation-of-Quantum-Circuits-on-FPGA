# Research paper guide — Hadamard IP v2.0

## Suggested title
*A Pipelined, Constant-Free Hadamard Processing IP for FPGA Quantum-Circuit Emulation and Walsh–Hadamard Transforms*

## Contributions (one sentence each, all backed by files in this project)
1. **Reusable Hadamard IP** with run-time operations (H, bypass, sum/diff, half, swap), 0–3 pipeline
   stages, valid/ready flow control, parallel lanes and AXI4-Stream/AXI4-Lite interfaces
   (`rtl/ip_hadamard/`, datasheet §3–5).
2. **Exact (constant-free) normalisation**: pairing an unscaled and a halving butterfly implements
   H⊗H with one exact shift instead of two rounded 1/√2 multiplications. This gives 4.4× lower RMS and
   15.9× lower maximum error than the baseline at n = 10, and bit-exact H⊗ⁿ|x⟩ for even n (§7, Fig. 1).
3. **Rounding analysis**: truncation is the dominant error source of the baseline; round-half-up has a
   bias that hurts the exact mode; convergent rounding is the right choice (Table 2, Fig. 1–2).
4. **Conflict-free parity-banked state memory**: butterfly partners always have opposite index parity,
   so two distributed-RAM banks serve one butterfly per clock with no stalls. With Yosys this cut the
   engine from ~4,000 LUTs + 1,200 FFs (flip-flop array) to ~650 LUTs + 190 FFs.
5. **Two multiplier styles**: DSP48 with the scale factor selected before the multiplier (4 DSP, no wide
   product multiplexer), or DSP-free CSD shift-add generated automatically for any precision.
6. **Backward compatibility, proven**: a legacy configuration is bit-identical to the submitted v1.0
   (≈2 M output words, 0 mismatches).

## Paper structure
1. Introduction — classical emulation of quantum circuits; the Hadamard gate is in almost every algorithm
   (superposition, DJ/BV/Simon, Grover diffusion, QFT). The same butterfly is the WHT kernel used in DSP and
   communications.
2. Background — Q2.F fixed point, the H butterfly, H⊗ⁿ as a WHT, the baseline v1.0 IP (your report).
3. Architecture — core datapath figure (datasheet §3), operations table, pipeline/handshake, lanes, AXI
   register map.
4. Transform engine — sequencing, EXACT normalisation (with the overflow-bound argument), parity banking
   (figure: index → bank/address), cycle formula.
5. Implementation — Vivado table from `scripts/sweep_hadamard.tcl`: LUT/FF/DSP/Fmax vs W × PIPE × MULT_STYLE,
   lanes scaling, engine size scaling. Compare v1.0 (combinational) Fmax with v2.0 PIPE=3 Fmax.
6. Accuracy — Fig. 1 `error_vs_qubits.png`, Fig. 2 `error_vs_width.png`, basis-exactness table, norm drift.
7. Verification — golden model checked against Qiskit `Operator` and numpy; 42 self-checking regressions
   (132k butterfly checks, 428 transforms, AXI system test, UART board test); legacy proof.
8. Board demonstration — `hadamard_v2_fpga_top`: H⊗⁴|x⟩, LEDs and UART; EXACT mode lights LED1 (exact
   ±1/4), SCALED mode does not.
9. Conclusion and future work — BRAM banks for n > 10, multi-lane transform engine, phase gates, integration
   with the full state-vector emulator (`docs/earlier_qgate_engine/`).

## Tables and figures to produce
| Item | Source |
|---|---|
| Table 1: resources and Fmax | run `scripts/sweep_hadamard.tcl` → `results/vivado_hadamard_sweep.csv` |
| Table 2: error vs n | `python/results/hadamard/error_vs_qubits_w16.csv` / `summary.txt` |
| Table 3: basis exactness | `python/results/hadamard/basis_exactness_w16.csv` |
| Table 4: latency / cycles | `python/results/hadamard/engine_cycles_p3.csv` |
| Fig. 1, Fig. 2 | `python/results/hadamard/error_vs_qubits.png`, `error_vs_width.png` |
| Fig. 3 datapath, Fig. 4 engine | draw from datasheet §3 / §4 |
| Board photo + UART log | after programming the board |

## Fair-comparison notes (reviewers check these)
* Compare at the same W/F. v1.0 is combinational: its Fmax must be measured with I/O registered to the
  same clock — `sweep_hadamard.tcl` does this.
* Quote Vivado numbers in the paper, not the Yosys estimates.
* State that EXACT needs ROUND_MODE = 2 (we report the half-up bias honestly — it strengthens the paper).
* Errors are relative to the exact transform of the *quantised* input, so input quantisation is not
  counted as engine error.
