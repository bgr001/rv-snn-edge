#pragma once
#include <stdint.h>
#include "snn_params.h"

typedef struct {
    int32_t  v1[N_HID]     __attribute__((aligned(4)));
    int32_t  v2[N_OUT_PAD] __attribute__((aligned(4)));
    uint32_t bitmap[BITMAP_WORDS];
    uint16_t spike_list[N_IN];
    uint16_t hid_list[N_HID];
    uint16_t counts[N_OUT];
    uint32_t last_step;
} snn_state_t;

void snn_reset(snn_state_t *s);
void snn_process_step(snn_state_t *s, uint32_t step,
                      const uint16_t *events, int n_events);
