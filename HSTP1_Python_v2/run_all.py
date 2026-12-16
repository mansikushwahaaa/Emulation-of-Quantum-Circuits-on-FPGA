#!/usr/bin/env python3
"""Run the complete Python flow in one go (Hadamard IP v2.0 steps at the end):
  1. original Qiskit scripts (Stages 1-6, unchanged logic)
  2. enhanced, seeded stage references (incl. Z-sensitive teleportation)
  3. golden model vs Qiskit gate matrices
  4. regenerate IP test vectors, engine tests and the program ROM (if the
     hardware project HSTP1_Hadamard_IP_v2 sits next to this folder)
  5. precision / rounding study with plots
"""
import os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
hw = os.path.normpath(os.path.join(here, "..", "HSTP1_Hadamard_IP_v2"))
if not os.path.isdir(hw):
    hw = os.path.normpath(os.path.join(here, ".."))           # python/ inside the hw project


def run(args):
    print("\n$", " ".join(args), flush=True)
    subprocess.run([sys.executable] + args, cwd=here, check=True)


for s in ("full_adder", "bell_state", "ghz_state", "probability_check", "teleportation"):
    run([f"original/{s}.py"])
run(["tools/stage_references.py"])
run(["tools/check_model_vs_qiskit.py"])
vec = os.path.join(hw, "sim", "vectors")
if os.path.isdir(vec):
    for w, r, s in ((8, 0, 1), (16, 0, 1), (16, 1, 1), (16, 2, 1), (16, 0, 0), (24, 0, 1), (24, 1, 1)):
        run(["tools/gen_qgate_vectors.py", "--width", str(w), "--round", str(r), "--sat", str(s),
             "--out", os.path.join(vec, f"qgate_w{w}_r{r}_s{s}.hex")])
    run(["tools/gen_engine_tests.py", "--hw", hw])
run(["tools/precision_study.py"])
# ---- Hadamard IP v2.0
run(["tools/check_hadamard_model.py"])
if os.path.isdir(vec):
    for w, f, r, s in ((8, 6, 0, 1), (16, 14, 0, 0), (16, 14, 1, 1), (16, 14, 2, 1), (24, 22, 0, 0), (24, 22, 1, 1), (24, 22, 2, 1)):
        run(["tools/gen_hadamard_vectors.py", "core", "--width", str(w), "--frac", str(f), "--round", str(r),
             "--sat", str(s), "--out", os.path.join(vec, f"had_w{w}_r{r}_s{s}.hex")])
    for p_, r in ((0, 1), (1, 1), (2, 1), (3, 1), (3, 0)):
        run(["tools/gen_hadamard_vectors.py", "wht", "--pipe", str(p_), "--round", str(r),
             "--out", os.path.join(vec, f"wht_p{p_}_r{r}.hex")])
    run(["tools/gen_hadamard_vectors.py", "wht", "--pipe", "3", "--round", "2", "--maxq", "8",
         "--out", os.path.join(vec, "wht_p3_r2_q8.hex")])
run(["tools/hadamard_precision_study.py"])
print("\nall Python steps completed")
