# Training recipes for the compared papers

This document collects the training recipe behind each accuracy number in
`related_work.md`. It covers the six papers in the comparison list plus two
standard DVS Gesture baselines. Values are copied from the cited paper or marked
as not stated. Source tags in the table point to the section, table, figure or
appendix that contains the value. A tag of not stated means the source does not
give the value; it is not an inference from another paper.

The table is transposed so that each field is one row. Papers are columns. The
accuracy column reports DVS Gesture only, and two papers have no DVS Gesture
number because they evaluate another dataset.

| Field | SNE | ColibriES | TA-SNN | DVS-Gesture-Chain | FeNN | Spike-RISC | SEW-ResNet | PLIF |
|---|---|---|---|---|---|---|---|---|
| Backbone and depth | 2 conv and 2 FC, 32 channels (IV-B, Fig. 6) | 2 conv and 2 FC, 16 and 32 channels (III, Table II) | 3 conv and 1 FC (Table 3) | S-ResNet-38, width 32 (App. A) | 1 recurrent hidden layer, 256 ALIF units (III-D) | 2 FC layers and 3 LIF layers, 2,312 to 289 to 10 (IV-A, Fig. 2) | 7B-Net, 7 SEW blocks, 32 channels (IV-B) | 5 conv blocks of 128 channels and 2 FC (Table 6) |
| Normalization | None stated (III-A, IV-B) | None stated (III) | Batch normalization, dropout rate not stated (Sec. 3.4) | BNTT, one BN per time step (Sec. 3.2) | None stated (III-D) | None stated (IV-B, V-B) | Batch normalization (IV-B, App. A.1) | Batch normalization (Table 6, App. G) |
| Threshold | Fixed and programmable Vth, value not stated (III-A) | Not stated, SNE threshold is programmable (III) | Fixed 0.3 (Table 2) | Fixed Uth, value not stated (App. A) | Adaptive ALIF, 0.6 plus 0.0174 A[t] (III-D) | Fixed 2.5, 8 and 4 by layer (V-A) | Fixed 1.0, membrane time constant learnable (App. A.1) | Fixed 1.0, membrane time constant learnable (App. G) |
| Reset and leak | Linear leak, spike reset not stated (III-A) | Leak, reset not stated (III) | Reset to rest potential, leak factor 0.3 per time step (III-B, Table 2) | Reset by subtraction, leak 0.874, zero reset also tested (App. A, Table 4) | Reset by subtraction of 0.6, leak tau 20 (III-D) | Reset by subtraction of Uth, leak beta 0.5 (IV-B, V-A) | Hard reset to 0, leak through PLIF (App. A.1) | Hard reset to 0, learnable leak (Sec. 3, App. G) |
| Weight and state precision | 4-bit weights and 8-bit state in hardware (III-D) | Not stated in ColibriES (III) | Not stated, no quantization described (Sec. 3.4) | Not stated, no quantization described (App. A) | 16-bit fixed point, S0.15 in the arithmetic tests (III-B, III-C) | Int8 weights and bias, 16-bit fixed-point neuron parameters (IV-C) | Mixed precision training, no quantization described (App. A.1) | Not stated, no quantization described (App. G) |
| Quantization-aware or hardware-in-the-loop | Trained in SLAYER with the SNE neuron model, QAT not stated, not hardware-in-the-loop (IV-B) | Trained in PyTorch with the SNE LIF model, QAT not stated, not hardware-in-the-loop (III) | No quantization (Sec. 3.4) | No quantization (App. A) | Post-training quantization of trained weights, not QAT, not hardware-in-the-loop (III-D) | Post-training quantization, explicitly not quantization-aware (IV-C, V-B) | No quantization (App. A.1) | No quantization (App. G) |
| Optimizer and learning rate | Not stated (IV-B) | Not stated (III) | Adam, 1e-4 (Table 2) | SGD, momentum 0.9, learning rate not stated (App. A) | Not stated (III-D) | Adam, 0.007 (V-B) | SGD, momentum 0.9, 0.001 (App. A.1, Tables 7 and 8) | Adam, 0.001 (App. G) |
| Schedule and weight decay | Not stated (IV-B) | Not stated (III) | Schedule and weight decay not stated (Table 2) | Schedule and weight decay not stated (App. A) | Not stated (III-D) | Schedule and weight decay not stated (V-B) | Step, 64 epochs, gamma 0.1, weight decay not stated (Table 7) | Cosine over 64, weight decay not stated (App. G) |
| Epochs | Not stated (IV-B) | Not stated (III) | 100 maximum (Table 2) | Not stated (App. A) | Not stated (III-D) | 6 (V-B) | 192 (Table 7) | Not stated (App. G) |
| Data augmentation | None stated (IV-B) | None stated (III) | Random consecutive slices and 10-crop voting (Sec. 4.1) | None stated (App. A) | None stated (III-D) | None stated, dropout 0.5 (V-B) | Random temporal delete, 12 of 16 slices (App. A.2) | None for DVS Gesture (App. F) |
| Split and window | 65/10/25 percent random split, window not stated (IV-B) | 23 train and 6 test subjects, 300 ms (III) | Split not stated, dt 1 ms with T 30 to 180, best at 25 ms and T 60 (Sec. 4.1, Table 5) | Original subject split, 50 frames over the full sequence (Sec. 3.1, Sec. 4.1) | SHD only, no DVS Gesture (III-D) | N-MNIST only, random 80/20, 31 frames of 10 ms (V-A) | Split follows PLIF preprocessing, counts not stated, T 16 (App. A.1, A.2) | Split follows PLIF preprocessing, counts not stated, T 20 (Table 3, App. F) |
| Input representation | Explicit events, 2 polarity channels, 128x128, bin width not stated (IV-B, Fig. 6) | 4x4x1 pooling to 32x32x2 (Table II) | Accumulated frames with polarity, 4x4 input max pooling, dt 1 ms (Sec. 3.1, Table 3) | Two-channel frames, 50 frames (Sec. 3.1) | SHD cochlear spikes (III-D) | 34x34x2 frames, 10 ms bins (V-A) | Event frames as PLIF, T 16 (App. A.1, A.2) | Equal-event slices, 128x128x2, T 20 (App. F, Table 3) |
| DVS Gesture accuracy | 92.80 (Table I) | 83 (Table III) | 98.61 LIAF at 25 ms and T 60 without RCS, best LIF 95.49 (Tables 5 and 8) | 89.82 SNN-BNTT, 94.84 with pretrained weights (Table 1) | No DVS Gesture, SHD 79.50 (III-D) | No DVS Gesture, N-MNIST 97.5 float and 91.5 quantized (V-A) | 97.92 (Tables 4 and 5) | 97.57 (Table 2) |

## SNE

The paper trains the same convolutional network in SLAYER with back
propagation. The authors write that "as the SNE implements a quantized variant of
the LIF dynamics, where a linear decay has approximated the exponential decay, we
implemented our SNE neuron model and replaced the default SLAYER spike response
model" (Sec. IV-B). The neuron equation is `Vmem[t+1] = -L + sum W S[t]`, where
`L` "is a re-programmable leakage quantity that is subtracted at every time
step", and the firing rule uses a programmable threshold `Vth` (Sec. III-A). No
spike reset term appears in that equation. The only reset described is `RST_OP`,
which clears the state at the start of an inference, not the post-spike rule
(Sec. III-A and III-C). The slice datapath stores "4 bits for synaptic weights
and 8 bits for the internal state" (Sec. III-D).

The accuracy split is "65%, 10%, and 25% of samples for training, validation, and
test set on the IBM-DVS-Gesture data set" (Sec. IV-B). That is a 65/10/25 sample
split, not the subject-disjoint 1,077/264 protocol. Table I reports 92.80 percent. The
conclusion later prints 98.2 percent, which conflicts with Table I and with the
abstract; this document uses the table value. Optimizer, learning rate, schedule,
weight decay, epoch count, augmentation, and input bin width are not stated.
Source: arXiv:2204.10687, and the local copy at
`literature/papers/SNE (Di Mauro et al., 2022)_.pdf`.

## ColibriES

ColibriES reports only the end-to-end system evaluation. It uses the IBM DVS
Gesture dataset and says "six subjects' data are used for testing and the
remaining for training" (Sec. III). The network has two convolutional layers and
two fully connected layers, with a first 4x4x1 pool to 32x32x2 (Table II). Training
is "a supervised learning approach based on back-propagation, derived from the one
presented in [25], which has been implemented in PyTorch", and "the Neuron dynamic
of the leaky-integrate and fire (LIF) neurons implemented in SNE is accurately
modeled" (Sec. III). Reference [25] is Wu et al., spatio-temporal
backpropagation, but the ColibriES paper does not restate any hyperparameter from
it. The window is 300 ms and the reported accuracy is 83 percent (Sec. III and
Table III).

Optimizer, learning rate, schedule, weight decay, epoch count, augmentation, the
numerical threshold, the reset rule, the input bin width, and the weight and state
precision are not stated in ColibriES. The paper runs on SNE, but it does not
restate the SNE arithmetic. Source: arXiv:2302.07957, and the local copy at
`literature/papers/ColibriES (Rutishauser et al., 2023).pdf`.

## TA-SNN

TA-SNN is a convolutional SNN with the structure
`Input-MP4-64C3-128C3-AP2-128C3-AP2-256FC-11` (Table 3). It uses "the Adam
optimizer" and "standard training techniques of deep learning, such as batch
normalization, dropout" (Sec. 3.4). Table 2 gives a maximum of 100 epochs, batch
size 36, learning rate 1e-4, threshold 0.3, and leak factor 0.3 for DVS128
Gesture. The neuron description says the neuron "resets U to urest" after firing
and applies `H[t] = exp(-dt/tau) U[t] (1 - Z[t])`, so the reset is to the resting
potential and the leak is active (Sec. 3.2).

The augmentation is random consecutive slices, described as selecting "a random
t0 as the starting point and aggregate consecutive frames", and test-time voting
uses "consecutive 10-crops" (Sec. 4.1). Table 5 reports 98.61 percent for LIAF
TA-SNN at dt 25 ms and T 60 without random consecutive slices, and 95.49 percent
for the best LIF TA-SNN at dt 15 ms with them. The abstract's 19 percent claim
refers to the short 60 ms setting, not to the 1.5 s best result. The paper does
not state the DVS Gesture split counts, the dropout rate, the learning rate
schedule, or weight decay. Source: arXiv:2107.11711.

## DVS-Gesture-Chain

The DVS Gesture experiments use the S-ResNet system from Vicente-Sola et al.,
with "a depth of 38 layers and a width of 32 base filters" (App. A). Normalization
is BNTT, which defines "an individual BN module per time-step" (Sec. 3.2). The
neuron uses a leak factor of 0.874, a fixed threshold `Uth`, and reset by
subtraction, `u* = u - Uth` (App. A). The paper also tests reset to zero and finds
that it helps IF neurons but not LIF neurons (Table 4). Training uses
"Backpropagation Through Time (BPTT), using Stochastic Gradient Descent with a
momentum of 0.9" and a triangle surrogate gradient with alpha 0.3 (App. A).

DVS Gesture is accumulated into frames, and "the time window is 1/50 of the total
event sequence" (Sec. 4.1), which means 50 frames over the full recording. Table 1
reports 89.82 percent for SNN-BNTT and 94.84 percent for the variant initialized
with pretrained weights. The subjects follow "the original DVS-Gesture split",
and "users appearing in the test set do not appear in the training set" (Sec.
3.1), but the sample counts are not printed. Learning rate, schedule, weight
decay, epoch count, and augmentation are not stated in the arXiv v3 version used
here. The published Neurocomputing version may add details that this extraction
cannot see. Sources: arXiv:2209.14915v3, and Neurocomputing 611 (2025) 128657 for
the citation.

## FeNN

FeNN evaluates only the Spiking Heidelberg Digits dataset. The classifier is "an
ALIF-based Recurrent SNN (RSNN) classifier with a single 256 neuron hidden layer"
(III-D). The ALIF neuron has a baseline threshold of 0.6, adaptation strength
0.0174, membrane time constant 20, and adaptation time constant 2000 (III-D). The
reset subtracts `Vth` when a spike occurs, and the leak is the exponential decay
with tau 20 (Eq. 1). Arithmetic is "16 bit fixed point", and the rounding tests
use S0.15 format, with stochastic rounding and saturating additions and
subtractions (III-B, III-C).
Training is not described beyond the statement that the authors "trained an
ALIF-based RSNN classifier" and then "quantized the trained weights and deployed
it onto FeNN" (III-D), so the quantization is post-training, not
quantization-aware and not hardware-in-the-loop.

FeNN reaches 79.50 percent on SHD against 79.6 percent for the 32-bit floating
point GeNN implementation (III-D). It does not evaluate DVS Gesture, so no DVS
number is entered. Optimizer, learning rate, schedule, weight decay, epoch count,
and augmentation are not stated. Source: arXiv:2506.11760.

## Spike-RISC

Spike-RISC evaluates N-MNIST only. The baseline is "a three-layer SNN" with
2,312 inputs from 34x34x2 frames, a 289-neuron hidden layer, and 10 output
neurons (IV-A, Fig. 2). Frames are 10 ms bins and each sample has 31 frames (V-A).
The neuron uses beta 0.5 and fixed thresholds of 2.5, 8, and 4 for the three LIF
layers (V-A). The reset is "a subtraction of the threshold Uth" (IV-B), and the
leak is the beta decay (Eq. 3).

Training uses snnTorch LIF layers and PyTorch fully connected layers, "the Adam
optimizer and a learning rate of 0.007", "six epochs", cross entropy, dropout 0.5,
and early stopping (V-B). Weights and biases are quantized to 8-bit integers with
"our custom post-training quantization", and neuron parameters use 16-bit
fixed-point (IV-C). The paper states that "the training is not quantization-aware"
and attributes the 6 point drop to that choice, citing learned step size
quantization as a way to limit the loss to about 0.3 points (V-B). The N-MNIST
split is a random 80/20 split, not subject-disjoint, and the reported accuracy is
97.5 percent for the float baseline and 91.5 percent for the quantized model
(V-A). Spike-RISC does not evaluate DVS Gesture. Learning rate schedule and weight
decay are not stated. Source: IEEE Access 13 (2025) 104666 to 104678, and the
local copy at
`literature/papers/Spike-RISC_Algorithm_ISA_Co-Optimization_for_Efficient_SNNs_on_RISC-V (1).pdf`.

## SEW-ResNet

SEW-ResNet uses a small network called 7B-Net,
`c32k3s1-BN-PLIF-{SEW Block-MPk2s2}*7-FC11`, with batch normalization and PLIF
neurons (IV-B). The neuron has `Vreset = 0` and `Vth = 1`, so the reset is hard to
zero and the leak is the learnable PLIF time constant (App. A.1). Training uses
SGD with momentum 0.9, a learning rate of 0.001 for the SEW ADD variant, batch
size 16, a step schedule that multiplies by 0.1 every 64 epochs, and 192 epochs
(App. A.1, Tables 7 and 8). The paper uses mixed precision training but does not
describe any weight or state quantization (App. A.1).

Augmentation is random temporal delete, which removes `T - Ttrain` slices during
training; the DVS Gesture setting is `Ttrain = 12` and `T = 16` (App. A.2). The
paper follows the AER preprocessing of Fang et al. 2021 (PLIF) and does not print
the sample counts of the split (App. A.1). Table 5 reports 97.92 percent with
T 16. Weight decay is not stated. Source: arXiv:2102.04159.

## PLIF

PLIF is the five-block network
`{c128k3s1-BN-PLIF-MPk2s2}*5-DP-FC512-PLIF-DP-FC110-PLIF-APk10s10`, with batch
normalization and a learnable membrane time constant (Table 6). The neuron uses
`Vreset = 0` and `Vth = 1`, with hard reset to zero and learnable leak (Sec. 3 and
App. G). Training uses Adam at 0.001, cosine annealing with `Tschedule = 64`, batch
size 16, and dropout 0.5 (App. G). The paper does not state the number of epochs or
weight decay. DVS Gesture uses T 20 (Table 3) and does not use augmentation; the
paper applies random flip and crop only to static datasets (App. F). Table 2
reports 97.57 percent. The split counts are not printed. Source: arXiv:2007.05785.

## Baseline split caveat

SEW-ResNet and PLIF share the same author code lineage. SEW-ResNet defers the DVS
Gesture preprocessing to the PLIF paper, and PLIF describes the equal-event
slicing but does not print the sample counts. The current SpikingJelly
DVS128Gesture loader reports 1,176 training and 288 test samples,
while tonic reports 1,077 training and 264 test samples for the same 23-subject
and 6-subject trial lists. The exact counts used by the two papers are therefore
unverified. The original DVS Gesture trial lists are 23 training subjects and 6
test subjects, and both loaders follow those lists, but the two papers do not
print which counts they used. The numbers in the table should not be treated as
proven to be on exactly 1,077/264. ColibriES is the only paper here that states an
explicit six-subject test set, and it is the safest same-split calibration.

The loader documentation that gives both counts and the user split is at
https://github.com/fangwei123456/spikingjelly/blob/master/spikingjelly/datasets/dvs128_gesture.py.

## Remaining unknowns

SNE and ColibriES do not report optimizer, learning rate, schedule, weight decay,
epochs, augmentation, or input bin width. SNE also does not write a spike reset
into its neuron equation, so the reset rule cannot be recovered from the paper.
ColibriES delegates training to Wu et al. and does not restate any hyperparameter.

TA-SNN does not state the split counts, the dropout rate, the learning rate
schedule, or weight decay. DVS-Gesture-Chain, in the arXiv v3 version, does not
state learning rate, schedule, weight decay, epochs, or augmentation, and its
threshold is symbolic. The journal version was not accessible, so a value added
there would be missed.

FeNN reports only SHD and gives no optimizer, learning rate, schedule, weight
decay, epoch count, or augmentation. Spike-RISC reports only N-MNIST, gives no DVS
Gesture number, and does not state a schedule or weight decay. Its quantization is
post-training and explicitly not quantization-aware.

SEW-ResNet and PLIF do not print the sample counts of their DVS Gesture split, and
the SpikingJelly and tonic loaders disagree on those counts. PLIF does not state
its epoch count. SEW-ResNet does not state weight decay. The 97.92 and 97.57
numbers therefore cannot be confirmed to sit on exactly the same subject protocol
or on a verified 1,077/264 count.

The SNE conclusion prints 98.2 percent while Table I prints 92.80 percent. This
document uses 92.80 because the table is the experimental result and the
conclusion appears to be a typo.
