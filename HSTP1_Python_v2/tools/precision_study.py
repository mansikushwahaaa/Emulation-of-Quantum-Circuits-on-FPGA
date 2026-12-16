#!/usr/bin/env python3
"""Precision / rounding design-space study for the paper.

Experiment A - benchmark accuracy vs word length and rounding mode:
  every benchmark circuit is run through the bit-accurate engine model at
  WIDTH = 8..24 with truncation / round-half-up / convergent rounding;
  error vs Qiskit (global phase removed) and fidelity are recorded.
Experiment B - error accumulation with circuit depth:
  a 3-qubit circuit of D random layers {H, T, S, SX, CX} is executed for
  D = 1..MAXD; truncation has a one-sided bias that accumulates linearly,
  rounding behaves like a random walk (~sqrt(D)).
Experiment C - 1/sqrt(2) constant: baseline 2965822 vs nearest 2965821.
Outputs CSV + PNG into results/.
"""
import argparse, csv, os, sys, random
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import numpy as np
from qiskit import QuantumCircuit
from qiskit.quantum_info import Statevector
from qemu import EngineModel, QFormat
from qemu.compiler import compile_circuit
from qemu import benchmarks as B

MODES = {0: "truncate", 1: "round-half-up", 2: "convergent"}


def run(qc, fmt):
    m = EngineModel(4, fmt).run(compile_circuit(qc, 4, fmt))
    return m.error_vs(Statevector(qc.remove_final_measurements(inplace=False)).data) + (m.ovf,)


def exp_a(out, widths):
    rows = []
    circs = [f() for f in B.ROM_PROGRAMS]
    for w in widths:
        for mode in MODES:
            fmt = QFormat(w, w - 2, mode)
            errs, fids = [], []
            for qc in circs:
                e, f, _ = run(qc, fmt)
                errs.append(e); fids.append(f)
                rows.append([w, MODES[mode], qc.name, f"{e:.3e}", f"{f:.8f}"])
            print(f"A  W={w:2d} {MODES[mode]:14s} max err {max(errs):.2e}  min fidelity {min(fids):.6f}")
    with open(os.path.join(out, "precision_benchmarks.csv"), "w", newline="") as f:
        csv.writer(f).writerows([["width", "rounding", "circuit", "max_abs_err", "fidelity"]] + rows)
    return rows


def deep_circuit(depth, seed=3):
    rng = random.Random(seed)
    qc = QuantumCircuit(4)
    for _ in range(depth):
        for q in range(3):
            getattr(qc, rng.choice(["h", "t", "s", "sx", "h"]))(q)
        a, b = rng.sample(range(3), 2)
        qc.cx(a, b)
    return qc


def exp_b(out, maxd, width=16):
    rows = []
    depths = sorted(set([1, 2, 5, 10, 20, 40, 60, 80, 100, 150, 200, 300, 400][: maxd] + [maxd]))
    depths = [d for d in depths if d <= maxd]
    for d in depths:
        qc = deep_circuit(d)
        ref = Statevector(qc).data
        line = [d]
        for mode in MODES:
            fmt = QFormat(width, width - 2, mode)
            m = EngineModel(4, fmt).run(compile_circuit(qc, 4, fmt))
            e, fid = m.error_vs(ref)
            norm = float(np.sum(np.abs(m.statevector()) ** 2))
            line += [f"{e:.3e}", f"{1 - fid:.3e}", f"{norm:.6f}"]
        rows.append(line)
        print(f"B  depth {d:4d}: " + "  ".join(f"{MODES[k]} err={line[1 + 3 * k]} norm={line[3 + 3 * k]}"
                                               for k in MODES))
    hdr = ["depth"] + [f"{MODES[k]}_{x}" for k in MODES for x in ("max_err", "infidelity", "norm")]
    with open(os.path.join(out, "error_vs_depth_w%d.csv" % width), "w", newline="") as f:
        csv.writer(f).writerows([hdr] + rows)
    return depths, rows


def exp_c(out):
    from qemu.fixedpoint import gate_pair
    lines = []
    for const in (2965822, 0):
        fmt = QFormat(24, 22, 0, inv_sqrt2_ovr=const)
        oa, _, _ = gate_pair(4, (fmt.one, 0), (0, 0), fmt)
        err = oa[0] / fmt.one - 2 ** -0.5
        lines.append(f"C  24-bit INV_SQRT2 = {fmt.inv}: H|0> amplitude {oa[0]} error {err:+.3e}")
        print(lines[-1])
    with open(os.path.join(out, "inv_sqrt2_constant.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")


def plots(out, rows_a, widths, depths, rows_b):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not installed - skipping plots")
        return
    fig, ax = plt.subplots(figsize=(6, 4))
    for mode in MODES.values():
        ys = [max(float(r[3]) for r in rows_a if r[0] == w and r[1] == mode) for w in widths]
        ax.semilogy(widths, ys, marker="o", label=mode)
    ax.set_xlabel("word length WIDTH (Q2.WIDTH-2)")
    ax.set_ylabel("max |amplitude error| over benchmarks")
    ax.set_title("Accuracy vs word length (8 benchmark circuits)")
    ax.grid(True, which="both", alpha=.3); ax.legend()
    fig.tight_layout(); fig.savefig(os.path.join(out, "accuracy_vs_width.png"), dpi=150)
    fig, ax = plt.subplots(figsize=(6, 4))
    for k, mode in MODES.items():
        ax.loglog(depths, [max(float(r[1 + 3 * k]), 1e-6) for r in rows_b], marker="o", label=mode)
    ax.set_ylim(1e-6, 2e-2)
    ax.text(1.05, 1.4e-6, "points at 1e-6 = exact result", fontsize=7, color="gray")
    ax.set_xlabel("circuit depth (layers of 3 one-qubit gates + 1 CX)")
    ax.set_ylabel("max |amplitude error| (16-bit)")
    ax.set_title("Error accumulation: truncation vs rounding")
    ax.grid(True, which="both", alpha=.3); ax.legend()
    fig.tight_layout(); fig.savefig(os.path.join(out, "error_vs_depth.png"), dpi=150)
    print("plots written to", out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "results"))
    ap.add_argument("--maxdepth", type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    widths = [8, 10, 12, 14, 16, 18, 20, 24]
    rows_a = exp_a(a.out, widths)
    depths, rows_b = exp_b(a.out, a.maxdepth)
    exp_c(a.out)
    plots(a.out, rows_a, widths, depths, rows_b)


if __name__ == "__main__":
    main()
