#include <stdint.h>
#include "snn_params_l2.h"
#include "dvs_sample0.h"

#define STDOUT_REG        (*(volatile uint32_t *)0x1A10FF80u)
#define CORESTATUS_REG    (*(volatile uint32_t *)0x1A1040A0u)

#define SOC_EVT_FC_MASK_4 (*(volatile uint32_t *)0x1A106014u)
#define EU_MASK_SET       (*(volatile uint32_t *)0x1A109004u)
#define EU_INT_CLEAR      (*(volatile uint32_t *)0x1A109014u)
#define EU_FIFO           (*(volatile uint32_t *)0x1A109024u)

#define HWPE_BASE         0x1A10C000u
#define HWPE_REG(off)     (*(volatile uint32_t *)(HWPE_BASE + (off)))
#define V1_REG(i)         HWPE_REG(0x100u + 4u * (unsigned)(i))
#define V2_REG(i)         HWPE_REG(0x300u + 4u * (unsigned)(i))

#define EV_X(e) ((e) & 0x3Fu)
#define EV_Y(e) (((e) >> 6) & 0x3Fu)
#define EV_P(e) (((e) >> 12) & 0x1u)

/* spike_list in Interleaved L2 so HWPE TCDM ports can read it directly */
__attribute__((section(".l2_intl_bss"), aligned(16)))
static uint16_t g_spike_list[N_IN];

/* Duplicate-event filter bitmap in Private L2 (zero contention with HWPE) */
static uint32_t g_bitmap[BITMAP_WORDS];
static uint16_t g_counts[N_OUT];

static volatile uint32_t g_irq26_count = 0;
static volatile uint32_t g_hwpe_done   = 0;

static void putc_sim(char c) { STDOUT_REG = (uint32_t)(uint8_t)c; }
static void puts_sim(const char *s) { while (*s) putc_sim(*s++); }
static void put_int(int32_t v) {
    char buf[16];
    int i = 0;
    uint32_t u;
    if (v < 0) { putc_sim('-'); u = (uint32_t)(-v); }
    else u = (uint32_t)v;
    if (u == 0) { putc_sim('0'); return; }
    while (u > 0) { buf[i++] = (char)('0' + (u % 10u)); u /= 10u; }
    while (i > 0) putc_sim(buf[--i]);
}

static inline uint32_t rdcycle(void) {
    uint32_t c;
    asm volatile("csrr %0, mcycle" : "=r"(c) :: "memory");
    return c;
}

static void exit_sim(uint32_t code) {
    CORESTATUS_REG = 0x80000000u | (code & 0x7FFFFFFFu);
    while (1) { asm volatile("wfi"); }
}

void irq26_handler(void) {
    uint32_t evt = EU_FIFO & 0xFFu;
    g_irq26_count++;
    if (evt == 140u) g_hwpe_done = 1;
}

static uint16_t beta_for(uint32_t gap) {
    if (gap == 0u) return 32768u;
    if (gap >= NMAX) return 0u;
    return (uint16_t)BETA_POW[gap];
}

int main(void) {
    /* Unmask Event 140 (HWPE) & enable IRQ 26 */
    SOC_EVT_FC_MASK_4 = ~(1u << 12);
    EU_INT_CLEAR      = (1u << 26);
    EU_MASK_SET       = (1u << 26);
    uint32_t mie_bit  = (1u << 26);
    asm volatile("csrs mie, %0" :: "r"(mie_bit));
    asm volatile("csrsi mstatus, 8");

    /* Clear HWPE internal neuron state */
    HWPE_REG(0x00) = 2u;
    while (HWPE_REG(0x04) & 1u) {}

    uint32_t last_step = 0;
    uint32_t cyc_cpu_filter = 0;
    uint32_t cyc_hwpe_wait  = 0;
    uint32_t t_total_start  = rdcycle();

    for (uint32_t i = 0; i < DVS0_STEPS; i++) {
        uint32_t step = DVS0_STEP[i];
        uint32_t gap  = step - last_step;
        last_step     = step;

        uint32_t t0 = rdcycle();
        uint32_t ev_begin = DVS0_OFF[i];
        uint32_t ev_end   = DVS0_OFF[i + 1];
        unsigned n = 0;
        for (uint32_t k = ev_begin; k < ev_end; k++) {
            uint32_t e = DVS0_EVENTS[k];
            uint32_t index = EV_P(e) * 1024u + EV_Y(e) * 32u + EV_X(e);
            uint32_t word  = index >> 5;
            uint32_t bit   = 1u << (index & 31u);
            if ((g_bitmap[word] & bit) == 0u) {
                g_bitmap[word] |= bit;
                g_spike_list[n++] = (uint16_t)index;
            }
        }
        cyc_cpu_filter += rdcycle() - t0;

        /* Program HWPE & sleep via WFI until IRQ 26 wakes CPU */
        uint32_t t1 = rdcycle();
        g_hwpe_done = 0;
        HWPE_REG(0x08) = (uint32_t)(uintptr_t)g_spike_list;
        HWPE_REG(0x0C) = (uint32_t)(uintptr_t)W1;
        HWPE_REG(0x10) = (uint32_t)(uintptr_t)W2;
        HWPE_REG(0x14) = ((uint32_t)beta_for(gap) << 16) | n;
        HWPE_REG(0x18) = ((uint32_t)(uint16_t)TH2 << 16) | (uint16_t)TH1;
        HWPE_REG(0x00) = 1u;

        while (!g_hwpe_done) {
            asm volatile("wfi" ::: "memory");
        }
        while (HWPE_REG(0x04) & 1u) {}
        cyc_hwpe_wait += rdcycle() - t1;

        /* Clear duplicate bitmap */
        uint32_t t2 = rdcycle();
        if (n > BITMAP_WORDS) {
            for (unsigned w = 0; w < BITMAP_WORDS; w++) g_bitmap[w] = 0u;
        } else {
            for (unsigned k = 0; k < n; k++) g_bitmap[g_spike_list[k] >> 5] = 0u;
        }
        cyc_cpu_filter += rdcycle() - t2;
    }

    /* Read final output spike counts */
    for (unsigned g = 0; g < 3u; g++) {
        uint32_t packed = HWPE_REG(0x24u + 4u * g);
        for (unsigned b = 0; b < 4u && (g * 4u + b) < N_OUT; b++) {
            g_counts[g * 4u + b] = (uint16_t)((packed >> (8u * b)) & 0xFFu);
        }
    }
    uint32_t total_cycles = rdcycle() - t_total_start;

    int best = 0;
    for (int j = 1; j < N_OUT; j++) {
        if (g_counts[j] > g_counts[best]) best = j;
    }

    /* Bit-exact check on final V1[96], V2[12], counts[11], pred */
    int v1_err = 0, v2_err = 0, cnt_err = 0;
    for (int j = 0; j < N_HID; j++) {
        if ((int16_t)V1_REG(j) != DVS0_FINAL_V1[j]) v1_err++;
    }
    for (int o = 0; o < N_OUT_PAD; o++) {
        if ((int16_t)V2_REG(o) != DVS0_FINAL_V2[o]) v2_err++;
    }
    for (int o = 0; o < N_OUT; o++) {
        if (g_counts[o] != DVS0_FINAL_COUNTS[o]) cnt_err++;
    }

    puts_sim("DVS_H96_PULPISSIMO: steps="); put_int(DVS0_STEPS);
    puts_sim(" events="); put_int(DVS0_N_EVENTS);
    puts_sim(" label="); put_int(DVS0_LABEL);
    puts_sim(" pred="); put_int(best);
    puts_sim(" (ref="); put_int(DVS0_FINAL_PRED); puts_sim(")\n");

    puts_sim("BIT_EXACT: v1_err="); put_int(v1_err);
    puts_sim(" v2_err="); put_int(v2_err);
    puts_sim(" cnt_err="); put_int(cnt_err);
    puts_sim(" irq26="); put_int((int32_t)g_irq26_count);
    putc_sim('\n');

    puts_sim("CYCLES: total="); put_int((int32_t)total_cycles);
    puts_sim(" cpu_filter="); put_int((int32_t)cyc_cpu_filter);
    puts_sim(" hwpe_wfi_wait="); put_int((int32_t)cyc_hwpe_wait);
    putc_sim('\n');

    if (v1_err || v2_err || cnt_err || best != DVS0_FINAL_PRED || g_irq26_count != DVS0_STEPS) {
        exit_sim(1);
    }
    puts_sim("PASS: DVS GESTURE H96 BIT-EXACT ON PULPISSIMO!\n");
    exit_sim(0);
    return 0;
}
