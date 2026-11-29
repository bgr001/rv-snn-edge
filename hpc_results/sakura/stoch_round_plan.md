# Stochastic rounding screen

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
