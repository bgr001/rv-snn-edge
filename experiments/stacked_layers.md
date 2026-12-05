# Stacked hidden layers

A two hidden layer LIF model was screened with widths h96 and h96. It uses 20 epochs, 2000 ms windows, pool 4, cap 7, beta 7/8, 16-bit voltage, validation subjects 9/17/20 and the full 264-recording test. Its weights use 206,976 bytes, inside the 230,000 byte soft limit.

| Seed | Best validation | Test | Peak |
|---:|---:|---:|---:|
| 0 | 0.6853 | 0.6364 | 23,245 |
| 1 | 0.6923 | 0.6326 | 23,030 |
| 2 | 0.6923 | 0.6098 | 18,890 |

Mean best validation is 0.6900 with standard deviation 0.0040, and mean test accuracy is 62.63 percent with standard deviation 1.40. The same-batch reference reaches 0.8368 best validation and 70.83 percent test. All three gates pass with zero clamps, so the gap is about accuracy rather than hardware. The arm loses 14.7 validation points and 8.2 test points, and the validation loss exceeds the three-seed noise band.

The arm was rejected. A later nine-seed 40-epoch run at 32-bit voltage reached 0.7747 ± 0.0143 best validation and 64.10% ± 1.00 test, still far below its own reference.
