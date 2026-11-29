# Liquid time constant screen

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
