# Matched CPU and HWPE report
## Complete offload timing with the original correctness checks
**RISC-V graduation project | 16 November 2026**

With one-cycle memory, the fastest tiled custom software takes **4,878,710 cycles** on the ten recorded N-MNIST digits. CPU-plus-HWPE takes **1,616,351 cycles**, including CPU filtering, all job-register writes, trigger, polling, required result reads, and bitmap clearing: **3.018x speedup and 66.87% fewer cycles**. Both pass **712/712 checks and 10/10 selected labels**.

On the four synthetic sequences, totals are **1,676,288 versus 529,729 cycles**, a **3.164x speedup** with **344/344 checks** in both variants. All voltages and count traces match the original rounded reference. The earlier class-5 prediction error is resolved.

### Fresh matched measurements
Both firmware variants execute on the same instantiated CV32E40P-plus-HWPE test system. Memory latency is changed for both together. Headline totals are unprofiled mcycle differences around the same snn_process_step API; they are not engine busy counts or whole-test simulation totals.

| Workload | Memory latency | Software cycles | CPU plus HWPE cycles | Speedup |
| --- | ---: | ---: | ---: | ---: |
| Four synthetic sequences | 1 | 1,676,288 | 529,729 | 3.164x |
| Four synthetic sequences | 3 | 3,385,114 | 1,028,135 | 3.292x |
| Ten N-MNIST recordings | 1 | 4,878,710 | 1,616,351 | 3.018x |
| Ten N-MNIST recordings | 3 | 9,750,167 | 3,133,901 | 3.111x |

Memory latency is accepted-request to consumed-response latency in clock cycles. The one-cycle software runs reproduce the earlier fastest results exactly. With three-cycle memory, N-MNIST falls from **9,750,167 to 3,133,901 cycles**, giving **3.111x**, with the same 712/712 checks and ten labels correct.

### The primary baseline
The baseline is the fastest register-tiled custom build with hardware loops and memory extensions, using Embecosm CORE-V GCC 14.1.0, -O2, and rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp. COREV_PULP=1 and FPU=0 apply to both variants. Disassembly checks verify custom low/high operations, hardware loops, and post-increment spike loads in the baseline.

The older **7,920,691-cycle** recorded result is custom instructions plus extensions before register tiling. It remains historical context, not the performance denominator. No scalar or plain-SIMD baseline is used to enlarge the reported HWPE gain.

### Scope
This is an integrated standalone CPU-plus-HWPE simulation, **not PULPissimo** or an FPGA result. It establishes matched cycle performance in the stated model. A later PULPissimo deployment must rerun both variants there.


<!-- pagebreak -->

# Platform timing and engine assumptions
## What is shared between the two variants

One Verilator executable instantiates the real CV32E40P and the real snn_hwpe. Both programs use the same 1 MiB memory, compiler flags, exported weights, event groups and reference arrays. The engine is present but idle for the software-only program. Data RAM has four interleaved 32-bit banks, one accepted access per bank per clock, with CPU priority followed by HWPE ports 0 through 3. Instruction fetch uses a separate read port in both runs.

The same executable is run with memory response latency 1 and 3. RAM responses are pipelined; CPU data transactions retain order through a single-outstanding-request adapter. Peripheral accesses receive a one-cycle response. The measured polling workloads produced zero data-bank conflicts because the waiting CPU reads MMIO; this is not a contention-heavy SoC experiment.

### What the measured interval includes
The core reads mcycle immediately before and after snn_process_step. The HWPE path performs event decoding and duplicate filtering, writes SPIKE_PTR, W1_PTR, W2_PTR, STEP_CFG and TH_CFG, writes TRIGGER, polls STATUS, reads three packed counter words, expands them into the application's count array, and clears the bitmap. All of that is timed.

Reset and initial-state setup, reference comparisons, diagnostic neuron-voltage dumps, console output and snn_predict are outside the interval in both variants. The returned class counters are read inside timing; voltage dumps exist only for verification. Waiting is real CPU polling, not an externally supplied completion signal or a synthetic driver delay. No WFI or interrupt service routine is used, and no energy saving is claimed.

### Fixed engine configuration
The first layer is fully connected, with 2312 model inputs and 64 hidden neurons. The recorded model has 10 classes padded to 12 weights per row. The engine's additional class 10 and padding slot 11 receive zero weights. Thresholds are 128 and 64. Weights are signed int8; **WEIGHTS_0213=1 consumes the original 0,2,1,3 byte order directly**, without a conversion pass.

The engine holds 64 plus 12 signed 20-bit voltage registers internally. It sums weights in those registers, clamps once to signed 16-bit range before firing, and subtracts the threshold once when voltage exceeds it. It does not use the software's 256-input SIMD batches. With at most 2312 unique inputs, int8 weights, signed 16-bit starting state and decay at most one, the first-layer sum bounds -328,704 and 326,391 fit in signed 20 bits. The RTL does not enforce that input bound.

Output counters saturate at 255; software counters are wider. All supplied traces fit below that limit, so the required tests are equivalent. Longer windows need an explicit counter-width decision. Convolution, other neuron counts or new weight precision requires revisiting address generation, byte selection, working-state range and state capacity.

### State access and portability
CPU MMIO windows at 0x100 and 0x200 initialize and inspect neuron state while idle; 0x30 and 0x34 retain the last hidden firing mask for tests. These replace hierarchical fixture forcing. Normal inference preserves neuron state inside the engine between steps. The platform is not a claim about PULPissimo capacity, real bank arbitration, maximum clock frequency, area or power.


<!-- pagebreak -->

# Correctness and sparse step overhead
## The original assertions now run through the CPU driver

Both unprofiled variants pass **344/344 synthetic checks** and **712/712 recorded checks** at each memory latency. The suite retains the original expectations for decay, LIF updates, weight sums, overflow and batch boundaries, supplied output traces, full-network voltages, counters and predictions. All **17/17 synthetic** and **385/385 recorded** active-step states agree, including **10/10 selected labels**. These labels are not whole-dataset accuracy.

Component entry points in snn_hwpe.c submit real MMIO jobs too. Their adapters load state and pad smaller weight widths to the fixed 64-neuron hardware shape outside inference timing. Full-network jobs use the original W1/W2 directly; there is no software accumulation or firing fallback. Diagnostic voltage collection occurs after the outer timer and before the unchanged state assertions.

### The numerical fix and start handshake
Both decay paths now add 16384 before the signed Q15 shift, matching software's rounded arithmetic. STATUS includes a pending start pulse, preventing a CPU status read from observing IDLE just before the FSM enters DECAY. The configured packed-weight selection preserves all existing voltage-index expressions.

Profiled CPU runs pass 346/346 and 714/714 because they add two CPU custom-routing probes. Profiled HWPE runs pass the original 344/344 and 712/712; they do not pretend to exercise a CPU direct/batched router. A separate rounded-arithmetic module regression also passed 323 timesteps with staggered grants and delayed responses.

### Sparse diagnostic measurements
Each row averages 16 real calls with the indicated number of distinct inputs per call, starting from reset for that row. Both implementations use the same events and weights; complete state/count signatures match across variants and both memory latencies. Values include setup, wait and required result reads, not just device time.

| Inputs per step | CPU latency 1 | HWPE latency 1 | CPU latency 3 | HWPE latency 3 |
| --- | ---: | ---: | ---: | ---: |
| 0 | 2,282.00 | 208.00 | 4,178.00 | 383.00 |
| 1 | 2,567.00 | 252.00 | 4,810.00 | 468.00 |
| 2 | 2,672.00 | 295.00 | 5,040.00 | 548.00 |
| 4 | 2,882.00 | 375.00 | 5,500.00 | 717.00 |
| 8 | 3,369.88 | 542.12 | 6,553.75 | 1,051.06 |
| 16 | 4,225.81 | 873.75 | 8,425.12 | 1,719.75 |
| 32 | 5,937.06 | 1,537.00 | 12,167.00 | 3,061.06 |
| 64 | 9,654.62 | 2,870.25 | 20,241.25 | 5,767.88 |

Units are total CPU clock cycles per call. An explicitly empty step still costs **208 cycles** with offload at latency 1, compared with **2,282 in software**, because both implementations still perform decay and firing. Empty calls are diagnostic; the event-driven application can skip silent intervals and apply accumulated decay later.

No negative crossover appeared in these cases: offload remained beneficial even for one or zero inputs. The fixed cost is nevertheless measured and included. That observation does not establish the same crossover on a different SoC, driver, interrupt policy or engine that offloads less work.


<!-- pagebreak -->

# The new bottleneck after offload
## Measured CPU phases on the recorded workload

This table comes from new instrumented runs on the matched one-cycle system. Each percentage uses its own profiled total. The unprofiled totals on page 1 remain the performance results; the instrumented totals below are for diagnosis.

| CPU phase | Software cycles and share | CPU plus HWPE cycles and share |
| --- | ---: | ---: |
| Input filtering | 1,231,951 (25.01%) | 1,231,951 (77.13%) |
| CPU decay accumulation firing and counting | 3,520,463 (71.47%) | 0 (0.00%) |
| HWPE job setup | 0 (0.00%) | 13,010 (0.81%) |
| CPU wait for engine completion | 0 (0.00%) | 147,061 (9.21%) |
| Required counter readback | 0 (0.00%) | 48,510 (3.04%) |
| Bitmap clearing | 127,492 (2.59%) | 127,513 (7.98%) |
| Outside measured phases | 45,815 (0.93%) | 29,260 (1.83%) |
| Profiled inference total | 4,925,721 (100%) | 1,597,305 (100%) |

Input filtering is now the measured bottleneck: **77.13%** of the HWPE build's profiled inference time. Its absolute cost is unchanged at **1,231,951 cycles**. Bitmap clearing takes 7.98%; waiting for the engine is 9.21%. The engine has removed most of the CPU's neural arithmetic, leaving CPU input handling dominant.

### Offload overhead is visible rather than assumed free
Measured job setup costs **13,010 cycles** across 385 calls, about 33.79 per call. Required result readback costs **48,510 cycles**, or **126 per call**. Waiting costs **147,061 cycles**, including engine progress and actual polling. These are instrumented phase intervals, not overhead subtracted from the headline totals.

The wait interval already includes elapsed engine work. Adding a separate engine-busy counter to it would double-count overlapping time. Setup and wait can overlap with the engine internally after TRIGGER; the CPU phase intervals themselves do not overlap and sum with the other phases to the profiled total.

### Amdahl analysis using the fastest baseline
Hidden plus output accumulation occupied 60.49% of the fastest CPU profile. If only that work became free, unchanged remaining work would limit improvement to **2.53x**. The current engine also handles decay, firing and counting, covering 71.47% of that profile; making all those phases free gives a diagnostic bound of **3.51x**, before offload cost. The old scalar accumulation share is not used for either bound.

At three-cycle memory the HWPE profile totals **3,092,894 cycles**; filtering consumes about **72.30%** and waiting about **13.54%**. The profile and performance totals differ because instrumentation changes generated code and layout: the one-cycle profiled HWPE total is lower than its unprofiled total. No profiling-overhead subtraction or mixing of denominators is used.


<!-- pagebreak -->

# Results by sequence and recording
## Unprofiled totals with matching memory timing

Each CPU column is the fastest tiled custom baseline rerun in the shared test system. Each HWPE column is the full snn_process_step CPU interval, including filtering, MMIO setup, polling, count readback and bitmap clearing. Compare columns with the same memory latency.

### Four synthetic sequences
The four sequences contain 14,728 raw events over 17 active steps and cover duplicates, dense/sparse activity, long gaps and near-limit initial voltages. Initial state is loaded through CPU MMIO outside timing, matching the baseline's untimed initialization.

| Sequence | CPU latency 1 | HWPE latency 1 | CPU latency 3 | HWPE latency 3 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 38,550 | 9,958 | 77,416 | 19,488 |
| 2 | 49,999 | 16,837 | 99,835 | 32,515 |
| 3 | 1,053,599 | 333,950 | 2,128,326 | 648,170 |
| 4 | 534,140 | 168,984 | 1,079,537 | 327,962 |
| Total | 1,676,288 | 529,729 | 3,385,114 | 1,028,135 |

### Ten selected N-MNIST recordings
Both variants see 42,568 raw events over 385 active timesteps. All ten predictions match their labels at both memory latencies, and every state check passes. The class-5 prediction is now 5, not the earlier truncating hardware's 4.

| Label | CPU latency 1 | HWPE latency 1 | CPU latency 3 | HWPE latency 3 |
| --- | ---: | ---: | ---: | ---: |
| 0 | 570,179 | 196,168 | 1,138,597 | 378,944 |
| 1 | 272,420 | 72,762 | 545,977 | 144,170 |
| 2 | 532,733 | 180,474 | 1,063,540 | 349,168 |
| 3 | 638,405 | 224,048 | 1,275,038 | 432,596 |
| 4 | 408,464 | 126,110 | 817,444 | 245,745 |
| 5 | 508,073 | 174,121 | 1,014,251 | 336,566 |
| 6 | 540,619 | 180,113 | 1,081,089 | 348,707 |
| 7 | 413,042 | 130,526 | 825,524 | 253,910 |
| 8 | 557,998 | 193,447 | 1,114,993 | 374,220 |
| 9 | 436,777 | 138,582 | 873,714 | 269,875 |
| Total | 4,878,710 | 1,616,351 | 9,750,167 | 3,133,901 |

The 3.018x and 3.111x recorded gains are measured cycle ratios within each matched platform setting. They do not combine a stalled HWPE run with an ideal-memory software baseline. A frequency or power comparison requires synthesis or physical measurements, which are outside these runs.


<!-- pagebreak -->

# Reproduce and inspect the evidence
## Run the same CPU programs and memory models

From the project root, with Verilator and the existing CORE-V GCC installed:

```sh
HWPE_BUILD_DIR=/private/tmp/hwpe_reproduce
python3 Simulation/snn_hwpe/run.py \
  --build-dir "$HWPE_BUILD_DIR" \
  --results /private/tmp/hwpe_reproduce_results
python3 Simulation/snn_hwpe/run_micro.py \
  --build-dir "$HWPE_BUILD_DIR" \
  --results /private/tmp/hwpe_reproduce_results
```

The full runner builds one CPU-plus-HWPE simulator, compiles software and HWPE firmware with matching flags, and executes both datasets with profiling off/on at latencies 1 and 3: **16 full-suite runs**. The sparse runner adds four executions and verifies identical state signatures. The CPU program's mcycle interval is the performance source; whole-simulation cycles include the test harness and are not substituted for inference timing.

### Files for review
```text
Simulation/snn_hwpe/tb.sv         Shared platform and memory model
Simulation/snn_hwpe/run.py        Build and full-suite runner
Simulation/snn_hwpe/run_micro.py  Sparse-step runner
snn software test/snn_hwpe.c      Actual CPU offload driver
cv32e40p/rtl/hwpe.sv              Rounded decay and state MMIO
```

The baseline implementation snn.c is unchanged. Test-main additions load and collect HWPE context outside the existing timer and preserve the original expected arrays and assertions. The original hardware voltage-index expressions are retained. Byte-enable support for partial peripheral writes is still outside scope; the driver uses full-word register accesses.

### Saved results and source pins
```text
Reports/Results/HWPE_Integrated_2026-11-16/
  summary.json and micro_summary.json
  software_* and hwpe_* logs and disassemblies
  micro_* logs
  rounded_standalone_regression.log
  sources/ snapshots of the tested RTL and software
```

summary.json records each command, compiler path, ISA flags, checks, cycle totals, sequence breakdown and source hashes. The simulator log also records actual HWPE jobs and memory reads, showing the engine executed. Bank-stall counters were zero in the measured polling workloads; no contention behavior is claimed beyond the stated model.

Tested HWPE RTL SHA-256:
```text
dfd39a8dd0d761137884ee0075f52b15fe1442bc0046eb283f1c6c1c91849278
```

### Relationship to earlier reports
The earlier device-only report is archived under Reports/Previous as SNN_HWPE_Device_Only_Report_2026-11-16. Its small engine latencies excluded CPU overhead and used truncating arithmetic; they are not the current speedup results. The 7,920,691-cycle untiled and 4,878,710-cycle tiled CPU results remain documented in the extension and tiling reports. The new one-cycle CPU run reproduces the tiled figure exactly.

This report satisfies the matched-measurement criteria on the integrated standalone test platform. PULPissimo integration, real interconnect behavior, hardware timing closure and energy remain separate deployment work; both variants must be rerun on that platform before claiming those results.

