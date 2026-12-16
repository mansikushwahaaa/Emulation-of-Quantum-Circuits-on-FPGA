# Stage 6 - Teleportation feedback logic (original Appendix A.5, prompts removed only)
from qiskit import QuantumCircuit
from qiskit_aer import AerSimulator


def build_teleportation(message_bit):
    qc = QuantumCircuit(3, 3)
    if message_bit:
        qc.x(0)            # prepare the qubit we want to teleport
    qc.h(1)                # make an entangled helper pair (q1, q2)
    qc.cx(1, 2)
    qc.cx(0, 1)            # "Bell measurement" step
    qc.h(0)
    qc.measure(0, 0)
    qc.measure(1, 1)
    with qc.if_test((1, 1)):   # if classical bit 1 == 1 -> correction
        qc.x(2)
    with qc.if_test((0, 1)):   # if classical bit 0 == 1 -> correction
        qc.z(2)
    qc.measure(2, 2)
    return qc


sim = AerSimulator()
for message_bit in (0, 1):
    qc = build_teleportation(message_bit)
    result = sim.run(qc, shots=20).result()
    counts = result.get_counts()
    print(f"\nteleporting message_bit={message_bit}, ran 20 times:")
    for outcome, n in counts.items():
        print(f"  {outcome}  (x{n})")
    print("Look at the LEFTMOST digit of every outcome above --")
    print(f"it should ALWAYS be {message_bit}, no matter what the other two digits are.")
