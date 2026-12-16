# HSTP1 — Python toolkit (Qiskit reference + FPGA emulator support)

```
pip install -r requirements.txt
python run_all.py                  # everything below in one go
```

## Hadamard IP v2.0 (new)
| File | Purpose |
|---|---|
| `qemu/hadamard.py` | **bit-accurate golden model** of `hadamard_core` (8 ops, rounding, saturation, exact 1/√2) and of the transform engine `hadamard_wht` (4 normalisations, qubit masks, cycle model) |
| `tools/check_hadamard_model.py` | model vs Qiskit `Operator` and numpy Kronecker products (independent check) |
| `tools/gen_hadamard_vectors.py` | bit-exact vectors for `tb_hadamard_core` (`core ...`) and `tb_hadamard_wht` / `tb_hadamard_axi` (`wht ...`) |
| `tools/hadamard_precision_study.py` | paper figures and tables → `results/hadamard/` (error vs qubits, error vs width, basis exactness, cycles) |

```
python tools/check_hadamard_model.py
python tools/hadamard_precision_study.py
```

## original/ — the submitted Qiskit scripts (Appendix A)
`full_adder.py`, `bell_state.py`, `ghz_state.py`, `probability_check.py` and `teleportation.py`
are the exact Appendix A code. Only the interactive-session prompts (`>>>`, `...`) were removed and
the indentation was restored, so they run as normal scripts.

## qemu/ — library
| Module | Purpose |
|---|---|
| `fixedpoint.py` | **bit-accurate golden model** of the QGate Unit IP (all opcodes, rounding, saturation) |
| `isa.py` | 32-bit instruction encoding of the state-vector engine |
| `compiler.py` | **Qiskit QuantumCircuit → engine program** (named gates, any controls, generic U, swap/cswap, negative controls, gate recognition) |
| `engine.py` | bit-accurate model of the whole engine + hardware sampler + exact cycle model |
| `benchmarks.py` | Bell, GHZ-3, full adder, teleportation, QFT-3, Grover-2, Deutsch–Jozsa-3, rotations |

## tools/
| Script | Output |
|---|---|
| `stage_references.py` | seeded references of all stages; teleportation of \|+⟩ and T·RY\|0⟩ (tests the Z correction) |
| `check_model_vs_qiskit.py` | golden model vs Qiskit gate matrices (independent check) |
| `gen_qgate_vectors.py` | bit-exact test vectors for `tb_qgate_core` / `tb_qgate_axis` |
| `gen_engine_tests.py` | engine programs + expected states, histograms and cycles; generates `rtl/top/qprog_rom.v` |
| `precision_study.py` | accuracy vs word length × rounding, error vs depth, 1/√2 constant → `results/*.csv, *.png` |
| `uart_reader.py` | reads the FPGA's UART report (`--port COM5` or `--file`) and compares it with Qiskit |

## Example: compile your own circuit for the FPGA
```python
from qiskit import QuantumCircuit
from qemu.compiler import compile_circuit
from qemu import EngineModel
qc = QuantumCircuit(4); qc.h(0); qc.cx(0, 1); qc.cry(0.8, 1, 2); qc.ccx(0, 1, 3)
prog = compile_circuit(qc)                       # list of 32-bit words
print([f"{w:08x}" for w in prog])
m = EngineModel(4).run(prog)                     # exactly what the hardware will compute
print(m.statevector(), EngineModel.cycle_model(prog, 4), "cycles")
```
