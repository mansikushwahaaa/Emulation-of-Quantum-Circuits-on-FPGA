/* ===========================================================================
 * hadamard_unit.h - bare-metal driver for the Hadamard Unit v2.0 IP
 * (pccoe.edu:hstp1:hadamard_unit:2.0) on MicroBlaze / Zynq.
 * Register access is through the AXI4-Lite slave; data move through the
 * AXI4-Stream ports (AXI DMA / AXI4-Stream FIFO, not part of this header).
 * ======================================================================== */
#ifndef HADAMARD_UNIT_H
#define HADAMARD_UNIT_H
#include <stdint.h>

#define HAD_REG_ID         0x00u
#define HAD_REG_CONFIG     0x04u
#define HAD_REG_CTRL       0x08u
#define HAD_REG_STATUS     0x0Cu
#define HAD_REG_WHT_CFG    0x10u
#define HAD_REG_BEATS_IN   0x14u
#define HAD_REG_BEATS_OUT  0x18u
#define HAD_REG_OVF_COUNT  0x1Cu
#define HAD_REG_WHT_CYCLES 0x20u
#define HAD_REG_WHT_COUNT  0x24u
#define HAD_REG_INV_SQRT2  0x28u

#define HAD_ID_VALUE       0x48440200u

/* pair-mode operations (CTRL.OP or TUSER) */
enum had_op { HAD_OP_H = 0, HAD_OP_BYPASS = 1, HAD_OP_SUMDIFF = 2, HAD_OP_HALF = 3,
              HAD_OP_XH = 4 /* RY(pi/2) */, HAD_OP_X = 5, HAD_OP_SUMDIFF_SWAP = 6, HAD_OP_HALF_SWAP = 7 };
/* transform normalisation */
enum had_norm { HAD_NORM_SCALED = 0, HAD_NORM_EXACT = 1, HAD_NORM_RAW = 2, HAD_NORM_MEAN = 3 };

#define HAD_CTRL_MODE_WHT  (1u << 0)
#define HAD_CTRL_OP(op)    (((uint32_t)(op) & 7u) << 1)
#define HAD_CTRL_OP_TUSER  (1u << 4)
#define HAD_CTRL_IRQ_EN    (1u << 5)
#define HAD_CTRL_CLEAR     (1u << 8)

#define HAD_ST_BUSY        (1u << 0)
#define HAD_ST_OVF         (1u << 1)
#define HAD_ST_MODE        (1u << 2)
#define HAD_ST_DONE        (1u << 3)

typedef struct { uintptr_t base; } had_dev_t;

static inline uint32_t had_rd(const had_dev_t *d, uint32_t off)
{ return *(volatile uint32_t *)(d->base + off); }
static inline void had_wr(const had_dev_t *d, uint32_t off, uint32_t v)
{ *(volatile uint32_t *)(d->base + off) = v; }

/* configuration decoded from the CONFIG register */
typedef struct { unsigned width, frac, pipe, round, saturate, mult_style, wht, max_qubits; } had_cfg_t;

static inline int had_init(had_dev_t *d, uintptr_t base, had_cfg_t *cfg)
{
    uint32_t c;
    d->base = base;
    if (had_rd(d, HAD_REG_ID) != HAD_ID_VALUE) return -1;
    c = had_rd(d, HAD_REG_CONFIG);
    if (cfg) {
        cfg->width = c & 0xFFu;           cfg->frac = (c >> 8) & 0xFFu;
        cfg->pipe = (c >> 16) & 3u;       cfg->round = (c >> 18) & 3u;
        cfg->saturate = (c >> 20) & 1u;   cfg->mult_style = (c >> 21) & 1u;
        cfg->wht = (c >> 22) & 1u;        cfg->max_qubits = (c >> 24) & 0xFu;
    }
    had_wr(d, HAD_REG_CTRL, HAD_CTRL_CLEAR);
    return 0;
}

/* pair mode: fixed operation from the register, or per beat from TUSER */
static inline void had_set_pair_mode(had_dev_t *d, enum had_op op, int op_from_tuser)
{ had_wr(d, HAD_REG_CTRL, HAD_CTRL_OP(op) | (op_from_tuser ? HAD_CTRL_OP_TUSER : 0u)); }

/* transform mode: H on every qubit set in mask of an n-qubit vector */
static inline void had_set_transform(had_dev_t *d, unsigned n_qubits, uint32_t mask,
                                     enum had_norm norm, int irq_en)
{
    had_wr(d, HAD_REG_WHT_CFG, (mask << 16) | (((uint32_t)norm & 3u) << 4) | (n_qubits & 0xFu));
    had_wr(d, HAD_REG_CTRL, HAD_CTRL_MODE_WHT | (irq_en ? HAD_CTRL_IRQ_EN : 0u));
}

/* wait until a mode change has taken effect (unit idle) */
static inline void had_wait_mode(const had_dev_t *d, int wht)
{ while (((had_rd(d, HAD_REG_STATUS) & HAD_ST_MODE) != 0) != (wht != 0)) { } }

static inline int  had_done(const had_dev_t *d)      { return (had_rd(d, HAD_REG_STATUS) & HAD_ST_DONE) != 0; }
static inline void had_ack_done(had_dev_t *d)        { had_wr(d, HAD_REG_STATUS, HAD_ST_DONE); }
static inline uint32_t had_cycles(const had_dev_t *d){ return had_rd(d, HAD_REG_WHT_CYCLES); }

/* pack one amplitude pair into a 4*W-bit stream word (W = 16 -> 64 bits) */
static inline uint64_t had_pack16(int16_t a_re, int16_t a_im, int16_t b_re, int16_t b_im)
{
    return  (uint64_t)(uint16_t)a_re        | ((uint64_t)(uint16_t)a_im << 16) |
           ((uint64_t)(uint16_t)b_re << 32) | ((uint64_t)(uint16_t)b_im << 48);
}
/* transform mode amplitude word: {im, re} in the low 2*W bits */
static inline uint64_t had_pack_amp16(int16_t re, int16_t im)
{ return (uint64_t)(uint16_t)re | ((uint64_t)(uint16_t)im << 16); }

/* expected compute cycles of a transform (P = pipeline stages, m = |mask|) */
static inline uint32_t had_expected_cycles(unsigned n, unsigned m, unsigned p)
{ return n + 1u + m * ((1u << (n - 1u)) + p + 1u); }

#endif /* HADAMARD_UNIT_H */
