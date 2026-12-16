"""HSTP1 QEMU v2 - Python toolkit for the FPGA quantum-circuit emulator.

Modules
-------
fixedpoint : bit-accurate golden model of the qgate_core IP
isa        : instruction-set encoding of the qsv_engine
compiler   : Qiskit QuantumCircuit -> qsv_engine program
engine     : bit-accurate model of the qsv_engine (whole state vector)
benchmarks : library of reference circuits (Bell, GHZ, adder, QFT, Grover ...)
hadamard   : bit-accurate golden model of the Hadamard IP v2.0 (core + transform engine)
"""
from .fixedpoint import QFormat, OPCODES, gate_pair, inv_sqrt2_int
from .isa import encode_gate, encode_init, encode_loadu, encode_halt, encode_nop, decode
from .engine import EngineModel
from .hadamard import HadFmt, butterfly, wht
