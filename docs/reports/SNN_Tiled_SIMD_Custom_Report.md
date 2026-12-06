# Register tiling for SNN accumulation
## Ordinary SIMD versus custom SIMD
**CV32E40P project | Measured 13 November 2026**

The tiled custom build uses **31.38% fewer inference cycles on synthetic inputs** and **25.76% fewer on ten N-MNIST recordings** than tiled ordinary SIMD. Both use the same loop order, compiler, hardware loops, and post-increment spike-list loads.

### Main results: total inference cycles
| Workload | Ordinary SIMD | Custom SIMD | Measured improvement |
| --- | ---: | ---: | --- |
| Four synthetic sequences | 2,442,933 | 1,676,288 | 31.38% fewer cycles; 1.457x speedup |
| Ten N-MNIST recordings | 6,571,242 | 4,878,710 | 25.76% fewer cycles; 1.347x speedup |

Cycles saved are 766,645 and 1,692,532, respectively. Fewer cycles uses ordinary SIMD as the denominator; speedup divides ordinary cycles by custom cycles. All performance totals above come from unprofiled runs.

### What register tiling changes
A tile is a small group of neurons processed together. The code loads 16 neuron voltages into eight packed CPU registers, streams every active input through those registers, then stores the tile once. The 64-neuron hidden layer therefore uses four tiles.

| Hidden-layer traffic per packed call | Previous input-first order | New 16-neuron tiles |
| --- | --- | --- |
| 32-bit voltage loads | 32 x active inputs | 32 |
| 32-bit voltage stores | 32 x active inputs | 32 |
| Spike-list traversals | 1 | 4 |

These are counts derived from the loops for a nonempty 64-neuron packed call, not measured memory counters. Each batch is a separate packed call. Tiling trades repeated spike-list reads for far fewer voltage accesses; weight accesses still contribute once per input and destination group.

### Matched setup and validation
Both builds use Embecosm CORE-V GCC 14.1.0 at -O2, the same modified RTL with COREV_PULP=1 and FPU disabled, and one-cycle memory responses. Implementation 1 uses ordinary SIMD; implementation 2 uses custom packed widen-and-add instructions. The hybrid direct/batched policy is identical.

Both builds passed **344/344 synthetic checks** and **712/712 recorded checks**, with **10/10 selected labels correct**. The recorded subset is not a whole-dataset accuracy measurement.


<!-- pagebreak -->

# The shared tiling code
**Exact tested function: snn software test/snn.c:176**

Both RISC-V builds execute this function. Only the snn_acc_lo/hi helper definitions change with SNN_IMPL. The first loop handles 16-neuron tiles; the second handles the 12-neuron padded output layer in groups of four.

```c
static void accumulate_packed(int16_t *neuron_voltages, const int8_t *weights,
                       int neuron_count, const uint16_t *active_input_indices,
                       int active_input_count)
{
    if (active_input_count == 0) return;

    packed_word_t *voltage_pairs = (packed_word_t *)neuron_voltages;
    int neuron = 0;

    /* Neuron tiles outside, active inputs inside: keep 16 voltages in eight
     * register pairs throughout the input loop. N_HID=64 uses four tiles.
     * The row stride remains neuron_count BYTES (four int8 weights per word). */
    for (; neuron + 16 <= neuron_count; neuron += 16) {
        int base = neuron / 2;
        uint32_t v0 = voltage_pairs[base + 0], v1 = voltage_pairs[base + 1];
        uint32_t v2 = voltage_pairs[base + 2], v3 = voltage_pairs[base + 3];
        uint32_t v4 = voltage_pairs[base + 4], v5 = voltage_pairs[base + 5];
        uint32_t v6 = voltage_pairs[base + 6], v7 = voltage_pairs[base + 7];

        for (int input = 0; input < active_input_count; input++) {
            const packed_word_t *row = (const packed_word_t *)(
                weights + active_input_indices[input] * neuron_count + neuron);

            uint32_t wA = row[0];
            v0 = snn_acc_lo(v0, wA); v1 = snn_acc_hi(v1, wA);

            uint32_t wB = row[1];
            v2 = snn_acc_lo(v2, wB); v3 = snn_acc_hi(v3, wB);

            uint32_t wC = row[2];
            v4 = snn_acc_lo(v4, wC); v5 = snn_acc_hi(v5, wC);

            uint32_t wD = row[3];
            v6 = snn_acc_lo(v6, wD); v7 = snn_acc_hi(v7, wD);
        }

        voltage_pairs[base + 0] = v0; voltage_pairs[base + 1] = v1;
        voltage_pairs[base + 2] = v2; voltage_pairs[base + 3] = v3;
        voltage_pairs[base + 4] = v4; voltage_pairs[base + 5] = v5;
        voltage_pairs[base + 6] = v6; voltage_pairs[base + 7] = v7;
    }

    /* Widths are multiples of four, but need not be multiples of 16:
     * N_OUT_PAD=12 and the four-neuron component tests use these small tiles. */
    for (; neuron + 4 <= neuron_count; neuron += 4) {
        int base = neuron / 2;
        uint32_t v0 = voltage_pairs[base], v1 = voltage_pairs[base + 1];

        for (int input = 0; input < active_input_count; input++) {
            const packed_word_t *row = (const packed_word_t *)(
                weights + active_input_indices[input] * neuron_count + neuron);
            uint32_t packed_weights = row[0];
            v0 = snn_acc_lo(v0, packed_weights);
            v1 = snn_acc_hi(v1, packed_weights);
        }

        voltage_pairs[base] = v0;
        voltage_pairs[base + 1] = v1;
    }
}
```


<!-- pagebreak -->

# Ordinary and custom arithmetic
## Same tile loop, different helper instructions

The helpers below come from the tested source; explanatory comments are omitted here. A uint32_t holds two signed 16-bit voltages. Each weight word holds four signed 8-bit weights in memory order [w0,w2,w1,w3].

```c
#if SNN_IMPL == 1

static inline uint32_t snn_acc_lo(uint32_t v, uint32_t w4)
{
    uint32_t pair;
    asm (
        "cv.sll.sci.h %[pair], %[weights], 8\n\t"
        "cv.sra.sci.h %[pair], %[pair], 8\n\t"
        "cv.add.h %[voltage], %[voltage], %[pair]"
        : [voltage] "+r"(v), [pair] "=&r"(pair)
        : [weights] "r"(w4)
    );
    return v;
}
static inline uint32_t snn_acc_hi(uint32_t v, uint32_t w4)
{
    uint32_t pair;
    asm (
        "cv.sra.sci.h %[pair], %[weights], 8\n\t"
        "cv.add.h %[voltage], %[voltage], %[pair]"
        : [voltage] "+r"(v), [pair] "=&r"(pair)
        : [weights] "r"(w4)
    );
    return v;
}
#else 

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
#endif
```

### Why these operations are equivalent
The low helper selects w0 and w1; the high helper selects w2 and w3. Ordinary SIMD uses lane-local shifts to sign-extend each selected byte, then adds two halfword lanes. Custom SIMD combines byte selection, sign extension, and the two additions into one instruction.

For every four neurons, ordinary SIMD executes **three shifts plus two additions**. Custom SIMD executes **two widen-and-add instructions**. The source helper name is shared; in implementation 1 it expands to ordinary instructions, not a custom opcode.

The +r constraint reads and writes the voltage register. The =&r temporary in ordinary SIMD cannot share an input register, because extraction writes it before the assembly block has finished using all inputs.

### Preserve exact arithmetic
The caller proves direct 16-bit partial sums safe. Otherwise it starts batches at zero, adds at most 256 inputs per batch, combines them with the original voltage in 32 bits, and clamps once. Decay and firing occur outside accumulation. Tiling preserves each neuron's input order.


<!-- pagebreak -->

# What the processor actually executes
## Hardware loops and post-increment accesses

The following excerpts are from the saved unprofiled synthetic disassemblies. Addresses are hexadecimal; omitted instructions are identified. Both builds keep all eight voltage pairs in registers throughout the full-tile input loop.

### Tiled ordinary SIMD: loop body from 0xf1c to before 0xf8c
```asm
f0c: cv.starti     0,f1c
f10: cv.endi       0,f8c
f14: cv.count      0,s11
     # two setup moves omitted
f1c: cv.lhu        a0,(t4),2
     # address calculation and weight load omitted
f30: cv.sll.sci.h  s11,a0,8
f34: cv.sra.sci.h  s11,s11,8
f38: cv.add.h      a3,a3,s11
f3c: cv.sra.sci.h  s11,a0,8
f40: cv.add.h      a4,a4,s11
     # remaining three weight groups omitted
```

### Tiled custom SIMD: loop body from 0xf08 to before 0xf48
```asm
f04: cv.setup 0,a5,f48
f08: cv.lhu   a5,(t2),2
     # address calculation omitted
f18: cv.lw    a5,a5(a1)
f1c: .insn 4, 0x00f2d2ab  # snn.acc.lo t0,t0,a5
f20: .insn 4, 0x02ffdfab  # snn.acc.hi t6,t6,a5
     # remaining three weight groups omitted
```

cv.starti/end/count configure the ordinary build's hardware loop; cv.setup combines setup in the custom build. Hardware handles repetition without a backward branch or software iteration-counter update inside either body. The end address is the first instruction after the repeated body.

cv.lhu reads a 16-bit spike index and advances its pointer by two bytes. The indexed cv.lw adds two address registers for a weight load; it does not post-increment. Weight loads use ordinary/indexed addressing.

### Verified in all six binaries
Each accumulation function has hardware loops and post-increment spike loads for both full and small tiles. Inner bodies are aligned, use 32-bit instructions, and contain no stores, branches, or stack accesses. The ordinary full-tile body has 28 instructions; the custom body has 16, including common address work and weight loads.

Ordinary builds contain no custom instruction encodings. Custom builds contain both CUSTOM_1 low/high encodings and no ordinary cv.add.h accumulation instructions. Compiler flags alone were not used as proof of instruction generation.


<!-- pagebreak -->

# Profiling the tiled custom build
## Input filtering now takes about one quarter of runtime

Each phase below is summed over the full workload. Shares use the total outer inference cycles of the **same profiled run**. The synthetic and N-MNIST measurements are separate workloads.

| Measured phase | Synthetic cycles (share) | N-MNIST cycles (share) |
| --- | ---: | ---: |
| Input filtering | 441,383 (26.49%) | 1,231,951 (25.01%) |
| Hidden decay | 5,191 (0.31%) | 149,705 (3.04%) |
| Output decay | 1,061 (0.06%) | 31,945 (0.65%) |
| Hidden accumulation | 1,176,411 (70.61%) | 2,677,587 (54.36%) |
| Hidden firing | 13,959 (0.84%) | 302,898 (6.15%) |
| Output accumulation | 17,480 (1.05%) | 301,757 (6.13%) |
| Output firing/counting | 2,502 (0.15%) | 56,571 (1.15%) |
| Bitmap clearing | 6,074 (0.36%) | 127,492 (2.59%) |
| Outside measured phases | 2,057 (0.12%) | 45,815 (0.93%) |
| Total profiled inference | 1,666,118 (100%) | 4,925,721 (100%) |

### What the phase distribution means
Input filtering is build_spike_list(): it decodes input events, checks the bitmap for duplicates, and appends newly active indices. It costs **441,383 cycles, or 26.49%**, on synthetic inputs and **1,231,951 cycles, or 25.01%**, on N-MNIST.

Hidden accumulation remains the largest phase: **1,176,411 cycles (70.61%)** on synthetic inputs and **2,677,587 cycles (54.36%)** on N-MNIST. Input filtering is now a substantial remaining cost, while accumulation still offers the largest share to reduce.

This illustrates Amdahl's law: reducing one part of a program makes the remaining parts occupy a larger fraction. If filtering alone became free while all other costs stayed fixed, these diagnostic shares imply an upper bound of about 1.36x additional speedup on synthetic inputs and 1.33x on N-MNIST. Real improvements would be smaller.

### Keep profiling separate from performance
Cycle reads and path counters add work and can change register allocation and code layout. The synthetic profiled total is slightly lower than the unprofiled total; instrumentation changes the generated program, so the difference is not a simple additive overhead. Use page 1 for speed comparisons and this page for diagnostic phase shares.

Profile routing totals were 26 direct / 8 batched / 0 scalar-wide calls on synthetic inputs and 769 direct / 1 batched / 0 scalar-wide on recordings. Empty calls are included. Diagnostic runs passed 346/346 and 714/714 checks; two extra checks verify routing.


<!-- pagebreak -->

# Results across individual inputs
## Unprofiled tiled builds, identical events and weights

### Synthetic stress sequences
| Sequence | Ordinary SIMD | Custom SIMD | Cycles saved |
| --- | ---: | ---: | ---: |
| 1 | 51,148 | 38,550 | 12,598 |
| 2 | 67,099 | 49,999 | 17,100 |
| 3 | 1,543,270 | 1,053,599 | 489,671 |
| 4 | 781,416 | 534,140 | 247,276 |
| Total | 2,442,933 | 1,676,288 | 766,645 |

The four sequences cover 17 active timesteps, including sparse/dense inputs, duplicate events, long gaps, and initial voltages near signed limits. Component tests also cover opposite-sign cancellation and 0/255/256/257/512/513-input batch boundaries.

### Recorded N-MNIST: one selected example per digit
| Label | Ordinary SIMD | Custom SIMD | Cycles saved |
| --- | ---: | ---: | ---: |
| 0 | 773,633 | 570,179 | 203,454 |
| 1 | 351,292 | 272,420 | 78,872 |
| 2 | 719,041 | 532,733 | 186,308 |
| 3 | 869,625 | 638,405 | 231,220 |
| 4 | 545,436 | 408,464 | 136,972 |
| 5 | 684,059 | 508,073 | 175,986 |
| 6 | 735,077 | 540,619 | 194,458 |
| 7 | 550,104 | 413,042 | 137,062 |
| 8 | 758,707 | 557,998 | 200,709 |
| 9 | 584,268 | 436,777 | 147,491 |
| Total | 6,571,242 | 4,878,710 | 1,692,532 |

Both builds match reference states at all 385 recorded active timesteps and predict all ten selected labels. The exported input contains 42,568 events. Host preprocessing, Python reference generation, test assertions, and console output are excluded from the inference totals.

### Scope of the comparison
The earlier untiled report showed 15.51% and 13.68% cycle reductions under a different compiler/configuration without the two extra extensions. The new reductions are larger, but comparing those historical percentages alone does not isolate tiling. The current matched builds isolate ordinary versus custom arithmetic under the same tiled source and enabled extensions.

These are standalone-core RTL results, not FPGA measurements. They demonstrate a cycle benefit from using the custom instructions; silicon area, achievable frequency, and energy have not been measured.


<!-- pagebreak -->

# Build settings and saved evidence
## Reproduce the matched comparison

Run from the project root. The installed compiler is selected explicitly because the generic xPack toolchain does not support both extra extensions.

```bash
export RISCV_GCC="$HOME/riscv-snn-tools/corev-20240530/"\
"corev-openhw-gcc-macos-20240530/bin/riscv32-corev-elf-gcc"

python3 "snn software test/run_tests.py" --target core \
  --impl 1 --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core \
  --impl 2 --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core \
  --impl 1 --dataset nmnist --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core \
  --impl 2 --dataset nmnist --corev-mem --corev-hwlp
```

For the two diagnostic profiles, repeat each implementation-2 command with --profile. The target ISA is rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp, with -mabi=ilp32 and -O2. Phase profiling is disabled in all four performance runs.

### Evidence folder
Reports/Results/Tiled_SIMD_Custom_2026-11-13/ contains six complete logs, six disassemblies, and the exact tested snn.c. Log filenames start with last_core_1 or last_core_2; _nmnist selects recordings, _profile selects instrumentation, and _xcvmem_xcvhwlp identifies the two extra extensions.

The report builder checks the saved source against the active source and derives the cycle tables and phase totals from these logs. It does not rerun the benchmarks or infer new timing results from source code.

### Source and implementation locations
| File / function | Role |
| --- | --- |
| snn software test/snn.c / accumulate_packed | Shared tiled RISC-V loop and arithmetic helpers |
| snn software test/snn.c / accumulate | Direct/batched range check and routing |
| snn software test/test_main.c | Reference checks, inference timing, phase output |
| snn software test/run_tests.py | Compiler flags, opcode checks, RTL build/run |
| Reports/Current/SNN_Tiled_SIMD_Custom_Results.md | Detailed measured-results notes |

### Source snapshot identifier
SHA-256 of the saved and active snn.c:
```text
b59b252b65d15160a50cbff0f769f195849ec5f1bd0ce09ec80d3d3edfa047b2
```

No software or RTL behavior was changed while preparing this report. The exact tiling function is reproduced on page 2, with both arithmetic helper variants on page 3.

