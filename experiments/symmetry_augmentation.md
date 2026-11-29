# Symmetry Augmentation

## Plan

Recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test.

Training-only transforms, applied independently per training sample:

| Transform | Probability | Label map |
|---|---:|---|
| Event time reversal with polarity inversion | 0.5 | forward roll to backward roll and back; cw to ccw and back for each arm |
| Horizontal flip | 0.5 | right wave to left wave and back; right-arm cw to left-arm ccw and back; right-arm ccw to left-arm cw and back; right roll to left roll and back |

Validation, test, window boundaries and the default path are unchanged. The
default-path fingerprint on the cluster is epoch-0 validation 0.3636 with max_v 8487.

Reference arm from the same batch: best validation 0.8368 plus or minus 0.0145,
test 70.83 percent. Under the three-seed noise rule, a gap below about 4.5
validation points is not evidence. Promotion consideration requires a mean best
validation above about 0.8818 with all gates passing, followed by a 40-epoch
confirmation.

## Result

Recipe: identical to the the cluster reference arm, with training-only event time
reversal at probability 0.5 and horizontal flip at probability 0.5, applied
independently. Slurm array job 163147, three tasks on cn19, cn20 and cn21.

| Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---:|---:|---:|---:|---:|---:|---|
| 0 | 0.6503 | 17 | 0.5152 | 136/264 | 29545 | PASS |
| 1 | 0.6154 | 12 | 0.4924 | 130/264 | 22369 | PASS |
| 2 | 0.6224 | 15 | 0.5455 | 144/264 | 28073 | PASS |

Means: best validation 0.6294 plus or minus 0.0185. Test 51.77 percent plus
or minus 2.66. All gates pass.

**Verdict:** rejected. The reference arm from the same batch reached 0.8368 plus
or minus 0.0145 best validation and 70.83 percent test. The augmented arm is
about 20.7 validation points and 19.1 test points lower, far beyond the
three-seed noise band. No 40-epoch confirmation is warranted.

Possible causes, to be treated as hypotheses rather than findings: the label
maps may be wrong for some classes, time reversal may be physically invalid
for gestures that are not reversible, or probability 0.5 for both transforms
may be too aggressive. Any future rerun needs a fresh pre-commit and sample
checks before training.

Raw logs: logs/aug_0_163147.log, aug_1_163147.log, aug_2_163147.log