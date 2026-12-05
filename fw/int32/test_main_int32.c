#include <stdio.h>
#include <stdint.h>
#include "snn_int32.h"
#include "snn_dvs_vectors_int32.h"

static snn_state_t state;

static int predict(void)
{
    int best = 0;
    for (int j = 1; j < N_OUT; j++)
        if (state.counts[j] > state.counts[best]) best = j;
    return best;
}

/* The padding output lane is accumulated but never thresholded or counted. */
static int padding_directed(void)
{
    snn_state_t s;
    int32_t kept = TH2 + 1000;
    snn_reset(&s);
    s.v2[N_OUT_PAD - 1] = kept;
    s.last_step = 7;
    snn_process_step(&s, 7, 0, 0);
    if (s.v2[N_OUT_PAD - 1] != kept) {
        printf("FAIL padding lane was thresholded: %ld expected %ld\n",
               (long)s.v2[N_OUT_PAD - 1], (long)kept);
        return 1;
    }
    return 0;
}

/* A step that repeats the previous timestep has a zero gap and must not decay.
 * The initial voltage is below the threshold, so only the decay can change it. */
static int gap_zero_directed(void)
{
    snn_state_t s;
    snn_reset(&s);
    s.v1[0] = 100;
    s.v2[0] = -100;
    s.last_step = 5;
    snn_process_step(&s, 5, 0, 0);
    if (s.v1[0] != 100 || s.v2[0] != -100) {
        printf("FAIL zero gap decayed V1[0]=%ld V2[0]=%ld\n",
               (long)s.v1[0], (long)s.v2[0]);
        return 1;
    }
    return 0;
}

/* The decay table ends at NMAX. A gap of NMAX - 3 still decays to one, while a
 * gap of NMAX clears the voltage. An off-by-four cutoff reads zero too early. */
static int nmax_directed(void)
{
    snn_state_t s;
    snn_reset(&s);
    s.v1[0] = 32767;
    snn_process_step(&s, NMAX - 3, 0, 0);
    if (s.v1[0] != 1) {
        printf("FAIL gap NMAX-3 gave V1[0]=%ld expected 1\n",
               (long)s.v1[0]);
        return 1;
    }
    snn_reset(&s);
    s.v1[0] = 32767;
    snn_process_step(&s, NMAX, 0, 0);
    if (s.v1[0] != 0) {
        printf("FAIL gap NMAX gave V1[0]=%ld expected 0\n", (long)s.v1[0]);
        return 1;
    }
    return 0;
}

/* The 8-bit output counter saturates at 255. */
static int counter_cap_directed(void)
{
    snn_state_t s;
    snn_reset(&s);
    s.v2[0] = TH2 + 1000;
    s.counts[0] = 255;
    s.last_step = 9;
    snn_process_step(&s, 9, 0, 0);
    if (s.counts[0] != 255) {
        printf("FAIL counter cap left counts[0]=%lu expected 255\n",
               (unsigned long)s.counts[0]);
        return 1;
    }
    return 0;
}

/* Duplicate events in one step must collapse through the bitmap. */
static int duplicate_directed(void)
{
    const uint16_t one[1] = {0};
    const uint16_t repeated[3] = {0, 0, 0};
    snn_state_t a, b;
    snn_reset(&a);
    snn_reset(&b);
    a.last_step = b.last_step = 3;
    snn_process_step(&a, 3, one, 1);
    snn_process_step(&b, 3, repeated, 3);
    for (int j = 0; j < N_HID; j++)
        if (a.v1[j] != b.v1[j]) {
            printf("FAIL duplicate events changed V1[%d]: %ld vs %ld\n",
                   j, (long)a.v1[j], (long)b.v1[j]);
            return 1;
        }
    for (int j = 0; j < N_OUT_PAD; j++)
        if (a.v2[j] != b.v2[j]) {
            printf("FAIL duplicate events changed V2[%d]\n", j);
            return 1;
        }
    for (int j = 0; j < N_OUT; j++)
        if (a.counts[j] != b.counts[j]) {
            printf("FAIL duplicate events changed counts[%d]\n", j);
            return 1;
        }
    return 0;
}

int main(void)
{
    unsigned long checks = 0, failures = 0, correct = 0;
    unsigned long samples_seen = 0, steps_seen = 0;
    unsigned long direct_failures = 0;

    direct_failures += (unsigned long)gap_zero_directed();
    direct_failures += (unsigned long)nmax_directed();
    direct_failures += (unsigned long)counter_cap_directed();
    direct_failures += (unsigned long)padding_directed();
    direct_failures += (unsigned long)duplicate_directed();

    for (int s = 0; s < NM_SAMPLES; s++) {
        samples_seen++;
        snn_reset(&state);
        for (uint32_t k = NM_START[s]; k < NM_START[s + 1]; k++) {
            steps_seen++;
            snn_process_step(&state, NM_STEP[k],
                             &NM_EVENTS[NM_OFF[k]],
                             NM_OFF[k + 1] - NM_OFF[k]);
            for (int j = 0; j < N_HID; j++) {
                checks++;
                if (state.v1[j] != NM_V1[k][j]) failures++;
            }
            for (int j = 0; j < N_OUT_PAD; j++) {
                checks++;
                if (state.v2[j] != NM_V2[k][j]) failures++;
            }
            for (int j = 0; j < N_OUT; j++) {
                checks++;
                if (state.counts[j] != NM_COUNTS[k][j]) failures++;
            }
            checks++;
            if (predict() != NM_PRED[k]) failures++;
        }
        if (predict() == NM_LABEL[s]) correct++;
    }

    /* The vector header fixes how many samples, steps and per-step checks the
     * replay must exercise. A truncated or empty header fails here instead of
     * passing with zero checks. */
    const unsigned long expected_samples = NM_SAMPLES;
    const unsigned long expected_steps = NM_START[NM_SAMPLES];
    const unsigned long checks_per_step = N_HID + N_OUT_PAD + N_OUT + 1;
    const unsigned long expected_checks = expected_steps * checks_per_step;

    printf("samples %lu / %lu, steps %lu / %lu, checks %lu / %lu\n",
           samples_seen, expected_samples, steps_seen, expected_steps,
           checks, expected_checks);
    if (samples_seen != expected_samples || steps_seen != expected_steps ||
        checks != expected_checks) {
        printf("INT32 C TEST FAIL: replay invariant not exercised\n");
        return 1;
    }

    printf("directed cases %lu failures\n", direct_failures);
    printf("checks %lu / %lu passed\n", checks - failures, checks);
    printf("classification %lu / %lu correct\n", (unsigned long)correct,
           (unsigned long)NM_SAMPLES);
    printf((failures || direct_failures) ? "INT32 C TEST FAIL\n"
                                         : "INT32 C TEST PASS\n");
    return (failures || direct_failures || correct != NM_SAMPLES) ? 1 : 0;
}
