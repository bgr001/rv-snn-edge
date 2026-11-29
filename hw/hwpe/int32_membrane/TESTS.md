# Int32 HWPE tests

Tests run with Verilator 5.048 on the host.

| Test | Result |
|---|---|
| `verilator --lint-only --Wno-fatal` on `hwpe_int32.sv` | Pass, exit 0 |
| `verilator --cc --Wno-fatal` elaboration | Pass, exit 0 |
| Warning comparison against the 16/20-bit HWPE | 37 warnings in both, no new warning types |
| `tb_state_aperture.sv` | Pass, `INT32 STATE APERTURE PASS` |
| `tb_datapath.sv` Q31 decay, int32 clamp and threshold reset | Pass, `INT32 DATAPATH PASS` |

The state aperture test writes 32-bit patterns into `V1[3]` and `V2[0]` through
the MMIO aperture and reads them back. The 16/20-bit hardware would truncate
those patterns.

The datapath test drives complete steps with no input spikes. It checks that a
voltage of 1000 decays to 875 with beta 7/8 under Q31 rounding, and that a
large positive voltage fires, resets and stays inside the signed 32-bit range.

Vivado synthesis, timing, area and power remain untested because Vivado is not
available in this environment.
