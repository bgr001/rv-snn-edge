# Reset Mode

## Plan

This screen tests the effect of removing the membrane leak and resetting fired
neurons to zero, against the shipped reset-by-subtraction rule with beta 7/8.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
20 epochs, validation subjects 9/17/20, full 264-recording test, 16-bit voltage
semantics.

| Arm | Seeds | Train rule |
|---|---|---|
| Reference | 0, 1, 2 | beta 7/8 with reset by subtraction, the default path |
| Reset zero | 0, 1, 2 | no leak and fired neurons reset to zero |

The default path reproduces the the cluster fingerprint: epoch-0 validation 0.3636,
max_v 8487, limit 32767. A tiny one-epoch reset-zero smoke ran cleanly but
reached peak 33023 with 340 clamps, so gate failure is an expected outcome to
test rather than a setup error.

Decision rule: every seed must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above 0.7452 and a gain
over the reference greater than about 4.5 validation points, the pre-committed
three-seed noise band. The test set is scored once at the end of each run and is
never used for selection.

## Result

Six h96 20-epoch runs at 16-bit voltage semantics, window 2000 ms,
tick-anchored binning, pool 4, cap 7, validation subjects 9/17/20, full
264-recording test. Slurm array job 163160, reference seeds on cn19 to cn21 and
reset-zero seeds on cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Clamps | Gate |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 19 | 0.7311 | 193/264 | 20814 | 0 | PASS |
| Reference | 1 | 0.8322 | 17 | 0.6894 | 182/264 | 29284 | 0 | PASS |
| Reference | 2 | 0.8252 | 12 | 0.7045 | 186/264 | 20445 | 0 | PASS |
| Reset zero | 0 | 0.6224 | 19 | 0.5947 | 157/264 | 35859 | 1484622 | FAIL |
| Reset zero | 1 | 0.6783 | 17 | 0.5947 | 157/264 | 35676 | 1297435 | FAIL |
| Reset zero | 2 | 0.6923 | 15 | 0.6174 | 163/264 | 34949 | 1148402 | FAIL |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83
percent. Reset-zero means: best validation 0.6643 plus or minus 0.0370, test
60.23 percent plus or minus 1.31.

The clock-driven integer diagnostic in this screen was affected by a decay bug.
The clock models called the membrane multiply directly instead of routing it
through the reset-aware decay path, so their reset-zero voltages still leaked.
The integer clock-side figures from these runs should not be quoted. The
promotion decision used the float validation numbers, which were not affected by
that bug, and it stands. The 32-bit retest was re-run after the fix and
reproduced its validation and peak numbers, as recorded in
`gate_failure_retests.md`; the 16-bit clock figures here remain unquoted.

The arm is rejected. The reset-zero arm loses 17.2 validation points and 10.6
test points against the same-batch reference, far beyond the three-seed noise
band. Every reset seed also fails the hardware gate with between 1.1 and 1.5
million clamps and peak voltage about 35k, just over the 32767 limit. The
published benefit of hard reset on an order-sensitive task does not transfer to
this dense DVS Gesture model under 16-bit voltage semantics.

The reference arm reproduced the earlier the cluster reference arm exactly, so the
reference side of this screen is a replication and not a new result.

Raw logs: logs/reset_0_163160.log through reset_5_163160.log