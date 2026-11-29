# Event Augmentation

## Plan

This is item 5 in to_test.md. Two training-only transforms are screened:
swapping the ON and OFF channels with probability 0.5, and shifting the frames
by a random offset within plus or minus 8 steps with wrapped frames zeroed.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| Polarity | 0, 1, 2 | --polarity-invert |
| Drift | 0, 1, 2 | --temporal-drift |
| Combined | 0, 1, 2 | --polarity-invert --temporal-drift |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Validation, test and window boundaries are untouched.
Header export is deferred for augmented models.

Local verification: the combined tiny run completed with gate PASS, and the
default smoke still gives 0.5035.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

## Result

This is item 5 in to_test.md. Twelve h96 20-epoch runs at 16-bit voltage
semantics, window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8,
validation subjects 9/17/20, full 264-recording test. Initial array job 163243
and retry job 163255. Three tasks failed with signal 9 on cluster nodes after
the best-val line and were resubmitted successfully.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Polarity invert | 0 | 0.7692 | 0.6515 | 172/264 | 17367 | PASS |
| Polarity invert | 1 | 0.7832 | 0.6742 | 178/264 | 23689 | PASS |
| Polarity invert | 2 | 0.7832 | 0.6553 | 173/264 | 28867 | PASS |
| Temporal drift | 0 | 0.8252 | 0.7159 | 189/264 | 23322 | PASS |
| Temporal drift | 1 | 0.7972 | 0.6553 | 173/264 | 30551 | PASS |
| Temporal drift | 2 | 0.8252 | 0.6742 | 178/264 | 22787 | PASS |
| Combined | 0 | 0.7622 | 0.6477 | 171/264 | 22025 | PASS |
| Combined | 1 | 0.7692 | 0.6439 | 170/264 | 17884 | PASS |
| Combined | 2 | 0.7832 | 0.7235 | 191/264 | 23540 | PASS |

Means:

- Reference: best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
- Polarity: best validation 0.7785 plus or minus 0.0081, test 66.03 percent.
- Drift: best validation 0.8159 plus or minus 0.0162, test 68.18 percent.
- Combined: best validation 0.7715 plus or minus 0.0107, test 67.17 percent.

**Verdict:** rejected. Polarity inversion loses 5.8 validation points, the combined
arm loses 6.5, and drift loses 2.1 points inside the noise band but with the
wrong sign. All gates pass. Swapping ON/OFF channels or shifting frames in time
does not help this model. This closes item 5 in to_test.md.

Raw logs: evtaug_0 through evtaug_11 in array 163243, with evtaug_retry_0
through evtaug_retry_2 for the resubmitted tasks.