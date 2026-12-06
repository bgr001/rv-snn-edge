# Hardware loops and memory extensions
## Compiler-generated optimizations on CV32E40P
**SNN project | 13 November 2026 | Synthetic tests and custom follow-up**

Enabling the existing CORE-V hardware-loop and memory extensions reduced inference time from 4,424,368 to 3,781,156 cycles on four synthetic sequences. This saves 643,212 cycles: **14.54% fewer cycles, or 1.17x faster**. Both builds passed all 344 checks in RTL simulation.

### Goal and starting point

The existing implementation already uses SIMD: one instruction updates multiple values. Its C loops still require address calculations, pointer increments and branches. The goal was to let GCC reduce this overhead using instructions already supported by CV32E40P.

### What is being compared?

| Build | Enabled CORE-V extensions | Inference cycles |
| --- | --- | --- |
| SIMD baseline | xcvsimd | 4,424,368 |
| Extended SIMD | xcvsimd, xcvmem, xcvhwlp | 3,781,156 |

Both builds use implementation 1 with the same direct/batched policy, C source, weights, inputs, modified processor RTL and simulated memory timing. Both use Embecosm CORE-V GCC 14.1.0 at -O2, COREV_PULP=1 and FPU=0. Internal phase profiling is disabled.

### What changed in the build?

The installed xPack GCC 15.2 rejected xcvmem and xcvhwlp. The downloaded Apple Silicon CORE-V toolchain, corev-openhw-gcc-macos-20240530, accepts them. The runner now offers --corev-mem and --corev-hwlp, checks compiler support early, and saves separate results.

```text
Baseline: -march=rv32imc_zicsr_xcvsimd
Extended: -march=rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp
Both:     -O2 -mabi=ilp32 -DSNN_IMPL=1 -DSNN_SIMD_HYBRID=1
```

No C-loop rewrite or RTL change was needed for this experiment. GCC generated the additional instructions. The existing SIMD arithmetic still comes from inline assembly.

### Scope of the result

This is the combined benefit of enabling both extensions across the program. It is not an isolated measurement of either extension, and it is not a recorded N-MNIST result. The baseline was rebuilt with the new compiler so a compiler-version change is not counted as extension speedup.

### Custom-instruction follow-up

The combination is now measured: implementation 2 with both extensions saves 17.54% on synthetic inputs and 16.14% on ten recorded N-MNIST samples, relative to the same custom code without the two extensions. See the final two pages for results and disassembly.


<!-- pagebreak -->

## Hardware loop in the accumulation code

A hardware loop repeats a body using a count and address registers inside the processor. Software configures it once; hardware handles the backward jump and remaining-iteration count.

### Before: an explicit backward branch

This shortened excerpt is from the same-compiler SIMD baseline, inside accumulate_packed. Addresses are hexadecimal; omitted instructions are marked explicitly.

```asm
e88:  lw       a4,0(t1)
      ...                         # SIMD calculation omitted
eb0:  addi     t1,t1,4
eb2:  addi     a5,a5,8
eb4:  blt      t3,t4,e88           # Repeat the inner loop
```

### After: the generated hardware-loop body

The following instructions are from last_core_1_hybrid_xcvmem_xcvhwlp.dis, lines 1195-1209. Instruction bytes and symbol annotations are omitted; comments are explanatory.

```asm
ea0:  cv.setup      0,a4,ed8       # Configure loop 0
ea4:  slli          a4,t1,0x2
ea8:  cv.lw         a4,a4(t3)
eac:  lw            a7,0(a5)
eb0:  cv.sll.sci.h  a6,a4,8
eb4:  cv.sra.sci.h  a6,a6,8
eb8:  cv.sra.sci.h  a4,a4,8
ebc:  cv.add.h      a7,a7,a6
ec0:  lw            a6,4(a5)
ec4:  sw            a7,0(a5)
ec8:  cv.add.h      a4,a6,a4
ecc:  sw            a4,4(a5)
ed0:  addi          t1,t1,1
ed4:  addi          a5,a5,8
ed8:  addi          a3,a3,2        # Outside the inner loop
```

cv.setup captures the iteration count from a4. The body starts at 0xea4 and ends with 0xed4; 0xed8 is the first address after the body. When another iteration is required, hardware returns to 0xea4 without an explicit branch at the end.

The group index t1 and voltage pointer a5 still advance in software. A hardware loop removes loop-control overhead; it does not automatically remove every increment. Reusing a4 for weight data after setup is valid because the loop count has already been captured internally.


<!-- pagebreak -->

## What the memory extension generated

The xcvmem extension includes both register-indexed memory access and post-increment loads/stores. These forms have different effects on the address registers.

### Inside accumulate_packed: register-indexed load

```asm
ea4:  slli   a4,t1,0x2
ea8:  cv.lw  a4,a4(t3)
```

The shift computes the group index times four bytes. cv.lw then reads a 32-bit word from address t3 plus the old a4, placing the four packed weights into a4. The base register t3 is unchanged. This combines address addition and the load, but it is not a post-increment load.

The voltage pointer still advances with addi a5,a5,8. Therefore, the disassembly does not support claiming that GCC converted all inner-loop pointer updates into post-increment operations.

### Elsewhere in accumulate: post-increment load and store

The following pair appears at lines 1279-1280 of the extended disassembly. It copies signed 16-bit voltages into 32-bit working totals.

```asm
f94:  cv.lh  a2,(a0),2
f98:  cv.sw  a2,(a5),4
```

cv.lh loads from the old address in a0, sign-extends the 16-bit value into a2, then increases a0 by two bytes. cv.sw stores the 32-bit value at the old address in a5, then increases a5 by four bytes. Each instruction performs a memory access and its pointer update together.

For example, if a0 is 0x1000, the load reads at 0x1000 and leaves a0 equal to 0x1002. If a5 is 0x2000, the store writes at 0x2000 and leaves a5 equal to 0x2004.

### Static evidence across the complete firmware

| Instruction category | Count in the executable |
| --- | --- |
| Post-increment loads/stores | 19 |
| Hardware-loop configuration instructions | 32 |

These counts include test code and runtime helpers as well as inference code. They are static instruction counts, not execution counts or numbers of loops. Some loops use separate cv.start, cv.end and cv.count instructions instead of a single cv.setup.

The evidence establishes hardware-loop use in the hot accumulation loop and post-increment use elsewhere. The measured total includes all changes produced by enabling the two extensions, including code layout and scheduling effects.


<!-- pagebreak -->

## Results, validation and reproduction

### Inference cycles by synthetic sequence

| Sequence | SIMD baseline | Both extensions | Cycles saved |
| --- | --- | --- | --- |
| 1 | 83,787 | 72,342 | 11,445 |
| 2 | 111,569 | 96,663 | 14,906 |
| 3 | 2,808,104 | 2,398,849 | 409,255 |
| 4 | 1,420,908 | 1,213,302 | 207,606 |
| Total | 4,424,368 | 3,781,156 | 643,212 |

The inputs contain 14,728 raw events across 17 active timesteps. Each sequence uses the same inputs and expected states in both runs. The largest sequences account for most of the absolute saving.

### What was checked and timed?

Both runs passed 344/344 checks: supplied decay, neuron updates, weight sums, overflow and batch-boundary regressions, output-layer replay, and all 17 synthetic full-network steps. Both programs exited successfully in the local Verilator RTL simulation.

The reported inference cycles are accumulated mcycle differences around snn_process_step. They include input handling, decay, both layers, output counting and call/counter overhead. Initial state setup, result comparisons, printing and Python preparation are outside the timed intervals. These are not whole-simulation cycle totals.

The result establishes correctness on these tests and a 14.54% cycle reduction for this workload. These first four pages describe implementation 1 on synthetic inputs. The following pages add implementation 2 on both workloads. Physical hardware, FPGA area, power and maximum clock frequency are not measured.

### Reproduce the comparison from the project directory

Select the downloaded compiler, then run both builds in the same shell:

```bash
COREV_DIR="$HOME/riscv-snn-tools/corev-20240530"
export RISCV_GCC="$COREV_DIR/corev-openhw-gcc-macos-20240530/bin/riscv32-corev-elf-gcc"
python3 "snn software test/run_tests.py" --target core --impl 1
python3 "snn software test/run_tests.py" --target core --impl 1 \
  --corev-mem --corev-hwlp
```

### Saved evidence

In snn software test/: last_core_1_hybrid.log and last_core_1_hybrid.dis are the new-compiler baseline; last_core_1_hybrid_xcvmem_xcvhwlp.log and the matching .dis file contain the extended run. These last-run files may be replaced by later executions.

Implementation and hardware references: snn software test/run_tests.py; snn software test/snn.c; cv32e40p/docs/source/corev_hw_loop.rst; cv32e40p/docs/source/instruction_set_extensions.rst. Earlier reports using xPack GCC 15.2 have a different baseline and should retain their original measurements.


<!-- pagebreak -->

## Custom instructions combined with extensions

Implementation 2 was rebuilt with the same Embecosm CORE-V GCC 14.1.0, once without xcvmem/xcvhwlp and once with both. Both builds use the custom widen-and-add instructions for safe direct accumulation and zero-initialized batches. Source, model, inputs, RTL, -O2 optimization and memory timing are identical within each comparison.

### Main results: custom code before and after

| Workload | Custom baseline | Custom + extensions | Fewer cycles |
| --- | --- | --- | --- |
| Four synthetic sequences | 3,730,097 | 3,075,661 | 17.54% |
| Ten recorded N-MNIST digits | 9,444,962 | 7,920,691 | 16.14% |

The synthetic gain is 1.213x; the recorded gain is 1.192x. These are the combined effects of xcvmem and xcvhwlp on custom-instruction software. Neither extension was measured alone. The new baselines differ from older xPack-compiler measurements; the percentages above use only the new same-compiler runs.

### Recorded inputs: one fixed sample of each digit

| Digit | Custom baseline | Custom + extensions | Cycles saved |
| --- | --- | --- | --- |
| 0 | 1,118,679 | 937,403 | 181,276 |
| 1 | 486,221 | 409,056 | 77,165 |
| 2 | 1,035,220 | 868,943 | 166,277 |
| 3 | 1,262,957 | 1,057,092 | 205,865 |
| 4 | 777,450 | 652,845 | 124,605 |
| 5 | 983,168 | 824,847 | 158,321 |
| 6 | 1,064,357 | 890,786 | 173,571 |
| 7 | 782,516 | 658,728 | 123,788 |
| 8 | 1,099,797 | 920,109 | 179,688 |
| 9 | 834,597 | 700,882 | 133,715 |
| Total | 9,444,962 | 7,920,691 | 1,524,271 |

Both recorded builds passed 712/712 checks, matched all 385 active-step reference states and predicted all ten selected labels correctly. Inputs contain 42,568 exported events. Both synthetic builds passed 344/344 checks across 17 active steps. All four executions exited successfully in RTL simulation with phase profiling disabled.

This is a fixed recorded subset, not whole-dataset accuracy. The timed intervals are the same snn_process_step intervals described earlier. No additional C or RTL changes were made for these runs.


<!-- pagebreak -->

## Custom instructions inside a hardware loop

The extended implementation-2 disassembly contains a hardware loop around both custom operations. This excerpt is from the synthetic executable. Bytes and symbol annotations are omitted; the .insn lines are exactly how this objdump displays our unnamed encodings.

```asm
ea0:  cv.setup  0,a4,ecc
ea4:  slli      t1,a7,0x2
ea8:  cv.lw     t1,t1(t3)
eac:  lw        a6,0(a5)
eb0:  lw        a4,4(a5)
eb4:  .insn     4, 0x0068582b
eb8:  .insn     4, 0x0267572b
ebc:  sw        a6,0(a5)
ec0:  sw        a4,4(a5)
ec4:  addi      a7,a7,1
ec8:  addi      a5,a5,8
ecc:  addi      a3,a3,2        # Outside the hardware loop
```

The body runs from 0xea4 through 0xec8. The word 0x0068582b decodes to snn.acc.lo a6,a6,t1; 0x0267572b decodes to snn.acc.hi a4,a4,t1. Both use opcode 0x2B and funct3=5, with funct7=0/1. Together they update four neuron voltages inside the hardware loop.

The runner verifies both actual custom encodings and the absence of ordinary cv.add.h/cv.sll.sci.h/cv.sra.sci.h instructions. The inner cv.lw is register-indexed; the base t3 is unchanged. Post-increment operations occur elsewhere. The synthetic firmware contains 19 post-increment accesses and 32 loop-configuration instructions; the recorded firmware contains 19 and 34, respectively. These are static whole-firmware counts.

### Relation to the ordinary-SIMD result

On the same synthetic inputs and compiler, ordinary SIMD with both extensions takes 3,781,156 cycles; custom instructions with both take 3,075,661. The custom version uses 18.66% fewer cycles. Against ordinary SIMD without either extension (4,424,368), the complete custom-plus-extensions version saves 30.48%.

### Reproduce and locate the evidence

After setting RISCV_GCC as described earlier, run the following commands. Add --dataset nmnist to both commands for the recorded comparison.

```bash
python3 "snn software test/run_tests.py" --target core --impl 2
python3 "snn software test/run_tests.py" --target core --impl 2 \
  --corev-mem --corev-hwlp
```

The eight new log/disassembly files are saved in Reports/Results/COREV_Custom_2026-11-13/. Baseline filenames end in _hybrid; extended filenames add _xcvmem_xcvhwlp. Recorded filenames also include _nmnist. Earlier baseline logs in the software directory were preserved so existing reports keep their original evidence.

