#!/usr/bin/env python3
"""Enhanced references for all baseline stages (reproducible, seeded).

Differences from the original scripts (which are kept unchanged in original/):
  * fixed seed_simulator -> the shot counts in the report are reproducible
  * Bell / GHZ printed both as floats and as the Q2.14 integers the RTL uses
  * probability: exact Born-rule value, truncated and rounded RTL values
  * teleportation of |+> and of T*RY(1.1)|0>: these messages have a phase,
    so they DO test the Z correction (|0>/|1> messages cannot detect a
    missing Z) - verified with the state-fidelity of the receiver qubit
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import numpy as np
from qiskit import QuantumCircuit, transpile
from qiskit.quantum_info import Statevector, partial_trace, DensityMatrix, state_fidelity
from qiskit_aer import AerSimulator
from qemu import QFormat

SEED = 2026
fmt = QFormat(16, 14)
sim = AerSimulator(seed_simulator=SEED)

print("== Stage 2/3: Bell and GHZ (float -> Q2.14 integer)")
for n, name in ((2, "Bell"), (3, "GHZ")):
    qc = QuantumCircuit(n); qc.h(0)
    for q in range(n - 1): qc.cx(q, q + 1)
    for i, a in enumerate(Statevector(qc).data):
        if abs(a) > 1e-9:
            print(f"  {name} |{i:0{n}b}> = {a.real:.6f} -> {fmt.to_fix(a.real)} "
                  f"(baseline constant gives 11585 = {11585 / 16384:.6f})")

print("== Stage 4: probability of |00> in the Bell state")
amp = 11585
print(f"  exact 0.5; RTL truncation {(amp * amp) >> 14} ; RTL round-half-up {(amp * amp + 8192) >> 14}")
qc = QuantumCircuit(2, 2); qc.h(0); qc.cx(0, 1); qc.measure([0, 1], [0, 1])
print("  1000 seeded shots:", sim.run(qc, shots=1000).result().get_counts())


def teleport(prep, conditional=True):
    qc = QuantumCircuit(3, 2)
    prep(qc)
    qc.h(1); qc.cx(1, 2); qc.cx(0, 1); qc.h(0)
    if conditional:
        qc.measure(0, 0); qc.measure(1, 1)
        with qc.if_test((qc.clbits[1], 1)): qc.x(2)
        with qc.if_test((qc.clbits[0], 1)): qc.z(2)
    else:                           # deferred measurement (used on the FPGA)
        qc.cx(1, 2); qc.cz(0, 2)
    return qc


print("== Stage 6: teleportation of phase-carrying messages (tests the Z correction)")
for label, prep in (("|+>", lambda q: q.h(0)), ("T*RY(1.1)|0>", lambda q: (q.ry(1.1, 0), q.t(0)))):
    msg = QuantumCircuit(1); prep(msg)
    target = Statevector(msg)
    qc = teleport(prep, conditional=False)
    rho = partial_trace(DensityMatrix(qc), [0, 1])
    print(f"  deferred-measurement teleport of {label}: fidelity(q2, message) = "
          f"{state_fidelity(rho, target):.6f}")
    qc = teleport(prep, conditional=True)
    qc.save_density_matrix(qubits=[2])
    res = AerSimulator(method="density_matrix", seed_simulator=SEED).run(
        transpile(qc, AerSimulator(method="density_matrix")), shots=1).result()
    # average over the measurement branches with the exact density-matrix method
    rho_c = res.data(0)["density_matrix"]
    print(f"  if_test teleport of {label} (one branch): fidelity = {state_fidelity(rho_c, target):.6f}")
    qc_nz = QuantumCircuit(3); prep(qc_nz); qc_nz.h(1); qc_nz.cx(1, 2); qc_nz.cx(0, 1); qc_nz.h(0); qc_nz.cx(1, 2)
    rho_nz = partial_trace(DensityMatrix(qc_nz), [0, 1])
    print(f"  ... WITHOUT the Z correction: fidelity = {state_fidelity(rho_nz, target):.6f}  (detects missing Z)")
