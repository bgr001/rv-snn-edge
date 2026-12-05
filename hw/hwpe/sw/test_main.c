/* Tests for supplied headers plus selectable synthetic or recorded inputs.
 * Full-network expectations come from an independent Python integer reference.
 * A small recorded subset is not a whole-dataset accuracy benchmark. */
#include "snn.h"
#include "snn_testvec.h"
#ifdef SNN_RECORDED_TEST
#include "snn_nmnist_vectors.h"
#else
#include "snn_smoke_vectors.h"
#endif
#ifndef SNN_TEST
#error "Build with -DSNN_TEST, or use run_tests.py"
#endif
#ifndef __riscv
#include <stdio.h>
#endif
static unsigned failures, checks;
static snn_state_t state;
static void character(char c)
{
#ifdef __riscv
    *(volatile unsigned *)0x10000000u = (unsigned char)c;
#else
    putchar(c);
#endif
}
static void text(const char *s) { while (*s) character(*s++); }
static void number(unsigned n)
{
    char digits[10]; unsigned len = 0;
    do { digits[len++] = (char)('0' + n % 10); n /= 10; } while (n);
    while (len) character(digits[--len]);
}
static unsigned cycles(void)
{
#ifdef __riscv
    unsigned n; asm volatile ("csrr %0, mcycle" : "=r"(n) : : "memory"); return n;
#else
    return 0;
#endif
}
#if SNN_PROFILE
static void print_profile_paths(void)
{
    text("  Accumulation paths: direct="); number(snn_profile.direct_accumulations);
    text(" batched="); number(snn_profile.batched_accumulations);
    text(" scalar_wide="); number(snn_profile.wide_accumulations); text("\n");
}
#endif
static void check(int ok, const char *group, unsigned index)
{
    checks++;
    if (!ok) {
        failures++;
        text("FAIL "); text(group); text(" case/step "); number(index); text("\n");
    }
}
static void summary(const char *name, unsigned before, unsigned count)
{
    text(name); text(": "); number(count - (failures-before));
    text(" / "); number(count); text(" passed\n");
}
static void component_tests(void)
{
    unsigned before = failures;
    for (unsigned i = 0; i < TV_DECAY_N_CASES; i++) {
        int16_t v = TV_DECAY_V[i];
        snn_test_decay(&v, 1, TV_DECAY_N[i]);
        check(v == TV_DECAY_OUT[i], "decay", i);
    }
    summary("Supplied decay", before, TV_DECAY_N_CASES);
    before = failures;
    for (unsigned i = 0; i < TV_LIF_N_CASES; i++) {
        int16_t v = TV_LIF_V[i];
        int fired = snn_test_lif(&v, TV_LIF_I[i], TV_LIF_THSEL[i] ? TH2 : TH1);
        check(v == TV_LIF_VOUT[i] && fired == TV_LIF_S[i], "LIF", i);
    }
    summary("Supplied neuron update", before, TV_LIF_N_CASES);
    before = failures;
    for (unsigned c = 0; c < TV_DOT_W1_CASES; c++) {
        int16_t v[N_HID] = {0}; int ok = 1;
        snn_test_accumulate(v, W1, N_HID, &TV_DOT1_IDX[c*TV_DOT_K], TV_DOT_K);
        for (unsigned j = 0; j < N_HID; j++)
            if (v[j] != TV_DOT1_IOUT[c*N_HID+j]) ok = 0;
        check(ok, "W1", c);
    }
    for (unsigned c = 0; c < TV_DOT_W2_CASES; c++) {
        int16_t v[N_OUT_PAD] = {0}; uint16_t indices[TV_DOT_K]; int ok = 1;
        for (unsigned k = 0; k < TV_DOT_K; k++) indices[k] = TV_DOT2_IDX[c*TV_DOT_K+k];
        snn_test_accumulate(v, W2, N_OUT_PAD, indices, TV_DOT_K);
        for (unsigned j = 0; j < N_OUT; j++)
            if (v[j] != TV_DOT2_IOUT[c*N_OUT+j]) ok = 0;
        check(ok, "W2", c);
    }
    summary("Supplied weight sums", before, TV_DOT_W1_CASES + TV_DOT_W2_CASES);
    before = failures;
    /* Opposite signs: clamp after the full sum, not after each individual weight. */
    const int8_t weights[8] __attribute__((aligned(4))) = {10,-10,10,-10,-10,10,10,-10};
    const uint16_t indices[2] = {0,1};
    int16_t v[4] __attribute__((aligned(4))) = {32760,32760,-32760,-32760};
    snn_test_accumulate(v, weights, 4, indices, 2);
    check(v[0] == 32760 && v[1] == 32767 && v[2] == -32760 && v[3] == -32768,
          "sum then saturate", 0);
    summary("Accumulation overflow regression", before, 1);

    /* Verify exact lane limits, repeated full batches, and cancellation ACROSS
     * a batch boundary. Only the 512-input case changes signs after input 256;
     * the other cases keep one sign to exercise worst-case partial sums. */
    before = failures;
    const int8_t boundary_weights[8] __attribute__((aligned(4))) = {
        127, 127, -128, -128,   /* natural neuron weights: 127,-128,127,-128 */
        -128, -128, 127, 127    /* natural neuron weights: -128,127,-128,127 */
    };
    uint16_t boundary_inputs[513];
    const unsigned lengths[6] = {0, 255, 256, 257, 512, 513};
    const int16_t initial_voltages[4] = {32760, -32760, 1000, -1000};
    for (unsigned test = 0; test < 6; test++) {
        int16_t voltages[4] __attribute__((aligned(4)));
        for (unsigned neuron = 0; neuron < 4; neuron++) {
            voltages[neuron] = initial_voltages[neuron];
        }
        unsigned first_row_count = lengths[test] == 512 ? 256 : lengths[test];
        unsigned second_row_count = lengths[test] - first_row_count;
        for (unsigned i = 0; i < lengths[test]; i++) {
            boundary_inputs[i] = i < first_row_count ? 0 : 1;
        }
        snn_test_accumulate(voltages, boundary_weights, 4, boundary_inputs, (int)lengths[test]);
        int ok = 1;
        for (unsigned neuron = 0; neuron < 4; neuron++) {
            int first_weight = neuron % 2 == 0 ? 127 : -128;
            int second_weight = neuron % 2 == 0 ? -128 : 127;
            int32_t expected = initial_voltages[neuron]
                + (int32_t)first_row_count * first_weight
                + (int32_t)second_row_count * second_weight;
            if (expected > 32767) expected = 32767;
            if (expected < -32768) expected = -32768;
            if (voltages[neuron] != expected) ok = 0;
        }
        check(ok, "batch boundary and cancellation", lengths[test]);
    }
    summary("Batch boundary regressions", before, 6);
#if SNN_IMPL == 2 && SNN_PROFILE && !SNN_HWPE
    /* Verify the requested policy, not just equal arithmetic results. */
    before = failures;
    int16_t safe_voltages[4] __attribute__((aligned(4))) = {0};
    uint16_t one_input = 0;
    unsigned direct_before = snn_profile.direct_accumulations;
    unsigned batched_before = snn_profile.batched_accumulations;
    unsigned wide_before = snn_profile.wide_accumulations;
    snn_test_accumulate(safe_voltages, boundary_weights, 4, &one_input, 1);
    check(safe_voltages[0] == 127 && safe_voltages[1] == -128 &&
          safe_voltages[2] == 127 && safe_voltages[3] == -128 &&
          snn_profile.direct_accumulations == direct_before + 1 &&
          snn_profile.batched_accumulations == batched_before &&
          snn_profile.wide_accumulations == wide_before,
          "custom hybrid direct custom instructions", 0);

    int16_t unsafe_voltages[4] __attribute__((aligned(4))) = {32760, -32760, 1000, -1000};
    for (unsigned i = 0; i < 512; i++) boundary_inputs[i] = i < 256 ? 0 : 1;
    direct_before = snn_profile.direct_accumulations;
    snn_test_accumulate(unsafe_voltages, boundary_weights, 4, boundary_inputs, 512);
    check(unsafe_voltages[0] == 32504 && unsafe_voltages[1] == -32768 &&
          unsafe_voltages[2] == 744 && unsafe_voltages[3] == -1256 &&
          snn_profile.direct_accumulations == direct_before &&
          snn_profile.batched_accumulations == batched_before + 1 &&
          snn_profile.wide_accumulations == wide_before,
          "custom hybrid batches and cancellation", 0);
    summary("Custom hybrid routing", before, 2);
#endif
}
/* Output-layer-only replay, driven by provided hidden spikes. These supplied
 * traces are clock-driven: decay once every step, including silent steps. */
static void replay_output(unsigned n, const uint32_t spikes[][2],
                          const int16_t expected_v[][N_OUT], const uint16_t *masks,
                          const int32_t *expected_counts)
{
    int16_t v[N_OUT_PAD] = {0}; unsigned counts[N_OUT] = {0};
    for (unsigned t = 0; t < n; t++) {
        uint16_t hidden[N_HID], fired[N_OUT]; int nh = 0, ok = 1;
        for (unsigned j = 0; j < N_HID; j++)
            if ((spikes[t][j/32] >> (j%32)) & 1u) hidden[nh++] = (uint16_t)j;
        snn_test_decay(v, N_OUT_PAD, 1);
        snn_test_accumulate(v, W2, N_OUT_PAD, hidden, nh);
        int nf = snn_test_fire(v, N_OUT, TH2, fired);
        unsigned mask = 0;
        for (int j = 0; j < nf; j++) { mask |= 1u << fired[j]; counts[fired[j]]++; }
        for (unsigned j = 0; j < N_OUT; j++) if (v[j] != expected_v[t][j]) ok = 0;
        check(ok && mask == masks[t], "output trace", t);
    }
    int ok = 1;
    for (unsigned j = 0; j < N_OUT; j++) if (counts[j] != (unsigned)expected_counts[j]) ok = 0;
    check(ok, "output counts", n);
}
#ifndef SNN_RECORDED_TEST
static void synthetic_tests(void)
{
    unsigned before = failures, old_checks = checks, total_cycles = 0;
    for (unsigned c = 0; c < SM_CASES; c++) {
        unsigned sequence_cycles = 0, event_count = 0;
#if SNN_PROFILE
        snn_profile_reset();
#endif
        snn_reset(&state);
        for (unsigned j = 0; j < N_HID; j++) state.v1[j] = SM_INIT1[c][j];
        for (unsigned j = 0; j < N_OUT; j++) state.v2[j] = SM_INIT2[c][j];
#if SNN_HWPE
        snn_hwpe_load_initial_state(&state);
#endif
        for (unsigned k = SM_START[c]; k < SM_START[c+1]; k++) {
            unsigned start = cycles();
            snn_process_step(&state, SM_STEP[k], &SM_EVENTS[SM_OFF[k]],
                             (int)(SM_OFF[k+1]-SM_OFF[k]));
            unsigned elapsed = cycles() - start;
#if SNN_HWPE
            snn_hwpe_collect_state(&state);
#endif
            sequence_cycles += elapsed;
            event_count += SM_OFF[k+1] - SM_OFF[k];
            int ok = snn_predict(&state) == SM_PRED[k];
            for (unsigned j = 0; j < N_HID; j++) if (state.v1[j] != SM_V1[k][j]) ok = 0;
            for (unsigned j = 0; j < N_OUT; j++)
                if (state.v2[j] != SM_V2[k][j] || state.counts[j] != SM_COUNTS[k][j]) ok = 0;
            for (unsigned j = 0; j < BITMAP_WORDS; j++) if (state.bitmap[j] != 0) ok = 0;
            check(ok, "synthetic full network", k);
        }
        total_cycles += sequence_cycles;
        text("Sequence "); number(c+1);
        text(": raw events="); number(event_count);
        text(" active timesteps="); number(SM_START[c+1]-SM_START[c]);
        text(" inference cycles="); number(sequence_cycles); text("\n");
#if SNN_PROFILE
        static const char *const names[SNN_PHASE_COUNT] = {
            "input filtering", "hidden decay", "output decay", "hidden accumulation",
            "hidden firing", "output accumulation", "output firing/counting", "bitmap clearing"
#if SNN_HWPE
            , "HWPE job setup", "HWPE wait", "HWPE result readback"
#endif
        };
        text("  Profiled calls: "); number(snn_profile.calls); text("\n");
        print_profile_paths();
        for (unsigned phase = 0; phase < SNN_PHASE_COUNT; phase++) {
            text("  "); text(names[phase]); text(": ");
            number(snn_profile.cycles[phase]); text(" cycles\n");
        }
#endif
    }
    summary("Synthetic full-network steps", before, checks-old_checks);
    text("Synthetic inference cycles (host = 0): "); number(total_cycles); text("\n");
}
#else
/* Each sample is a recorded digit. All variants see identical event groups and
 * start from zero state. Matching the reference and recognizing the digit are
 * separate results: a wrong prediction can still be calculated correctly. */
static void recorded_tests(void)
{
    unsigned before = failures;
    unsigned old_checks = checks;
    unsigned total_cycles = 0;
    unsigned correct_predictions = 0;

    for (unsigned sample = 0; sample < NM_SAMPLES; sample++) {
        snn_reset(&state);
        unsigned sample_cycles = 0;
        unsigned raw_events = 0;
        unsigned sample_failures = failures;
#if SNN_PROFILE
        snn_profile_reset();
#endif
        for (unsigned step_index = NM_START[sample]; step_index < NM_START[sample+1]; step_index++) {
            unsigned event_start = NM_OFF[step_index];
            unsigned event_count = NM_OFF[step_index+1] - event_start;
            unsigned start_cycles = cycles();
            snn_process_step(&state, NM_STEP[step_index], &NM_EVENTS[event_start], (int)event_count);
            sample_cycles += cycles() - start_cycles;
#if SNN_HWPE
            snn_hwpe_collect_state(&state);
#endif
            raw_events += event_count;

            int ok = snn_predict(&state) == NM_PRED[step_index];
            for (unsigned neuron = 0; neuron < N_HID; neuron++) {
                if (state.v1[neuron] != NM_V1[step_index][neuron]) ok = 0;
            }
            /* NM_V2 stores the full padded width, so compare all twelve lanes.
             * Only the real classes carry counters. */
            for (unsigned neuron = 0; neuron < N_OUT_PAD; neuron++) {
                if (state.v2[neuron] != NM_V2[step_index][neuron]) ok = 0;
            }
            for (unsigned neuron = 0; neuron < N_OUT; neuron++) {
                if (state.counts[neuron] != NM_COUNTS[step_index][neuron]) ok = 0;
            }
            for (unsigned word = 0; word < BITMAP_WORDS; word++) {
                if (state.bitmap[word] != 0) ok = 0;
            }
            check(ok, "recorded N-MNIST state", step_index);
        }
        unsigned prediction = (unsigned)snn_predict(&state);
        if (prediction == NM_LABEL[sample]) correct_predictions++;
        total_cycles += sample_cycles;

        text("Recording "); number(sample+1);
        text(": label="); number(NM_LABEL[sample]);
        text(" pred="); number(prediction);
        text(" raw events="); number(raw_events);
        text(" active timesteps="); number(NM_START[sample+1]-NM_START[sample]);
        text(" inference cycles="); number(sample_cycles);
        text(failures == sample_failures ? " MATCH\n" : " MISMATCH\n");
#if SNN_PROFILE
        print_profile_paths();
        static const char *const names[SNN_PHASE_COUNT] = {
            "input filtering", "hidden decay", "output decay", "hidden accumulation",
            "hidden firing", "output accumulation", "output firing/counting", "bitmap clearing"
#if SNN_HWPE
            , "HWPE job setup", "HWPE wait", "HWPE result readback"
#endif
        };
        for (unsigned phase = 0; phase < SNN_PHASE_COUNT; phase++) {
            text("  "); text(names[phase]); text(": ");
            number(snn_profile.cycles[phase]); text(" cycles\n");
        }
#endif
    }
    summary("Recorded N-MNIST active steps", before, checks-old_checks);
    text("Recorded classification correct: "); number(correct_predictions);
    text(" / "); number(NM_SAMPLES); text("\n");
    text("Recorded inference cycles (host = 0): "); number(total_cycles); text("\n");
}
#endif
int main(void)
{
#ifdef __riscv
    asm volatile ("csrw 0x320, zero");
#endif
    text("SNN supplied-vector tests; SNN_IMPL="); number(SNN_IMPL); text("\n");
#if SNN_IMPL == 1
#if SNN_SIMD_HYBRID
    text("SIMD mode: dynamic direct/batched selection\n");
#else
    text(SNN_SIMD_BATCHED ? "SIMD mode: 256-input batches\n" : "SIMD mode: guarded direct accumulation\n");
#endif
#endif
#if SNN_HWPE
    text("HWPE offload: CPU filtering, real MMIO setup, polling, and result readback\n");
#elif SNN_IMPL == 2
    text("Custom hybrid mode: custom instructions directly / in 256-input batches\n");
#endif
#if SNN_PROFILE
    text("Phase profiling ENABLED: cycle totals include instrumentation overhead.\n");
#else
    text("Phase profiling disabled: inference timing excludes phase instrumentation.\n");
#endif
    component_tests();
    unsigned before = failures, old_checks = checks;
#define REPLAY(s) replay_output(TV_S##s##_T, TV_S##s##_S1, TV_S##s##_V2, TV_S##s##_S2, TV_S##s##_CNT)
    REPLAY(0); REPLAY(1); REPLAY(2); REPLAY(3);
    summary("Supplied output-layer replay", before, checks-old_checks);
#ifdef SNN_RECORDED_TEST
    recorded_tests();
#else
    synthetic_tests();
#endif
    text("TOTAL: "); number(checks-failures); text(" / "); number(checks); text(" passed\n");
    text(failures ? "SNN TEST FAIL\n" : "SNN TEST PASS\n");
    return failures ? 1 : 0;
}
