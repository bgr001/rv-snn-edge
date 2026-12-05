# Gate failure retests

The 32-bit membrane model removes the post-hoc clamp veto. These runs measure
the configurations that previously failed the int16 gate, against same-batch
references under the same 32-bit semantics.

All arms use 20 epochs, tick-anchored 2 s windows, pool 4, cap 7, validation
subjects 9/17/20 and the full 264-recording test. Every arm uses `--v-bits 32`.
The 32-bit decay table is derived from the Q15 entries and shifted into Q31,
which is the same table the int32 runtime, the RTL and the exporter use. Header
export is deferred because the deployable RTL still uses 16-bit state unless the
modified HWPE is integrated.

| Arm | Width | Seeds | Flags |
|---|---:|---|---|
| h80 reference | 80 | 0, 1, 2 | --v-bits 32 |
| Beta 15/16 | 80 | 0, 1, 2 | --v-bits 32 --beta-num 15 --beta-den 16 |
| Mixed beta | 80 | 0, 1, 2 | --v-bits 32 --beta-mix 0.5 |
| h96 reference | 96 | 0, 1, 2 | --v-bits 32 |
| Reset to zero | 96 | 0, 1, 2 | --v-bits 32 --reset-mode zero |
| Liquid time constants | 96 | 0, 1, 2 | --v-bits 32 --ltc |

The decision rule is that all gates pass by construction under the wider limit, but
zero clamps are still required. Promotion consideration for an arm requires mean
best validation above 0.7452 and a gain over its same-batch reference greater
than the pre-committed three-seed noise band, about 4.5 validation points. The
test set is scored once at the end of each run and is never used for selection.

## Result

All gates pass under the 32-bit limit with zero clamps.

| Arm | Best validation | Test | Peak range |
|---|---:|---:|---:|
| h80 reference | **0.8042 ± 0.0145** | 68.56% | 20,476 to 22,255 |
| Beta 15/16 | 0.7902 ± 0.0210 | 65.40% | 35,704 to 45,606 |
| Mixed beta | 0.7995 ± 0.0039 | 65.91% | 36,808 to 48,887 |
| h96 reference | **0.8368 ± 0.0145** | 70.83% | 20,445 to 29,284 |
| Reset to zero | 0.6643 ± 0.0370 | 60.23% | 343,041 to 604,637 |
| Liquid time constants | 0.8112 ± 0.0210 | 68.06% | 26,791 to 43,056 |

The Liquid time constants arm was re-run after the decay table fix. The earlier
row was invalid: its table was built with a hardcoded Q15 scale before the
32-bit decay fraction was applied, so the membrane decayed to zero every step
and the recorded peaks were only 4,109 to 4,802. The corrected arm reaches peaks
of 26,791 to 43,056, which is real membrane integration.

Beta 15/16 is 1.4 validation points below its h80 reference, within the noise
band. Mixed beta is 0.5 points below, also level. Reset to zero remains a 17.2
point regression under the wider voltage model, and its re-run reproduces the
original validation and peak numbers. Liquid time constants sit 2.6 validation
points and 2.8 test points below the h96 reference, inside the noise band, so
the corrected result is a small loss rather than the tie the invalid run
suggested.

No valid arm clears the promotion rule. The configurations that failed the int16
gate were not hiding an accuracy gain behind the clamp veto. The wider membrane
removes the veto without changing the ranking of the ideas.

Raw logs: the re-run is `logs/gate32r_0_163527.log` through `logs/gate32r_8_163527.log`.
