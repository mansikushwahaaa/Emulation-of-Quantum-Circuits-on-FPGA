/* ==========================================================================
 * qgate_unit.h - bare-metal driver for the QGate Unit v2.0 IP
 * (pccoe.edu:hstp1:qgate_unit:2.0, rtl/ip_qgate/qgate_axis.v)
 * Works with MicroBlaze / Zynq PS / any AXI4-Lite master. The data path is
 * AXI4-Stream (connect through AXI DMA or AXI4-Stream FIFO).
 * ========================================================================== */
#ifndef QGATE_UNIT_H
#define QGATE_UNIT_H
#include <stdint.h>

/* ---- register map (byte offsets) ---------------------------------------- */
#define QGATE_REG_ID         0x00u  /* RO 0x51470200                        */
#define QGATE_REG_CONFIG     0x04u  /* RO build parameters                  */
#define QGATE_REG_CTRL       0x08u  /* RW [0] ovr_en [7:4] ovr_op [8] clear */
#define QGATE_REG_STATUS     0x0Cu  /* RO [0] sticky overflow               */
#define QGATE_REG_BEATS_IN   0x10u
#define QGATE_REG_BEATS_OUT  0x14u
#define QGATE_REG_OVF_COUNT  0x18u
#define QGATE_REG_INV_SQRT2  0x1Cu
#define QGATE_REG_U(k)       (0x20u + 4u * (k))  /* k = 0..7               */

#define QGATE_ID_VALUE       0x51470200u

/* ---- opcodes (TUSER[3:0] of every beat, or CTRL override) --------------- */
enum qgate_op {
    QGATE_I = 0, QGATE_X = 1, QGATE_Y = 2, QGATE_Z = 3, QGATE_H = 4,
    QGATE_S = 5, QGATE_SDG = 6, QGATE_T = 7, QGATE_TDG = 8,
    QGATE_SX = 9, QGATE_SXDG = 10, QGATE_U = 15
};

/* ---- CONFIG decoding ------------------------------------------------------ */
#define QGATE_CFG_WIDTH(c)   ((c) & 0xFFu)
#define QGATE_CFG_FRAC(c)    (((c) >> 8) & 0xFFu)
#define QGATE_CFG_PIPE(c)    (((c) >> 16) & 0xFu)
#define QGATE_CFG_ROUND(c)   (((c) >> 20) & 0x3u)
#define QGATE_CFG_SAT(c)     (((c) >> 22) & 0x1u)
#define QGATE_CFG_GENERIC(c) (((c) >> 23) & 0x1u)
#define QGATE_CFG_TAGW(c)    (((c) >> 24) & 0xFFu)

static inline void     qgate_wr(uintptr_t base, uint32_t off, uint32_t v) { *(volatile uint32_t *)(base + off) = v; }
static inline uint32_t qgate_rd(uintptr_t base, uint32_t off) { return *(volatile uint32_t *)(base + off); }

/* returns 0 if the IP answers with the expected ID */
static inline int qgate_probe(uintptr_t base) { return qgate_rd(base, QGATE_REG_ID) == QGATE_ID_VALUE ? 0 : -1; }

/* float -> Q2.F fixed point (round to nearest) */
static inline int32_t qgate_fix(double x, unsigned frac) { return (int32_t)(x * (double)(1u << frac) + (x >= 0 ? 0.5 : -0.5)); }

/* load the generic 2x2 unitary used by opcode QGATE_U
 * m = {u00re,u00im,u01re,u01im,u10re,u10im,u11re,u11im} already in Q2.F */
static inline void qgate_set_unitary(uintptr_t base, const int32_t m[8])
{
    for (unsigned k = 0; k < 8; k++) qgate_wr(base, QGATE_REG_U(k), (uint32_t)m[k]);
}

/* force every beat to one opcode (ignores TUSER); en = 0 releases */
static inline void qgate_override(uintptr_t base, int en, enum qgate_op op)
{
    qgate_wr(base, QGATE_REG_CTRL, (en ? 1u : 0u) | ((uint32_t)op << 4));
}

static inline void qgate_clear_counters(uintptr_t base) { qgate_wr(base, QGATE_REG_CTRL, 1u << 8); }

/* AXI4-Stream beat helpers for WIDTH = 16 (64-bit TDATA) */
static inline uint64_t qgate_pack16(int16_t a_re, int16_t a_im, int16_t b_re, int16_t b_im)
{
    return  (uint64_t)(uint16_t)a_re        | ((uint64_t)(uint16_t)a_im << 16) |
           ((uint64_t)(uint16_t)b_re << 32) | ((uint64_t)(uint16_t)b_im << 48);
}
static inline uint32_t qgate_tuser(enum qgate_op op, uint32_t tag) { return (tag << 4) | (uint32_t)op; }

#endif /* QGATE_UNIT_H */
