# Stage 4 - Measurement and probability (original Appendix A.4, prompts removed only)
from qiskit import QuantumCircuit
from qiskit_aer import AerSimulator

qc = QuantumCircuit(2, 2)
qc.h(0)
qc.cx(0, 1)
qc.measure([0, 1], [0, 1])

sim = AerSimulator()
shots = 1000
result = sim.run(qc, shots=shots).result()
counts = result.get_counts()

print(f"Ran the experiment {shots} times. Results:")
for outcome, count in counts.items():
    print(f"  got '{outcome}' {count} times -> probability ~ {count/shots:.3f}")
