# Stage 3 - GHZ state (original Appendix A.3, prompts removed only)
from qiskit import QuantumCircuit
from qiskit.quantum_info import Statevector

qc = QuantumCircuit(3)
qc.h(0)
qc.cx(0, 1)
qc.cx(1, 2)

sv = Statevector.from_instruction(qc)
for i, amp in enumerate(sv.data):
    print("state", format(i, '03b'), "-> amplitude", round(amp.real, 6))
