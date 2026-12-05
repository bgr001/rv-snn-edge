#include "snn_int32.h"
#include <limits.h>
#include <stddef.h>

static inline int32_t mulsrn31(int32_t x, uint16_t b_q15)
{
    int64_t b_q31 = (int64_t)b_q15 << 16;
    return (int32_t)((x * b_q31 + (1LL << 30)) >> 31);
}

static void decay31(int32_t *v, int n, uint32_t gap)
{
    if (gap == 0) return;
    if (gap >= (uint32_t)NMAX || BETA_POW[gap] == 0) {
        for (int j = 0; j < n; j++) v[j] = 0;
        return;
    }
    uint16_t b = (uint16_t)BETA_POW[gap];
    for (int j = 0; j < n; j++) v[j] = mulsrn31(v[j], b);
}

static inline int32_t clip32(int64_t x)
{
    if (x > INT32_MAX) return INT32_MAX;
    if (x < INT32_MIN) return INT32_MIN;
    return (int32_t)x;
}

static void accumulate32(int32_t *v, const int8_t *w, int n_out,
                         const uint16_t *list, int n)
{
    static const int perm[4] = {0, 2, 1, 3};
    for (int j = 0; j < n_out; j++) {
        int64_t acc = v[j];
        for (int k = 0; k < n; k++) {
            uint32_t i = list[k];
            const int8_t *row = w + (size_t)i * n_out;
            int off = (j / 4) * 4 + perm[j % 4];
            acc += row[off];
        }
        v[j] = clip32(acc);
    }
}

static int fire32(int32_t *v, int n, int32_t th, uint16_t *out)
{
    int m = 0;
    for (int j = 0; j < n; j++) {
        if (v[j] > th) {
            out[m++] = (uint16_t)j;
            v[j] -= th;
        }
    }
    return m;
}

void snn_reset(snn_state_t *s)
{
    for (int j = 0; j < N_HID; j++) s->v1[j] = 0;
    for (int j = 0; j < N_OUT_PAD; j++) s->v2[j] = 0;
    for (int w = 0; w < BITMAP_WORDS; w++) s->bitmap[w] = 0;
    for (int j = 0; j < N_OUT; j++) s->counts[j] = 0;
    s->last_step = 0;
}

void snn_process_step(snn_state_t *s, uint32_t step,
                      const uint16_t *events, int n_events)
{
    int n = 0;
    for (int i = 0; i < n_events; i++) {
        uint32_t e = events[i];
        uint32_t x = e & 31u;
        uint32_t y = (e >> 6) & 31u;
        uint32_t p = (e >> 12) & 1u;
        uint32_t idx = p * 1024u + y * 32u + x;
        uint32_t word = idx >> 5;
        uint32_t bit = 1u << (idx & 31u);
        if ((s->bitmap[word] & bit) == 0) {
            s->bitmap[word] |= bit;
            s->spike_list[n++] = (uint16_t)idx;
        }
    }

    uint32_t gap = step - s->last_step;
    s->last_step = step;
    decay31(s->v1, N_HID, gap);
    decay31(s->v2, N_OUT_PAD, gap);

    accumulate32(s->v1, W1, N_HID, s->spike_list, n);
    int n_hid = fire32(s->v1, N_HID, TH1, s->hid_list);

    uint16_t out[N_OUT];
    /* All 12 lanes accumulate, but only the 11 real lanes are thresholded. The
     * padding lane keeps its accumulated value and never fires or counts. */
    accumulate32(s->v2, W2, N_OUT_PAD, s->hid_list, n_hid);
    int n_out = fire32(s->v2, N_OUT, TH2, out);
    for (int k = 0; k < n_out; k++) {
        int j = out[k];
        /* The hardware counter is 8 bits and saturates at 255. */
        if (j < N_OUT && s->counts[j] < 255u) s->counts[j]++;
    }

    if (n > BITMAP_WORDS) {
        for (int w = 0; w < BITMAP_WORDS; w++) s->bitmap[w] = 0;
    } else {
        for (int k = 0; k < n; k++) s->bitmap[s->spike_list[k] >> 5] = 0;
    }
}
