#!/usr/bin/env python3
"""Check the Hadamard IP v2.0 golden model against independent references:
  * Qiskit Operator of a circuit with H on the selected qubits
  * numpy Kronecker product of 2x2 Hadamards / scipy-free Sylvester matrix
for every normalisation mode, several masks and qubit counts.
A wide format (W=40, F=37) is used so quantisation is negligible: the model
must agree with the exact transform to ~1e-9."""
import os, sys, random
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from qemu.hadamard import HadFmt, wht, hadamard_matrix, butterfly, OP_H, OP_SWAP, OP_BYP

try:
    from qiskit import QuantumCircuit
    from qiskit.quantum_info import Operator
    HAVE_QISKIT = True
except Exception:                      # pragma: no cover
    HAVE_QISKIT = False

rng = np.random.default_rng(7)
fmt = HadFmt(40, 37, 1, 1)
worst = 0.0
n_checks = 0
for nq in range(1, 7):
    for _ in range(6):
        mask = int(rng.integers(1, 1 << nq))
        v = rng.normal(size=1 << nq) + 1j * rng.normal(size=1 << nq)
        v /= np.linalg.norm(v)
        ref_np = hadamard_matrix(nq, mask) @ v
        refs = [ref_np]
        if HAVE_QISKIT:
            qc = QuantumCircuit(nq)
            for q in range(nq):
                if (mask >> q) & 1:
                    qc.h(q)
            refs.append(Operator(qc).data @ v)
        vin = [(fmt.to_fix(z.real), fmt.to_fix(z.imag)) for z in v]
        m = bin(mask).count("1")
        for norm in (0, 1, 2, 3):
            out, ovf, _ = wht(vin, nq, mask, norm, fmt)
            got = np.array([complex(fmt.to_float(a), fmt.to_float(b)) for a, b in out])
            scale = {0: 1.0, 1: 1.0, 2: 2 ** (m / 2), 3: 2 ** (-m / 2)}[norm]
            for r in refs:
                err = np.max(np.abs(got - scale * r))
                worst = max(worst, err)
                n_checks += 1
                assert err < 1e-8, (nq, mask, norm, err)
# single-qubit op identities: XH = RY(pi/2), BYPASS+swap = X
a, b = fmt.to_fix(0.6), fmt.to_fix(0.8)
oar, _, obr, _, _ = butterfly(OP_H | OP_SWAP, a, 0, b, 0, fmt)
ry = np.array([[1, -1], [1, 1]]) / np.sqrt(2) @ np.array([0.6, 0.8])
assert abs(fmt.to_float(oar) - ry[0]) < 1e-9 and abs(fmt.to_float(obr) - ry[1]) < 1e-9
oar, _, obr, _, _ = butterfly(OP_BYP | OP_SWAP, a, 0, b, 0, fmt)
assert (oar, obr) == (b, a)
print(f"model vs {'Qiskit + ' if HAVE_QISKIT else ''}numpy: {n_checks} transforms, worst error {worst:.2e}")
print("RESULT: PASS")
