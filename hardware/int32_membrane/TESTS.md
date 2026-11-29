# Int32 HWPE tests

Tests run with Verilator 5.048 on the host.

| Test | Result |
|---|---|
| `verilator --lint-only --Wno-fatal` on `hwpe_int32.sv` | Pass, exit 0 |
| `verilator --cc --Wno-fatal` elaboration | Pass, exit 0 |
| Warning comparison against the original HWPE | 37 warnings in both, no new warning types |
| Directed 32-bit state aperture simulation | Pass, `INT32 STATE APERTURE PASS` |

The directed test writes 32-bit patterns into `V1[3]` and `V2[0]` through the
MMIO aperture and reads them back. The original 20-bit hardware would truncate
those patterns, so this test checks the state-width change directly.

Vivado synthesis, timing, area and power remain untested because Vivado is not
available in this environment.
