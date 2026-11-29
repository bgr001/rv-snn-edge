# Recurrent Adaptive LIF

## Plan

This is item 8 in to_test.md. FeNN's classifier used ALIF neurons and recurrence
together; our previous screens tested them separately and both failed. This arm
combines the recurrent hidden matrix with the slow adaptive threshold.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| RSNN plus ALIF | 0, 1, 2 | --rsnn --alif |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. At h96 the recurrent matrix is 9,216 bytes and the
adaptation state is about 192 bytes. Header export is deferred.

Local verification: the combined tiny run completed with integer clock and event
agreement and gate PASS. The default path was unchanged by this flag merge.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

## Result

This is item 8 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163264.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| RSNN+ALIF | 0 | 0.7972 | 0.6818 | 180/264 | 18564 | PASS |
| RSNN+ALIF | 1 | 0.7622 | 0.6591 | 174/264 | 23084 | PASS |
| RSNN+ALIF | 2 | 0.7622 | 0.6818 | 180/264 | 29310 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
RSNN+ALIF means: best validation 0.7739 plus or minus 0.0202, test 67.42 percent
plus or minus 1.31. All gates pass.

**Verdict:** rejected. The FeNN-style combination loses 6.3 validation points and
3.4 test points against the same-batch reference. The validation loss is beyond
the pre-committed noise band. Combining recurrence with adaptation does not
recover the result that either mechanism alone failed to deliver on this dataset.
This closes item 8 in to_test.md.

Raw logs: logs/rsnnalif_0_163264.log through rsnnalif_5_163264.log