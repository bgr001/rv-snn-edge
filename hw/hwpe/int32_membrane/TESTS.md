# Int32 HWPE tests

Tests run with Verilator 5.048 on the host.

| Test | Result |
|---|---|
| `verilator --lint-only --Wno-fatal` on `hwpe_int32.sv` | Pass, exit 0, 25 warnings |
| `verilator --cc --Wno-fatal` elaboration | Pass, exit 0 |
| Warning comparison against the 16/20-bit HWPE | 37 warnings there and 25 here, same warning types |
| `tb_state_aperture.sv` | Pass, `INT32 STATE APERTURE PASS` |
| `tb_datapath.sv` | Pass, `INT32 DATAPATH PASS` |

## State aperture

The state aperture test writes 32-bit patterns into `V1[3]` and `V2[0]` through
the MMIO aperture and reads them back. The 16/20-bit hardware would truncate
those patterns.

## Datapath

The datapath test drives steps with no input spikes. Tests that do not fire run
to DONE. Tests that fire stop in ACCUM_L2 because the bench supplies no TCDM
response, and their checks read `V1_q` and `h_mask_q` at that point.

The test checks that positive and negative voltages of 1000 decay to 875 and
minus 875 with beta 7/8 under Q31 rounding. It checks that `beta_scale_q` equal
to 32768 is unity for both signs, so the sign is not inverted. It checks that a
beta one Q15 LSB above unity, 32769, grows a maximum positive voltage above the
int32 range, that the 36-bit accumulator holds the over-range value and the FIRE
clamp saturates it, and that the threshold subtraction then leaves 2147450880
with the hidden mask bit set. It also checks a threshold reset from the maximum
positive voltage.

The saturation test uses an over-unity decay because this testbench has no TCDM
driver to inject weights. The path from the wide decay result through the FIRE
clamp and the 32-bit commit is exercised. Saturation caused by weight
accumulation itself is not exercised.

## Not covered

The following behaviours are not covered by these testbenches.

- Weight path accumulation and the packed `WEIGHTS_0213` layout. The testbench
  holds `tcdm_gnt_i` and `tcdm_r_valid_i` at zero.
- Spike list fetch. No spike pointer or spike response is driven.
- Layer 2 firing from real weights.
- Count saturation at 8 bits in `out_cnt_q`.
- The h64 geometry limitation. The RTL keeps 64 V1 lanes and 12 V2 lanes, so the
  h96 DVS vectors in `fw/int32` exercise the C runtime only.

Vivado synthesis, timing, area and power remain untested because Vivado is not
available in this environment.
