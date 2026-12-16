#!/usr/bin/env python3
"""Paper tables and figures from the Vivado sweep (scripts/sweep_hadamard.tcl).

Input : results/vivado_hadamard_sweep.csv
Output: results/vivado/*.png  (figures) and results/vivado/vivado_tables.md (tables)
Fmax is 1000/(4.0 ns - WNS) after place and route, out-of-context, I/O constrained
to the same clock (v1.0 is combinational: its figure is the in->out path rate).
"""
import os, sys, csv
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CSV = os.path.join(ROOT, "results", "vivado_hadamard_sweep.csv")
if not os.path.exists(CSV):
    CSV = os.path.normpath(os.path.join(HERE, "..", "..", "HSTP1_Hadamard_IP_v2", "results", "vivado_hadamard_sweep.csv"))
OUT = os.path.join(os.path.dirname(CSV), "vivado")
os.makedirs(OUT, exist_ok=True)

rows = [r for r in csv.DictReader(open(CSV)) if r["design"]]
def num(r, k):
    try: return float(r[k])
    except ValueError: return None
def sel(design, **kw):
    out = [r for r in rows if r["design"] == design and all(r[k] == str(v) for k, v in kw.items())]
    return out[0] if out else None

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
plt.rcParams.update({"font.size": 10, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.grid": True, "grid.color": "#e6e6e6", "grid.linewidth": 0.6})
COL = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac"]   # validated categorical palette
MRK = ["o", "s", "^", "D", "v"]
WIDTHS = [8, 12, 16, 20, 24]

# ---- Fig 1: Fmax vs pipeline stages, one panel per multiplier style
fig, axs = plt.subplots(1, 2, figsize=(9.6, 3.9), dpi=150, sharey=True)
for ax, m, ttl in ((axs[0], 0, "DSP48 multipliers"), (axs[1], 1, "multiplier-less (CSD)")):
    for w, c, mk in zip(WIDTHS, COL, MRK):
        ys = [num(sel("v2.0_hadamard_core", WIDTH=w, PIPE=p, MULT_STYLE=m), "Fmax_MHz") for p in range(4)]
        ax.plot(range(4), ys, color=c, marker=mk, markersize=6, linewidth=2, label=f"W = {w}")
    ax.set_xticks(range(4)); ax.set_xlabel("PIPE_STAGES"); ax.set_title(ttl, loc="left", fontsize=10.5)
axs[0].set_ylabel("Fmax (MHz, post-route)"); axs[0].legend(frameon=False, fontsize=8, ncol=2)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "fmax_vs_pipeline.png")); plt.close(fig)

# ---- Fig 2: area vs width (LUT) at PIPE = 3, v1.0 vs v2.0 DSP vs v2.0 CSD
fig, ax = plt.subplots(figsize=(6.4, 4.0), dpi=150)
ws = [8, 16, 24]
ax.plot(ws, [num(sel("v1.0_hadamard_stage", WIDTH=w), "LUT") for w in ws], color=COL[0], marker="o", markersize=6, linewidth=2, label="v1.0 (combinational)")
ax.plot(WIDTHS, [num(sel("v2.0_hadamard_core", WIDTH=w, PIPE=3, MULT_STYLE=0), "LUT") for w in WIDTHS], color=COL[1], marker="s", markersize=6, linewidth=2, label="v2.0 PIPE=3, DSP48")
ax.plot(WIDTHS, [num(sel("v2.0_hadamard_core", WIDTH=w, PIPE=3, MULT_STYLE=1), "LUT") for w in WIDTHS], color=COL[2], marker="^", markersize=6, linewidth=2, label="v2.0 PIPE=3, CSD (0 DSP)")
ax.set_xlabel("word length W (bits)"); ax.set_ylabel("LUTs"); ax.legend(frameon=False, fontsize=8)
ax.set_title("Area vs word length (post-route)", loc="left", fontsize=11)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "area_vs_width.png")); plt.close(fig)

# ---- Fig 3: lane scaling (two bar charts: LUT, throughput)
lanes = [1, 2, 4, 8]
L = [sel("v2.0_hadamard_core_lanes", LANES=l) for l in lanes]
fig, axs = plt.subplots(1, 2, figsize=(9.0, 3.6), dpi=150)
axs[0].bar([str(l) for l in lanes], [num(r, "LUT") for r in L], color=COL[0], width=0.6)
for i, r in enumerate(L):
    axs[0].text(i, num(r, "LUT") + 40, f"{int(num(r,'DSP'))} DSP", ha="center", fontsize=8)
axs[0].set_xlabel("LANES"); axs[0].set_ylabel("LUTs"); axs[0].set_title("Area", loc="left", fontsize=10.5)
thr = [num(r, "Fmax_MHz") * int(r["LANES"]) / 1000 for r in L]
axs[1].bar([str(l) for l in lanes], thr, color=COL[1], width=0.6)
for i, t in enumerate(thr): axs[1].text(i, t + 0.03, f"{t:.2f}", ha="center", fontsize=8)
axs[1].set_xlabel("LANES"); axs[1].set_ylabel("throughput (Gpairs/s)"); axs[1].set_title("Throughput = lanes x Fmax", loc="left", fontsize=10.5)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "lane_scaling.png")); plt.close(fig)

# ---- tables
T = []
T.append("## Table A - v1.0 vs v2.0 (PIPE=3, DSP48), post-route, xc7a12tcpg238-3\n")
T.append("| W | design | LUT | FF | DSP | Fmax (MHz) | latency (cyc) | throughput (Mpairs/s) |")
T.append("|---|---|---|---|---|---|---|---|")
for w in (8, 16, 24):
    a = sel("v1.0_hadamard_stage", WIDTH=w); b = sel("v2.0_hadamard_core", WIDTH=w, PIPE=3, MULT_STYLE=0)
    c = sel("v2.0_hadamard_core", WIDTH=w, PIPE=3, MULT_STYLE=1)
    for name, r in (("v1.0 (comb.)", a), ("v2.0 DSP48", b), ("v2.0 CSD", c)):
        T.append(f"| {w} | {name} | {r['LUT']} | {r['FF']} | {r['DSP']} | {r['Fmax_MHz']} | {r['latency_cyc']} | {float(r['Fmax_MHz']):.0f} |")
T.append("\n## Table B - v2.0 core, all pipeline depths (DSP48 style / CSD style): LUT / FF / DSP / Fmax\n")
T.append("| W | PIPE | DSP48: LUT | FF | DSP | Fmax | CSD: LUT | FF | DSP | Fmax |")
T.append("|---|---|---|---|---|---|---|---|---|---|")
for w in WIDTHS:
    for p in range(4):
        d = sel("v2.0_hadamard_core", WIDTH=w, PIPE=p, MULT_STYLE=0); c = sel("v2.0_hadamard_core", WIDTH=w, PIPE=p, MULT_STYLE=1)
        T.append(f"| {w} | {p} | {d['LUT']} | {d['FF']} | {d['DSP']} | {d['Fmax_MHz']} | {c['LUT']} | {c['FF']} | {c['DSP']} | {c['Fmax_MHz']} |")
T.append("\n## Table C - lanes (W=16, PIPE=3)\n")
T.append("| LANES | LUT | FF | DSP | Fmax | Gpairs/s |")
T.append("|---|---|---|---|---|---|")
for r in L:
    T.append(f"| {r['LANES']} | {r['LUT']} | {r['FF']} | {r['DSP']} | {r['Fmax_MHz']} | {num(r,'Fmax_MHz')*int(r['LANES'])/1000:.2f} |")
T.append("\n## Table D - transform engine and complete IP (W=16, PIPE=3)\n")
T.append("| design | MAX_QUBITS | LUT | LUTRAM | FF | DSP | Fmax |")
T.append("|---|---|---|---|---|---|---|")
for r in rows:
    if r["design"] in ("v2.0_hadamard_wht", "v2.0_hadamard_unit_axi", "v2.0_hadamard_unit_axi_paironly"):
        T.append(f"| {r['design'].replace('v2.0_','')} | {r['MAX_QUBITS']} | {r['LUT']} | {r['LUTRAM']} | {r['FF']} | {r['DSP']} | {r['Fmax_MHz']} |")
axi = sel("v2.0_hadamard_unit_axi")
T.append(f"\nComplete AXI IP uses {float(axi['LUT'])/8000*100:.1f}% of the xc7a12t LUTs, {float(axi['FF'])/16000*100:.1f}% of its FFs and {float(axi['DSP'])/40*100:.0f}% of its DSP48E1.")
open(os.path.join(OUT, "vivado_tables.md"), "w").write("\n".join(T) + "\n")
print("\n".join(T))
