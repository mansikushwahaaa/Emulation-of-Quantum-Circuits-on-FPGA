#!/usr/bin/env python3
"""Read the result report of qemu_fpga_top over the serial port (or from a
captured text file) and compare it with Qiskit.

  python tools/uart_reader.py --port COM5            (Windows)
  python tools/uart_reader.py --port /dev/ttyUSB1    (Linux)
  python tools/uart_reader.py --file capture.txt     (offline)

Report format (all hex):
  QEMU P<p> N<n> C<cycles> G<gates> S<shots> O<ovf>
  S<k> <re> <im> <count>      (Q2.14 two's complement)
  END
"""
import argparse, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import numpy as np
from qiskit.quantum_info import Statevector
from qemu import benchmarks as B


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def parse(lines):
    hdr, states = None, {}
    for ln in lines:
        ln = ln.strip()
        if ln.startswith("QEMU"):
            f = {t[0]: t[1:] for t in ln.split()[1:]}
            hdr = dict(prog=int(f["P"], 16), n=int(f["N"], 16), cycles=int(f["C"], 16),
                       gates=int(f["G"], 16), shots=int(f["S"], 16), ovf=int(f["O"], 16))
            states = {}
        elif ln.startswith("S") and hdr:
            k, re, im, cnt = ln[1:].split()
            states[int(k, 16)] = (s16(int(re, 16)), s16(int(im, 16)), int(cnt, 16))
        elif ln == "END" and hdr:
            return hdr, states
    raise ValueError("incomplete report")


def compare(hdr, states, frac=14, clk_mhz=100.0):
    qc = B.ROM_PROGRAMS[hdr["prog"]]()
    ref = Statevector(qc.remove_final_measurements(inplace=False)).data
    dim = 1 << hdr["n"]
    got = np.array([complex(states[k][0], states[k][1]) / (1 << frac) for k in range(dim)])
    ov = np.vdot(ref, got)
    ph = ov / abs(ov) if abs(ov) else 1
    err = np.max(np.abs(got / ph - ref))
    print(f"program {hdr['prog']} ({qc.name}): {hdr['gates']} gates in {hdr['cycles']} cycles "
          f"= {hdr['cycles'] / clk_mhz:.2f} us at {clk_mhz:.0f} MHz, overflow={hdr['ovf']}")
    print(f"max |amplitude error| vs Qiskit = {err:.2e}, fidelity = {abs(ov) ** 2:.6f}")
    print(f"{'state':>6} {'FPGA amplitude':>22} {'Qiskit':>22} {'P_qiskit':>9} {'FPGA shots':>11}")
    for k in range(dim):
        if abs(ref[k]) > 1e-9 or states[k][2]:
            print(f"{k:06b}"[-hdr['n']:].rjust(6),
                  f"{got[k].real:+.5f}{got[k].imag:+.5f}j".rjust(22),
                  f"{ref[k].real:+.5f}{ref[k].imag:+.5f}j".rjust(22),
                  f"{abs(ref[k]) ** 2:9.4f}", f"{states[k][2]:6d} ({states[k][2] / hdr['shots']:.3f})")
    return err


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port"); ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--file"); ap.add_argument("--clk-mhz", type=float, default=100.0)
    a = ap.parse_args()
    if a.file:
        lines = open(a.file).read().splitlines()
    elif a.port:
        import serial                      # pip install pyserial
        ser = serial.Serial(a.port, a.baud, timeout=30)
        print("waiting for report - press btn_run on the board ...")
        lines = []
        while True:
            ln = ser.readline().decode(errors="ignore")
            if not ln:
                break
            lines.append(ln)
            if ln.strip() == "END":
                break
    else:
        ap.error("give --port or --file")
    hdr, states = parse(lines)
    compare(hdr, states, clk_mhz=a.clk_mhz)


if __name__ == "__main__":
    main()
