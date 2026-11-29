# Convolutional First Layer Under Wide Voltage

## Plan

This screen revisits the convolutional variant that previously failed the 16-bit
gate and trailed dense h80 on accuracy. The wider voltage model removes the gate
failure by construction, leaving accuracy as the deciding question.

| Arm | Seeds | Architecture |
|---|---|---|
| Reference | 0, 1, 2 | dense h80 |
| Conv-32 | 0, 1, 2 | R2: 16 filters, 5x5 valid, pool 4, flat 784, hidden 80 |

Common recipe: window 2000 ms, tick-anchored binning, pool 4 at the sensor,
cap 7, beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording
test, --v-bits 20 with signed saturation at 524287.

A tiny conv smoke at this configuration ran cleanly and reported the 524287
limit, with header export deferred for conv models as expected.

Decision rule: every seed must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the dense reference
greater than about 4.5 validation points, the pre-committed three-seed noise
band. The test set is scored once at the end of each run and is never used for
selection. Conv-128 is not screened because its 369 kB state does not fit.

## Result

Six h80 20-epoch runs with --v-bits 20, window 2000 ms, tick-anchored binning,
cap 7, beta 7/8, validation subjects 9/17/20, full 264-recording test. Slurm
array job 163175, dense reference seeds on cn19 to cn21 and conv-32 seeds on
cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Dense h80 | 0 | 0.8112 | 18 | 0.6591 | 174/264 | 20476 | PASS |
| Dense h80 | 1 | 0.8042 | 19 | 0.6742 | 178/264 | 22255 | PASS |
| Dense h80 | 2 | 0.7972 | 16 | 0.7235 | 191/264 | 22068 | PASS |
| Conv-32 | 0 | 0.7413 | 18 | 0.5606 | 148/264 | 436926 | PASS |
| Conv-32 | 1 | 0.7413 | 19 | 0.6023 | 159/264 | 320579 | PASS |
| Conv-32 | 2 | 0.7692 | 12 | 0.5265 | 139/264 | 370217 | PASS |

**Dense means:** best validation 0.8042 plus or minus 0.0070, test 68.56 percent.
**Conv-32 means:** best validation 0.7506 plus or minus 0.0161, test 56.31 percent
plus or minus 3.80. All six seeds pass the hardware gate.

**Verdict:** rejected. Conv-32 trails the dense reference by 5.4 validation points,
slightly beyond the pre-committed 4.5 point noise band, and by 12.3 test points.
The old int16 gate veto is removed by the wider voltage model, but the accuracy
gap that was also present in the original screen remains. Conv-32 peaks reach
320579 to 436926 under the 524287 limit, with 1.2 to 1.6 times headroom; these
are higher than the old clamped peaks because the wider model no longer cuts
accumulation short. A real deployment would still need the RTL clamp change.

Conv-32 runs took about 26 minutes each versus 12 minutes for dense, consistent
with its roughly 3.5 times higher per-step compute.

Raw logs: logs/conv_0_163175.log through conv_5_163175.log