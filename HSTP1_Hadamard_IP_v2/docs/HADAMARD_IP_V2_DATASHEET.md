# Hadamard IP v2.0 — Datasheet

HSTP1 *Emulation of Quantum Circuits on FPGA* · PCCOE Pune · Mansi Kushwaha (123B1E061) · Guide Dr. D. S. Khurge

Version 2.0 grows the submitted `hadamard_stage_configurable` v1.0 into a reusable, pipelined,
configurable Hadamard processing IP. The arithmetic of v1.0 is kept, and a legacy configuration
reproduces v1.0 **bit for bit**.

## 1. Deliverables

| VLNV / module | File | Use |
|---|---|---|
| `pccoe.edu:hstp1:hadamard_unit:2.0` → `hadamard_unit_axi` | `rtl/ip_hadamard/hadamard_unit_axi.v` | SoC IP: AXI4-Stream data, AXI4-Lite control, irq; pair mode + transform mode |
| `pccoe.edu:hstp1:hadamard_core:2.0` → `hadamard_core` | `rtl/ip_hadamard/hadamard_core.v` | Native butterfly core, same `a_re … out_b_im` ports as v1.0 |
| `hadamard_wht` / `hadamard_wht_ctrl` | `rtl/ip_hadamard/hadamard_wht.v` | Transform engine: H on any qubit subset of a 2ⁿ vector / fast Walsh–Hadamard transform |
| `hadamard_v2_fpga_top` | `rtl/ip_hadamard/hadamard_v2_fpga_top.v` | Board demonstrator (4 qubits, switches, LEDs, UART) |
| C driver | `drivers/hadamard_unit.h` | MicroBlaze / Zynq bare-metal access |
| Golden model | `python/qemu/hadamard.py` | Bit-exact Python model of all of the above |

## 2. v1.0 → v2.0

| Feature | v1.0 (submitted) | v2.0 |
|---|---|---|
| Function | `(a±b)/√2` only | 8 run-time ops: H, BYPASS, SUMDIFF `a±b`, HALF `(a±b)/2`, each with optional output swap (XH = RY(π/2), X) |
| Timing | combinational | `PIPE_STAGES` 0–3, latency = PIPE_STAGES, 1 pair/clock/lane |
| Flow control | none | valid/ready back-pressure, USER tag and LAST carried with the data |
| Parallelism | 1 butterfly | `LANES` butterflies per clock |
| Rounding | truncation | truncate / round-half-up / convergent |
| Overflow | silent wrap | saturation + per-beat overflow flag + counters |
| 1/√2 | typed constant (24-bit value off by 1 LSB) | computed exactly for any `FRAC_BITS` (`INV_SQRT2_OVR` to reproduce v1.0) |
| Multiplier | DSP48 | DSP48 (scale selected before the DSP) or multiplier-less CSD shift-add |
| Multi-qubit | — | transform engine: H on any qubit subset, H⊗ⁿ, WHT, 4 normalisation modes |
| Bus | plain ports | AXI4-Stream + AXI4-Lite + interrupt, C driver |

## 3. Butterfly core `hadamard_core`

### Parameters
| Parameter | Range | Default | Meaning |
|---|---|---|---|
| `WIDTH` | 8–32 | 16 | word length W, format Q2.F |
| `FRAC_BITS` | 1…W−2 | 14 | fractional bits F |
| `LANES` | 1–16 | 1 | parallel butterflies per clock |
| `PIPE_STAGES` | 0–3 | 3 | 0 = combinational (v1.0), 1 = output reg, 2 = +pre-adder reg, 3 = +multiplier reg |
| `ROUND_MODE` | 0–2 | 1 | 0 truncate, 1 round-half-up, 2 convergent (half-to-even) |
| `SATURATE` | 0–1 | 1 | 1 clamp on overflow, 0 wrap (v1.0) |
| `MULT_STYLE` | 0–1 | 0 | 0 DSP48E1, 1 multiplier-less canonical-signed-digit shift-add |
| `USER_W` | 1–32 | 8 | sideband tag width |
| `INV_SQRT2_OVR` | 0 / value | 0 | 0 = exact round(2^F/√2); v1.0 used 2965822 at F = 22 |

### Ports (lane k uses bits `[k*W +: W]`)
| Port | Dir | Description |
|---|---|---|
| `clk`, `rst_n` | in | clock, synchronous active-low reset |
| `in_valid` / `in_ready` | in / out | input handshake |
| `in_op[2:0]` | in | operation (below) |
| `in_user`, `in_last` | in | sideband, returned with the result |
| `a_re a_im b_re b_im` | in | amplitude pair (same names as v1.0) |
| `out_valid` / `out_ready` | out / in | output handshake (back-pressure) |
| `out_op`, `out_user`, `out_last` | out | sideband |
| `out_a_re out_a_im out_b_re out_b_im` | out | result (same names as v1.0) |
| `out_ovf[LANES-1:0]` | out | a result of this lane saturated / wrapped |

### Operations `in_op`
| op | Name | out_a | out_b | Use |
|---|---|---|---|---|
| 0 | H | (a+b)/√2 | (a−b)/√2 | Hadamard gate |
| 1 | BYPASS | a | b | identity / pipeline balancing |
| 2 | SUMDIFF | a+b | a−b | unnormalised WHT butterfly |
| 3 | HALF | (a+b)/2 | (a−b)/2 | exactly scaled butterfly (no constant) |
| 4 | XH | (a−b)/√2 | (a+b)/√2 | X·H = RY(π/2) |
| 5 | X | b | a | Pauli-X |
| 6, 7 | SUMDIFF / HALF + swap | | | butterflies with swapped outputs |

### Datapath
```
 a,b ─► pre-adder (W+1 bits, guard bit as v1.0) ─►|R1|─► ×k  (k = 1/√2, 1 or ½) ─►|R2|─► round + saturate ─►|R3|─► out
          s = a+b, d = a−b  (or a, b for BYPASS)       DSP48: k selected before the multiplier    sign-bit overflow check
                                                       CSD:   x·1/√2 as shift-add, ×1 and ×½ as shifts
```
R1 exists for PIPE ≥ 2, R2 for PIPE = 3, R3 for PIPE ≥ 1. Data registers have no reset, so Vivado
can absorb them into the DSP48E1 A/M/P registers. A global stall-all clock enable gives
`in_ready = out_ready | ~out_valid`.

Legacy configuration (bit-identical to v1.0): `PIPE_STAGES=0, ROUND_MODE=0, SATURATE=0,
INV_SQRT2_OVR=<v1 constant>, in_op=0` — proven by `sim/tb_hadamard/tb_hadamard_legacy.v`
(1,986,432 output words, 0 mismatches, at W = 8, 16 and 24).

## 4. Transform engine `hadamard_wht`

Streams in 2ⁿ amplitudes (index order |0…0⟩ … |1…1⟩), applies a Hadamard on every qubit q with
`cfg_mask[q] = 1`, and streams the result out (`m_last` on the last beat, `m_index` = amplitude index).

| `cfg_norm` | Name | Per pass | Result |
|---|---|---|---|
| 0 | SCALED | H (×1/√2) | H on the selected qubits (like v1.0 in a cascade) |
| 1 | **EXACT** | SUMDIFF, HALF, SUMDIFF, HALF, … (+ H if the count is odd) | the same unitary, with no irrational constant for every pair of qubits |
| 2 | RAW | SUMDIFF | unnormalised WHT, 2^(m/2)·H |
| 3 | MEAN | HALF | WHT / 2^m |

**EXACT normalisation.** Two Hadamards together scale by (1/√2)² = ½, which is an exact shift. So the
engine applies the unscaled butterfly on one qubit and the halving butterfly on the next. The rounded
constant and its bias disappear, and the number of rounding events halves. No overflow is possible for a
normalised input: after a SUMDIFF pass |a+b| ≤ √2 < 2, which fits Q2.F, and the HALF pass computes from
the W+1-bit pre-adder.

**Parity-banked memory.** The two indices of a butterfly differ in exactly one bit, so they have
opposite parity. Amplitude i is stored in bank `^i` at address `i>>1`. Every cycle therefore needs one
read and one write per bank, so each bank is a simple dual-port **distributed RAM**. There are no bank
conflicts and no stall cycles.

**Timing.** Load 2ⁿ, then compute `n + 1 + m·(2ⁿ⁻¹ + P + 1)` (reported on `cycles` / `WHT_CYCLES`), then
unload 2ⁿ. The core is busy every compute cycle except the P+2 drain/seek cycles per pass.

| n | amplitudes | butterflies | total cycles (P=3) | time @100 MHz |
|---|---|---|---|---|
| 4 | 16 | 32 | 85 | 0.85 µs |
| 6 | 64 | 192 | 351 | 3.5 µs |
| 8 | 256 | 1024 | 1577 | 15.8 µs |
| 10 | 1024 | 5120 | 7219 | 72 µs |

`MAX_QUBITS` 2–10 sets the memory size (2 banks × 2^(MAX_QUBITS−1) × 2W bits).

## 5. AXI IP `hadamard_unit_axi` (Hadamard Unit v2.0)

One `hadamard_core` is shared by both modes.

**Mode 0 PAIR.** `s_axis_tdata = {b_im, b_re, a_im, a_re}` (4W bits), `s_axis_tuser = op` (when
`CTRL.OP_SRC = 1`, otherwise `CTRL.OP`). `m_axis_tdata = {out_b_im, out_b_re, out_a_im, out_a_re}`,
`m_axis_tuser = {0000, ovf, op}`. `tlast` is passed through.

**Mode 1 TRANSFORM.** Send 2ⁿ beats with `tdata[2W-1:0] = {im, re}` and receive 2ⁿ beats back, with
`m_axis_tuser` = index and `tlast` on the last beat.

| Offset | Register | Access | Fields |
|---|---|---|---|
| 0x00 | ID | RO | 0x4844_0200 ("HD", v2.00) |
| 0x04 | CONFIG | RO | [7:0] WIDTH [15:8] FRAC_BITS [17:16] PIPE [19:18] ROUND [20] SAT [21] MULT_STYLE [22] ENABLE_WHT [27:24] MAX_QUBITS |
| 0x08 | CTRL | RW | [0] MODE [3:1] OP [4] OP_SRC [5] IRQ_EN [8] CLEAR (self-clearing) |
| 0x0C | STATUS | RO / W1C | [0] busy [1] overflow (sticky) [2] active mode [3] transform done (write 1 to clear) [4] s_axis_tready [5] m_axis_tvalid |
| 0x10 | WHT_CFG | RW | [3:0] n [5:4] norm [31:16] qubit mask |
| 0x14 | BEATS_IN | RO | accepted beats |
| 0x18 | BEATS_OUT | RO | delivered beats |
| 0x1C | OVF_COUNT | RO | butterflies that saturated |
| 0x20 | WHT_CYCLES | RO | compute cycles of the last transform |
| 0x24 | WHT_COUNT | RO | transforms completed |
| 0x28 | INV_SQRT2 | RO | constant in use |

A mode change takes effect only when the unit is idle (no beat in flight). `irq = STATUS.done & CTRL.IRQ_EN`.

## 6. Resources (Yosys `synth_xilinx` estimates, xc7)

These are estimates only. Run `scripts/sweep_hadamard.tcl` in Vivado for the paper; Vivado normally
needs fewer LUTs for the CSD variant.

| Design | LUT | FF | DSP48 |
|---|---|---|---|
| v1.0 `hadamard_stage_configurable`, W=16 (comb.) | 32 | 0 | 4 |
| v2.0 core, W=16, P=0, DSP | 232 | 0 | 4 |
| v2.0 core, W=16, P=3, DSP | 233 | 77 | 4 |
| v2.0 core, W=16, P=3, CSD multiplier-less | 856 | 221 | **0** |
| v2.0 core, W=24, P=3, DSP | 345 | 109 | 8 |
| v2.0 core, W=16, P=3, LANES=4 | 920 | 272 | 16 |
| transform engine, W=16, 32 amplitudes | 655 | 187 | 4 |
| transform engine, W=16, 256 amplitudes | 787 | 202 | 4 |
| **complete AXI IP**, W=16, transform 32 amps | 957 | 388 | 4 |
| AXI IP, pair mode only | 389 | 251 | 4 |

Full list: `results/hadamard_yosys_estimates.txt`. The xc7a12t has 8,000 LUTs, 16,000 FFs and 40 DSP48E1.

## 7. Accuracy (bit-exact model, W = 16, H on all n qubits, Haar-random states)

| n | v1.0 arithmetic RMS / max (LSB) | scaled + rounding | **EXACT + convergent** |
|---|---|---|---|
| 4 | 2.51 / 7.1 | 0.91 / 2.7 | **0.68 / 1.6** |
| 6 | 3.40 / 13.5 | 1.08 / 3.1 | **0.85 / 2.1** |
| 10 | 4.79 / 54.1 | 1.31 / 4.0 | **1.10 / 3.4** |

At n = 10 EXACT + convergent has 4.4× lower RMS error, 15.9× lower maximum error and 4× lower norm
drift than the v1.0 arithmetic. Basis states H⊗ⁿ|x⟩ are bit-exact (every amplitude exactly ±2^(−n/2)) for
every even n, and never with v1.0 arithmetic. Use `ROUND_MODE = 2` with EXACT: round-half-up adds a
+½ LSB bias in every HALF pass, and that bias accumulates. Figures: `python/results/hadamard/`.
