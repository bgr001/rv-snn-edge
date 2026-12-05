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

## Correction

The first version of this screen carried a scaling bug in the integer conv model. The float path pools binary spikes with an average, so the first dense layer sees an input in the unit range. The integer model multiplied that average by the pool area instead of scaling the MAC down, so its input entered the same trained layer sixteen times larger. Integer test accuracies were depressed and peak voltages were inflated by up to sixteen times. The dense rows never touched that path.

The bug is fixed in the training script: the integer model now keeps the pooled sum and scales the MAC down by the pool area with round-half-up, which reproduces the float input scale exactly. The three saved conv-32 checkpoints were re-evaluated with the corrected model at 20-bit and 16-bit semantics in the re-evaluation runs `convfix_0_163520.log` through `convfix_5_163520.log`. No retraining was involved; the checkpoints are the original ones.

## Result

Six h80 20-epoch runs with 20-bit voltage semantics, window 2000 ms, tick-anchored binning, cap 7, beta 7/8, validation subjects 9/17/20, full 264-recording test. Slurm array job 163175, dense reference seeds on cn19 to cn21 and conv-32 seeds on cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Dense h80 | 0 | 0.8112 | 18 | 0.6591 | 174/264 | 20,476 | PASS |
| Dense h80 | 1 | 0.8042 | 19 | 0.6742 | 178/264 | 22,255 | PASS |
| Dense h80 | 2 | 0.7972 | 16 | 0.7235 | 191/264 | 22,068 | PASS |
| Conv-32 | 0 | 0.7413 | 18 | 0.6136 | 162/264 | 26,469 | PASS |
| Conv-32 | 1 | 0.7413 | 19 | 0.6667 | 176/264 | 20,036 | PASS |
| Conv-32 | 2 | 0.7692 | 12 | 0.5985 | 158/264 | 23,138 | PASS |

The dense reference means are best validation 0.8042 plus or minus 0.0070, test 68.56 percent.
The conv-32 means are best validation 0.7506 plus or minus 0.0161, test 62.63 percent plus or minus 3.58. All six seeds pass the hardware gate.

The corrected conv-32 test accuracies are 61.36, 66.67 and 59.85 percent against float test accuracies of 61.74, 66.67 and 59.85 percent from the same checkpoints, so the float-to-integer gap is at most 0.4 points. The earlier 5.7-point integer drop was entirely the scaling bug.

The arm is rejected. Conv-32 trails the dense reference by 5.4 validation points, slightly beyond the pre-committed 4.5 point noise band, and by 5.9 corrected test points. The accuracy gap that was already present in the first conv screen remains.

The corrected peaks are 20,036 to 26,469, between 1.2 and 1.6 times below the 32,767 int16 limit with zero saturations when the same checkpoints are evaluated under 16-bit semantics. The earlier int16 record of conv-32 peaks at 63,367 to 77,276 with no cap that fit was an artifact of the same scaling bug, so a convolutional first layer is not excluded by the int16 voltage gate at cap 7. Its exclusion rests on the validation gap above.

Raw training logs: `logs/conv_0_163175.log` through `logs/conv_5_163175.log` are the pre-fix runs. The corrected integer cells come from the re-evaluation runs `logs/convfix_0_163520.log` through `logs/convfix_5_163520.log`, which are the authoritative source for those numbers.