# Mechanism-enabling arm

The arm gave the temporal mechanisms conditions in which they can operate. It uses decay 63/64, no activity cap under the 32-bit voltage model, and a readout that weights late spikes more heavily through a linear ramp. It ran for 40 epochs with nine seeds. The same-batch reference keeps decay 7/8, cap 7 and the standard spike count readout, with the same voltage model, epoch count and seed set.

| Seed | Reference validation | Enabling validation | Reference test | Enabling test |
|---:|---:|---:|---:|---:|
| 0 | 0.9091 | 0.6084 | 0.7462 | 0.5189 |
| 1 | 0.8951 | 0.7203 | 0.7500 | 0.5795 |
| 2 | 0.8741 | 0.7762 | 0.7879 | 0.5909 |
| 3 | 0.8601 | 0.7483 | 0.7311 | 0.6402 |
| 4 | 0.8951 | 0.7832 | 0.7197 | 0.6629 |
| 5 | 0.8601 | 0.7133 | 0.7727 | 0.5795 |
| 6 | 0.8811 | 0.6783 | 0.7992 | 0.5720 |
| 7 | 0.8671 | 0.8322 | 0.7500 | 0.5909 |
| 8 | 0.8671 | 0.7902 | 0.7386 | 0.6591 |

The reference mean best validation is 0.8788 with standard deviation 0.0175, and its mean test accuracy is 75.50 percent with standard deviation 2.64. The enabling mean best validation is 0.7389 with standard deviation 0.0675, and its mean test accuracy is 59.93 percent with standard deviation 4.67. Every enabling seed sits below its same-seed reference on both metrics.

The paired validation gap is 0.1398 with standard deviation 0.0786. Its 95 percent confidence interval runs from 0.0794 to 0.2002, so the smallest compatible loss is about eight validation points. The paired test gap is 0.1557 with standard deviation 0.0646.

Longer training helps the reference. The 40-epoch reference gains 4.2 validation points and 4.7 test points over the 20-epoch three-seed reference, so the enabling arm is not harmed by the training length itself.

All 18 runs pass the hardware gate with zero clamps. Reference peaks run from 19,478 to 31,337, which approach the 16-bit limit of 32,767 but leave the 32-bit model with ample headroom. Enabling peaks run from 137,789 to 255,376, between 8,400 and 15,600 times below the int32 limit. The regression is not a clamp, an overflow or a gate veto.

The enabling arm is rejected. Giving the temporal mechanisms a long membrane, no activity cap and a late-weighted readout does not recover an accuracy gain in this recipe. Combined with the mechanism instrumentation, the result says the ideas were active and still unhelpful when their conditions were met. No weaker screen promotes them on this dataset and model size.
