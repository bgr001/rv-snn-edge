# Step Shift7

## Plan

This screen tests halving the bin width from 7.8125 ms to 3.90625 ms while
keeping the 2000 ms window. The finer grid gives 512 frames instead of 256.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

| Arm | Seeds | Timer shift |
|---|---|---|
| Reference | 0, 1, 2 | --step-shift 8, 256 frames |
| Finer bins | 0, 1, 2 | --step-shift 7, 512 frames |

The step-7 cache is built with 1077 train and 264 test files. It records 1021
boundary event drops over 1166 transformed recordings, at most 11 per
recording. This is part of the configuration under test.

Decision rule: all seeds must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above 0.7452 and a gain
over the step-8 reference greater than about 4.5 validation points, the
pre-committed three-seed noise band. The test set is scored once at the end of
each run and is never used for selection.

## Result

Six h96 20-epoch runs at 16-bit voltage semantics, window 2000 ms, pool 4,
cap 7, beta 7/8, validation subjects 9/17/20, full 264-recording test. Slurm
array job 163168, step-8 reference seeds on cn19 to cn21 and step-7 seeds on
cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Step 8 | 0 | 0.8531 | 19 | 0.7311 | 193/264 | 20814 | PASS |
| Step 8 | 1 | 0.8322 | 17 | 0.6894 | 182/264 | 29284 | PASS |
| Step 8 | 2 | 0.8252 | 12 | 0.7045 | 191/264 | 20445 | PASS |
| Step 7 | 0 | 0.8182 | 19 | 0.7955 | 210/264 | 21120 | PASS |
| Step 7 | 1 | 0.8042 | 13 | 0.7348 | 194/264 | 17941 | PASS |
| Step 7 | 2 | 0.8182 | 19 | 0.7992 | 211/264 | 16264 | PASS |

**Step-8 means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
**Step-7 means:** best validation 0.8135 plus or minus 0.0081, test 77.65 percent
plus or minus 3.62. All six seeds pass the hardware gate.

**Verdict:** not promoted. The pre-committed rule uses validation means, and step 7
is 2.3 validation points below the step-8 reference, inside the 4.5 point noise
band with the wrong sign. The test accuracy of step 7 is 6.8 points higher, but
that difference is inside the roughly 8 point test-mean noise band and the test
set is never used for selection. It is recorded as an observation only.

The step-7 cache bakes in 1021 boundary event drops over 1166 recordings during
cache construction; the training runs show zero drops because they read cached
frames. Step-7 runs took about 25 minutes each versus about 13 minutes for step
8, because the recording has 512 frames instead of 256.

Raw logs: logs/step_0_163168.log through step_5_163168.log
