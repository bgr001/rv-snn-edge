/* DVS replay harness for the h96 model.
 *
 * Build with -DSNN_DVS_TEST to replay vectors/generated/snn_dvs_vectors.h.
 * Build with -DSNN_RECORDED_TEST against an N-MNIST vector header on the
 * include path. The supported 16-bit N-MNIST run lives in hw/custom_isa/sw;
 * this directory only compiles that mode as a portability check.
 */
#include "snn.h"
#ifdef SNN_DVS_TEST
#include "snn_dvs_vectors.h"
#elif defined(SNN_RECORDED_TEST)
#include "snn_nmnist_vectors.h"
#else
#error "Build with -DSNN_DVS_TEST or -DSNN_RECORDED_TEST"
#endif
#ifndef SNN_TEST
#error "Build with -DSNN_TEST"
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

/* Directed checks on the shared 16-bit runtime. They run before the vector
 * replay, so a decay or counter regression fails even when the header is
 * missing a boundary case. */
static void runtime_directed(void)
{
    unsigned before = failures;
    snn_state_t s;
    snn_reset(&s);
    s.v1[0] = 100;
    s.v2[0] = -100;
    s.last_step = 5;
    snn_process_step(&s, 5, 0, 0);
    check(s.v1[0] == 100 && s.v2[0] == -100, "zero gap", 0);

    snn_reset(&s);
    s.v1[0] = 32767;
    snn_process_step(&s, NMAX - 3, 0, 0);
    check(s.v1[0] == 1, "decay table end", 0);

    snn_reset(&s);
    s.v1[0] = 32767;
    snn_process_step(&s, NMAX, 0, 0);
    check(s.v1[0] == 0, "fully decayed", 0);

    snn_reset(&s);
    s.v2[0] = TH2 + 1000;
    s.counts[0] = 255;
    s.last_step = 9;
    snn_process_step(&s, 9, 0, 0);
    check(s.counts[0] == 255, "counter cap", 0);
    summary("Runtime semantics", before, 4);
}

/* Each sample is a recorded digit. All variants see identical event groups and
 * start from zero state. Matching the reference and recognizing the digit are
 * separate results: a wrong prediction can still be calculated correctly. */
static void recorded_tests(void)
{
    unsigned before = failures;
    unsigned old_checks = checks;
    unsigned total_cycles = 0;
    unsigned correct_predictions = 0;
    /* Read the vector header's own row widths and reject a header whose
     * geometry differs from this build. The DVS header matches N_HID and
     * N_OUT_PAD. A 16-bit N-MNIST header has 64 hidden lanes and 10 real
     * classes, so it is a compile check only in this directory. */
    const unsigned v1_cols = (unsigned)(sizeof(NM_V1[0]) / sizeof(NM_V1[0][0]));
    const unsigned v2_cols = (unsigned)(sizeof(NM_V2[0]) / sizeof(NM_V2[0][0]));
    const unsigned cnt_cols = (unsigned)(sizeof(NM_COUNTS[0]) / sizeof(NM_COUNTS[0][0]));

    if (v1_cols != N_HID || v2_cols != N_OUT_PAD || cnt_cols != N_OUT) {
        text("FAIL recorded vector geometry V1="); number(v1_cols);
        text(" V2="); number(v2_cols); text(" counts="); number(cnt_cols);
        text(" does not match this build V1="); number(N_HID);
        text(" V2="); number(N_OUT_PAD); text(" counts="); number(N_OUT);
        text("\n");
        check(0, "recorded vector geometry", 0);
        return;
    }

    /* A header with no samples would otherwise pass every loop and report a
     * clean run. The header also declares its own step total twice, once as the
     * last NM_START entry and once as the length of NM_STEP; require them to
     * agree before replaying anything. */
    const unsigned header_steps = (unsigned)(sizeof(NM_STEP) / sizeof(NM_STEP[0]));
    const unsigned declared_steps = NM_START[NM_SAMPLES];
    if (NM_SAMPLES == 0 || declared_steps != header_steps) {
        text("FAIL recorded vector totals: samples="); number(NM_SAMPLES);
        text(" declared steps="); number(declared_steps);
        text(" header steps="); number(header_steps); text("\n");
        check(0, "recorded vector totals", 0);
        return;
    }

    unsigned replayed_steps = 0;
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
            raw_events += event_count;

            int ok = snn_predict(&state) == NM_PRED[step_index];
            for (unsigned neuron = 0; neuron < N_HID && neuron < v1_cols; neuron++) {
                if (state.v1[neuron] != NM_V1[step_index][neuron]) ok = 0;
            }
            /* Compare every stored V2 lane, including the padding lane. The
             * geometry check above guarantees v2_cols == N_OUT_PAD. */
            for (unsigned neuron = 0; neuron < v2_cols; neuron++) {
                if (state.v2[neuron] != NM_V2[step_index][neuron]) ok = 0;
            }
            for (unsigned neuron = 0; neuron < N_OUT && neuron < cnt_cols; neuron++) {
                if (state.counts[neuron] != NM_COUNTS[step_index][neuron]) ok = 0;
            }
            for (unsigned word = 0; word < BITMAP_WORDS; word++) {
                if (state.bitmap[word] != 0) ok = 0;
            }
            check(ok, "recorded active step", step_index);
            replayed_steps++;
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
        };
        for (unsigned phase = 0; phase < SNN_PHASE_COUNT; phase++) {
            text("  "); text(names[phase]); text(": ");
            number(snn_profile.cycles[phase]); text(" cycles\n");
        }
#endif
    }
    if (replayed_steps != header_steps) {
        text("FAIL replayed steps "); number(replayed_steps);
        text(" differ from header total "); number(header_steps); text("\n");
        check(0, "replayed step total", 0);
    }
    summary("Recorded DVS active steps", before, checks-old_checks);
    text("Recorded classification correct: "); number(correct_predictions);
    text(" / "); number(NM_SAMPLES); text("\n");
    text("Recorded inference cycles (host = 0): "); number(total_cycles); text("\n");
}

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
#if SNN_IMPL == 2
    text("Custom hybrid mode: custom instructions directly / in 256-input batches\n");
#endif
#if SNN_PROFILE
    text("Phase profiling ENABLED: cycle totals include instrumentation overhead.\n");
#else
    text("Phase profiling disabled: inference timing excludes phase instrumentation.\n");
#endif
    runtime_directed();
    recorded_tests();
    text("TOTAL: "); number(checks-failures); text(" / "); number(checks); text(" passed\n");
    text(failures ? "SNN TEST FAIL\n" : "SNN TEST PASS\n");
    return failures ? 1 : 0;
}
