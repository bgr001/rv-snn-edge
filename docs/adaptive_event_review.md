# Adaptive event-driven execution: prior work check

This note checks the novelty of a workload-adaptive SNN accelerator that switches between event-by-event and batched execution, and of the related directions in `research_direction.md`. It is a first pass from web search, not a systematic review.

## Event-driven and asynchronous SNN hardware

Event-by-event execution is not new. Speck runs a fully asynchronous event-driven convolutional pipeline and reports 3.36 microseconds per incoming event at sub-milliwatt power. Loihi and Loihi 2 are asynchronous many-core processors with barrier synchronization, and TrueNorth and SpiNNaker also use event-driven communication. muBrain is a clockless fully event-driven digital architecture. S2N2 is a streaming accelerator that avoids tick-batching for the same reason: buffering a whole tick costs memory that grows with event count. An event-driven SNN accelerator for DVS data appeared in IEEE TCAS-I in 2025, with early-stop inference and 79 percent on DVS Gesture. EDICT compares event-driven against time-stepped RRAM compute-in-memory and reports about 3.9 times lower latency and energy. A low-cost event-based convolution deployment in ISCAS 2025 reports 92.36 percent on DVS Gesture and 12.87 times speedup over periodic computation.

Conclusion: an event-by-event engine, an asynchronous core, or "event-driven instead of clock-driven" is not a novelty by itself.

## Event-driven versus clock-driven: the boundary is studied

A 2025 study, "Energy-Efficient Digital Design: A Comparative Study of Event-Driven and Clock-Driven Spiking Neurons" (arXiv:2506.13268), measures accuracy, latency, power, energy and resources on FPGA for both modes. The event-driven advantage shrinks as input density rises and disappears at high density, where event management overhead dominates. A 2018 SpiNNaker comparison reaches the same conclusion: time-step execution wins at high event rates, spike-driven wins at low rates and has finer timing resolution. A 2024 review, "Reconsidering the Energy Efficiency of Spiking Neural Network Inference" (arXiv:2409.08290), gives the SNN-versus-QNN boundary: below about 5.7 percent spike rate and with short windows, SNNs beat quantized networks on energy.

Conclusion: the question "when does event-driven beat clock-driven" has prior answers. A new contribution would need the adaptive policy, the accuracy guarantee, or a new regime, not the comparison itself.

## Dynamic timesteps and adaptive batching

Input-aware dynamic timesteps exist. DT-SNN (DAC 2023) stops inference per input on output entropy and reports about 80 percent energy-delay saving. ASTER (2025) uses confidence-based timestep reduction and layer skipping on DVS Gesture and CIFAR-10 DVS. "Learning to be Lazy" (2026) learns a per-example termination time, and MTT (2025) trains models that deploy on both time-stepped and fully event-driven chips. Adaptive batching is standard in inference systems: AdaptB dispatches on a max batch size or a timeout, and Fluid Batching (ICCAD 2023) adapts batches per layer for early-exit networks using latency SLOs and arrival rates. SENECA uses spike-grouping to batch spikes in an event-driven core. "Parallel Time Batching" (HPCA 2022) and SaARSP batch across time windows on systolic arrays.

Conclusion: the components are well covered. The specific combination of a FIFO-occupancy or event-rate driven controller that switches the same SNN array between individual-event and batched modes, with a measured accuracy-preservation bound, was not found in this search, but it is a combination of known ideas and would need a careful related-work section to defend.

## Event filtering in hardware

Bounded-latency event denoising already exists as a hardware block. The in-camera MLP denoiser (CVPRW 2023) processes one event in about 10 clock cycles, reaches 25 million events per second at 4 nJ per event in 65 nm, and uses about 3.5k flip-flops and 11.5k LUTs on FPGA. A polarity-focused denoiser (2024) processes one event in 7 clock cycles. The DIF filter architecture (2025) reaches 403 to 428 million events per second at 30 clock cycles. An IIR filter matrix reaches 385.8 million events per second. A 2024 FPGA survey lists eight filtering papers.

Conclusion: a filter block with a hard latency bound is not novel. The remaining space is integrating filtering with the L2 memory system and the SNN engine and measuring the end-to-end pipeline, which is what the partner's cycle report suggests.

## Quantization and firing activity

The firing-divergence paper (arXiv:2604.14487) uses Earth Mover's Distance on SEW-ResNet for CIFAR-10 and CIFAR-100. It shows large distribution gaps at equal accuracy, but it does not report spike-count or energy ratios. Any claim that quantization causes a 2 to 3.5 times firing increase should be measured on our models and datasets, not imported from the paper.

## Verdict

The broad directions are crowded. Event-driven engines, asynchronous chips, dynamic timesteps, adaptive batching in inference systems and bounded-latency event filters all have prior art. The only defensible novelty in the proposal is a measured adaptive policy over execution modes for one SNN model on one RISC-V platform, with an accuracy-preservation guarantee and a crossover surface against event rate, burstiness and sparsity. That is a narrow but real question. It needs a dedicated related-work pass before any hardware is built.

## Sources

- Speck: arXiv:2304.06793 and Nature Communications 2024, doi 10.1038/s41467-024-47811-6.
- Loihi: IEEE Micro 2018, asynchronous many-core. Loihi 2 survey 2021.
- muBrain: Frontiers in Neuroscience 2021, 10.3389/fnins.2021.664208.
- S2N2: FPGA 2021, streaming SNN accelerator.
- Event-driven DVS accelerator: IEEE TCAS-I 72(7), 2025, doi 10.1109/TCSI.2025.3560666.
- EDICT: arXiv:2612.08117.
- Low-cost event-based convolution: ISCAS 2025, doi 10.1109/ISCAS56072.2025.11043247.
- Event-driven vs clock-driven neurons: arXiv:2506.13268.
- SpiNNaker time-step vs spike-driven: 2018 study.
- SNN energy boundary: arXiv:2409.08290.
- DT-SNN: DAC 2023, arXiv:2305.17346.
- ASTER: arXiv:2511.06770.
- MTT: arXiv:2503.17394.
- Learning to be Lazy: Machine Intelligence Research 2026.
- AdaptB and Fluid Batching: arXiv:2209.13443.
- SENECA: Frontiers in Neuroscience 2024, 10.3389/fnins.2024.1335422.
- Parallel Time Batching: HPCA 2022, doi 10.1109/HPCA53966.2022.00031.
- MLPF: CVPRW 2023, arXiv:2304.07543.
- PFD: IEEE 2024, document 10804847.
- DIF: arXiv:2506.05825.
- IIR filter: arXiv:2207.00860.
- FPGA event filtering survey: arXiv:2407.08356.
- Firing divergence: arXiv:2604.14487.
- DepAsync: IEEE Transactions on Computers 2026, asynchronous SNN cores.
