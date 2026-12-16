# Stage 2 - Bell state (original Appendix A.2, prompts removed only)
from qiskit import QuantumCircuit
from qiskit.quantum_info import Statevector

qc = QuantumCircuit(2)
qc.h(0)      # put qubit 0 into superposition (the "spinning coin")
qc.cx(0, 1)  # link qubit 1 to qubit 0 (entanglement)

sv = Statevector.from_instruction(qc)
for i, amp in enumerate(sv.data):
    print("state", format(i, '02b'), "-> amplitude", round(amp.real, 6))
