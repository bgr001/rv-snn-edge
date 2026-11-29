# Mixed Membrane Under Wide Voltage

## Plan

This retest targets the question left open by the int16 mixed-beta screen: two
of three seeds were vetoed by voltage clamping before their accuracy could be
read. The golden integer model now supports a 20-bit membrane range with signed
saturation at 524287, matching the guard-bit width of the hardware engine.

Common recipe: dense h80, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
--v-bits 20.

| Arm | Seeds | Transform |
|---|---|---|
| Reference | 0, 1, 2 | none |
| Mixed beta | 0, 1, 2 | --beta-mix 0.5, interleaved beta 15/16 on half of hidden neurons |

The default path at 16 bits remains the shipped semantics and reproduces the
the cluster fingerprint: epoch-0 validation 0.3636, max_v 8487, limit 32767.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and an improvement over the 20-bit
reference greater than about 4.5 validation points, the pre-committed three-seed
noise band. The test set is scored once at the end of each run and is never used
for selection.

## Result

Six h80 20-epoch runs under --v-bits 20, window 2000 ms, tick-anchored binning,
pool 4, cap 7, beta 7/8, validation subjects 9/17/20, full 264-recording test.
Slurm array job 163152, reference seeds on cn19 to cn21 and mixed-beta seeds on
cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8112 | 18 | 0.6591 | 174/264 | 20476 | PASS |
| Reference | 1 | 0.8042 | 19 | 0.6742 | 178/264 | 22255 | PASS |
| Reference | 2 | 0.7972 | 16 | 0.7235 | 191/264 | 22068 | PASS |
| Mixed beta | 0 | 0.8112 | 16 | 0.7121 | 188/264 | 37035 | PASS |
| Mixed beta | 1 | 0.7832 | 17 | 0.7008 | 185/264 | 42218 | PASS |
| Mixed beta | 2 | 0.8322 | 15 | 0.6667 | 176/264 | 37278 | PASS |

**Reference means:** best validation 0.8042 plus or minus 0.0070, test 68.56
percent plus or minus 3.37. Mixed-beta means: best validation 0.8089 plus or
minus 0.0246, test 69.32 percent plus or minus 2.36.

**Verdict:** not promoted. The mixed arm is 0.47 validation points above the
reference, far below the pre-committed 4.5 point noise band, and 0.76 test
points above, also inside noise. Every seed passes the hardware gate. The
earlier int16 gate vetoes therefore hid no clean accuracy gain; the slower
membrane question is answered at noise level with no benefit.

Voltage note: reference peaks sit between 20,476 and 22,255, about 24 times
below the 524287 limit. Mixed-beta peaks sit between 37,035 and 42,218, about
13 times below the limit but consistently about 1.8 times higher than the
reference, confirming the extra accumulation from the slower membrane.

Raw logs: logs/vmix_0_163152.log through vmix_5_163152.log