# rv-snn-edge

Event-driven spiking neural networks for DVS Gesture on RISC-V edge platforms.

This repository holds the host training pipeline and integer golden model, the
CV32E40P custom instruction and HWPE implementations, the DVS vector exporter,
and the Slurm job scripts used on the university HPC.

| Path | Contents |
|---|---|
| docs/related_work.md | Comparison with the strongest related papers and repositories |
| experiments/history.md | N-MNIST and DVS background and design lessons |
| train_plan.md | HPC training plan, preconditions and decision rules |
| hw/ | Original CV32E40P SNN implementations, from scalar software to the HWPE engine |
| hardware/int32_membrane/ | Modified HWPE RTL with a 32-bit membrane datapath |
| train/ | Host training code |
| fw/ | Adapted firmware and RTL |
| vectors/ | DVS vector generation and generated verification vectors |
| sbatch/ | Slurm job scripts |

## Target

The model is a dense h96 LIF network trained with quantisation-aware training,
int8 weights and a subject-disjoint DVS Gesture test set. The hardware lineage
runs from scalar C through stock SIMD and custom instructions to a dedicated
HWPE neuron engine, all at core level. PULPissimo is the long-term platform.
