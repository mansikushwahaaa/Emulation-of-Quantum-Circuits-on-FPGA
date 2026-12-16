"""Compile a Qiskit QuantumCircuit into a qsv_engine program.

Supported directly (1 instruction each):
  id x y z h s sdg t tdg sx sxdg            -> GATE op
  any of the above with controls              -> GATE op + control mask
  (cx cy cz ch cs csdg ccx mcx c3x ...)
Supported through the generic-U path (8 LOADU + 1 GATE):
  any other 1-qubit gate (u, u1/u2/u3, rx, ry, rz, p, r ...) and any
  controlled version of it (cp, crx, cry, crz, cu, mcp ...)
Decomposed: swap -> 3 CX, cswap -> CX/CCX/CX.
Ignored: barrier, measure (use the hardware sampler), delay.
Negative controls (ctrl_state with zeros) are handled with X conjugation.
"""
import numpy as np
from qiskit import QuantumCircuit, transpile
from qiskit.circuit import ControlledGate
from .fixedpoint import QFormat, OPCODES
from .isa import encode_gate, encode_init, encode_loadu, encode_halt

NAMED = {"id": 0, "x": 1, "y": 2, "z": 3, "h": 4, "s": 5, "sdg": 6, "t": 7,
         "tdg": 8, "sx": 9, "sxdg": 10}
BASIS = list(NAMED) + ["u", "p", "rx", "ry", "rz", "r", "cx", "cy", "cz", "ch", "cs", "csdg",
                       "csx", "ccx", "cp", "crx", "cry", "crz", "cu", "swap", "cswap", "ccz"]
IGNORE = {"barrier", "measure", "delay"}


def _named_matrices():
    from qiskit.circuit.library import (IGate, XGate, YGate, ZGate, HGate, SGate, SdgGate,
                                        TGate, TdgGate, SXGate, SXdgGate)
    g = [IGate(), XGate(), YGate(), ZGate(), HGate(), SGate(), SdgGate(), TGate(), TdgGate(),
         SXGate(), SXdgGate()]
    return {x.name: np.asarray(x.to_matrix()) for x in g}


_NAMED_MATS = _named_matrices()


class CompileError(Exception):
    pass


class Compiler:
    def __init__(self, n_qubits=4, fmt: QFormat = None):
        self.n = n_qubits
        self.fmt = fmt or QFormat()
        self.prog = []
        self._u_loaded = None

    # ---------------------------------------------------------------- emit
    def _gate(self, op, target, controls=()):
        mask = 0
        for c in controls:
            mask |= 1 << c
        self.prog.append(encode_gate(op, target, mask))

    def _unitary(self, m, target, controls=()):
        coefs = [self.fmt.to_fix(x) for z in np.asarray(m).flatten() for x in (z.real, z.imag)]
        if coefs != self._u_loaded:
            for i, c in enumerate(coefs):
                self.prog.append(encode_loadu(i, c))
            self._u_loaded = coefs
        self._gate(OPCODES["u"], target, controls)

    def _one(self, gate, target, controls=()):
        if gate.name in NAMED:
            self._gate(NAMED[gate.name], target, controls)
            return
        self._one_matrix(np.asarray(gate.to_matrix()), target, controls)

    def _one_matrix(self, m, target, controls=()):
        # gate recognition: e.g. cp(pi/2) -> controlled-S, p(pi/4) -> T (saves 8 LOADU)
        for name, ref in _NAMED_MATS.items():
            if np.allclose(m, ref, atol=1e-12):
                self._gate(NAMED[name], target, controls)
                return
        self._unitary(m, target, controls)

    # ------------------------------------------------------------- compile
    def compile(self, qc: QuantumCircuit, init_state=0):
        if qc.num_qubits > self.n:
            raise CompileError(f"circuit has {qc.num_qubits} qubits, engine has {self.n}")
        qc = transpile(qc, basis_gates=BASIS, optimization_level=0)
        self.prog = [encode_init(init_state)]
        self._u_loaded = None
        for inst in qc.data:
            op = inst.operation
            qs = [qc.find_bit(q).index for q in inst.qubits]
            name = op.name
            if name in IGNORE:
                continue
            if name == "swap":
                a, b = qs
                for c, t in ((a, b), (b, a), (a, b)):
                    self._gate(NAMED["x"], t, (c,))
                continue
            if name == "cswap":
                c, a, b = qs
                self._gate(NAMED["x"], a, (b,))
                self._gate(NAMED["x"], b, (c, a))
                self._gate(NAMED["x"], a, (b,))
                continue
            if isinstance(op, ControlledGate):
                nc = op.num_ctrl_qubits
                ctrls, tgt = qs[:nc], qs[nc:]
                if len(tgt) != 1:
                    raise CompileError(f"controlled multi-qubit target not supported: {name}")
                neg = [c for i, c in enumerate(ctrls) if not (op.ctrl_state >> i) & 1]
                for c in neg:
                    self._gate(NAMED["x"], c)
                if op.base_gate.name in NAMED and op.name not in ("cu",):
                    self._one(op.base_gate, tgt[0], ctrls)
                else:
                    # take the effective target unitary from the FULL controlled
                    # matrix (keeps e.g. the gamma phase of CUGate, which
                    # base_gate omits)
                    full = np.asarray(op.to_matrix())
                    i0 = op.ctrl_state
                    i1 = i0 | (1 << nc)
                    self._one_matrix(full[np.ix_([i0, i1], [i0, i1])], tgt[0], ctrls)
                for c in neg:
                    self._gate(NAMED["x"], c)
                continue
            if op.num_qubits == 1:
                self._one(op, qs[0])
                continue
            raise CompileError(f"unsupported instruction {name} on {qs}")
        self.prog.append(encode_halt())
        return list(self.prog)


def compile_circuit(qc, n_qubits=4, fmt=None):
    return Compiler(n_qubits, fmt).compile(qc)
