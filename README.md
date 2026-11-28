# rv-snn-edge

Event-driven spiking neural networks for DVS Gesture on RISC-V edge platforms.

This is the working repository for the graduation project. It will hold the
host training pipeline and integer golden model, the adapted CV32E40P custom
instruction and HWPE files, the DVS vector exporter, and the Slurm job scripts
used on the university HPC.

## Current contents

docs/related_work.md reviews the strongest papers and repositories we have
compared against, states what they have over us, and identifies the claims we
could still own.

The remaining directories are placeholders for the code and experiments that
will be added as the project moves from local and HPC training toward core
simulation and eventual PULPissimo integration.

## Long-term target

The shipped model is a dense h96 LIF network trained with quantisation-aware
training, int8 weights and a subject-disjoint DVS Gesture test set. The long
term hardware target is PULPissimo, while current validation is core level
simulation with a modified CV32E40P and a custom HWPE neuron engine.

experiment_history.md records what was tried on N-MNIST and on the local DVS
setup, what worked, what failed, the measured improvements and the lessons that
carry forward. It is a narrative record and does not contain raw local result
files.
