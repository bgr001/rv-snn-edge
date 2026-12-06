#include <stdint.h>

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

#define N_IN_TEST         16
#define N_HID             96
#define N_OUT             11
#define N_OUT_PAD         12

/* Place HWPE DMA arrays in 256 KB Interleaved L2 (0x1C01_0000) */
__attribute__((section(".l2_intl"), aligned(16)))
static int8_t W1_packed[N_IN_TEST * N_HID];

__attribute__((section(".l2_intl"), aligned(16)))
static int8_t W2_packed[N_HID * N_OUT_PAD];

__attribute__((section(".l2_intl"), aligned(16)))
static uint16_t spike_list[N_IN_TEST];

static volatile uint32_t g_irq26_count = 0;
static volatile uint32_t g_last_evt_id = 0;
static volatile uint32_t g_hwpe_done   = 0;

static void putc_sim(char c) { STDOUT_REG = (uint32_t)(uint8_t)c; }

static void puts_sim(const char *s) {
    while (*s) putc_sim(*s++);
}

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

static void exit_sim(uint32_t code) {
    CORESTATUS_REG = 0x80000000u | (code & 0x7FFFFFFFu);
    while (1) { asm volatile("wfi"); }
}

void irq26_handler(void) {
    uint32_t evt = EU_FIFO & 0xFFu;
    g_last_evt_id = evt;
    g_irq26_count++;
    if (evt == 140u) {
        g_hwpe_done = 1;
    }
}

static inline uint32_t snn_acc_lo(uint32_t v, uint32_t w4) {
    asm (".insn r 0x2B, 5, 0, %0, %0, %1" : "+r"(v) : "r"(w4));
    return v;
}

static inline uint32_t snn_acc_hi(uint32_t v, uint32_t w4) {
    asm (".insn r 0x2B, 5, 1, %0, %0, %1" : "+r"(v) : "r"(w4));
    return v;
}

static int16_t sat16(int32_t x) {
    if (x > 32767) return 32767;
    if (x < -32768) return -32768;
    return (int16_t)x;
}

static uint32_t ref_snn_acc(uint32_t v, uint32_t w4, int hi) {
    int16_t v0 = (int16_t)(v & 0xFFFFu);
    int16_t v1 = (int16_t)(v >> 16);
    int8_t  w0 = (int8_t)((w4 >> (hi ? 8 : 0)) & 0xFFu);
    int8_t  w1 = (int8_t)((w4 >> (hi ? 24 : 16)) & 0xFFu);
    uint16_t r0 = (uint16_t)sat16((int32_t)v0 + (int32_t)w0);
    uint16_t r1 = (uint16_t)sat16((int32_t)v1 + (int32_t)w1);
    return ((uint32_t)r1 << 16) | (uint32_t)r0;
}

static int test_custom_insn(void) {
    const uint32_t vs[] = { 0x0010FFF6u, 0x7FF08005u, 0x7FFF8000u, 0x00000000u };
    const uint32_t ws[] = { 0x807F05FBu, 0x7F807F80u, 0x01FF01FFu, 0xF010817Eu };
    for (int i = 0; i < 4; i++) {
        uint32_t lo_hw = snn_acc_lo(vs[i], ws[i]);
        uint32_t lo_rf = ref_snn_acc(vs[i], ws[i], 0);
        uint32_t hi_hw = snn_acc_hi(vs[i], ws[i]);
        uint32_t hi_rf = ref_snn_acc(vs[i], ws[i], 1);
        if (lo_hw != lo_rf || hi_hw != hi_rf) {
            puts_sim("FAIL: snn.acc mismatch\n");
            return 1;
        }
    }
    puts_sim("PASS: snn.acc.lo/hi (normal + saturation)\n");
    return 0;
}

/* Pack logical weight matrix [rows][cols] in WEIGHTS_0213 order (groups of 4: w0,w2,w1,w3) */
static void pack_0213(int8_t *dst, int rows, int cols, int seed) {
    for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c += 4) {
            int8_t w0 = (int8_t)(((r * 13 + (c + 0) * 7 + seed) % 121) - 60);
            int8_t w1 = (int8_t)(((r * 13 + (c + 1) * 7 + seed) % 121) - 60);
            int8_t w2 = (int8_t)(((r * 13 + (c + 2) * 7 + seed) % 121) - 60);
            int8_t w3 = (int8_t)(((r * 13 + (c + 3) * 7 + seed) % 121) - 60);
            int base = r * cols + c;
            dst[base + 0] = w0;
            dst[base + 1] = w2;
            dst[base + 2] = w1;
            dst[base + 3] = w3;
        }
    }
}

static int8_t get_w_logical(const int8_t *packed, int r, int cols, int c) {
    int grp = c & ~3;
    int lane = c & 3;
    int map[4] = {0, 2, 1, 3};
    return packed[r * cols + grp + map[lane]];
}

static int16_t decay_q15(int16_t v, uint16_t beta) {
    return (int16_t)(((int32_t)v * (int32_t)beta + 16384) >> 15);
}

int main(void) {
    if (test_custom_insn() != 0) exit_sim(1);

    /* 1. Unmask Event 140 in soc_event_generator (bit = 0 unmasks) */
    SOC_EVT_FC_MASK_4 = ~(1u << 12);
    /* 2. Enable IRQ 26 in apb_interrupt_cntrl (bit = 1 enables) */
    EU_INT_CLEAR = (1u << 26);
    EU_MASK_SET  = (1u << 26);
    /* 3. Enable CPU mie[26] and mstatus.MIE (bit 3) */
    uint32_t mie_bit = (1u << 26);
    asm volatile("csrs mie, %0" :: "r"(mie_bit));
    asm volatile("csrsi mstatus, 8");

    /* 4. Clear HWPE engine and test APB R/W across V1[0..95], V2[0..11] */
    HWPE_REG(0x00) = 2u;
    while (HWPE_REG(0x04) & 1u) {}

    for (int j = 0; j < N_HID; j++) V1_REG(j) = (uint32_t)(int32_t)(j * 3 - 100);
    for (int j = 0; j < N_OUT_PAD; j++) V2_REG(j) = (uint32_t)(int32_t)(j * 5 - 20);
    for (int j = 0; j < N_HID; j++) {
        if ((int16_t)V1_REG(j) != (int16_t)(j * 3 - 100)) {
            puts_sim("FAIL: V1 APB R/W mismatch\n");
            exit_sim(2);
        }
    }
    for (int j = 0; j < N_OUT_PAD; j++) {
        if ((int16_t)V2_REG(j) != (int16_t)(j * 5 - 20)) {
            puts_sim("FAIL: V2 APB R/W mismatch\n");
            exit_sim(3);
        }
    }
    puts_sim("PASS: HWPE APB R/W (96 V1 + 12 V2)\n");

    /* 5. Prepare deterministic weights in Interleaved L2 */
    pack_0213(W1_packed, N_IN_TEST, N_HID, 17);
    pack_0213(W2_packed, N_HID, N_OUT_PAD, 43);

    /* Clear HWPE and reference state */
    HWPE_REG(0x00) = 2u;
    while (HWPE_REG(0x04) & 1u) {}

    int16_t ref_v1[N_HID];
    int16_t ref_v2[N_OUT_PAD];
    uint16_t ref_cnt[N_OUT];
    for (int j = 0; j < N_HID; j++) ref_v1[j] = 0;
    for (int j = 0; j < N_OUT_PAD; j++) ref_v2[j] = 0;
    for (int j = 0; j < N_OUT; j++) ref_cnt[j] = 0;

    const int16_t th1 = 128, th2 = 128;
    const uint16_t betas[3] = { 32768u, 28672u, 25088u }; /* gap=0,1,2 */

    /* Run 3 SNN steps via HWPE + WFI + IRQ 26 */
    for (int step = 0; step < 3; step++) {
        int n_sp = 6 + step * 3; /* 6, 9, 12 spikes */
        for (int k = 0; k < n_sp; k++) spike_list[k] = (uint16_t)((k + step) % N_IN_TEST);

        /* Golden C reference matching hwpe.sv (20-bit signed accum -> int16 clamp) */
        for (int j = 0; j < N_HID; j++) ref_v1[j] = decay_q15(ref_v1[j], betas[step]);
        for (int j = 0; j < N_OUT_PAD; j++) ref_v2[j] = decay_q15(ref_v2[j], betas[step]);

        int32_t acc1[N_HID];
        for (int j = 0; j < N_HID; j++) acc1[j] = ref_v1[j];
        for (int k = 0; k < n_sp; k++) {
            int in_idx = spike_list[k];
            for (int j = 0; j < N_HID; j++) acc1[j] += get_w_logical(W1_packed, in_idx, N_HID, j);
        }
        uint8_t fired1[N_HID];
        for (int j = 0; j < N_HID; j++) {
            int16_t v = sat16(acc1[j]);
            if (v > th1) { fired1[j] = 1; ref_v1[j] = (int16_t)(v - th1); }
            else         { fired1[j] = 0; ref_v1[j] = v; }
        }
        int32_t acc2[N_OUT_PAD];
        for (int j = 0; j < N_OUT_PAD; j++) acc2[j] = ref_v2[j];
        for (int h = 0; h < N_HID; h++) {
            if (!fired1[h]) continue;
            for (int o = 0; o < N_OUT_PAD; o++) acc2[o] += get_w_logical(W2_packed, h, N_OUT_PAD, o);
        }
        for (int o = 0; o < N_OUT_PAD; o++) {
            int16_t v = sat16(acc2[o]);
            if (o < N_OUT && v > th2) {
                ref_v2[o] = (int16_t)(v - th2);
                ref_cnt[o]++;
            } else {
                ref_v2[o] = v;
            }
        }

        /* Trigger HWPE and sleep via WFI until IRQ 26 (Event 140) wakes CPU */
        g_hwpe_done = 0;
        HWPE_REG(0x08) = (uint32_t)(uintptr_t)spike_list;
        HWPE_REG(0x0C) = (uint32_t)(uintptr_t)W1_packed;
        HWPE_REG(0x10) = (uint32_t)(uintptr_t)W2_packed;
        HWPE_REG(0x14) = ((uint32_t)betas[step] << 16) | (uint32_t)n_sp;
        HWPE_REG(0x18) = ((uint32_t)(uint16_t)th2 << 16) | (uint16_t)th1;
        HWPE_REG(0x00) = 1u;

        while (!g_hwpe_done) {
            asm volatile("wfi" ::: "memory");
        }
        while (HWPE_REG(0x04) & 1u) {}

        /* Bit-exact check on V1, V2, out_cnt */
        for (int j = 0; j < N_HID; j++) {
            int16_t hw = (int16_t)V1_REG(j);
            if (hw != ref_v1[j]) {
                puts_sim("FAIL: V1 mismatch step="); put_int(step);
                puts_sim(" j="); put_int(j);
                puts_sim(" hw="); put_int(hw);
                puts_sim(" ref="); put_int(ref_v1[j]);
                putc_sim('\n');
                exit_sim(10 + step);
            }
        }
        for (int o = 0; o < N_OUT_PAD; o++) {
            int16_t hw = (int16_t)V2_REG(o);
            if (hw != ref_v2[o]) {
                puts_sim("FAIL: V2 mismatch step="); put_int(step);
                puts_sim(" o="); put_int(o);
                puts_sim(" hw="); put_int(hw);
                puts_sim(" ref="); put_int(ref_v2[o]);
                putc_sim('\n');
                exit_sim(20 + step);
            }
        }
        for (unsigned g = 0; g < 3; g++) {
            uint32_t packed = HWPE_REG(0x24u + 4u * g);
            for (unsigned b = 0; b < 4 && g * 4 + b < N_OUT; b++) {
                uint16_t hw = (uint16_t)((packed >> (8 * b)) & 0xFFu);
                if (hw != ref_cnt[g * 4 + b]) {
                    puts_sim("FAIL: out_cnt mismatch\n");
                    exit_sim(30 + step);
                }
            }
        }
    }

    puts_sim("PASS: 3-step HWPE bit-exact (V1[96], V2[12], out_cnt[11])\n");
    puts_sim("PASS: WFI+IRQ26 count="); put_int((int32_t)g_irq26_count);
    puts_sim(" last_evt="); put_int((int32_t)g_last_evt_id);
    putc_sim('\n');

    if (g_irq26_count != 3 || g_last_evt_id != 140) exit_sim(40);
    exit_sim(0);
    return 0;
}
