# rv-snn-edge

Event-driven spiking neural networks for DVS Gesture on RISC-V edge platforms.

| Path | Contents |
|---|---|
| docs/related_work.md | Comparison with related papers and repositories |
| experiments/ | Experiment plans, results and raw logs |
| train/ | Host training code and integer golden model |
| fw/ | DVS-adapted firmware, including the int32 C runtime |
| hw/ | CV32E40P SNN implementations, from scalar software to the HWPE engine |
| hw/hwpe/int32_membrane/ | HWPE RTL with a 32-bit membrane datapath |
| vectors/ | DVS vector generation and generated verification vectors |
| sbatch/ | Cluster job scripts |

## Target

The model is a dense h96 LIF network trained with quantisation-aware training,
int8 weights and a subject-disjoint DVS Gesture test set. The hardware lineage
runs from scalar C through stock SIMD and custom instructions to a dedicated
HWPE neuron engine, all at core level. PULPissimo is the long-term platform.
