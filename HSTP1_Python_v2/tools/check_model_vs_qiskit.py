#!/usr/bin/env python3
"""Independent check: golden fixed-point model vs Qiskit gate matrices.

Guards against the RTL and the golden model sharing the same mistake: each
fixed gate is applied to random normalised states and compared with the
exact matrix that Qiskit uses for that gate.
"""
import os, sys, random, math
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from qiskit.circuit.library import (IGate, XGate, YGate, ZGate, HGate, SGate, SdgGate,
                                    TGate, TdgGate, SXGate, SXdgGate, UGate)
from qemu.fixedpoint import QFormat, gate_pair, OPCODES

GATES = {"i": IGate(), "x": XGate(), "y": YGate(), "z": ZGate(), "h": HGate(), "s": SGate(),
         "sdg": SdgGate(), "t": TGate(), "tdg": TdgGate(), "sx": SXGate(), "sxdg": SXdgGate()}


def main():
    rng = random.Random(1)
    ok = True
    for width in (16, 24):
        fmt = QFormat(width, width - 2, round_mode=1)
        tol = 4.0 / fmt.one
        for name, g in list(GATES.items()) + [("u", None)]:
            worst = 0.0
            for _ in range(500):
                v = np.array([complex(rng.gauss(0, 1), rng.gauss(0, 1)) for _ in range(2)])
                v /= np.linalg.norm(v)
                if g is None:
                    m = UGate(rng.uniform(0, 3), rng.uniform(0, 6), rng.uniform(0, 6)).to_matrix()
                else:
                    m = g.to_matrix()
                u = [fmt.to_fix(x) for z in m.flatten() for x in (z.real, z.imag)]
                a = (fmt.to_fix(v[0].real), fmt.to_fix(v[0].imag))
                b = (fmt.to_fix(v[1].real), fmt.to_fix(v[1].imag))
                oa, ob, _ = gate_pair(OPCODES[name], a, b, fmt, u)
                got = np.array([complex(*oa), complex(*ob)]) / fmt.one
                worst = max(worst, np.max(np.abs(got - m @ v)))
            flag = "OK " if worst < tol else "BAD"
            ok &= worst < tol
            print(f"{flag} W={width:2d} gate {name:4s} max|error| = {worst:.2e}")
    print("RESULT:", "PASS" if ok else "FAIL")


if __name__ == "__main__":
    main()
