"""Bit-accurate golden model of the Hadamard IP v2.0.

Mirrors rtl/ip_hadamard/hadamard_core.v (butterfly) and
rtl/ip_hadamard/hadamard_wht.v (transform engine) step by step, so the
results can be compared bit-for-bit with Vivado xsim / Icarus.

Operations (op[1:0]; op[2] swaps the two outputs):
    0 H        (a+b)/sqrt2, (a-b)/sqrt2
    1 BYPASS    a, b
    2 SUMDIFF   a+b, a-b
    3 HALF     (a+b)/2, (a-b)/2
Transform normalisation (cfg_norm):
    0 SCALED  H every pass          1 EXACT  SUMDIFF/HALF pairs (+H if odd)
    2 RAW     SUMDIFF every pass    3 MEAN   HALF every pass
"""
from dataclasses import dataclass, field
from math import isqrt

OP_H, OP_BYP, OP_SUMDIFF, OP_HALF = 0, 1, 2, 3
OP_SWAP = 4
OP_NAMES = {0: "H", 1: "BYPASS", 2: "SUMDIFF", 3: "HALF",
            4: "XH", 5: "X", 6: "SUMDIFF_SWAP", 7: "HALF_SWAP"}
NORM_SCALED, NORM_EXACT, NORM_RAW, NORM_MEAN = 0, 1, 2, 3
NORM_NAMES = {0: "SCALED", 1: "EXACT", 2: "RAW", 3: "MEAN"}

V1_INV_SQRT2_24 = 2965822          # constant typed in the submitted v1.0 (W=24, F=22)


def inv_sqrt2_int(frac: int) -> int:
    """round(2^frac / sqrt2), exact integer arithmetic (same as the RTL function)."""
    return (isqrt(1 << (2 * frac + 1)) + 1) >> 1


def to_signed(v: int, w: int) -> int:
    v &= (1 << w) - 1
    return v - (1 << w) if v >> (w - 1) else v


@dataclass
class HadFmt:
    width: int = 16
    frac: int = 14
    round_mode: int = 1          # 0 trunc, 1 half-up, 2 convergent
    saturate: int = 1
    inv_ovr: int = 0
    k: int = field(init=False)

    def __post_init__(self):
        if not 1 <= self.frac <= self.width - 2:
            raise ValueError("need 1 <= FRAC_BITS <= WIDTH-2")
        self.k = self.inv_ovr or inv_sqrt2_int(self.frac)

    @property
    def one(self):
        return 1 << self.frac

    def to_fix(self, x: float) -> int:
        v = int(round(x * self.one))
        lo, hi = -(1 << (self.width - 1)), (1 << (self.width - 1)) - 1
        return max(lo, min(hi, v))

    def to_float(self, v: int) -> float:
        return v / self.one

    def rnd_sat(self, p: int):
        f, w = self.frac, self.width
        if self.round_mode == 1:
            t = p + (1 << (f - 1))
        elif self.round_mode == 2:
            t = p + (1 << (f - 1)) - 1 + ((p >> f) & 1)
        else:
            t = p
        sh = t >> f
        mx, mn = (1 << (w - 1)) - 1, -(1 << (w - 1))
        ov = sh > mx or sh < mn
        if ov and self.saturate:
            return (mx if sh > 0 else mn), True
        return to_signed(sh, w), ov


def butterfly(op: int, ar: int, ai: int, br: int, bi: int, fmt: HadFmt):
    """One butterfly exactly as hadamard_core. Returns (oar, oai, obr, obi, ovf)."""
    kind = op & 3
    if kind == OP_BYP:
        x = (ar, ai, br, bi)
    else:
        x = (ar + br, ai + bi, ar - br, ai - bi)
    f = fmt.frac
    if kind == OP_H:
        p = [v * fmt.k for v in x]
    elif kind == OP_HALF:
        p = [v << (f - 1) for v in x]
    else:
        p = [v << f for v in x]
    r = [fmt.rnd_sat(v) for v in p]
    y = [v for v, _ in r]
    ovf = any(o for _, o in r)
    if op & OP_SWAP:
        y = [y[2], y[3], y[0], y[1]]
    return y[0], y[1], y[2], y[3], ovf


def pass_ops(norm: int, m: int):
    """Operation of every selected pass (same rule as hadamard_wht_ctrl.op_for)."""
    ops = []
    for j in range(m):
        if norm == NORM_SCALED:
            ops.append(OP_H)
        elif norm == NORM_EXACT:
            ops.append(OP_H if (m % 2 == 1 and j == m - 1) else (OP_HALF if j % 2 else OP_SUMDIFF))
        elif norm == NORM_RAW:
            ops.append(OP_SUMDIFF)
        else:
            ops.append(OP_HALF)
    return ops


def wht(vec, nq: int, mask: int, norm: int, fmt: HadFmt, pipe: int = 3):
    """Transform engine. vec = list of (re, im) ints (len 2^nq).
    Returns (out_vec, ovf, compute_cycles)."""
    n = len(vec)
    assert n == 1 << nq
    re = [v[0] for v in vec]
    im = [v[1] for v in vec]
    mask &= (1 << nq) - 1
    sel = [q for q in range(nq) if (mask >> q) & 1]
    ops = pass_ops(norm, len(sel))
    ovf = False
    for q, op in zip(sel, ops):
        for k in range(n >> 1):
            low = k & ((1 << q) - 1)
            i0 = ((k >> q) << (q + 1)) | low
            i1 = i0 | (1 << q)
            a, b, c, d, o = butterfly(op, re[i0], im[i0], re[i1], im[i1], fmt)
            re[i0], im[i0], re[i1], im[i1] = a, b, c, d
            ovf |= o
    cycles = nq + 1 + len(sel) * ((n >> 1) + pipe + 1)
    return list(zip(re, im)), ovf, cycles


def total_cycles(nq: int, m: int, pipe: int) -> int:
    """load + compute + unload cycles of one transform."""
    n = 1 << nq
    return n + (nq + 1 + m * ((n >> 1) + pipe + 1)) + n


def hadamard_matrix(nq: int, mask: int):
    """Exact float reference: H on the selected qubits (numpy)."""
    import numpy as np
    h = np.array([[1, 1], [1, -1]]) / np.sqrt(2)
    m = np.array([[1.0]])
    for q in reversed(range(nq)):               # qubit 0 = least significant
        m = np.kron(m, h if (mask >> q) & 1 else np.eye(2))
    return m
