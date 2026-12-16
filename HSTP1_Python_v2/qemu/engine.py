"""Bit-accurate model of rtl/engine/qsv_engine.v (whole state vector)."""
import numpy as np
from .fixedpoint import QFormat, gate_pair, to_signed
from .isa import decode


class EngineModel:
    def __init__(self, n_qubits=4, fmt: QFormat = None):
        self.n = n_qubits
        self.fmt = fmt or QFormat()
        self.dim = 1 << n_qubits
        self.reset()

    def reset(self):
        self.re = [0] * self.dim
        self.im = [0] * self.dim
        self.re[0] = self.fmt.one
        self.u = [self.fmt.one, 0, 0, 0, 0, 0, self.fmt.one, 0]   # identity
        self.ovf = False
        self.gates = 0

    def apply(self, op, target, mask=0):
        for p in range(self.dim >> 1):
            lo = p & ((1 << target) - 1)
            i0 = ((p >> target) << (target + 1)) | lo
            i1 = i0 | (1 << target)
            if (i0 & mask) != mask:
                continue
            oa, ob, ov = gate_pair(op, (self.re[i0], self.im[i0]),
                                   (self.re[i1], self.im[i1]), self.fmt, self.u)
            self.re[i0], self.im[i0] = oa
            self.re[i1], self.im[i1] = ob
            self.ovf |= ov
        self.gates += 1

    def run(self, program, max_steps=100000):
        for step, word in enumerate(program):
            ins = decode(word)
            if ins[0] == "HALT":
                break
            if ins[0] == "INIT":
                self.re = [0] * self.dim
                self.im = [0] * self.dim
                self.re[ins[1] % self.dim] = self.fmt.one
            elif ins[0] == "LOADU":
                self.u[ins[1]] = to_signed(ins[2], self.fmt.width)
            elif ins[0] == "GATE":
                _, op, t, m = ins
                if t >= self.n or (m >> self.n) or (m >> t) & 1:
                    raise ValueError(f"illegal gate at {step}: {ins}")
                self.apply(op, t, m)
        return self

    # ------------------------------------------------------------- helpers
    def statevector(self):
        return (np.array(self.re) + 1j * np.array(self.im)) / self.fmt.one

    def error_vs(self, reference):
        """max |amplitude error| after removing the (unobservable) global phase."""
        ref = np.asarray(reference)
        got = self.statevector()
        ov = np.vdot(ref, got)
        ph = ov / abs(ov) if abs(ov) > 1e-12 else 1.0
        return float(np.max(np.abs(got / ph - ref))), float(abs(ov) ** 2)

    def probabilities(self):
        """Born rule exactly as qsv_sampler / probability_calculator_pipe(ROUND=0):
        floor((re^2 + im^2) / 2^F)."""
        f = self.fmt.frac
        return [(r * r + i * i) >> f for r, i in zip(self.re, self.im)]

    # ---------------------------------------------------------- sampling
    @staticmethod
    def xorshift32(x):
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= x >> 17
        x ^= (x << 5) & 0xFFFFFFFF
        return x & 0xFFFFFFFF

    def sample(self, n_shots, rng_state):
        """Bit-exact model of rtl/engine/qsv_sampler.v.
        Returns (histogram, new_rng_state). rng_state persists between runs
        exactly like the hardware register (reset value SEED = 0x2545F491)."""
        f = self.fmt.frac
        probs = self.probabilities()
        hist = [0] * self.dim
        for _ in range(n_shots):
            r = rng_state >> (32 - f)
            rng_state = self.xorshift32(rng_state)
            cum, found, lastnz = 0, None, 0
            for k, p in enumerate(probs):
                cum += p
                if found is None and r < cum:
                    found = k
                if p:
                    lastnz = k
            hist[found if found is not None else lastnz] += 1
        return hist, rng_state

    # ---------------------------------------------------------- timing
    @staticmethod
    def cycle_model(program, n_qubits, pipe_stages=3):
        """Exact clock-cycle count of qsv_engine (validated in simulation)."""
        half = 1 << (n_qubits - 1)
        cycles = 0
        for word in program:
            ins = decode(word)
            cycles += 3                                   # fetch, wait, decode
            if ins[0] == "HALT":
                break
            if ins[0] == "GATE":
                _, op, t, m = ins
                issued = []
                for p in range(half):
                    lo = p & ((1 << t) - 1)
                    i0 = ((p >> t) << (t + 1)) | lo
                    if (i0 & m) == m:
                        issued.append(p)
                cycles += half
                if issued:
                    x = max(half, issued[-1] + pipe_stages + 1)
                    cycles += x - half + 1
                else:
                    cycles += 1
        return cycles
