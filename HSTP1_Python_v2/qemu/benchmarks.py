"""Reference circuits used for hardware verification and the paper results.

All circuits are written for a 4-qubit engine (q0 = least significant bit,
Qiskit convention). The first three reproduce the baseline project stages.
"""
import math
from qiskit import QuantumCircuit
from qiskit.circuit.library import QFTGate


def bell():
    qc = QuantumCircuit(4, name="bell")
    qc.h(0); qc.cx(0, 1)
    return qc


def ghz3():
    qc = QuantumCircuit(4, name="ghz3")
    qc.h(0); qc.cx(0, 1); qc.cx(1, 2)
    return qc


def full_adder(a=1, b=1, cin=1):
    """Baseline Stage-1 reversible adder: q0=A q1=B q2=Cin q3=ancilla."""
    qc = QuantumCircuit(4, name=f"full_adder_{a}{b}{cin}")
    if a: qc.x(0)
    if b: qc.x(1)
    if cin: qc.x(2)
    qc.ccx(0, 1, 3); qc.cx(0, 1); qc.ccx(1, 2, 3); qc.cx(1, 2)
    return qc


def message_state(qc, q):
    """Non-trivial message |psi> = T * RY(1.1)|0>  (has a relative phase, so a
    missing Z correction is detected - |0>/|1> messages cannot detect it)."""
    qc.ry(1.1, q); qc.t(q)


def teleport_deferred():
    """Teleportation with the principle of deferred measurement: the
    classically-controlled X/Z become CX(q1,q2) and CZ(q0,q2)."""
    qc = QuantumCircuit(4, name="teleport")
    message_state(qc, 0)
    qc.h(1); qc.cx(1, 2)            # Bell pair q1-q2
    qc.cx(0, 1); qc.h(0)            # Bell measurement basis change
    qc.cx(1, 2); qc.cz(0, 2)        # corrections (X if m1, Z if m0)
    return qc


def qft3(k=5):
    qc = QuantumCircuit(4, name=f"qft3_on_{k}")
    for i in range(3):
        if (k >> i) & 1: qc.x(i)
    qc.append(QFTGate(3), [0, 1, 2])
    return qc


def grover2(marked=3):
    qc = QuantumCircuit(4, name=f"grover2_{marked}")
    qc.h([0, 1])
    for i in range(2):                       # oracle: phase flip on |marked>
        if not (marked >> i) & 1: qc.x(i)
    qc.cz(0, 1)
    for i in range(2):
        if not (marked >> i) & 1: qc.x(i)
    qc.h([0, 1]); qc.x([0, 1]); qc.cz(0, 1); qc.x([0, 1]); qc.h([0, 1])   # diffusion
    return qc


def deutsch_jozsa3():
    """Balanced oracle f(x) = x0 ^ x1 ^ x2, ancilla q3 -> input register |111>."""
    qc = QuantumCircuit(4, name="deutsch_jozsa3")
    qc.x(3); qc.h([0, 1, 2, 3])
    qc.cx(0, 3); qc.cx(1, 3); qc.cx(2, 3)
    qc.h([0, 1, 2])
    return qc


def rotation_demo():
    """Generic-U path: RY(pi/3) then CNOT -> P(00)=0.75, P(11)=0.25; plus CRZ."""
    qc = QuantumCircuit(4, name="rotation_demo")
    qc.ry(math.pi / 3, 0); qc.cx(0, 1); qc.h(2); qc.crz(math.pi / 2, 2, 3); qc.rx(0.7, 3)
    return qc


ROM_PROGRAMS = [bell, ghz3, full_adder, teleport_deferred, qft3, grover2, deutsch_jozsa3, rotation_demo]
