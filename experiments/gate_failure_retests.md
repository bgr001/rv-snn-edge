# Gate failure retests

The 32-bit membrane model removes the post-hoc clamp veto. These runs measure
the configurations that previously failed the int16 gate, against same-batch
references under the same 32-bit semantics.

All arms use 20 epochs, tick-anchored 2 s windows, pool 4, cap 7, validation
subjects 9/17/20 and the full 264-recording test. Every arm uses `--v-bits 32`
with Q31 decay. Header export is deferred because the deployable RTL still uses
16-bit state unless the modified HWPE is integrated.

| Arm | Width | Seeds | Flags |
|---|---:|---|---|
| h80 reference | 80 | 0, 1, 2 | --v-bits 32 |
| Beta 15/16 | 80 | 0, 1, 2 | --v-bits 32 --beta-num 15 --beta-den 16 |
| Mixed beta | 80 | 0, 1, 2 | --v-bits 32 --beta-mix 0.5 |
| h96 reference | 96 | 0, 1, 2 | --v-bits 32 |
| Reset to zero | 96 | 0, 1, 2 | --v-bits 32 --reset-mode zero |
| Liquid time constants | 96 | 0, 1, 2 | --v-bits 32 --ltc |

**Decision rule:** all gates pass by construction under the wider limit, but
zero clamps are still required. Promotion consideration for an arm requires mean
best validation above 0.7452 and a gain over its same-batch reference greater
than the pre-committed three-seed noise band, about 4.5 validation points. The
test set is scored once at the end of each run and is never used for selection.
