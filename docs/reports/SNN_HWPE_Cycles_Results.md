# HWPE cycle measurements against existing report workloads

**Historical device-only measurement before CPU integration and the rounding
fix.** For the new matched CPU-plus-HWPE runs, original correctness suites, and
measured setup/wait/readback costs, see [the current report](SNN_HWPE_Cycles_Report.md).
The old values and source hashes below are retained as evidence, not current
equivalent-inference speedups.

Measured 16 November 2026 with the actual `cv32e40p/rtl/hwpe.sv` and Verilator
5.054. No RTL or software inference implementation was changed for this check.

The current HWPE takes **64,586 trigger-to-interrupt cycles on the four synthetic
sequences** and **147,646 on the ten N-MNIST recordings** with immediate grants
and one-cycle read responses. Those counts are device latency from a prepared
spike list, not total CPU-plus-HWPE inference time.

**A numerical mismatch also needs attention before claiming an equivalent
implementation speedup:** software rounds Q15 decay, while the current HWPE
truncates it. The HWPE matches its truncating reference on every replayed step,
but differs from the software report states and predicts the selected class-5
recording as class 4. It gets 9/10 selected recording labels, versus the report's
10/10. This is a selected subset, not full-dataset accuracy.

## Cycle comparison and measurement boundaries

| Implementation / boundary | Four synthetic sequences, 17 steps | Ten N-MNIST recordings, 385 steps |
|---|---:|---:|
| Tiled ordinary SIMD: full software step | 2,442,933 | 6,571,242 |
| Tiled custom SIMD: full software step | 1,676,288 | 4,878,710 |
| Current HWPE: accepted trigger to interrupt, ideal memory | **64,586** | **147,646** |
| Current HWPE: accepted trigger to interrupt, stalled memory | 321,084 | 720,880 |

The CPU figures are the saved, unprofiled results from
[the tiled comparison](SNN_Tiled_SIMD_Custom_Results.md), not fresh CPU runs.
Their logs were checked against this replay's sequence counts, raw-event counts,
and timestep counts. Both CPU variants use CORE-V memory/loop extensions and
one-cycle memory responses.

Software timing includes input duplicate filtering, spike-list construction,
decay, both accumulations and firing stages, output counting, and bitmap
clearing. HWPE timing begins when the TRIGGER write is accepted and ends when
`evt_o` first asserts in DONE. It excludes CPU filtering, creating/transferring
the spike list, register configuration before the trigger, CPU result reads,
interrupt service, and other CPU control costs. Dataset loading, correctness
checks, and console output are excluded from both relevant measurement windows.

Therefore the ratio of a software-total entry to an HWPE entry is **not a
measured end-to-end speedup**. As additional context, the saved custom N-MNIST
profile spent 1,231,951 cycles on input filtering and 127,492 on bitmap clearing;
that work is absent from the HWPE measurement. Profiled and unprofiled CPU totals
must not be mixed to manufacture a measured system total.

Ideal memory supplies four independent 32-bit ports, immediate grants, and a
response one cycle after acceptance, including simultaneous response/new-grant
operation. The stalled mode uses independent per-port grant stalls (25% denial
probability) and response delays of 1..7 cycles with seed 1. It is a sensitivity
test, not a measured SoC memory system or a worst-case bound. Clock-frequency,
area, and energy differences have not been measured.

## Where the HWPE cycles go

These are actual FSM cycle counts, excluding the one-cycle accepted-command
delay per step and excluding the DONE pulse itself.

| State | Synthetic ideal | Synthetic stalled | N-MNIST ideal | N-MNIST stalled |
|---|---:|---:|---:|---:|
| DECAY | 85 | 85 | 1,925 | 1,925 |
| FETCH_SPIKES | 5,475 | 19,853 | 11,997 | 42,655 |
| ACCUM_L1 | 58,336 | 298,001 | 122,488 | 625,581 |
| FIRE_L1, including response drain | 34 | 90 | 770 | 2,186 |
| ACCUM_L2 | 607 | 2,948 | 9,313 | 45,979 |
| FIRE_L2, including response drain | 32 | 90 | 768 | 2,169 |
| Total active FSM cycles | **64,569** | **321,067** | **147,261** | **720,495** |
| Command acceptance to DECAY delay | 17 | 17 | 385 | 385 |
| Accepted trigger to DONE/interrupt | **64,586** | **321,084** | **147,646** | **720,880** |

The four synthetic sequences contain 14,728 raw events and 14,584 unique input
spikes after per-step duplicate removal. N-MNIST contains 42,568 raw events and
30,622 unique input spikes. The current HWPE fires 607 hidden spikes on synthetic
inputs and 9,313 on the recordings.

For ideal memory, Layer-1 accumulation takes exactly **four cycles per unique
input spike**: four 16-neuron beats cover 64 neurons. Layer-2 accumulation takes
one cycle per firing hidden neuron: three ports cover all 12 padded outputs in
one beat. Each eight-index fetch batch costs three FETCH_SPIKES cycles.

All report timesteps contain at least one input. For these nonempty steps, the
observed ideal latency satisfies:

```text
trigger_to_DONE = 4*U + 3*B + H + 10*S - Z

U = total unique input spikes
B = sum of ceil(unique inputs in a step / 8)
H = total firing hidden neurons
S = number of active timesteps
Z = number of steps with no hidden spikes
```

Synthetic has B=1,825 and Z=2; N-MNIST has B=3,999 and Z=2. The formula agrees
exactly with the counted clocks. It is not a timing formula for arbitrary memory
stalls or empty-input steps.

## Sequence and recording detail

All HWPE entries below use the accepted-trigger-to-interrupt boundary.

| Synthetic sequence | Raw events | Steps | Tiled SIMD | Tiled custom | HWPE ideal | HWPE stalled |
|---|---:|---:|---:|---:|---:|---:|
| 1 | 220 | 5 | 51,148 | 38,550 | 1,121 | 5,357 |
| 2 | 444 | 4 | 67,099 | 49,999 | 1,502 | 7,301 |
| 3 | 9,344 | 5 | 1,543,270 | 1,053,599 | 41,171 | 204,919 |
| 4 | 4,720 | 3 | 781,416 | 534,140 | 20,792 | 103,507 |

| N-MNIST label | Steps | Tiled SIMD | Tiled custom | HWPE ideal | HWPE stalled | HWPE prediction |
|---|---:|---:|---:|---:|---:|---:|
| 0 | 39 | 773,633 | 570,179 | 17,655 | 86,274 | 0 |
| 1 | 38 | 351,292 | 272,420 | 7,116 | 33,894 | 1 |
| 2 | 39 | 719,041 | 532,733 | 16,235 | 79,363 | 2 |
| 3 | 39 | 869,625 | 638,405 | 19,994 | 98,141 | 3 |
| 4 | 39 | 545,436 | 408,464 | 12,043 | 58,462 | 4 |
| 5 | 38 | 684,059 | 508,073 | 15,326 | 75,099 | **4** |
| 6 | 39 | 735,077 | 540,619 | 16,870 | 82,724 | 6 |
| 7 | 38 | 550,104 | 413,042 | 12,098 | 58,799 | 7 |
| 8 | 37 | 758,707 | 557,998 | 17,363 | 85,052 | 8 |
| 9 | 39 | 584,268 | 436,777 | 12,946 | 63,072 | 9 |

## Numerical finding: decay rounding

The software's `mulsrn15` calculates:

```c
(v * beta + 16384) >> 15
```

This section documents the earlier standalone engine, whose decay truncated. The integrated
overlay in `pulpissimo/` now rounds with `+2^14` before the shift, matching the software. The
stored states below belong to the truncating variant and do not describe the current overlay.

The current hardware calculates the signed equivalent of:

```text
(v * beta) >>> 15
```

For voltage 4 and beta=7/8, software rounds 3.5 to 4, whereas hardware truncates
to 3. This difference accumulates over timesteps and changes threshold crossings
and eventually spike counts. For negative products, arithmetic right shift
rounds downward rather than toward zero.

The fixture exporter independently reconstructs rounded software and asserts
agreement with **all 17 synthetic and 385 N-MNIST stored reference states**. It
then generates a separate truncating reference for the unchanged HWPE. The RTL
matches every one of those 402 truncating states in both memory modes.

Against the rounded report reference, exact whole-state matches are only 8/17
synthetic steps and 10/385 recorded steps. Counter vectors still match all 17
synthetic steps, but only 270/385 recorded steps. Final synthetic predictions
match in all four cases; recorded predictions match in 9/10 cases. The recorded
class-5 error appears in both memory modes, so it is not caused by memory stalls.

The previous full-module simulation used a reference with the current HWPE's
truncating arithmetic. Its passing results validated that implementation and
handshakes; they did not establish equivalence to the software/training decay.
The cycle report is provisional for equivalent-inference performance until the
arithmetic agrees and the CPU/HWPE control path is measured together.

## Replay adaptations and limits

- Uses the existing `snn_params.h`, `snn_smoke_vectors.h`, and
  `snn_nmnist_vectors.h`, with TH1=128 and TH2=64.
- Removes duplicate inputs in the same first-occurrence order as the CPU and
  converts events to 2312-input indices before timing.
- Converts weight byte order from the SIMD layout 0,2,1,3 to the HWPE's natural
  0,1,2,3 order. Shapes are 2312x64 and 64x12 padded.
- The report network has 10 real classes. HWPE's additional class 10 receives
  zero weights, remains zero, and cannot fire with positive thresholds. The
  padded class 11 also receives zero weights.
- N=0 becomes beta=32768 (identity); gaps at least NMAX become beta=0; other
  gaps use the existing BETA_POW entry. This preserves software gap handling
  while retaining hardware's rounding difference.
- Counts in these short sequences never approach 255, so 8-bit saturation
  versus software's wider counters does not account for the observed mismatch.
- Sequences start with the normal clear command. Only synthetic sequence 4's
  existing nonzero initial voltages are preloaded hierarchically in the
  testbench, outside measurement: there is no voltage-load configuration
  register. No FSM states, masks, or response tags are forced.
- All 64 hidden voltages, all 12 stored output voltages, 11 counters, output
  spikes, and final read drain are checked after every step. The timed run is
  not a CPU/SoC integration or FPGA timing test.

## Reproduce and evidence

From the project root:

```sh
sh cv32e40p/example_tb/snn_hwpe/run_cycles.sh
```

The command exports both references, compiles the unchanged RTL, and runs both
memory modes. It prints a temporary artifact directory containing CSV phase
counts and logs. `PASS` in these logs means agreement with the **current
truncating hardware reference**, not agreement with the rounded report states.

[Saved evidence](../Results/HWPE_Cycles_2026-11-16/) contains per-step CSVs,
simulation logs (including actual DUT predictions), reference mismatch details,
source hashes, archived CPU baselines, and aggregated counts in `summary.json`.
The standalone runner and fixture exporter are under
`cv32e40p/example_tb/snn_hwpe/`.
