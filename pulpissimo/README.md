# PULPissimo SNN HWPE Integration Overlay

This directory contains only the custom and modified files applied on top of upstream [`pulp-platform/pulpissimo`](https://github.com/pulp-platform/pulpissimo) (plus Nexys A7-100T Vivado reports):

- `Bender.local`, `Bender.lock` — Local Bender overrides pointing `pulp_soc` and `cv32e40p` to `hw/custom_ips/`.
- `hw/custom_ips/pulp_soc/rtl/fc/snn_hwpe.sv` — Parameterized 96-neuron SNN HWPE (`N_HID = 96`, `WEIGHTS_0213 = 1`).
- `hw/custom_ips/pulp_soc/rtl/fc/fc_hwpe.sv` — Instantiates `snn_hwpe` in the FC HWPE slot, fixes `per_master_r_opc_i(1'b0)`, wires `evt_o`.
- `hw/custom_ips/pulp_soc/rtl/fc/fc_subsystem.sv` — Exposes `core_sleep` wire for Verilator sleep-cycle measurement.
- `hw/custom_ips/pulp_soc/Bender.yml` — Replaces `hwpe-mac-engine` with `rtl/fc/snn_hwpe.sv`.
- `hw/custom_ips/cv32e40p/rtl/{include/cv32e40p_pkg.sv, cv32e40p_decoder.sv, cv32e40p_alu.sv}` — Adds `snn.acc.lo` / `snn.acc.hi` custom instructions.
- `target/fpga/pulpissimo-nexys/rtl/xilinx_pulpissimo.v` — Sets `USE_FPU = 0` and `USE_HWPE = 1`.
- `target/fpga/pulpissimo-nexys/{reports_unmod, reports_hwpe, reports_hwpe_impl}/` — Vivado 2023.1 synthesis and post-route reports on `xc7a100tcsg324-1`.

See `docs/reports/PULPissimo_SNN_HWPE_Integration_Report.pdf` for full interconnect, Verilator, and Vivado documentation.

This directory is a subset overlay, not a standalone tree. It must be applied on top of an
upstream PULPissimo checkout, and the checked-in files alone cannot build because the upstream
sources and the full `cv32e40p` package are not vendored. The full verified tree from commit
`d7bbe4e` can be restored with `git checkout d7bbe4e -- pulpissimo` before running Bender.
The FPGA build disables the FPU (`USE_FPU = 0`) and keeps all other peripherals.

