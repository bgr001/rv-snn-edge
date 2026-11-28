# Reset-mode screen

This screen tests the effect of removing the membrane leak and resetting fired
neurons to zero, against the shipped reset-by-subtraction rule with beta 7/8.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
20 epochs, validation subjects 9/17/20, full 264-recording test, 16-bit voltage
semantics.

| Arm | Seeds | Train rule |
|---|---|---|
| Reference | 0, 1, 2 | beta 7/8 with reset by subtraction, the default path |
| Reset zero | 0, 1, 2 | no leak and fired neurons reset to zero |

The default path reproduces the Sakura fingerprint: epoch-0 validation 0.3636,
max_v 8487, limit 32767. A tiny one-epoch reset-zero smoke ran cleanly but
reached peak 33023 with 340 clamps, so gate failure is an expected outcome to
test rather than a setup error.

Decision rule: every seed must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above 0.7452 and a gain
over the reference greater than about 4.5 validation points, the pre-committed
three-seed noise band. The test set is scored once at the end of each run and is
never used for selection.
