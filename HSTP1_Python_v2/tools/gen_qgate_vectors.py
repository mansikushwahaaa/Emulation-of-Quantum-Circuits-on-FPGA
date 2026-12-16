#!/usr/bin/env python3
"""Generate bit-exact test vectors for tb_qgate_core.v from the golden model.

Each line is ONE hex word, fields packed LSB-first:
  a_re a_im b_re b_im u0..u7 | ea_re ea_im eb_re eb_im | eovf(1) | op(4)
Vector mix: normalised random states (realistic), basis states, extreme /
unnormalised values (exercise clamp + saturation), random generic-U matrices.
"""
import argparse, math, random, sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from qemu.fixedpoint import QFormat, gate_pair

OPS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15]


def rand_unitary(rng):
    a, b, c, d = (rng.uniform(0, 2 * math.pi) for _ in range(4))
    th = rng.uniform(0, math.pi)
    e = complex(math.cos(a), math.sin(a))
    m = [[math.cos(th) * complex(math.cos(b), math.sin(b)), math.sin(th) * complex(math.cos(c), math.sin(c))],
         [-math.sin(th) * complex(math.cos(-c), math.sin(-c)), math.cos(th) * complex(math.cos(-b), math.sin(-b))]]
    return [[e * x for x in row] for row in m]


def make(fmt: QFormat, n, seed):
    rng = random.Random(seed)
    W = fmt.width
    lo, hi = -(1 << (W - 1)), (1 << (W - 1)) - 1
    vecs = []
    for i in range(n):
        op = OPS[i % len(OPS)] if i < 4 * len(OPS) else rng.choice(OPS)
        kind = rng.random()
        if kind < 0.6:        # normalised random state
            v = [rng.gauss(0, 1) for _ in range(4)]
            nrm = math.sqrt(sum(x * x for x in v)) or 1
            a = (fmt.to_fix(v[0] / nrm), fmt.to_fix(v[1] / nrm))
            b = (fmt.to_fix(v[2] / nrm), fmt.to_fix(v[3] / nrm))
        elif kind < 0.75:     # basis-like
            a = (rng.choice([0, fmt.one, -fmt.one]), 0)
            b = (rng.choice([0, fmt.one, -fmt.one]), 0)
        else:                 # full-range random (overflow / clamp corner cases)
            a = (rng.randint(lo, hi), rng.randint(lo, hi))
            b = (rng.randint(lo, hi), rng.randint(lo, hi))
        m = rand_unitary(rng)
        u = [fmt.to_fix(x) for z in (m[0][0], m[0][1], m[1][0], m[1][1]) for x in (z.real, z.imag)]
        oa, ob, ovf = gate_pair(op, a, b, fmt, u)
        vecs.append((op, a, b, u, oa, ob, ovf))
    return vecs


def pack(fmt, v):
    W = fmt.width
    op, a, b, u, oa, ob, ovf = v
    fields = [a[0], a[1], b[0], b[1], *u, oa[0], oa[1], ob[0], ob[1]]
    word, off = 0, 0
    for f in fields:
        word |= (f & ((1 << W) - 1)) << off
        off += W
    word |= (1 if ovf else 0) << off
    word |= op << (off + 1)
    return word, off + 5


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--width", type=int, default=16)
    ap.add_argument("--frac", type=int, default=None)
    ap.add_argument("--round", type=int, default=0)
    ap.add_argument("--sat", type=int, default=1)
    ap.add_argument("--n", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=2026)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    fmt = QFormat(a.width, a.frac if a.frac is not None else a.width - 2, a.round, a.sat)
    vecs = make(fmt, a.n, a.seed)
    bits = None
    with open(a.out, "w") as f:
        for v in vecs:
            w, bits = pack(fmt, v)
            f.write(f"{w:0{(bits + 3) // 4}x}\n")
    n_ovf = sum(1 for v in vecs if v[6])
    print(f"{a.out}: {len(vecs)} vectors, {bits} bits, W={fmt.width} F={fmt.frac} "
          f"round={fmt.round_mode} sat={fmt.saturate} inv={fmt.inv} ovf_cases={n_ovf}")


if __name__ == "__main__":
    main()
