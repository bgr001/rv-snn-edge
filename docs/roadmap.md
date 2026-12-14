# Roadmap

## Firmware and hardware validation

The int32 membrane path now exists in the golden model, the C runtime and the
HWPE RTL. The remaining work is physical validation.

Vivado synthesis must be run on the modified HWPE and the custom-instruction
core. The required outputs are LUT and FF counts, BRAM use, maximum frequency,
timing closure and power. These numbers decide whether the 32-bit membrane is
affordable on the target part.

The custom instruction still moves 16-bit voltage lanes. A 32-bit membrane
needs either a redesigned instruction that moves two 32-bit lanes per result, or
a decision to use the HWPE engine and the plain-C path only. That choice belongs
in the hardware handoff.

PULPissimo integration follows synthesis. It needs the SoC build flow, the MMIO
map, the uDMA or DVS event interface, timers, UART and a board or FPGA target.
The adapted firmware in `fw/` and the generated vectors in `vectors/` are the
inputs to that work.

## Model and training work

The h96 model remains the reference recipe. Every training-side idea in the plan
was screened against a same-batch reference under the pre-committed noise rule,
and none cleared the promotion bar. Further cheap screens are not planned.

The mechanism-enabling arm and the depth sweep have now run at 40 epochs with nine seeds per arm and were rejected by wide paired margins. Depth 2, 3 and 4 lost 10.4, 18.4 and 31.2 validation points against the same-batch reference. Its conditions were met and the mechanisms were active, so no weaker screen promotes the same ideas.

Two lines remain open if the hardware work motivates them. The voltage ledger
needs cross-dataset validation before its ranking signal can support a soft
training constraint. A recurrent or adaptive model would need a 40-epoch
confirmation with six to ten seeds per arm, not another three-seed screen.

## Evidence and publication

The repository now contains the merged experiment reports, raw logs, the related
work comparison, the exact integer golden model and the hardware design files.
Together these support a systems contribution around hardware-software
co-design for event-driven SNN inference: exact integer equivalence between the
golden model and the C runtime, a measured voltage-safe deployment path, and a
complete map of which architecture changes help or hurt under that path.

Figures worth building from the existing results are the gate lottery across
seeds, the accuracy versus headroom frontier, the mirror-pair error structure,
and the model-to-C state equivalence trace. The paper should lead with the
design method and the validated deployment path.

The int32 engine keeps the h64 N-MNIST geometry, so the h96 vectors run on the C runtime only. The parameterisation, testbench port and RTL vector replay that close this gap are planned in `hw/hwpe/int32_membrane/PLAN.md`.

The staged accuracy work, with its evaluation protocol and compute cost, is in `accuracy_plan.md`.

The research direction that follows from the event-vision scan is in `research_direction.md`.

