# Stage 1 - Quantum full adder (original Appendix A.1, prompts removed only)
from qiskit import QuantumCircuit, transpile
from qiskit_aer import AerSimulator


def build_full_adder(A, B, Cin):
    qc = QuantumCircuit(4, 2)
    if A: qc.x(0)
    if B: qc.x(1)
    if Cin: qc.x(2)
    qc.ccx(0, 1, 3)
    qc.cx(0, 1)
    qc.ccx(1, 2, 3)
    qc.cx(1, 2)
    qc.measure(2, 0)
    qc.measure(3, 1)
    return qc


sim = AerSimulator()
print("A B Cin Sum Cout")
for A in (0, 1):
    for B in (0, 1):
        for Cin in (0, 1):
            qc = build_full_adder(A, B, Cin)
            tqc = transpile(qc, sim)
            result = sim.run(tqc, shots=1).result()
            bits = list(result.get_counts().keys())[0]
            print(A, " ", B, " ", Cin, " ", bits[-1], " ", bits[-2])
