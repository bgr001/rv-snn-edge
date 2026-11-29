# RSNN plus ALIF screen

This is item 8 in to_test.md. FeNN's classifier used ALIF neurons and recurrence
together; our previous screens tested them separately and both failed. This arm
combines the recurrent hidden matrix with the slow adaptive threshold.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| RSNN plus ALIF | 0, 1, 2 | --rsnn --alif |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. At h96 the recurrent matrix is 9,216 bytes and the
adaptation state is about 192 bytes. Header export is deferred.

Local verification: the combined tiny run completed with integer clock and event
agreement and gate PASS. The default path was unchanged by this flag merge.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.
