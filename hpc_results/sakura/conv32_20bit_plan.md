# Conv-32 revival screen under the wider voltage model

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
