# Recurrent LIF

## Plan

This document fixes the protocol for the recurrent LIF experiment before any
job is submitted. No HPC job has been submitted from this plan.

The model adds a recurrent weight matrix on hidden layer 1. At every step the
hidden input is the feedforward input plus the previous hidden spike vector
multiplied by the recurrent matrix. The recurrence is trained with the existing
surrogate-gradient backpropagation through time. The integer golden model uses
the same recurrent matrix quantised at the feedforward weight scale, so the
clock-driven and event-driven paths remain comparable.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

| Arm | Seeds | Training rule |
|---|---|---|
| Reference | 0, 1, 2 | feedforward dense h96, no recurrence |
| RSNN | 0, 1, 2 | dense h96 plus recurrent hidden matrix, --rsnn |

The recurrent matrix adds 96 times 96 equals 9216 bytes, bringing total int8
weights to 206,976 bytes, 78.9 percent of the 256 KiB scratchpad. Header export
is deferred because the current hardware path has no recurrent accumulation.

Decision rule: every seed must pass the hardware gate with zero clamps. Because
six seeds are used per arm where possible, the three-seed 4.5 point noise band
is treated as a lower bound on uncertainty. Promotion consideration requires
mean best validation above 0.7452 and a gain over the reference greater than
the applicable noise band. The test set is scored once at the end of each run
and is never used for selection.

## Result

Six h96 20-epoch runs at 16-bit voltage semantics, window 2000 ms,
tick-anchored binning, pool 4, cap 7, beta 7/8, validation subjects 9/17/20,
full 264-recording test. Slurm array job 163196, reference seeds on cn19 to
cn21 and RSNN seeds on cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 19 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 17 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 12 | 0.7045 | 191/264 | 20445 | PASS |
| RSNN | 0 | 0.7762 | 15 | 0.6439 | 170/264 | 22565 | PASS |
| RSNN | 1 | 0.7902 | 17 | 0.6780 | 179/264 | 25787 | PASS |
| RSNN | 2 | 0.7762 | 18 | 0.6553 | 173/264 | 25052 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83
percent. RSNN means: best validation 0.7809 plus or minus 0.0081, test 65.91
percent plus or minus 1.74. All six seeds pass the hardware gate. Clock-driven
and event-driven integer predictions are identical on all samples; spike-count
agreement is 0.9962 in every run, matching the feedforward baseline.

**Verdict:** rejected. The recurrent model loses 5.6 validation points and 4.9 test
points against the same-batch reference, both beyond the pre-committed three-seed
noise band for validation. Adding recurrence did not improve the mirror-pair
problem enough to pay for itself at this training length. This closes the last
item in the training plan.

Raw logs: logs/rsnn_0_163196.log through rsnn_5_163196.log