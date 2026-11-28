# Symmetry augmentation screen

Recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test.

Training-only transforms, applied independently per training sample:

| Transform | Probability | Label map |
|---|---:|---|
| Event time reversal with polarity inversion | 0.5 | forward roll to backward roll and back; cw to ccw and back for each arm |
| Horizontal flip | 0.5 | right wave to left wave and back; right-arm cw to left-arm ccw and back; right-arm ccw to left-arm cw and back; right roll to left roll and back |

Validation, test, window boundaries and the default path are unchanged. The
default-path fingerprint on Sakura is epoch-0 validation 0.3636 with max_v 8487.

Reference arm from the same batch: best validation 0.8368 plus or minus 0.0145,
test 70.83 percent. Under the three-seed noise rule, a gap below about 4.5
validation points is not evidence. Promotion consideration requires a mean best
validation above about 0.8818 with all gates passing, followed by a 40-epoch
confirmation.
