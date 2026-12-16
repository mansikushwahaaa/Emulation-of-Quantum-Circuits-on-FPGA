"""Instruction set of rtl/engine/qsv_engine.v (32-bit words).

 [31:28] type : 0 GATE, 1 INIT, 2 HALT, 3 NOP, 4 LOADU
 GATE   : [3:0] opcode, [7:4] target qubit, [15:8] control mask
          (gate applied only where every control-mask qubit is |1>;
           CNOT = X+mask, CZ = Z+mask, Toffoli = X+2-bit mask, CS, CT, CH ...)
 INIT   : [7:0] basis index k  -> state = |k>
 LOADU  : [26:24] coefficient index (0..7), [23:0] signed value (Q2.F)
 HALT   : stop, engine raises done
"""
T_GATE, T_INIT, T_HALT, T_NOP, T_LOADU = 0, 1, 2, 3, 4


def encode_gate(op, target, ctrl_mask=0):
    assert 0 <= op < 16 and 0 <= target < 16 and 0 <= ctrl_mask < 256
    assert not (ctrl_mask >> target) & 1, "target cannot be a control"
    return (T_GATE << 28) | (ctrl_mask << 8) | (target << 4) | op


def encode_init(k=0):
    return (T_INIT << 28) | (k & 0xFF)


def encode_loadu(idx, value):
    assert 0 <= idx < 8
    return (T_LOADU << 28) | (idx << 24) | (value & 0xFFFFFF)


def encode_halt():
    return T_HALT << 28


def encode_nop():
    return T_NOP << 28


def decode(word):
    t = (word >> 28) & 0xF
    if t == T_GATE:
        return ("GATE", word & 0xF, (word >> 4) & 0xF, (word >> 8) & 0xFF)
    if t == T_INIT:
        return ("INIT", word & 0xFF)
    if t == T_LOADU:
        v = word & 0xFFFFFF
        v = v - (1 << 24) if v >> 23 else v
        return ("LOADU", (word >> 24) & 7, v)
    if t == T_HALT:
        return ("HALT",)
    return ("NOP",)
