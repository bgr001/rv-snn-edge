# Mixed-beta retest under the wider voltage model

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
Sakura fingerprint: epoch-0 validation 0.3636, max_v 8487, limit 32767.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and an improvement over the 20-bit
reference greater than about 4.5 validation points, the pre-committed three-seed
noise band. The test set is scored once at the end of each run and is never used
for selection.
