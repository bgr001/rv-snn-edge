# PULPissimo SNN HWPE Integration

This directory contains the buildable PULPissimo RTL tree with local Bender overrides for the custom `CV32E40P` core and 96-neuron `snn_hwpe` accelerator (upstream documentation, CI files, and camera test images are omitted).

## Custom and Modified Files

- `Bender.local`, `Bender.lock`: Local Bender overrides pointing `pulp_soc` and `cv32e40p` to `hw/custom_ips/`.
- `hw/custom_ips/pulp_soc/rtl/fc/snn_hwpe.sv`: Parameterized 96-neuron SNN HWPE (`N_HID = 96`, `WEIGHTS_0213 = 1`).
- `hw/custom_ips/pulp_soc/rtl/fc/fc_hwpe.sv`: Instantiates `snn_hwpe` in the FC HWPE slot, fixes `per_master_r_opc_i(1'b0)`, wires `evt_o`.
- `hw/custom_ips/pulp_soc/rtl/fc/fc_subsystem.sv`: Exposes `core_sleep` wire for Verilator sleep-cycle measurement.
- `hw/custom_ips/pulp_soc/Bender.yml`: Replaces `hwpe-mac-engine` with `rtl/fc/snn_hwpe.sv`.
- `hw/custom_ips/cv32e40p/rtl/{include/cv32e40p_pkg.sv, cv32e40p_decoder.sv, cv32e40p_alu.sv}`: Adds `snn.acc.lo` / `snn.acc.hi` custom instructions.
- `target/fpga/pulpissimo-nexys/rtl/xilinx_pulpissimo.v`: Sets `USE_FPU = 0` and `USE_HWPE = 1` (all other peripherals retained).
- `target/fpga/pulpissimo-nexys/{reports_unmod, reports_hwpe, reports_hwpe_impl}/`: Vivado 2023.1 synthesis and post-route reports on `xc7a100tcsg324-1`.

## Building from a Fresh Clone

Run `bender checkout` inside `pulpissimo/` once to fetch external IP dependencies into `.bender/`, then use `fw/pulpissimo_h96/verilator/build_and_run.py` for Verilator simulation or `bender --local script vivado -t rtl -t fpga -t xilinx -t nexys` for Vivado.

See `docs/reports/PULPissimo_SNN_HWPE_Integration_Report.pdf` for interconnect, Verilator, and Vivado documentation.
