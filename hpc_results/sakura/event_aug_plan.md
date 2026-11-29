# Event augmentation screen

This is item 5 in to_test.md. Two training-only transforms are screened:
swapping the ON and OFF channels with probability 0.5, and shifting the frames
by a random offset within plus or minus 8 steps with wrapped frames zeroed.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| Polarity | 0, 1, 2 | --polarity-invert |
| Drift | 0, 1, 2 | --temporal-drift |
| Combined | 0, 1, 2 | --polarity-invert --temporal-drift |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Validation, test and window boundaries are untouched.
Header export is deferred for augmented models.

Local verification: the combined tiny run completed with gate PASS, and the
default smoke still gives 0.5035.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.
