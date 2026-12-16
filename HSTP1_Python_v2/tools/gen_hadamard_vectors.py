#!/usr/bin/env python3
"""Generate bit-exact test vectors for the Hadamard IP v2.0 testbenches.

core  : one line per butterfly, 10 x 32-bit slots (hex, MSB slot first):
        op | a_re a_im b_re b_im | out_a_re out_a_im out_b_re out_b_im | ovf
        terminated by a line whose op slot is FFFFFFFF.
wht   : 64-bit words.  header  A5 nq(8) mask(16) norm(8) ovf(8) cycles(16)
        then 2^nq input words {im, re} and 2^nq expected words; FF.. = end
Usage:
  gen_hadamard_vectors.py core --width 16 --frac 14 --round 1 --sat 1 --out f.hex
  gen_hadamard_vectors.py wht  --pipe 3 --round 1 [--maxq 8] --out f.hex   (W=16, F=14)
"""
import argparse, os, sys, random, math
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from qemu.hadamard import HadFmt, butterfly, wht

M32 = 0xFFFFFFFF


def rand_state(rng, n, fmt):
    v = [complex(rng.gauss(0, 1), rng.gauss(0, 1)) for _ in range(n)]
    s = math.sqrt(sum(abs(z) ** 2 for z in v))
    return [(fmt.to_fix(z.real / s), fmt.to_fix(z.imag / s)) for z in v]


def gen_core(a):
    fmt = HadFmt(a.width, a.frac, a.round, a.sat, a.inv)
    rng = random.Random(1000 * a.width + 10 * a.round + a.sat)
    w = a.width
    lo, hi = -(1 << (w - 1)), (1 << (w - 1)) - 1
    edges = [lo, lo + 1, -1, 0, 1, hi - 1, hi, fmt.one, -fmt.one, fmt.k, -fmt.k, fmt.one // 2]
    lines = []
    for i in range(a.count):
        op = i % 8
        mode = (i // 8) % 4
        if mode == 0:                                     # full range random
            v = [rng.randint(lo, hi) for _ in range(4)]
        elif mode == 1:                                   # normalised pair
            st = rand_state(rng, 2, fmt)
            v = [st[0][0], st[0][1], st[1][0], st[1][1]]
        elif mode == 2:                                   # corner values
            v = [rng.choice(edges) for _ in range(4)]
        else:                                             # small values (LSB rounding)
            v = [rng.randint(-8, 8) for _ in range(4)]
        o = butterfly(op, *v, fmt)
        slots = [op] + v + list(o[:4]) + [int(o[4])]
        lines.append("".join(f"{s & M32:08X}" for s in slots))
    lines.append("FFFFFFFF" + "0" * 72)
    return lines


def gen_wht(a):
    fmt = HadFmt(16, 14, a.round, 1)
    rng = random.Random(77 + 10 * a.pipe + a.round)
    lines = []

    def emit(nq, mask, norm, vec):
        out, ovf, cyc = wht(vec, nq, mask, norm, fmt, a.pipe)
        lines.append(f"A5{nq:02X}{mask & 0xFFFF:04X}{norm:02X}{int(ovf):02X}{cyc & 0xFFFF:04X}")
        for re, im in vec:
            lines.append(f"{0:08X}{im & 0xFFFF:04X}{re & 0xFFFF:04X}")
        for re, im in out:
            lines.append(f"{0:08X}{im & 0xFFFF:04X}{re & 0xFFFF:04X}")

    # basis states, full H^n, all norms (n = 1..5)
    for nq in range(1, 6):
        for norm in range(4):
            x = rng.randrange(1 << nq)
            vec = [(fmt.one if i == x else 0, 0) for i in range(1 << nq)]
            emit(nq, (1 << nq) - 1, norm, vec)
    # random normalised states, random masks
    for t in range(40):
        nq = rng.randint(1, 5)
        mask = rng.randrange(0, 1 << nq)
        norm = rng.choice([0, 1, 1, 3])
        emit(nq, mask, norm, rand_state(rng, 1 << nq, fmt))
    # larger vectors when the engine is built with MAX_QUBITS > 5
    for t in range(3 * max(0, a.maxq - 5)):
        nq = rng.randint(6, a.maxq)
        emit(nq, rng.randrange(1, 1 << nq), rng.choice([0, 1, 3]), rand_state(rng, 1 << nq, fmt))
        if t < 2:
            emit(nq, (1 << nq) - 1, 1, [(fmt.one if i == 3 else 0, 0) for i in range(1 << nq)])
    # RAW (unnormalised) with small integers and a saturating case
    for t in range(6):
        nq = rng.randint(2, 5)
        vec = [(rng.randint(-200, 200), rng.randint(-200, 200)) for _ in range(1 << nq)]
        emit(nq, (1 << nq) - 1, 2, vec)
    emit(3, 7, 2, [(30000, -30000)] * 8)                  # overflow -> saturation
    lines.append("FF" + "0" * 14)
    return lines


p = argparse.ArgumentParser()
p.add_argument("kind", choices=["core", "wht"])
p.add_argument("--width", type=int, default=16)
p.add_argument("--frac", type=int, default=14)
p.add_argument("--round", type=int, default=1)
p.add_argument("--sat", type=int, default=1)
p.add_argument("--inv", type=int, default=0)
p.add_argument("--pipe", type=int, default=3)
p.add_argument("--count", type=int, default=4000)
p.add_argument("--maxq", type=int, default=5, help="engine MAX_QUBITS (wht vectors)")
p.add_argument("--out", required=True)
a = p.parse_args()
lines = gen_core(a) if a.kind == "core" else gen_wht(a)
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
with open(a.out, "w") as f:
    f.write("\n".join(lines) + "\n")
print(f"{a.out}: {len(lines) - 1} records")
