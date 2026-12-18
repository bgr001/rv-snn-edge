# Research direction

## Where the project stands

The dense DVS Gesture model is not far from the state of the art once the benchmark is read correctly. The standard test split is 264 clips, and the 95 percent interval on a test proportion is about plus or minus 1.7 points. Our 79.17 percent shipped model and 81.06 percent best single 64-epoch model sit within a few points of ColibriES at 83 on the same subject-disjoint split. The 92.8 percent SNE number is not like for like. Accuracy work on this benchmark has reached its measurement limit.

The hardware side is engineering. ColibriES, SNE, SpikeStream, Spike-RISC and Stratum already occupy the integer and event-driven accelerator space. Another HWPE, another exact integer runtime or another parameterised engine does not constitute a research contribution.

The voltage-overflow prediction idea does not survive the scan. The literature has an activity drift and saturation problem, not a membrane overflow problem. The useful residue is a diagnostic, not a thesis.

## What the scan found

The surveys name two open problems that nobody has closed: closed-loop control of sensor bias and region of interest driven by the network's own activity, and quantification of the trade-offs between sensor settings, algorithm and processing so they can be adjusted dynamically. The older survey is the better source; the file labelled as a 2025 survey is the 2024 ECCV NeVi workshop paper and has no open-problems or architecture section.

Vendors sell systems rather than sensors, and none publishes a worst-case end-to-end latency bound, a measured whole-chain power budget, or false activations per hour on unscripted activity. The SDKs target x86 and Jetson. The vendor answer for an accelerator is an already-accumulated frame. An eleven-class gesture classifier has no industrial demand; eye tracking and always-on wake-up do.

The community vocabulary confirms the vacancy. The UZH resource hub has zero README mentions of RISC-V, PULP, quantization or int8, and its processor list is mostly 2006 to 2015. The AECV 2026 call lists spiking networks, edge deployment and benchmarks, but no accepted oral is about any of the three. The workshop is about sensing and optics, and its keynote on event-driven edge hardware frames the same accuracy, speed and compute trilemma we have been circling.

The published energy numbers are mostly not system measurements. A 2026 energy taxonomy shows the SNN advantage over an equivalent quantized DNN only below roughly 5.7 percent spike rate and beyond about five timesteps, and notes that state, temporal, leakage and clock terms are routinely omitted. A 2026 edge review says full-pipeline size, weight and power is rarely reported. Quantized SNNs drift in activity by two to three and a half times at under one point of accuracy difference, but that has been shown only in float simulation on static images. Always-on interaction is evaluated as segmented classification, while deployment work treats false activations per hour as the decisive metric. Helios states that false positives under ego-motion are the requirement and that prior work ignores it.

## Shortlist and recommendation

The exhaustive read produced five defensible candidates. They are ranked by how
much they use the project's actual assets rather than by how attractive they
sound.

The first is an energy-per-accepted-interaction study for always-on interaction.
It is the only one with a direct user need and no published number: vendors do not
publish worst-case latency, whole-chain power or false activations per hour on
unscripted activity. It needs a camera, a power probe and our integer runtime, and
it can fail informatively if false activations dominate.

The second is activity drift of quantized SNNs on real event streams, measured in
joules. The float literature already shows two to three and a half times firing
divergence at under one point of accuracy difference, but nobody has connected it
to event streams or to energy. It is the natural second chapter and the only place
where our overflow diagnostics belong.

The third is an event representation study on an MCU: Histo3D and Diff3D against
voxel grids and time surfaces at matched accuracy, measured in energy and latency.
The vendor supplies those formats as primitives, so the question is which
representation is cheapest on a constrained integer pipeline. It is cheap, it can
produce a design rule, and it risks being an ablation unless the boundary matters.

The fourth is a sensor-side suppression or rate-limiting primitive with a hard
latency bound. This is the highest-novelty option and the one that turns a
measurement into a design. RPG has shown that suppression and learned re-tokenising
cut event rates without losing accuracy; nobody has put that filter in line with a
sensor as a bounded-latency integer block. It needs sensor access and an RTL
implementation, and it risks being judged against a GPU baseline.

The fifth is the event-driven-versus-clocked boundary itself: at which event rate
and decay does table-based timestep skipping stop paying in energy and accuracy. This is
the one thing our project has that the sources do not discuss, and it is a real
differentiator only if the boundary is surprising.

The recommended thesis is the first two, with the third or fourth as an optional
primitive if a knee appears. The fifth is a cheap auxiliary experiment that should
run regardless.

## Recommended direction

The project should become a measurement and design-rule thesis about the energy of
always-on event-driven interaction, with the hardware as the instrument rather
than the contribution.

The headline quantity is energy per accepted interaction: true and false
activations multiplied by the measured cost of running the full network, plus
standby. The comparison is an integer spiking model against an equivalent
quantized dense model on the same board, at matched accuracy and across a sweep
of decision thresholds, with the energy boundary drawn explicitly to include the
sensor interface and the wake logic.

The second chapter measures activity drift under quantization on real event
streams: bit width and clipping sweeps, accuracy with confidence intervals,
spikes per inference, firing-distribution distance, measured energy per
inference and saturation counts.

A third chapter, optional and only if the first two produce a knee, adds one
hardware primitive justified by the measurement: a sensor-governed rate limiter
or an integer streaming suppression filter with a hard latency bound, evaluated
on the always-on budget.

The design rule to aim for is a sentence of the form: below a stated spike rate
and false-activation rate, an integer spiking model saves a stated fraction of
energy per accepted interaction; above it, a quantized dense model wins, and the
sensor-side suppression budget must be at most a stated value to keep the
advantage. If the measurements do not support such a rule, the negative result
still constrains a claim the field makes loosely.

## What the sources actually supply

The UZH hub inventory is exhaustive: 1,416 bullet entries across 19 categories
and 121 headings, with 214 dated 2024 to 2026. It has no benchmarks and
competitions category, no gesture or human-action dataset section, and no entries
for RISC-V, quantized inference, or energy and latency measurement. That is the
clearest vacancy signal in the scan, and it also explains why the vacancy exists.

Gallego's survey supplies 54 numbered open questions with page references, not a
vague sense of future work. The Chakravarthi survey has no open-problems section
at all and functions as a catalogue of innovations and datasets, with zero
mentions of quantization or RISC-V and named MCU-tier platforms. The AECV
programme and RPG projects show that dedicated spiking work is dormant since
2023, and that ETHEREAL is an event-GNN accelerator, not an SNN.

iniVation's "perfect reconstruction" claim is narrower than it sounds. The
published phrase is "Lossless image reconstruction using adaptive multi-bit
events", and the clarification is that all events are encoded losslessly except
the single-bit events. It is a vendor claim about lossless encoding of sampled
values, not a proof that the scene is reconstructed without information loss, and
the bandwidth arithmetic does not support a naive interpretation. It is not a
lever for this project.

Sony's application taxonomy and Prophesee's ecosystem supply integration hooks
rather than research problems: rate control, spatio-temporal contrast and
anti-flicker filters, Histo3D and Diff3D frame formats, and low-power parts.
EventDrive is a 471,543-sample, 17-task GPU benchmark with a Qwen2.5-VL backbone
and a research-only warning, so it is an offline evaluation resource, not a
deployable method.

## The first experiment

Record three to five hours of continuous event data of ordinary lab activity with no intended gestures. Replay it through the model at a sweep of decision thresholds. Report false activations per hour with Poisson intervals, the measured energy of each false activation, standby energy per hour, and energy per accepted interaction. Include the sensor idle power and the wake logic. Run the same protocol for an equivalent quantized dense model on the same board.

This needs the camera, the board, a power probe and the existing integer runtime. It does not need new silicon. It produces a number that no vendor publishes and no benchmark currently reports, and it can fail in an informative way.

## What we stop doing

We stop treating membrane overflow as a research target. It is not a literature problem, and the diagnostic is the part worth keeping.

We stop chasing DVS Gesture accuracy. The benchmark cannot support the claims, and our comparisons did not report intervals.

We stop presenting another accelerator or another exact integer runtime as a contribution. Both are crowded engineering.

We stop using N-MNIST as evidence of temporal processing. The dataset is a saccade over static images and does not test spike timing.

## Risks and falsification

The main risk is that reviewers read the work as engineering. The mitigation is a pre-registered hypothesis, a measured trade-off surface and a design rule, not a port.

The second risk is that false activations dominate the energy at any threshold that gives usable precision. If that happens, the honest result is that an always-on spiking classifier is the wrong architecture for this use case, and the thesis says so with numbers.

The third risk is that activity drift does not reproduce on event streams. That is also a result, and it bounds the relevance of the float studies.

## Blind spots to fix

Every comparison should report confidence intervals and seed variance. On 264 clips their absence makes the results unfalsifiable.

DVS Gesture background noise should be handled explicitly. A 2026 review reports that removing hot-pixel and background-activity noise improved accuracy by up to ten percent, and that correlated noise across classes can create exploitable patterns. Part of any accuracy may be background memorisation.

Energy should be measured at a defined boundary. Our current energy story is inherited from operation counts or RTL estimates, which is exactly the bias the 2026 review describes.

The literature review should date its sources honestly. The older surveys contain nothing about energy attacks, bias-tuning benchmarks, fixed-point drift, false-activation metrics or system-level power.

## Sources

The detailed reading notes are in `../../literature/findings/`, with the synthesis in `05_synthesis.md`. Key anchors are the 2026 energy taxonomy, the 2026 edge review, the EMD quantization study, Helios, OpenGlass, the 2026 sponge paper, the AECV 2026 programme, the RPG research index and the UZH resource hub.
