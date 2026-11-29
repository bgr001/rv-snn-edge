# Adaptive Threshold and Late Readout

## Plan

This screen tests two mechanisms from the post-RSNN ideas. They are distinct
from plain recurrence and were not covered by the rejected RSNN screen.

Adaptive LIF adds a slow adapting threshold. A spike raises the threshold by 3
integer units on a threshold of 128, and the adaptation variable decays with
beta 0.984. The variable is clamped at 64. It adds 192 bytes of state at h96 and
needs a small datapath extension, so header export is deferred.

Late readout counts output spikes only in the second half of the 2 s window.
The decision normally uses an accumulated count over the whole window, which is
time symmetric. The late counter is a cheaper way to make the readout sensitive
to order. Header export is deferred because the hardware output counters would
need a second window.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| ALIF | 0, 1, 2 | --alif |
| Late | 0, 1, 2 | --late-readout |
| Combined | 0, 1, 2 | --alif --late-readout |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

Local verification: the default full-data fingerprint remains 0.5035 with
max_v 11135. Tiny runs of each new flag completed with integer clock and event
agreement and gate PASS.

Decision rule: every seed must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above the 0.7452 bar and a
gain over the same-batch reference greater than the pre-committed noise band for
three seeds, about 4.5 validation points. The test set is scored once at the end
of each run and is never used for selection. Stochastic rounding and liquid time
constants are not screened here because they need an RNG instruction and
per-neuron decay parameters respectively.

## Result

Twelve h96 20-epoch runs at 16-bit voltage semantics, window 2000 ms,
tick-anchored binning, pool 4, cap 7, beta 7/8, validation subjects 9/17/20,
full 264-recording test. Initial array job 163202 and retry job 163215.

Three tasks in the initial array failed with signal 9 after the best-val line,
on cn19, cn20 and cn22. They were resubmitted on other nodes and reproduced the
reference numbers exactly, so the failures were node issues, not data or code.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| ALIF | 0 | 0.8112 | 0.6970 | 184/264 | 18545 | PASS |
| ALIF | 1 | 0.8112 | 0.7235 | 191/264 | 22577 | PASS |
| ALIF | 2 | 0.8322 | 0.7462 | 197/264 | 22834 | PASS |
| Late readout | 0 | 0.8462 | 0.6970 | 184/264 | 24611 | PASS |
| Late readout | 1 | 0.8462 | 0.7197 | 190/264 | 22774 | PASS |
| Late readout | 2 | 0.8112 | 0.7083 | 187/264 | 20405 | PASS |
| Combined | 0 | 0.7972 | 0.6629 | 175/264 | 18591 | PASS |
| Combined | 1 | 0.7902 | 0.6629 | 175/264 | 21582 | PASS |
| Combined | 2 | 0.8252 | 0.7083 | 187/264 | 22834 | PASS |

Means:

- Reference: best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
- ALIF: best validation 0.8182 plus or minus 0.0121, test 72.22 percent.
- Late readout: best validation 0.8345 plus or minus 0.0202, test 70.83 percent.
- Combined: best validation 0.8042 plus or minus 0.0185, test 67.80 percent.

**Verdict:** no arm is promoted. ALIF loses 1.9 validation points and gains 1.4
test points, both inside the noise band. Late readout is level on both metrics.
The combined arm loses 3.3 validation points and 3.0 test points, also inside
the pre-committed noise band but pointing the wrong way. All gates pass. The
test set was not used for selection.

Local default fingerprint remained 0.5035 with max_v 11135, and the ALIF and
late paths completed in tiny local runs with integer clock and event agreement.

Raw logs: more_0 through more_11 in the initial array and more_retry_0 through
more_retry_2 for the resubmitted tasks.