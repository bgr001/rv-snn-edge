# Liquid Time Constants

## Plan

This is item 10 in to_test.md. Hidden neurons get fixed decay rates spread
linearly from 0.78 to 0.95 instead of one global beta 7/8. The integer golden
model uses a per-neuron Q15 decay table with the same rates.

| Arm | Seeds | Decay |
|---|---|---|
| Reference | 0, 1, 2 | global beta 7/8 |
| LTC | 0, 1, 2 | --ltc, rates 0.78 to 0.95 across hidden neurons |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
20 epochs, validation subjects 9/17/20, full 264-recording test, 16-bit voltage
semantics. Header export is deferred because the hardware needs per-neuron decay
parameters.

Local verification: the LTC tiny run completed with integer clock and event
agreement and gate PASS. The default smoke still gives 0.5035.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

## Result

This is item 10 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, 20 epochs, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163276.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| LTC | 0 | 0.8392 | 0.6515 | 172/264 | 26817 | PASS |
| LTC | 1 | 0.8252 | 0.7197 | 190/264 | 33534 | FAIL, 298 clamps |
| LTC | 2 | 0.8462 | 0.7311 | 193/264 | 28748 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
LTC means: best validation 0.8369 plus or minus 0.0107, test 70.08 percent plus
or minus 4.30.

**Verdict:** rejected. Validation is level with the reference, test is 0.8 points
lower inside noise, and one of three seeds fails the hardware gate with 298
clamps. There is no accuracy gain and a new gate failure. This closes item 10 in
to_test.md.

Raw logs: logs/ltc_0_163276.log through ltc_5_163276.log