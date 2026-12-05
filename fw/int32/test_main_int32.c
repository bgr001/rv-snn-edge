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

int main(void)
{
    unsigned long checks = 0, failures = 0, correct = 0;
    for (int s = 0; s < NM_SAMPLES; s++) {
        snn_reset(&state);
        for (uint32_t k = NM_START[s]; k < NM_START[s + 1]; k++) {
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
    printf("checks %lu / %lu passed\n", checks - failures, checks);
    printf("classification %lu / %lu correct\n", (unsigned long)correct, (unsigned long)NM_SAMPLES);
    printf(failures ? "INT32 C TEST FAIL\n" : "INT32 C TEST PASS\n");
    return failures ? 1 : 0;
}
