# Tiled ordinary SIMD versus tiled custom SIMD

Measured 13 November 2026 on the local CV32E40P RTL testbench.

With the same register tiling and both CORE-V loop/memory extensions enabled,
custom instructions reduce total inference cycles by **31.38% on synthetic
inputs** and **25.76% on the ten selected N-MNIST recordings**. Separate profiles
put input filtering at **26.49%** and **25.01%** of the respective profiled totals.

## Matched builds

Both RISC-V implementations now call the same `accumulate_packed` tile loop in
`snn software test/snn.c`. The hidden layer uses four 16-neuron tiles, each holding
eight packed voltage pairs in registers across all active inputs. Four-neuron
tiles handle the padded 12-neuron output layer. The host vector equivalent retains
its original ordering; all performance figures here are from RISC-V RTL execution.

Only the arithmetic helpers differ: implementation 1 uses ordinary packed shifts
and additions; implementation 2 uses the custom low/high widen-and-add operations.
Both preserve input order per neuron, weight layout, decay, firing, and the same
direct/batched overflow policy. An unsafe direct bound uses zero-initialized
batches of at most 256 inputs, combines in 32 bits, and clamps once.

Common configuration:

- Embecosm CORE-V GCC 14.1.0, `-O2`, `-mabi=ilp32`.
- `-march=rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp`.
- Same modified RTL, `COREV_PULP=1`, FPU disabled, one-cycle memory responses.
- Same weights, synthetic sequences, and fixed ten downloaded N-MNIST recordings.
- Unprofiled runs for performance; separate custom-build profiles for phase shares.

Inference cycles include `snn_process_step`, including input filtering, decay,
accumulation, firing, counting, and bitmap clearing. They exclude host dataset
export, reference generation, test comparisons, and console output.

## Unprofiled performance

| Workload | Tiled ordinary SIMD, impl 1 | Tiled custom, impl 2 | Cycles saved | Fewer cycles | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| Four synthetic sequences | 2,442,933 | 1,676,288 | 766,645 | 31.38% | 1.457x |
| Ten N-MNIST recordings | 6,571,242 | 4,878,710 | 1,692,532 | 25.76% | 1.347x |

Fewer cycles = `(ordinary - custom) / ordinary`. Speedup = `ordinary / custom`.
These are total inference improvements, not isolated arithmetic timings.

Both synthetic builds passed **344/344 checks**. Both recorded builds passed
**712/712 checks**, including all 385 active-step reference states, and predicted
**10/10 selected labels** correctly. This subset does not measure whole-dataset
classification accuracy. The unchanged host vector path also passed 344/344 checks.

The earlier untiled report's 15.51% synthetic and 13.68% recorded cycle reductions
used a different compiler/configuration without the two extra extensions. The
new reductions are larger, but that historical comparison alone does not isolate
the effect of tiling. The table above compares two freshly built, matched tiled
implementations. No silicon area, maximum clock frequency, or energy was measured.

## Assembly evidence

All six saved disassemblies were inspected. Each accumulation function has a
hardware loop for full tiles and another for small tiles, and both bodies load
spike indices with a post-increment `cv.lhu`. The bodies are 32-bit aligned,
contain only 32-bit instructions, and have no software branches, stores, or stack
accesses. Voltage loads and stores occur outside the input loops, so neither
version spills the eight live voltage pairs inside the full-tile loop.

For every four neurons, ordinary SIMD performs three shifts and two additions;
custom SIMD performs two widen-and-add instructions. In the unprofiled synthetic
binary, the full-tile input body has 28 instructions for ordinary SIMD versus
16 for custom SIMD, including common indexing and weight loads.

Ordinary SIMD, from `last_core_1_hybrid_xcvmem_xcvhwlp.dis`:

```asm
f0c: cv.starti     0,f1c
f10: cv.endi       0,f8c
f14: cv.count      0,s11
     # setup moves omitted; input body begins at f1c
f1c: cv.lhu        a0,(t4),2
     # address calculation and weight load omitted
f30: cv.sll.sci.h  s11,a0,8
f34: cv.sra.sci.h  s11,s11,8
f38: cv.add.h      a3,a3,s11
f3c: cv.sra.sci.h  s11,a0,8
f40: cv.add.h      a4,a4,s11
     # remaining three weight groups omitted; body ends before f8c
```

Custom SIMD, from `last_core_2_hybrid_xcvmem_xcvhwlp.dis`:

```asm
f04: cv.setup  0,a5,f48
f08: cv.lhu    a5,(t2),2
     # address calculation omitted
f18: cv.lw     a5,a5(a1)
f1c: .insn 4, 0x00f2d2ab   # snn.acc.lo t0,t0,a5
f20: .insn 4, 0x02ffdfab   # snn.acc.hi t6,t6,a5
     # remaining three weight groups omitted; body ends before f48
```

The post-increment accesses are spike-list loads, advancing by two bytes.
Weight loads use ordinary/indexed addressing. Custom opcodes were checked by
encoding: opcode `0x2B`, funct3 `5`, funct7 `0/1`. Both ordinary binaries contain
zero such custom encodings. All custom binaries contain both custom operations
and no ordinary `cv.add.h` accumulation instructions.

## Custom-build phase profiles

Each row sums the phase counters over all sequences or recordings. Percentages
use the total outer inference cycles of the **same profiled run** as denominator.

| Phase | Synthetic cycles | Share | N-MNIST cycles | Share |
| --- | ---: | ---: | ---: | ---: |
| Input filtering / build spike list | 441,383 | 26.49% | 1,231,951 | 25.01% |
| Hidden decay | 5,191 | 0.31% | 149,705 | 3.04% |
| Output decay | 1,061 | 0.06% | 31,945 | 0.65% |
| Hidden accumulation | 1,176,411 | 70.61% | 2,677,587 | 54.36% |
| Hidden firing | 13,959 | 0.84% | 302,898 | 6.15% |
| Output accumulation | 17,480 | 1.05% | 301,757 | 6.13% |
| Output firing/counting | 2,502 | 0.15% | 56,571 | 1.15% |
| Bitmap clearing | 6,074 | 0.36% | 127,492 | 2.59% |
| Outside measured phases | 2,057 | 0.12% | 45,815 | 0.93% |
| Total profiled inference | 1,666,118 | 100% | 4,925,721 | 100% |

Input filtering now consumes approximately one quarter of runtime in both
workloads. Hidden accumulation remains the largest phase, at about 71% on
synthetic inputs and 54% on N-MNIST. These measured shares identify the remaining
costs; they do not establish that input filtering is now the largest bottleneck.
The synthetic filtering value (441,383 cycles) must not be divided by the
recorded total or mixed with historical phases measured under another build.

The profiled synthetic build passes **346/346 checks**; the profiled recorded
build passes **714/714 checks** and recognizes 10/10 selected labels. The two
extra checks verify custom direct/batched routing. Inference routing totals are
26 direct / 8 batched / 0 scalar-wide for synthetic inputs and 769 direct /
1 batched / 0 scalar-wide for recordings. Empty accumulation calls are included.

Profiling adds cycle reads and counters and can change register allocation and
code layout. The synthetic profiled total is slightly *lower* than its unprofiled
total; instrumentation changes the generated program, so these totals need
not differ by a simple positive measurement overhead.
Use the unprofiled table for speed comparisons and these separate profiles for
diagnostic phase shares. No attempt was made to subtract profiling overhead.

## Reproduce and inspect

Run from the project root:

```bash
export RISCV_GCC="$HOME/riscv-snn-tools/corev-20240530/corev-openhw-gcc-macos-20240530/bin/riscv32-corev-elf-gcc"
python3 "snn software test/run_tests.py" --target core --impl 1 --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core --impl 2 --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core --impl 1 --dataset nmnist --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core --impl 2 --dataset nmnist --corev-mem --corev-hwlp
python3 "snn software test/run_tests.py" --target core --impl 2 --corev-mem --corev-hwlp --profile
python3 "snn software test/run_tests.py" --target core --impl 2 --dataset nmnist --corev-mem --corev-hwlp --profile
```

[Saved evidence](../Results/Tiled_SIMD_Custom_2026-11-13/) contains all six logs,
all six disassemblies, and the exact `snn.c` source used for these runs. Logs
include full compiler and simulation commands. Filenames distinguish the
implementation, dataset, profiling setting, and enabled extensions.
