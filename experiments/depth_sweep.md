# Depth sweep

Three hidden stacks were run at h96 with two, three and four hidden LIF layers. Each arm uses nine seeds, 40 epochs, 2000 ms windows, pool 4, cap 7, beta 7/8 and 32-bit voltage. The same-batch reference is the nine-seed 40-epoch arm recorded with the mechanism-enabling comparison: 0.8788 best validation with standard deviation 0.0175 and 75.50 percent test with standard deviation 2.64.

| Hidden layers | Weight bytes | Scratchpad left with int32 state |
|---:|---:|---:|
| 2 | 206,976 | 54,352 |
| 3 | 216,192 | 44,752 |
| 4 | 225,408 | 35,152 |

The weight bytes count the padded twelfth output column of the final weight matrix, and the int32 state counts the padded output lane. A count with eleven outputs would use 100 fewer bytes in each row.

All three configurations fit under the 230,000 byte soft limit and the 262,144 byte hard limit.

| Hidden layers | Best validation | Test | Paired validation gap | 95 percent interval |
|---:|---:|---:|---:|---|
| 2 | 0.7747 ± 0.0143 | 64.10% ± 1.00 | 10.4 points | 8.6 to 12.2 |
| 3 | 0.6946 ± 0.0469 | 58.04% ± 5.25 | 18.4 points | 14.5 to 22.3 |
| 4 | 0.5672 ± 0.0434 | 47.64% ± 3.47 | 31.2 points | 27.4 to 34.9 |

The paired gaps compare each seed with the reference seed of the same index. Every interval lies entirely below zero gain. All 27 runs pass the hardware gate with zero clamps; voltage peaks stay below 35,000 even at 32-bit semantics.

Accuracy falls monotonically with depth. Adding a second hidden layer costs about 10 validation points, the third adds about 8 more and the fourth adds about 13 more. The earlier three-seed 20-epoch screen of the two-layer stack pointed the same way, and this sweep confirms it at full power. Depth is not a promising direction for this dataset and model size, even though the memory budget allows it.

Raw logs: `logs/deep2_*`, `logs/deep3_*` and `logs/deep4_*` are on the cluster run directory. The earlier two-layer screen is in `stacked_layers.md`.
