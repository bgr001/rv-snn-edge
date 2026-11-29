# Stochastic Rounding

## Plan

This is item 9 in to_test.md. The Q15 decay in the integer golden model gets a
deterministic pseudo-random offset before the shift, to probe whether rounding
noise closes the float-to-integer gap. It is not a hardware RNG; a deployment
would need an RNG instruction, so header export is deferred.

| Arm | Seeds | Golden model |
|---|---|---|
| Reference | 0, 1, 2 | deterministic Q15 decay |
| Stoch | 0, 1, 2 | --stoch-round |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

Local verification: the tiny stoch run completed with integer clock and event
agreement and gate PASS. The default smoke still gives 0.5035.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

## Result

This is item 9 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163270.

| Arm | Seed | Best validation | Integer test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Stoch | 0 | 0.8531 | 0.7348 | 194/264 | 20812 | PASS |
| Stoch | 1 | 0.8322 | 0.6742 | 178/264 | 29280 | PASS |
| Stoch | 2 | 0.8252 | 0.7008 | 185/264 | 20440 | PASS |

Validation is identical by construction because stochastic rounding changes only
the integer golden model after training, not the float QAT path that selects
checkpoints. Reference integer test mean is 70.83 percent; stochastic-rounding
mean is 70.33 percent, a difference of 0.5 points inside the noise band. Peaks
and gates are effectively unchanged.

**Verdict:** rejected. Deterministic pseudo-stochastic Q15 rounding has no measurable
effect on this model. A real RNG instruction would still be needed for FeNN-style
stochastic rounding, but the present evidence gives no reason to add one.
This closes item 9 in to_test.md.

Raw logs: logs/stoch_0_163270.log through stoch_5_163270.log