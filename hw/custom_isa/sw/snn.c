#include "snn.h"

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
static inline uint32_t profile_cycles(void)
{
#ifdef __riscv
    uint32_t value;
    asm volatile ("csrr %0, mcycle" : "=r"(value) : : "memory");
    return value;
#else
    return 0;
#endif
}
#define PROFILE_BEGIN() (profile_start = profile_cycles())
#define PROFILE_END(phase) do { \
    snn_profile.cycles[phase] += profile_cycles() - profile_start; \
} while (0)
#define COUNT_PATH(field) (snn_profile.field++)
#else
#define PROFILE_BEGIN() do {} while (0)
#define PROFILE_END(phase) do {} while (0)
#define COUNT_PATH(field) do {} while (0)
#endif

/* ------------------------------------------------------------------ decay */
/* V * (7/8)^N with the same rounding as cv.mulsRN: (V*b + 2^14) >> 15 */
static inline int16_t mulsrn15(int16_t v, int16_t b)
{
#if defined(SNN_ASM_MULSRN) && defined(__riscv)
    int32_t r;
    asm ("cv.mulsrn %0, %1, %2, 15" : "=r"(r) : "r"(v), "r"(b));
    return (int16_t)r;
#else
    return (int16_t)(((int32_t)v * b + (1 << 14)) >> 15);
#endif
}

static void decay(int16_t *v, int n, uint32_t N)
{
    if (N == 0)                                   /* no time passed */
        return;
    if (N >= NMAX) {                              /* fully decayed */
        for (int j = 0; j < n; j++) v[j] = 0;
        return;
    }
    int16_t b = BETA_POW[N];
    for (int j = 0; j < n; j++)
        v[j] = mulsrn15(v[j], b);
}

/* ------------------------------------------------------------- accumulate */
/* For each fired input, add its weight row to the voltages.
 * Weights are stored [input][output], each group of 4 outputs in the order 0,2,1,3. */

static const uint8_t POS[4] = {0, 2, 1, 3};      /* where neuron 4g+o sits in its group */

/* The Python model sums in wide precision, then clamps ONCE per timestep.
 * Clamping after each weight would give a different result when signs differ. */
static int16_t saturate16(int32_t x)
{
    if (x > 32767) return 32767;
    if (x < -32768) return -32768;
    return (int16_t)x;
}

#if SNN_IMPL == 0 || (SNN_IMPL == 1 && !SNN_SIMD_BATCHED && !SNN_SIMD_HYBRID)
static void accumulate_wide(int16_t *v, const int8_t *w, int n_out,
                            const uint16_t *list, int n)
{
    int32_t sum[n_out];
    for (int j = 0; j < n_out; j++) sum[j] = v[j];
    for (int k = 0; k < n; k++) {
        const int8_t *row = w + list[k] * n_out;
        for (int j = 0; j < n_out; j++)
            sum[j] += row[(j & ~3) + POS[j & 3]];
    }
    for (int j = 0; j < n_out; j++) v[j] = saturate16(sum[j]);
}

#endif

#if SNN_IMPL == 2 || (SNN_IMPL == 1 && !SNN_SIMD_BATCHED)
/* Prove direct 16-bit additions safe. If not proven, hybrid mode batches
 * from zero and combines in 32 bits; guarded SIMD uses scalar-wide sums. */
static int needs_wide_accumulation(const int16_t *v, int n_out, int n)
{
    for (int j = 0; j < n_out; j++)
        if ((int32_t)v[j] - 128 * n < -32768 ||
            (int32_t)v[j] + 127 * n > 32767) return 1;
    return 0;
}
#endif

#if SNN_IMPL == 0          /* plain C: exact saturating reference */
static void accumulate(int16_t *v, const int8_t *w, int n_out,
                       const uint16_t *list, int n)
{
    COUNT_PATH(wide_accumulations);
    accumulate_wide(v, w, n_out, list, n);
}

#elif SNN_IMPL == 1 || SNN_IMPL == 2 /* Same hybrid policy, different packed instructions. */

#if SNN_IMPL == 1 && defined(__riscv) && !defined(__riscv_xcvsimd)
#error "SNN_IMPL=1 on RISC-V requires -march=rv32imc_zicsr_xcvsimd and COREV_PULP=1"
#endif
#if SNN_IMPL == 2 && !defined(__riscv)
#error "SNN_IMPL=2 requires the modified RISC-V core"
#endif
#if SNN_IMPL == 1
/* A vector occupies 4 bytes total: two independent 16-bit lanes.
 * may_alias lets these types access the existing weight/voltage arrays. */
typedef int16_t signed_pair_t __attribute__((vector_size(4), may_alias));
typedef uint16_t unsigned_pair_t __attribute__((vector_size(4), may_alias));
#endif
#ifdef __riscv
/* One ordinary 32-bit C value holds either four int8 weights or two int16
 * voltages. The cv.*.h instructions interpret it as two 16-bit lanes. */
typedef uint32_t packed_word_t __attribute__((may_alias));
#endif

#if SNN_IMPL == 1
/* Add the weights of each active input to all destination neuron voltages.
 *
 * Example for one group of four neurons:
 *   Natural neuron order:     neuron 0, neuron 1, neuron 2, neuron 3
 *   Weight order in memory:  weight 0, weight 2, weight 1, weight 3
 *   After extraction:        weights_01 = [weight 0, weight 1]
 *                            weights_23 = [weight 2, weight 3]
 *
 * The original int8 weights are signed. Extraction must preserve their signs:
 * for example, the byte 0xFE (-2) must become the halfword 0xFFFE (-2).
 * The function updates neuron_voltages in place; it does not fire neurons.
 */
static void accumulate_packed(int16_t *neuron_voltages, const int8_t *weights,
                       int neuron_count, const uint16_t *active_input_indices,
                       int active_input_count)
{
    /* Caller guarantees every temporary lane stays within signed 16-bit range.
     * Default mode proves this with a bound; batched mode starts at zero and
     * limits each call to at most 256 signed int8 contributions. */
    /* Each active input contributes one complete row of destination weights. */
    for (int input_position = 0; input_position < active_input_count; input_position++) {
        uint16_t input_index = active_input_indices[input_position];
        const int8_t *weight_row_start = weights + input_index * neuron_count;

#ifdef __riscv
        const packed_word_t *weight_groups = (const packed_word_t *)weight_row_start;
        packed_word_t *voltage_pairs = (packed_word_t *)neuron_voltages;

        /* One iteration updates four neurons using two packed additions. */
        for (int group = 0; group < neuron_count / 4; group++) {
            /* Load four weights, then advance by one 32-bit word (4 bytes).
             * Keeping these as separate statements makes the pointer update
             * explicit: it changes the pointer, not the stored weights. */
            uint32_t packed_weights = *weight_groups;
            weight_groups++;

            uint32_t weights_01;
            uint32_t weights_23;
            uint32_t updated_voltages_01;
            uint32_t updated_voltages_23;

            /* Inline assembly layout:
             *   asm (instructions : outputs : inputs);
             * A name in %[brackets] refers to the operand declared below it.
             * "r" requests a register; "=r" declares a written output.
             * "=&r" also prevents that output from sharing an input register
             * because this two-instruction block writes it before finishing.
             *
             * Each .h shift acts INSIDE each 16-bit lane, with no bits crossing
             * between lanes. Left 8 then signed-right 8 extracts each lane's
             * low byte and sign-extends it, yielding [weight 0, weight 1]. */
            asm (
                "cv.sll.sci.h %[pair01], %[packed], 8\n\t"
                "cv.sra.sci.h %[pair01], %[pair01], 8"
                : [pair01] "=&r" (weights_01)
                : [packed] "r" (packed_weights)
            );

            /* Signed-right 8 extracts each lane's high byte instead:
             * the resulting pair contains [weight 2, weight 3]. */
            asm (
                "cv.sra.sci.h %[pair23], %[packed], 8"
                : [pair23] "=r" (weights_23)
                : [packed] "r" (packed_weights)
            );

            /* Add to the first two neuron voltages. Each cv.add.h performs
             * two separate 16-bit additions within one 32-bit register. */
            asm (
                "cv.add.h %[result], %[voltages], %[weight_pair]"
                : [result] "=r" (updated_voltages_01)
                : [voltages] "r" (voltage_pairs[0]),
                  [weight_pair] "r" (weights_01)
            );

            /* Add to the next two neuron voltages. */
            asm (
                "cv.add.h %[result], %[voltages], %[weight_pair]"
                : [result] "=r" (updated_voltages_23)
                : [voltages] "r" (voltage_pairs[1]),
                  [weight_pair] "r" (weights_23)
            );

            voltage_pairs[0] = updated_voltages_01;
            voltage_pairs[1] = updated_voltages_23;

            /* Advance by two 32-bit pairs: four 16-bit neuron voltages. */
            voltage_pairs += 2;
        }
#else
        /* Host-only equivalent using compiler vector types, so the same
         * arithmetic can be checked on the Mac without CORE-V instructions. */
        const unsigned_pair_t *weight_groups = (const unsigned_pair_t *)weight_row_start;
        unsigned_pair_t *voltage_pairs = (unsigned_pair_t *)neuron_voltages;

        for (int group = 0; group < neuron_count / 4; group++) {
            unsigned_pair_t packed_weights = *weight_groups;
            weight_groups++;

            unsigned_pair_t low_bytes_shifted = packed_weights << 8;
            signed_pair_t signed_low_bytes = (signed_pair_t)low_bytes_shifted;
            unsigned_pair_t weights_01 = (unsigned_pair_t)(signed_low_bytes >> 8);

            signed_pair_t signed_packed_weights = (signed_pair_t)packed_weights;
            unsigned_pair_t weights_23 = (unsigned_pair_t)(signed_packed_weights >> 8);

            voltage_pairs[0] += weights_01;
            voltage_pairs[1] += weights_23;
            voltage_pairs += 2;
        }
#endif
    }
}


#endif // SNN_IMPL == 1

#if SNN_IMPL == 2
/* CUSTOM_1 opcode 0x2B, funct3=5, funct7=0/1 selects low/high bytes.
 * Direct calls are proven safe by the range check. Batched calls start at
 * zero and add at most 256 int8 weights. Neither case activates saturation. */
static inline uint32_t snn_acc_lo(uint32_t v, uint32_t w4)
{
    asm (".insn r 0x2B, 5, 0, %0, %0, %1" : "+r"(v) : "r"(w4));
    return v;
}
static inline uint32_t snn_acc_hi(uint32_t v, uint32_t w4)
{
    asm (".insn r 0x2B, 5, 1, %0, %0, %1" : "+r"(v) : "r"(w4));
    return v;
}

static void accumulate_packed(int16_t *neuron_voltages, const int8_t *weights,
                       int neuron_count, const uint16_t *active_input_indices,
                       int active_input_count)
{
    for (int input = 0; input < active_input_count; input++) {
        const packed_word_t *row = (const packed_word_t *)(
            weights + active_input_indices[input] * neuron_count);
        packed_word_t *voltage_pairs = (packed_word_t *)neuron_voltages;
        for (int group = 0; group < neuron_count / 4; group++) {
            uint32_t packed_weights = *row++;
            voltage_pairs[0] = snn_acc_lo(voltage_pairs[0], packed_weights);
            voltage_pairs[1] = snn_acc_hi(voltage_pairs[1], packed_weights);
            voltage_pairs += 2;
        }
    }
}
#endif

#if SNN_IMPL == 2 || SNN_SIMD_BATCHED || SNN_SIMD_HYBRID
static void accumulate_batched(int16_t *neuron_voltages, const int8_t *weights,
                       int neuron_count, const uint16_t *active_input_indices,
                       int active_input_count)
{
    /* Large voltages stay in these wide totals, outside the packed additions. */
    int32_t voltage_totals[neuron_count];
    int16_t batch_sums[neuron_count] __attribute__((aligned(4)));

    for (int neuron = 0; neuron < neuron_count; neuron++) {
        voltage_totals[neuron] = neuron_voltages[neuron];
    }

    for (int batch_start = 0; batch_start < active_input_count; batch_start += 256) {
        int batch_size = active_input_count - batch_start;
        if (batch_size > 256) {
            batch_size = 256;
        }

        for (int neuron = 0; neuron < neuron_count; neuron++) {
            batch_sums[neuron] = 0;
        }

        /* Every prefix sum fits: 256*(-128) = -32768; 256*127 = 32512.
         * No voltage is added here, and no decay, firing, or clamping occurs
         * between batches. All batches belong to ONE inference timestep. */
        const uint16_t *batch_inputs = active_input_indices + batch_start;
        accumulate_packed(batch_sums, weights, neuron_count, batch_inputs, batch_size);

        /* Reading int16_t sign-extends each lane to int32_t before addition. */
        for (int neuron = 0; neuron < neuron_count; neuron++) {
            voltage_totals[neuron] += batch_sums[neuron];
        }
    }

    /* Clamp only once, after every batch has contributed. */
    for (int neuron = 0; neuron < neuron_count; neuron++) {
        neuron_voltages[neuron] = saturate16(voltage_totals[neuron]);
    }
}
#endif

/* Choose separately for every layer, on every inference timestep. The check
 * proves whether ALL intermediate direct additions fit into signed 16 bits.
 * An unsafe bound means "not proven safe", not necessarily actual overflow. */
static void accumulate(int16_t *neuron_voltages, const int8_t *weights,
                       int neuron_count, const uint16_t *active_input_indices,
                       int active_input_count)
{
#if SNN_IMPL == 2 || SNN_SIMD_HYBRID
    if (!needs_wide_accumulation(neuron_voltages, neuron_count, active_input_count)) {
        COUNT_PATH(direct_accumulations);
        accumulate_packed(neuron_voltages, weights, neuron_count,
                          active_input_indices, active_input_count);
        return;
    }
    COUNT_PATH(batched_accumulations);
    accumulate_batched(neuron_voltages, weights, neuron_count,
                       active_input_indices, active_input_count);
#elif SNN_SIMD_BATCHED
    COUNT_PATH(batched_accumulations);
    accumulate_batched(neuron_voltages, weights, neuron_count,
                       active_input_indices, active_input_count);
#else
    if (needs_wide_accumulation(neuron_voltages, neuron_count, active_input_count)) {
        COUNT_PATH(wide_accumulations);
        accumulate_wide(neuron_voltages, weights, neuron_count,
                        active_input_indices, active_input_count);
        return;
    }
    COUNT_PATH(direct_accumulations);
    accumulate_packed(neuron_voltages, weights, neuron_count,
                      active_input_indices, active_input_count);
#endif
}

#else
#error "SNN_IMPL must be 0, 1 or 2"
#endif

/* ------------------------------------------------------------------- fire */
static int fire(int16_t *v, int n, int32_t th, uint16_t *out)
{
    int m = 0;
    for (int j = 0; j < n; j++) {
        if (v[j] > th) {                          /* strictly greater, as in training */
            v[j] = (int16_t)(v[j] - th);          /* reset by subtraction */
            out[m++] = (uint16_t)j;
        }
    }
    return m;
}

/* ------------------------------------------------------ spike list / bitmap */
static int build_spike_list(snn_state_t *s, const uint16_t *ev, int n_ev)
{
    int n = 0;
    for (int i = 0; i < n_ev; i++) {
        /* N-MNIST uses a 34 by 34 grid, while a 6-bit x or y field can reach
         * 63. Reject off-grid events before indexing so they cannot run past
         * the bitmap or the weight rows. The grid size is not a power of two,
         * so a mask cannot replace this range check. */
        uint32_t e    = ev[i];
        if (!(EV_X(e) < 34 && EV_Y(e) < 34)) continue;
        uint32_t idx  = EV_P(e) * (34 * 34) + EV_Y(e) * 34 + EV_X(e);
        uint32_t word = idx >> 5;
        uint32_t bit  = 1u << (idx & 31);
        if ((s->bitmap[word] & bit) == 0) {       /* first time this step */
            s->bitmap[word] |= bit;
            s->spike_list[n++] = (uint16_t)idx;
        }
    }
    return n;
}

static void clear_bitmap(snn_state_t *s, int n)
{
    if (n > BITMAP_WORDS) {
        for (int w = 0; w < BITMAP_WORDS; w++) s->bitmap[w] = 0;
    } else {
        for (int k = 0; k < n; k++) s->bitmap[s->spike_list[k] >> 5] = 0;
    }
}

/* ------------------------------------------------------------- public API */
void snn_reset(snn_state_t *s)
{
    for (int j = 0; j < N_HID; j++)        s->v1[j] = 0;
    for (int j = 0; j < N_OUT_PAD; j++)    s->v2[j] = 0;
    for (int w = 0; w < BITMAP_WORDS; w++) s->bitmap[w] = 0;
    for (int j = 0; j < N_OUT; j++)        s->counts[j] = 0;
    s->last_step = 0;
}

/* Process one active step. The code below uses plain unsigned 32-bit
 * subtraction of the step counter. That is safe for the 32-bit counter: when
 * the timer wraps, the unsigned difference still gives the small forward gap
 * between the current and previous step. */
void snn_process_step(snn_state_t *s, uint32_t step, const uint16_t *events, int n_events)
{
#if SNN_PROFILE
    uint32_t profile_start;
    snn_profile.calls++;
#endif
    uint32_t N = step - s->last_step;
    s->last_step = step;

    PROFILE_BEGIN();
    int n_in = build_spike_list(s, events, n_events);
    PROFILE_END(SNN_PHASE_INPUTS);

    PROFILE_BEGIN();
    decay(s->v1, N_HID, N);
    PROFILE_END(SNN_PHASE_DECAY_HIDDEN);
    PROFILE_BEGIN();
    decay(s->v2, N_OUT_PAD, N);
    PROFILE_END(SNN_PHASE_DECAY_OUTPUT);

    PROFILE_BEGIN();
    accumulate(s->v1, W1, N_HID, s->spike_list, n_in);
    PROFILE_END(SNN_PHASE_ACCUMULATE_HIDDEN);
    PROFILE_BEGIN();
    int n_hid = fire(s->v1, N_HID, TH1, s->hid_list);
    PROFILE_END(SNN_PHASE_FIRE_HIDDEN);

    PROFILE_BEGIN();
    accumulate(s->v2, W2, N_OUT_PAD, s->hid_list, n_hid);
    PROFILE_END(SNN_PHASE_ACCUMULATE_OUTPUT);
    uint16_t out[N_OUT];
    PROFILE_BEGIN();
    int n_out = fire(s->v2, N_OUT, TH2, out);
    for (int i = 0; i < n_out; i++) s->counts[out[i]]++;
    PROFILE_END(SNN_PHASE_FIRE_COUNT_OUTPUT);

    PROFILE_BEGIN();
    clear_bitmap(s, n_in);
    PROFILE_END(SNN_PHASE_CLEAR_BITMAP);
}

int snn_predict(const snn_state_t *s)
{
    int best = 0;
    for (int j = 1; j < N_OUT; j++)
        if (s->counts[j] > s->counts[best]) best = j;
    return best;
}

/* Test-only entry points exercise the same helpers used by inference. */
#ifdef SNN_TEST
void snn_test_decay(int16_t *v, int n, uint32_t steps) { decay(v, n, steps); }
void snn_test_accumulate(int16_t *v, const int8_t *w, int width,
                         const uint16_t *indices, int n)
{ accumulate(v, w, width, indices, n); }
int snn_test_fire(int16_t *v, int n, int32_t threshold, uint16_t *spikes)
{ return fire(v, n, threshold, spikes); }
int snn_test_lif(int16_t *v, int32_t input, int32_t threshold)
{
    uint16_t spike;
    *v = saturate16((int32_t)*v + input);
    return fire(v, 1, threshold, &spike);
}
#endif
