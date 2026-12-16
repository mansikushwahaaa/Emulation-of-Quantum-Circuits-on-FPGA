#!/usr/bin/env python3
"""Precision study of the Hadamard IP v2.0 (figures + tables for the paper).

Experiments (bit-exact golden model = what the FPGA computes):
  A  error vs number of qubits n (H on all qubits), W=16 F=14
  B  error vs word length W at n = 6
  C  basis-state exactness: H^n|x> exactly 2^(-n/2) ?
  D  cycle count / throughput of the transform engine
Variants
  v1.0      SCALED, truncation, wrap      (submitted arithmetic)
  S-RHU     SCALED, round-half-up, sat
  S-CONV    SCALED, convergent, sat
  E-RHU     EXACT normalisation, round-half-up
  E-CONV    EXACT normalisation, convergent
Outputs -> results/hadamard/ : CSV files, two PNG figures, summary.txt
"""
import os, sys, csv, math
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from qemu.hadamard import HadFmt, wht, hadamard_matrix, total_cycles

OUT = os.path.join(os.path.dirname(__file__), "..", "results", "hadamard")
os.makedirs(OUT, exist_ok=True)
VARIANTS = [  # label, norm, round, sat
    ("v1.0 (scaled, truncate)", 0, 0, 0),
    ("scaled, round-half-up", 0, 1, 1),
    ("scaled, convergent", 0, 2, 1),
    ("EXACT, round-half-up", 1, 1, 1),
    ("EXACT, convergent", 1, 2, 1),
]
COLORS = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac"]   # validated palette
MARKERS = ["o", "s", "^", "D", "v"]                                  # secondary encoding
rng = np.random.default_rng(2026)


def run(nq, width, frac, norm, rm, sat, states):
    fmt = HadFmt(width, frac, rm, sat)
    ref_m = hadamard_matrix(nq, (1 << nq) - 1)
    errs, drift, infid = [], [], []
    for v in states:
        vin = [(fmt.to_fix(z.real), fmt.to_fix(z.imag)) for z in v]
        out, _, _ = wht(vin, nq, (1 << nq) - 1, norm, fmt)
        got = np.array([complex(a, b) for a, b in out]) / fmt.one
        ref = ref_m @ (np.array([complex(a, b) for a, b in vin]) / fmt.one)  # same quantised input
        e = np.abs(got - ref) * fmt.one                    # in LSB
        errs.append(e)
        drift.append(abs(np.vdot(got, got).real - np.vdot(ref, ref).real))
        infid.append(1 - abs(np.vdot(ref, got)) ** 2 / (np.vdot(got, got).real * np.vdot(ref, ref).real))
    e = np.concatenate(errs)
    return dict(rms=float(np.sqrt(np.mean(e ** 2))), max=float(e.max()),
                drift=float(np.mean(drift)), infid=float(np.mean(infid)))


def states(nq, k):
    s = rng.normal(size=(k, 1 << nq)) + 1j * rng.normal(size=(k, 1 << nq))
    return s / np.linalg.norm(s, axis=1, keepdims=True)


# ---------------- A: error vs n
A = []
for nq in range(1, 11):
    st = states(nq, max(8, 400 >> nq))
    for lab, norm, rm, sat in VARIANTS:
        r = run(nq, 16, 14, norm, rm, sat, st)
        A.append(dict(n=nq, variant=lab, **r))
with open(os.path.join(OUT, "error_vs_qubits_w16.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(A[0])); w.writeheader(); w.writerows(A)

# ---------------- B: error vs width
B = []
st = states(6, 40)
for width in (8, 10, 12, 14, 16, 20, 24):
    for lab, norm, rm, sat in VARIANTS:
        r = run(6, width, width - 2, norm, rm, sat, st)
        B.append(dict(width=width, variant=lab, **r))
with open(os.path.join(OUT, "error_vs_width_n6.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(B[0])); w.writeheader(); w.writerows(B)

# ---------------- C: basis-state exactness (W=16)
C = []
for nq in range(1, 11):
    for lab, norm, rm, sat in VARIANTS:
        fmt = HadFmt(16, 14, rm, sat)
        exact = True
        for x in (0, (1 << nq) - 1, (1 << nq) // 3):
            vec = [(fmt.one if i == x else 0, 0) for i in range(1 << nq)]
            out, _, _ = wht(vec, nq, (1 << nq) - 1, norm, fmt)
            for y, (re, im) in enumerate(out):
                ideal = (-1) ** bin(x & y).count("1") * fmt.one * 2 ** (-nq / 2)
                if im != 0 or re != ideal:
                    exact = False
        C.append(dict(n=nq, variant=lab, exact=int(exact)))
with open(os.path.join(OUT, "basis_exactness_w16.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(C[0])); w.writeheader(); w.writerows(C)

# ---------------- D: performance of the transform engine (P = 3)
D = []
for nq in range(1, 11):
    n = 1 << nq
    D.append(dict(n=nq, amplitudes=n, butterflies=nq * n // 2,
                  compute_cycles=nq + 1 + nq * (n // 2 + 4),
                  total_cycles=total_cycles(nq, nq, 3),
                  us_at_100MHz=round(total_cycles(nq, nq, 3) / 100, 3)))
with open(os.path.join(OUT, "engine_cycles_p3.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(D[0])); w.writeheader(); w.writerows(D)

# ---------------- figures
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
plt.rcParams.update({"font.size": 10, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.grid": True, "grid.color": "#e6e6e6", "grid.linewidth": 0.6})


from matplotlib.ticker import ScalarFormatter
# scaled round-half-up and scaled convergent give identical results (an
# irrational constant never produces an exact tie) -> drawn as one series
PLOT = [(0, "v1.0 (scaled, truncate)"), (1, "scaled, round-half-up = convergent"),
        (3, "EXACT, round-half-up"), (4, "EXACT, convergent")]


def fig(rows, xkey, xlabel, fname, title, absolute=False):
    fig, ax = plt.subplots(figsize=(6.4, 4.0), dpi=150)
    for (i, lab), c, m in zip(PLOT, COLORS, MARKERS):
        src = VARIANTS[i][0]
        xs = [r[xkey] for r in rows if r["variant"] == src]
        ys = [r["rms"] / (2 ** (r["width"] - 2) if absolute else 1) for r in rows if r["variant"] == src]
        ax.plot(xs, ys, color=c, marker=m, markersize=6, linewidth=2, label=lab)
    ax.set_yscale("log")
    if not absolute:
        ax.yaxis.set_major_formatter(ScalarFormatter()); ax.yaxis.set_minor_formatter(ScalarFormatter())
    ax.set_xlabel(xlabel)
    ax.set_ylabel("RMS amplitude error" + ("" if absolute else " (LSB)"))
    ax.set_title(title, loc="left", fontsize=11)
    ax.legend(frameon=False, fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, fname))
    plt.close(fig)


fig(A, "n", "qubits n (Hadamard on every qubit)", "error_vs_qubits.png",
    "H$^{\\otimes n}$ error vs qubits (W=16, Q2.14)")
fig(B, "width", "word length W (bits, Q2.(W-2))", "error_vs_width.png",
    "H$^{\\otimes 6}$ error vs word length", absolute=True)

# ---------------- summary
def get(rows, key, val, lab):
    return next(r for r in rows if r[key] == val and r["variant"] == lab)

lines = ["Hadamard IP v2.0 precision study (bit-exact model of the RTL)", ""]
lines.append("A. RMS / max error in LSB, H on all n qubits, W=16 (Q2.14)")
lines.append(f"{'n':>3} " + " | ".join(f"{l[:22]:>22}" for l, *_ in VARIANTS))
for nq in (2, 4, 6, 8, 10):
    lines.append(f"{nq:>3} " + " | ".join(
        f"{get(A, 'n', nq, l)['rms']:9.3f} /{get(A, 'n', nq, l)['max']:7.2f}   " for l, *_ in VARIANTS))
g = lambda i, k: get(A, "n", 10, VARIANTS[i][0])[k]
lines += ["", f"n=10, EXACT + convergent vs v1.0 arithmetic : RMS {g(0,'rms')/g(4,'rms'):.1f}x lower, "
          f"max {g(0,'max')/g(4,'max'):.1f}x lower, norm drift {g(0,'drift')/g(4,'drift'):.1f}x lower",
          f"n=10, EXACT + convergent vs best scaled mode: RMS {g(1,'rms')/g(4,'rms'):.2f}x lower, "
          f"max {g(1,'max')/g(4,'max'):.2f}x lower, norm drift {g(1,'drift')/g(4,'drift'):.1f}x lower",
          "Note: EXACT + round-half-up accumulates the +1/2 LSB bias of the HALF passes",
          "(max error grows with n); use convergent rounding (ROUND_MODE=2) with EXACT.", ""]
lines.append("B. norm drift |<psi|psi>-1| at n=10: " + ", ".join(
    f"{l}: {get(A, 'n', 10, l)['drift']:.2e}" for l, *_ in VARIANTS))
lines.append("")
lines.append("C. basis states H^n|x> bit-exact (1 = every amplitude exactly +-2^(-n/2)):")
for lab, *_ in VARIANTS:
    lines.append(f"   {lab:26s} n=1..10: " + "".join(str(get(C, 'n', k, lab)['exact']) for k in range(1, 11)))
lines += ["", "D. transform engine, PIPE_STAGES=3, H on all qubits:"]
for r in D:
    lines.append(f"   n={r['n']:2d}  {r['amplitudes']:5d} amps  {r['butterflies']:5d} butterflies  "
                 f"{r['total_cycles']:6d} cycles  {r['us_at_100MHz']:8.2f} us @100 MHz")
open(os.path.join(OUT, "summary.txt"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
