# Int32 Membrane Model

Item 12 has a software half and a hardware half. The software half is done.

The training script now accepts --v-bits 32. It uses a signed 32-bit membrane
limit of 2147483647 and a Q31 decay table so the decay multiplier does not
collapse at the old Q15 cutoff. Header export is deferred because the hardware
datapath cannot support this configuration yet.

Local verification: the default full-data smoke still gives 0.5035 with
max_v 11135. A tiny --v-bits 32 run reports the 2147483647 limit, gate PASS,
integer clock and event agreement, and deferred header export.

A modified HWPE RTL with 32-bit state, Q31 decay and 32-bit clamps is in
`hardware/int32_membrane/`. The exact edits are in `hwpe_int32.patch`. The custom
instruction path still uses 16-bit lanes and is not part of this change.

Synthesis, timing, area and power still require Vivado with the target part and
constraints.

Verilator lint, elaboration and a directed 32-bit state-aperture simulation pass.
See `hardware/int32_membrane/TESTS.md`. Vivado synthesis remains untested.
