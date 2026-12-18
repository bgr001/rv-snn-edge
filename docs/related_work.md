# Related work and competitor landscape

This document lists the strongest related papers and repositories and compares
their methods and evidence with ours. For each it states what they have over us
and what directions remain available. The training recipes behind their reported
numbers are in [training_recipes.md](training_recipes.md).

## Event-camera SNN training

| Work | What they have over us | What we can do |
|---|---|---|
| snnTorch, github.com/jeshraghian/snntorch | Mature neurons, surrogate gradients, export utilities and a real community. It is the library our training script already uses. | Keep using it and cite it. Do not reimplement a training framework. |
| TA-SNN, BICLab/TA-SNN, ICCV 2021, arXiv:2107.11711 | Temporal-wise attention, random consecutive slice augmentation and crop voting, with about a 19 percent gain on DVS Gesture at 60 ms. | Treat RCS and crop voting as a lower-priority the cluster experiment, not as our headline claim. |
| DVS-Gesture-Chain, Vicente-Sola et al., Neurocomputing 611 (2025) 128657, arXiv:2209.14915 | A controlled study of temporal order. Their frame-accumulated networks solve DVS Gesture, while an order task needs leak and hard reset. On their 81-p task, LIF with subtraction scored 86.0 percent against 92.59 percent for no leak with reset to zero. | Run our reset-mode ablation and treat our count-readout time symmetry as a hypothesis worth testing. |
| Retro-Actions, Price and Damen, ICCVW 2019, arXiv:1909.09422 | A formal framework for label transforms under time reversal and horizontal flip. They show that naive flipping without relabeling hurts equivariant classes. | Make label-aware symmetry augmentation our first training experiment, with the correct class swaps verified on samples first. |
| EventID and ESTF, Shen et al., arXiv:2207.11659v2, retitled in v3 as Training Robust Spiking Neural Networks on Neuromorphic Data with Spatiotemporal Fragments, ICASSP 2023 | Augmentation designed for event sensors, with temporal and polar inversion and drift. | Combine polarity inversion with time reversal, and keep EventDrift as a later augmentation. |
| SkiST, Huang et al., DAC 2026, doi 10.1145/3770743.3803948 | Memory-efficient fine-tuning of large pre-trained SNNs with low-rank side networks and dynamic sparse BPTT, about 50 percent GPU memory reduction on a SpikeGPT language model. | Not applicable at our scale: the 197 KB dense model is trained from scratch and memory is not the bottleneck. Cite it as training-efficiency prior art, and revisit only if training moves to long sequences or a much larger model. Our spatial compression is 4x4 pooling and int8 quantisation rather than low-rank side adapters, and our temporal sparsity is event-driven timestep skipping at inference rather than sparse BPTT during training; the gap decay uses a precomputed table, so it is not bit-identical to repeated per-step rounding. |

## SNN accelerators on RISC-V

| Work | What they have over us | What we can do |
|---|---|---|
| FeNN, Aizaz, Knight and Nowotny, arXiv:2506.11760, github.com/neworderofjamie/riscv_ise | A CV32E40X with a 32-lane 16-bit vector co-processor, stochastic rounding, saturation, an ALIF RSNN on SHD at 79.5 percent against 79.6 float, Vivado synthesis, a Kria KV260 prototype and about 8 nJ per synaptic event. | Use their numerical work as a benchmark for our own saturation analysis. Do not claim our two custom instructions are a new vector processor. |
| RV-SCNN, BaoBao-zhu/RV-SCNN, github.com/BaoBao-zhu/RV-SCNN | Custom SIMD instructions on CV32E40P for SNN and CNN inference, an IM2COL unit, loop control, address calculation and layer fusion, verified in core-v-verif with Verilator. | Treat it as the closest prior art for the custom instruction. Our differentiator has to be QAT and gate analysis, not the existence of an instruction. |
| Spike-RISC, Akdeniz et al., IEEE Access 13 (2025) 104666 to 104678 | int8 weights, 16-bit neuron parameters, a custom vector accumulate and LIF instructions, 78 microjoules per inference on N-MNIST, and a measured 6 point loss from skipping QAT where QAT limits loss to about 0.3. | Our 0.1 point integer versus float gap is the measured value of having done QAT correctly. Turn that into a method claim rather than a table row. |
| SpikeStream, Manoni et al., arXiv:2504.06134, DATE 2025 | Sparse computation extensions on an eight-core Snitch cluster with stream semantic registers, a compressive fibre-tree format and a 4.39 times speedup. Its FPUs and 128 KiB SPM are the opposite of our single-core no-FPU design. | Use its warning that quantisation can destroy SNN behaviour as motivation for our golden integer model. Do not compare efficiency directly. |
| OpenSpike, sfmth/openspike, github.com/sfmth/openspike | A 130 nm tape-out with over 1 M weights, PicoRV32 control, 40 MHz, 56.8 GOPS/W and adaptive threshold neurons. | Treat as prior art for fully open SNN accelerators. Our contribution must be the co-design method, not the existence of an accelerator. |

## PULP and HWPE systems

| Work | What they have over us | What we can do |
|---|---|---|
| PULPissimo, pulp-platform/pulpissimo, github.com/pulp-platform/pulpissimo | The actual SoC our project is named after, with RI5CY or Ibex, uDMA, 256 KiB L2 TCDM, peripherals and HWPE integration through hwpe-stream, hwpe-ctrl and an example hwpe-mac-engine. We have not integrated with it. | Keep the long-term platform stage already recorded in future.md. Do not pretend our core simulation is an SoC result. |
| NEureka, pulp-platform/neureka | 2 to 8 bit weights, 8 bit activations, the HWPE paradigm with HCI, hwpe-ctrl and hwpe-stream, and a QuestaSim environment. | Cite as official PULP HWPE prior art. Distinguish it from the HWPE-like engine. |
| RBE, pulp-platform/rbe | The Reconfigurable Binary Engine uses HWPE concepts and the same HCI and HWPE IPs. | Mention only as further evidence that HWPE is an established design pattern. |
| SNE, pulp-platform/sne and Di Mauro et al., DATE 2022, arXiv:2204.10687 | A fully digital sparse event-based convolution accelerator in 22 nm, 8,192 neurons, 0.221 pJ per SOP, 92.8 percent on DVS Gesture with 4 bit weights and 8 bit state, and a linear leak trained in the loop. | Note that their split is 65/10/25 and their network is convolutional, so it is not like for like. Use their hardware-neuron training as evidence that our QAT approach is the right direction. |
| ColibriES, Rutishauser et al., arXiv:2302.07957 | A Kraken SoC with SNE and CUTIE in an EHWPE domain, a uDMA with a DVS interface, 83 percent on DVS Gesture with the same 4x4 pooling to 32x32x2 and a subject-disjoint split, a 300 ms window, 164.5 ms and 7.7 mJ per inference. | Use this as the fairest external calibration for our 79.17 percent dense model. |
| HWPE lecture, Yvan Tortorella, EFCL Winter School Lecture 3 | A mature design methodology for loosely coupled HWPEs, job queues, MMIO control, valid and ready streams, and TCDM access. | Use it to explain what the engine has and what a real PULPissimo integration would still need. |

## Deployment frameworks

| Work | What they have over us | What we can do |
|---|---|---|
| Spiker, smilies-polito/Spiker | snnTorch training through quantisation to generated VHDL FPGA accelerators, with optional on-chip local learning. | Treat as prior art for toolchain ambitions. We are not going to build a general framework. |
| YANA, fzi-forschungszentrum-informatik/yana | Event-driven FPGA SNN emulation with training, NIR deployment and recurrent support. | Cite as a programmable alternative to fixed-function engines. |

## Methods worth borrowing

Hard reset and leakage come from DVS-Gesture-Chain and are covered above.
Random consecutive slices and crop voting come from TA-SNN and are covered
above. Both are experiments we can run on the cluster, but neither is a new idea of
ours.

Voltage-aware training is the one item in this landscape that nobody else in
the set provides. No paper we read gives a predictive, training-time bound on
peak membrane voltage for fixed-point deployment. We currently check peak
voltage after training and discard failing seeds. If we can derive a bound from
per-neuron weight quantiles and measured input sparsity, validate it across our
existing checkpoints, and train under it, that becomes a method.

Cross-machine numerical drift is also ours to measure. The the cluster reproduction
differed from the local champion by one test recording and about 0.4 validation
points, while the cache files and seeded random streams matched. No paper we
read reports this for QAT SNN deployment. It is supporting evidence for the
numerical-fidelity story, not a standalone paper claim.

## Memory-efficient training

SkiST, Huang et al., DAC 2026, DOI 10.1145/3770743.3803948, reduces the memory
cost of BPTT fine-tuning rather than improving accuracy. On the spatial side it
uses low-rank side networks with adaptive rank filtering to shrink the trainable
parameters. On the temporal side it uses Dynamic Sparse BPTT, which skips
non-critical timesteps during gradient propagation and compensates with
exponentially decayed gradients. The abstract reports up to 50 percent less GPU
memory than full fine-tuning at competitive accuracy, and 23.2 GB against 40.3 GB
on a 1024-token SNN language model.

This does not change our accuracy plan. The dense h96 model trains from scratch
in about 25 minutes on one node and is not memory bound, so the method has no
headroom to recover. It is relevant as prior art for on-device or subject-level
adaptation, where a shipped model is fine-tuned with a small parameter budget,
and the sparse BPTT idea could matter if we ever train much longer windows or a
convolutional model. Adapting on test subjects would violate the subject-disjoint
protocol, so it stays outside the main result. Only the abstract was accessible;
the ACM full text returned 403 and no preprint or code repository was found.

## What this means for us

HWPE is not novel as a concept. The PULP ecosystem has several official HWPE
accelerators and a documented integration methodology. the engine follows
the same pattern, with MMIO job registers, TCDM ports and internal state, but it
is a standalone CV32E40P plus HWPE simulation system rather than an official
PULP HWPE or a PULPissimo integration.

Custom RISC-V SNN instructions are not novel either. RV-SCNN, Spike-RISC and
FeNN all put SNN operations into a RISC-V datapath, and several do it with a
richer instruction set than ours. A paper that only reports our instruction,
our cycles and our power would be mediocre even after Vivado synthesis.

The part of our work that is genuinely unusual is the co-design discipline:
quantisation-aware training with a golden integer model, a hardware gate
treated as a veto, a pre-committed screening protocol, six-seed noise analysis,
and a per-class error analysis that names the mirror-pair confusion. That is
strong graduation-project work. It becomes a paper claim only if it leads to a
new design rule.

The strongest candidate for that rule is turning the voltage gate into a
predicted and trainable quantity. The cheapest first step is to validate an a
priori voltage bound against the dozens of checkpoints whose peaks we already
measured. If it works, we build a constrained QAT objective and test whether it
recovers the configurations we discarded. If it fails, we abandon it quickly.

The augmentation, reset ablation, synthesis, cross-machine checks and
PULPissimo integration are supporting experiments or long-term work. They make
the final system credible, but they are not the paper's spine.
