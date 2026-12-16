# Errata of the submitted report / project and how v2 handles them

The submitted RTL in `baseline/` is unchanged. The fixes are either new testbenches around it or
new v2 modules, so the report's numbers stay reproducible.

| # | Where | Problem | Fix / correct text |
|---|---|---|---|
| 1 | Report §4.3.5, §5.4, Table 5.10 | 11585² / 2¹⁴ = **8191.66**, not 8191.94. Of the 1-LSB deficit, 0.34 LSB comes from the rounded constant and **0.66 LSB** from truncation, not 0.94. | Correct the numbers. `probability_calculator_pipe` with ROUND_MODE=1 returns exactly 8192. |
| 2 | §3.4, §6.3, IP default | The 24-bit constant 2965822 is 1 LSB above the nearest integer 2965821. The error is +2.86×10⁻⁷ instead of +4.75×10⁻⁸ (about 6× worse). | v2 computes round(2^F/√2) automatically. `INV_SQRT2_OVR=2965822` reproduces the baseline. |
| 3 | §7.2, Table 7.2 | `system_tb.v` drove `a_im_0` / `b_im_0`, the **imaginary** ports. The console pair is (re, im), so the vectors were imaginary inputs and not real ones as the report says. | `sim/tb_baseline/tb_hadamard_ip_bd.v` drives and checks both real and imaginary paths, with 6/6 PASS. |
| 4 | Abstract, §4.5 | "Every module passed self-checking simulation": only the Bell, GHZ and integration testbenches compared results automatically. | `tb_baseline_stages.v` makes every stage self-checking (18 checks, PASS). |
| 5 | §5.3.6, Table 5.9 | `done` of the FSM was "not tested". The testbench reset the FSM on the same edge where `done` rises. | `tb_teleport_fsm_fixed.v` observes `done = 1` in all 4 cases (8/8 PASS). FSM v2 holds `done` until acknowledged. |
| 6 | Integration TB | The label vector `[255:0]` holds 32 characters, so the log read "rtation correction logic correct". | `top_level_integration_tb_fixed.v` widens it to 48 characters. |
| 7 | Table 5.9 | "Post-synthesis or timing simulation: not tested". The submitted project archive contains post-synthesis functional **and** timing (SDF) runs of the integration testbench, both 6/6 PASS. | Update the table. Note that the timing run was unconstrained. |
| 8 | §4.4 | Part "recorded as Artix-7". The .xpr gives **xc7a12tcpg238-3**. | Name the part. The v2 scripts use it as the default. |
| 9 | §5.4, §6.4 | No timing constraints, so no Fmax. | `constraints/*.xdc` (100 MHz clock, false paths, pin template). `build.tcl` and `sweep_qgate.tcl` report WNS and Fmax. |
| 10 | §8.3 | "A Hadamard layer needs 2^(n−1) stages" describes H on **one** qubit. H on all n qubits needs n·2^(n−1) pair operations. | Reword. The engine time-multiplexes one gate unit: 2^(n−1) cycles per gate. |
| 11 | §5.2.4 | Teleportation was validated only with messages \|0⟩ and \|1⟩. Both are Z eigenstates, so a missing Z correction cannot be detected. | `python/tools/stage_references.py`: \|+⟩ and T·RY(1.1)\|0⟩ give fidelity 1.0 with Z and 0.50 / 0.60 without it. The engine teleports T·RY(1.1)\|0⟩ in hardware. |
| 12 | §5.2.3 | The 1000-shot run was unseeded, so 503/497 is not reproducible. | Seeded references in `stage_references.py`. |
| 13 | Project archive | Absolute `C:/Users/...` IP paths, a duplicate IP repository (`sources_1/new/component.xml`), a stale `ipshared/7123` copy without the guard bit, and a crash-log zip. | Clean, relative Tcl rebuild. `baseline/` keeps only the real sources. |
| 14 | `bell_state.v` hadamard_stage | The 16-bit stage has no guard bit, so a+b wraps for unnormalised inputs. It is correct for all normalised states. | Documented. v2 clamps to W+1 bits and raises an overflow flag. |
| 15 | `hadamard_fpga_top` | Table 7.3 was "derived from the RTL" only. | `tb_hadamard_fpga_top.v` gives 4/4 PASS, confirming 0000/0011/1011/0001. |
| 16 | §6.2 | Bell/GHZ "use DSP slices although all inputs are constants". | Discussed. The v2 engine has real inputs, so the DSPs do useful work. |

## Suggested one-line updates for the report/viva
- "All submitted modules now pass **self-checking** testbenches (baseline 5/5 regressions PASS)."
- "The FSM `done` handshake is verified."
- "The IP was verified on the real **and** imaginary paths."
