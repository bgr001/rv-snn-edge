# Training plan

This plan covers the next training work on the university HPC. It is based on
the state of the project before the competitor review, so it uses only our own
records, our own pre-committed bars and the experiments already written in the
project notebook. Local results remain the reference for what was tested before,
but no local result files will be pushed to this repository. Sakura results will
live in their own namespace, and the two setups will not be mixed.

## State at the start

The HPC environment is working. Sakura has Python 3.13, torch 2.15.0 plus cpu,
tonic 1.7.0, snntorch 1.0.0, h5py 3.16.0 and numpy 2.5.4. The DVS Gesture raw
data and the w2000 pool-4 cache are present under the remote home directory.

A 40-epoch h96 seed-2 run on Sakura reproduced the local champion closely
enough to trust the port: best validation 0.8741 at epoch 30, test 208 of 264
recordings, peak |V| 21,227 and the gate passed. That differs from the local
record by one test recording and about 0.4 validation points. Because the two
machines are not bit-identical, all new comparisons will use a reference arm
run on Sakura in the same batch.

The smoke fingerprint on Sakura is one-epoch h80 seed 1 with the default path,
which reproducibly gives epoch-0 validation 0.3636 there. Any code change that
leaves the default path untouched must reproduce that value before we trust an
experiment built on top of it.

## First batch: reference arm

The first job is a pure reference arm, with no new augmentation and no new
hyperparameter. Its purpose is to establish the Sakura baseline under the exact
protocol we will use for the first experiment.

Configuration:

| Item | Value |
|---|---|
| Architecture | dense h96, one hidden LIF layer |
| Window | 2000 ms, tick-anchored binning |
| Bin width | 256 ticks, 7.8125 ms |
| Pooling | 4, giving 32 by 32 by 2 inputs |
| Weights | int8 quantisation aware training, cap 7 |
| Decay | beta 7/8 |
| Epochs | 20 |
| Seeds | 0, 1 and 2 |
| Validation | subject holdout 9, 17 and 20, 143 recordings |
| Evaluation | full 264 recordings, integer event mode |
| Gate | peak magnitude at most 32,767 and zero clamps |

Each seed runs in its own working directory so the default artifact names
cannot collide. The data directory is symlinked into each working directory.
The three jobs run on three separate compute nodes in the short_mdbf partition.

For each seed we record best validation and its epoch, final validation, test
accuracy over the full 264 recordings, peak |V|, clamps and the hardware gate
line. These numbers become the Sakura reference. They are not compared to the
local screening numbers for selection.

## Second batch: label-aware symmetry augmentation

This is the first new training idea to test. It targets the two named error
clusters in the shipped model: forward roll predicted as backward roll, and
right-arm counterclockwise predicted as right-arm clockwise. It also addresses
the left and right accuracy gap seen in the per-class table.

The plan is to add two training-only transforms:

- Time reversal with polarity inversion. An event records the sign of a
  brightness derivative, so reversing time flips that sign. The label map swaps
  forward roll with backward roll, and clockwise with counterclockwise for each
  arm. Wave and clap stay unchanged.
- Horizontal flip with the label map checked visually on sample recordings
  before training. Right wave maps to left wave, right-arm clockwise maps to
  left-arm counterclockwise, and the reverse mapping also holds. Forward and
  backward roll and clap are treated as flip invariant unless the sample check
  says otherwise.

The transform is applied only to training recordings. The validation holdout,
the test recordings and the window boundaries are untouched. The augmented arm
uses the same h96, 20-epoch, 2 s, cap-7 recipe and the same three seeds as the
reference arm. The default path with both transforms off must reproduce the
Sakura smoke fingerprint 0.3636 before the experiment runs.

Decision rule: compare the three-seed mean best validation of the augmented arm
against the Sakura reference from the same batch. With three seeds, a gap below
about 4.5 validation points is not evidence. All seeds must pass the hardware
gate or have a gate failure explained. If the arm clears the pre-committed
0.7452 promotion bar, beats the reference by more than the noise band and has no
unexplained gate failure, it moves to a 40-epoch confirmation. If not, record it
as a screened negative and continue.

## Later experiments, in order

1. Mixed-timescale membranes under wider voltage semantics. The old mixed-beta
   screen lost two of three seeds to int16 clamping, so its accuracy question
   was never read cleanly. The integer golden model must first be changed to
   model the wider membrane range used by the HWPE guard bits. Then rerun the
   same 20-epoch h80 screen with three seeds and compare against a same-batch
   reference. This is cheap and high information.

2. Reset-mode ablation. The training script currently uses reset by subtraction
   at line 167. A hard-reset or no-leak variant is a small code change, but it
   changes voltage semantics, so the gate must be rechecked. Three seeds at the
   same recipe are enough for a screening verdict under the usual noise rule.

3. Finer time bins. Step shift 7 gives 3.9 ms bins instead of 7.8 ms. The DVS
   bin width has never been varied, only the window length. This needs a new
   cache to be built or regenerated, then the same three-seed screen at step
   shift 8 as the reference.

4. Conv-32 revival under a wider voltage model. Voltage was one of the two
   blockers for conv-32, but its seven-point accuracy deficit was the other.
   Run a screening arm, compare against the dense reference, and stop if the
   accuracy gap remains. Conv-128 stays excluded on state memory.

5. Voltage-aware training constraint. Add a penalty or weight-magnitude bound
   that keeps peak |V| inside the limit during quantisation aware training.
   This is a companion idea for configurations that fail the gate routinely,
   not a redo of the shipped model.

6. RSNN with a plain recurrent LIF layer. This is the most expensive item. It
   needs a BPTT path through a recurrent matrix, 6 to 10 seeds per arm because
   of the measured seed noise, and a second matrix multiply on the hardware
   side. Run it only after the cheaper temporal-memory ideas have reported.

## What we cannot easily do yet

| Item | Why it is blocked | What must happen first |
|---|---|---|
| Core simulation with the shipped h96 model | All vectors in the hardware drop are h64 N-MNIST, and the runtime event index is 34 by 34 shaped | Write a DVS exporter from our golden model, fix the event index to 32 by 32, regenerate the h96 component tests |
| Real chip or board run | The drop is a Verilator test system with no PULPissimo boot flow, UART driver, timer definition or live DVS input path | Obtain the platform scaffold for the chip side, integrate it, then run a host functional check |
| int32 membrane in RTL | The HWPE has 20 bit state with four guard bits but clamps to int16 at firing; widening needs an RTL change | Change the RTL clamps, mirror the semantics in the golden model, verify the state layout and rerun the gate |
| Synthesis, area, power and timing | Sakura has no Vivado environment and the modified RTL lives outside this repository | Run synthesis in the toolchain used for the chip RTL and record the numbers separately from accuracy |
| conv-128 | State memory alone is 369 kB at int16, more than the whole scratchpad | Do not schedule it unless the architecture changes to streaming, which is a separate project |
| PULPissimo integration | Current validation is core level simulation, not the SoC | Treat it as long-term work after the firmware prerequisites are done |

## Rough time estimates

These are based on measured Sakura runtimes, not on guesswork about hardware.

| Task | Estimate |
|---|---|
| One-epoch smoke on Sakura | about 3 minutes compute |
| One 20-epoch h96 run | about 12 to 15 minutes |
| Three-seed reference batch on three nodes | about 15 to 20 minutes wall clock, plus queue time |
| Augmentation code change and smoke verification | about 1 to 2 hours of focused work |
| Three-seed augmented screen | about 15 to 20 minutes |
| 40-epoch confirmation for a promoted arm | about 25 minutes per seed |
| Mixed-beta golden-model change plus screen | about 1 hour of code work plus 15 to 20 minutes of runs |
| Reset-mode flag plus screen | about 1 hour of code work plus 15 to 20 minutes of runs |
| Step-shift 7 cache build plus screen | about 30 minutes for cache generation plus 15 to 20 minutes of runs |
| Conv-32 screen | about 1 hour of setup and 30 to 45 minutes of runs |
| RSNN implementation and screening | several hours of code work, then 6 to 10 seeds per arm |
| DVS exporter and h96 vector regeneration | a focused code task before any core simulation |

## Decision points

After the reference arm finishes, we record its numbers and decide whether the
environment is stable enough to run the augmented arm. If the augmented arm
wins under the pre-committed rule, we run a 40-epoch confirmation and only then
talk about promotion. If it loses, we keep it as a documented negative and move
to the mixed-beta wider-voltage retest.

No test-set result from a screening arm is used to pick a checkpoint. The test
set is scored once at the end of each run, exactly as in the existing protocol.
