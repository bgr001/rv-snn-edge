/* CPU driver for the fixed 64-hidden-neuron HWPE. No software math fallback.
 * Existing packed weights are consumed with WEIGHTS_0213=1 in the RTL system.
 */
#include "snn.h"
#if !SNN_HWPE || !defined(__riscv)
#error "Build this driver for RISC-V with SNN_HWPE=1"
#endif
/* This driver talks to the fixed 64-lane HWPE: the MMIO aperture exposes 64
 * V1 lanes and the RTL uses a W1 stride of 64 bytes. The h96 DVS model is
 * C-only until the datapath is parameterised, so refuse to build a wider
 * model against this aperture instead of writing past it. */
#if N_HID > 64
#error "snn_hwpe.c requires N_HID <= 64; the h96 model is C-only until the HWPE datapath is parameterised"
#endif
#if N_OUT_PAD > 12
#error "snn_hwpe.c requires N_OUT_PAD <= 12 (the HWPE exposes 12 V2 lanes)"
#endif
#define HWPE_BASE 0x30000000u
#define REG(offset) (*(volatile uint32_t *)(HWPE_BASE + (offset)))
#define V1_REG(i) REG(0x100u + 4u*(unsigned)(i))
#define V2_REG(i) REG(0x200u + 4u*(unsigned)(i))

#if SNN_PROFILE
snn_profile_t snn_profile;
void snn_profile_reset(void)
{
    for (int i = 0; i < SNN_PHASE_COUNT; i++) snn_profile.cycles[i] = 0;
    snn_profile.calls = 0;
    snn_profile.direct_accumulations = 0;
    snn_profile.batched_accumulations = 0;
    snn_profile.wide_accumulations = 0;
}
static inline uint32_t cycle_now(void)
{
    uint32_t n;
    asm volatile ("csrr %0, mcycle" : "=r"(n) : : "memory");
    return n;
}
#define BEGIN_PHASE() (phase_start = cycle_now())
#define END_PHASE(p) (snn_profile.cycles[p] += cycle_now() - phase_start)
#else
#define BEGIN_PHASE() do {} while (0)
#define END_PHASE(p) do {} while (0)
#endif

static uint16_t beta_for(uint32_t gap)
{
    if (gap == 0) return 32768u;
    if (gap >= NMAX) return 0;
    return (uint16_t)BETA_POW[gap];
}

static void wait_idle(void)
{
    /* STATUS includes the pending start pulse, avoiding an early IDLE read. */
    while (REG(0x04) & 1u) { asm volatile ("" : : : "memory"); }
}

static void clear_engine(void)
{
    /* The RTL honours a clear only in IDLE, so let an in-flight step finish
     * first; otherwise the clear would be dropped and the state would survive
     * the reset. */
    wait_idle();
    REG(0x00) = 2;
    wait_idle();
}

static void start_job(const uint16_t *indices, unsigned n, const int8_t *w1,
                      const int8_t *w2, uint16_t beta, int th1, int th2)
{
    REG(0x08) = (uint32_t)(uintptr_t)indices;
    REG(0x0c) = (uint32_t)(uintptr_t)w1;
    REG(0x10) = (uint32_t)(uintptr_t)w2;
    REG(0x14) = ((uint32_t)beta << 16) | n;
    REG(0x18) = ((uint32_t)(uint16_t)th2 << 16) | (uint16_t)th1;
    REG(0x00) = 1;
}

void snn_reset(snn_state_t *s)
{
    for (int j = 0; j < N_HID; j++) s->v1[j] = 0;
    for (int j = 0; j < N_OUT_PAD; j++) s->v2[j] = 0;
    for (int j = 0; j < BITMAP_WORDS; j++) s->bitmap[j] = 0;
    for (int j = 0; j < N_OUT; j++) s->counts[j] = 0;
    s->last_step = 0;
    clear_engine();
}

void snn_hwpe_load_initial_state(const snn_state_t *s)
{
    for (int j = 0; j < N_HID; j++) V1_REG(j) = (uint32_t)(int32_t)s->v1[j];
    for (int j = 0; j < N_OUT_PAD; j++) V2_REG(j) = (uint32_t)(int32_t)s->v2[j];
}

void snn_hwpe_collect_state(snn_state_t *s)
{
    /* Called after the outer inference timer stops, solely for original checks. */
    for (int j = 0; j < N_HID; j++) s->v1[j] = (int16_t)V1_REG(j);
    for (int j = 0; j < N_OUT_PAD; j++) s->v2[j] = (int16_t)V2_REG(j);
}

void snn_process_step(snn_state_t *s, uint32_t step, const uint16_t *events, int n_events)
{
#if SNN_PROFILE
    uint32_t phase_start;
    snn_profile.calls++;
#endif
    uint32_t gap = step - s->last_step;
    s->last_step = step;
    BEGIN_PHASE();
    unsigned n = 0;
    for (int k = 0; k < n_events; k++) {
        uint32_t e = events[k];
        uint32_t index = EV_P(e)*1024u + EV_Y(e)*32u + EV_X(e);
        uint32_t word = index >> 5, bit = 1u << (index & 31);
        if ((s->bitmap[word] & bit) == 0) {
            s->bitmap[word] |= bit;
            s->spike_list[n++] = (uint16_t)index;
        }
    }
    END_PHASE(SNN_PHASE_INPUTS);
    BEGIN_PHASE();
    start_job(s->spike_list, n, W1, W2, beta_for(gap), TH1, TH2);
    END_PHASE(SNN_PHASE_HWPE_SETUP);
    BEGIN_PHASE();
    wait_idle();
    END_PHASE(SNN_PHASE_HWPE_WAIT);
    BEGIN_PHASE();
    for (unsigned group = 0; group < 3; group++) {
        uint32_t packed = REG(0x24u + 4u*group);
        for (unsigned b = 0; b < 4 && group*4+b < N_OUT; b++)
            s->counts[group*4+b] = (uint16_t)((packed >> (8*b)) & 255u);
    }
    END_PHASE(SNN_PHASE_HWPE_READBACK);
    BEGIN_PHASE();
    if (n > BITMAP_WORDS) {
        for (unsigned word = 0; word < BITMAP_WORDS; word++) s->bitmap[word] = 0;
    } else {
        for (unsigned k = 0; k < n; k++) s->bitmap[s->spike_list[k] >> 5] = 0;
    }
    END_PHASE(SNN_PHASE_CLEAR_BITMAP);
}

int snn_predict(const snn_state_t *s)
{
    int best = 0;
    for (int j = 1; j < N_OUT; j++) if (s->counts[j] > s->counts[best]) best = j;
    return best;
}

#ifdef SNN_TEST
/* Component checks use real CPU MMIO jobs too. Width adaptation and context
 * load/readback are outside the inference benchmarks, just as component tests
 * were outside all earlier reported inference intervals. */
static int8_t unit_weights[N_IN * N_HID] __attribute__((aligned(4)));
static const int8_t zero_w2[N_HID * N_OUT_PAD] __attribute__((aligned(4))) = {0};
static uint16_t unit_indices[N_IN] __attribute__((aligned(4)));

void snn_test_decay(int16_t *v, int n, uint32_t gap)
{
    clear_engine();
    for (int j = 0; j < n; j++) V1_REG(j) = (uint32_t)(int32_t)v[j];
    start_job(unit_indices, 0, unit_weights, zero_w2, beta_for(gap), 32767, 32767);
    wait_idle();
    for (int j = 0; j < n; j++) v[j] = (int16_t)V1_REG(j);
}

void snn_test_accumulate(int16_t *v, const int8_t *w, int width,
                         const uint16_t *indices, int n)
{
    clear_engine();
    unsigned rows = 0;
    for (int k = 0; k < n; k++) {
        unit_indices[k] = indices[k];
        if ((unsigned)indices[k] + 1 > rows) rows = (unsigned)indices[k] + 1;
    }
    for (unsigned row = 0; row < rows; row++) {
        for (int j = 0; j < N_HID; j++)
            unit_weights[row*N_HID+j] = j < width ? w[row*(unsigned)width+j] : 0;
    }
    for (int j = 0; j < width; j++) V1_REG(j) = (uint32_t)(int32_t)v[j];
    start_job(unit_indices, (unsigned)n, unit_weights, zero_w2, 32768u, 32767, 32767);
    wait_idle();
    for (int j = 0; j < width; j++) v[j] = (int16_t)V1_REG(j);
}

int snn_test_fire(int16_t *v, int n, int32_t threshold, uint16_t *out)
{
    clear_engine();
    for (int j = 0; j < n; j++) V1_REG(j) = (uint32_t)(int32_t)v[j];
    start_job(unit_indices, 0, unit_weights, zero_w2, 32768u, threshold, 32767);
    wait_idle();
    uint32_t masks[2] = {REG(0x30), REG(0x34)};
    int fired = 0;
    for (int j = 0; j < n; j++) {
        v[j] = (int16_t)V1_REG(j);
        if ((masks[j/32] >> (j%32)) & 1u) out[fired++] = (uint16_t)j;
    }
    return fired;
}

/* The software reference saturates the membrane sum to signed 16 bits, so clamp
 * the same way before the voltage register sees it. */
static int16_t saturate16(int32_t x)
{
    if (x > 32767) return 32767;
    if (x < -32768) return -32768;
    return (int16_t)x;
}

int snn_test_lif(int16_t *v, int32_t input, int32_t threshold)
{
    clear_engine();
    V1_REG(0) = (uint32_t)(int32_t)saturate16((int32_t)*v + input);
    start_job(unit_indices, 0, unit_weights, zero_w2, 32768u, threshold, 32767);
    wait_idle();
    *v = (int16_t)V1_REG(0);
    return (int)(REG(0x30) & 1u);
}
#endif
