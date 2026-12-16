"""Bit-accurate golden model of rtl/ip_qgate/qgate_core.v.

Every arithmetic step mirrors the RTL exactly (pre-adder, clamp to W+1 bits,
multiplication by the selected constant, rounding, saturation), so results can
be compared bit-for-bit with Vivado / Icarus simulations.
"""
from dataclasses import dataclass, field
from math import isqrt

OPCODES = {
    "id": 0, "i": 0, "x": 1, "y": 2, "z": 3, "h": 4, "s": 5, "sdg": 6,
    "t": 7, "tdg": 8, "sx": 9, "sxdg": 10, "u": 15,
}
OPNAMES = {v: k for k, v in OPCODES.items() if k != "id"}

C_ONE, C_INV, C_HALF = 0, 1, 2


def inv_sqrt2_int(frac: int) -> int:
    """round(2^frac / sqrt(2)) using exact integer arithmetic (same as RTL)."""
    return (isqrt(1 << (2 * frac + 1)) + 1) >> 1


def to_signed(v: int, w: int) -> int:
    v &= (1 << w) - 1
    return v - (1 << w) if v >> (w - 1) else v


@dataclass
class QFormat:
    width: int = 16
    frac: int = 14
    round_mode: int = 0      # 0 trunc, 1 half-up, 2 convergent
    saturate: int = 1
    generic_u: int = 1
    inv_sqrt2_ovr: int = 0
    inv: int = field(init=False)

    def __post_init__(self):
        if not (1 <= self.frac <= self.width - 2):
            raise ValueError("need 1 <= FRAC_BITS <= WIDTH-2 (Q2.F format)")
        self.inv = self.inv_sqrt2_ovr or inv_sqrt2_int(self.frac)

    @property
    def one(self) -> int:
        return 1 << self.frac

    def to_fix(self, x: float) -> int:
        """float -> nearest representable integer (clamped)."""
        v = int(round(x * self.one))
        lo, hi = -(1 << (self.width - 1)), (1 << (self.width - 1)) - 1
        return max(lo, min(hi, v))

    def to_float(self, v: int) -> float:
        return v / self.one

    # ------------------------------------------------------------------ steps
    def _coef(self, c):
        return {C_ONE: self.one, C_INV: self.inv, C_HALF: 1 << (self.frac - 1)}[c]

    def _rnd_sat(self, v):
        f, w = self.frac, self.width
        if self.round_mode == 1:
            t = v + (1 << (f - 1))
        elif self.round_mode == 2:
            t = v + (1 << (f - 1)) - 1 + ((v >> f) & 1)
        else:
            t = v
        sh = t >> f                                   # arithmetic shift
        mx, mn = (1 << (w - 1)) - 1, -(1 << (w - 1))
        ov = sh > mx or sh < mn
        if ov and self.saturate:
            return (mx if sh > 0 else mn), True
        return to_signed(sh, w), ov


def gate_pair(op, a, b, fmt: QFormat, u=None):
    """Apply a single-qubit gate to one amplitude pair.

    op   : opcode int (see OPCODES)
    a, b : (re, im) integer tuples, a = target qubit 0, b = target qubit 1
    u    : 8 ints (u00re,u00im,u01re,u01im,u10re,u10im,u11re,u11im) for op 15
    returns ((oa_re, oa_im), (ob_re, ob_im), ovf)
    """
    ar, ai = a
    br, bi = b
    w = fmt.width
    pw = w + 1          # pre-adder / multiplier operand width (1 guard bit)
    gsel = fmt.generic_u and op == 15

    if gsel:
        u00r, u00i, u01r, u01i, u10r, u10i, u11r, u11i = u
        v = [u00r * ar - u00i * ai + u01r * br - u01i * bi,
             u00r * ai + u00i * ar + u01r * bi + u01i * br,
             u10r * ar - u10i * ai + u11r * br - u11i * bi,
             u10r * ai + u10i * ar + u11r * bi + u11i * br]
        povf = False
    else:
        s = [ar, ai, br, bi]
        c = [C_ONE] * 4
        if op == 1:   s = [br, bi, ar, ai]
        elif op == 2: s = [bi, -br, -ai, ar]
        elif op == 3: s = [ar, ai, -br, -bi]
        elif op == 4: s = [ar + br, ai + bi, ar - br, ai - bi]; c = [C_INV] * 4
        elif op == 5: s = [ar, ai, -bi, br]
        elif op == 6: s = [ar, ai, bi, -br]
        elif op == 7: s = [ar, ai, br - bi, br + bi]; c = [C_ONE, C_ONE, C_INV, C_INV]
        elif op == 8: s = [ar, ai, br + bi, bi - br]; c = [C_ONE, C_ONE, C_INV, C_INV]
        elif op == 9:
            s = [ar + br - ai + bi, ai + bi + ar - br, ar + ai + br - bi, ai - ar + br + bi]
            c = [C_HALF] * 4
        elif op == 10:
            s = [ar + ai + br - bi, ai - ar + br + bi, ar + br - ai + bi, ai + bi + ar - br]
            c = [C_HALF] * 4
        pmax, pmin = (1 << (pw - 1)) - 1, -(1 << (pw - 1))
        povf = False
        cl = []
        for x in s:
            if x > pmax or x < pmin:
                povf = True
                x = pmax if x > pmax else pmin
            cl.append(x)
        v = [x * fmt._coef(ci) for x, ci in zip(cl, c)]

    outs, ov = [], povf
    for x in v:
        r, o = fmt._rnd_sat(x)
        outs.append(r)
        ov = ov or o
    return (outs[0], outs[1]), (outs[2], outs[3]), ov
