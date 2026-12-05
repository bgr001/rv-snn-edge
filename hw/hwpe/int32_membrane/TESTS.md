# Int32 HWPE tests

Tests run with Verilator 5.048 on the host.

| Test | Result |
|---|---|
| `verilator --lint-only --Wno-fatal` on `hwpe_int32.sv` | Pass, exit 0, 25 warnings |
| `verilator --cc --Wno-fatal` elaboration | Pass, exit 0 |
| Warning comparison against the 16/20-bit HWPE | 37 warnings there and 25 here, same warning types |
| `tb_state_aperture.sv` | Pass, `INT32 STATE APERTURE PASS` |
| `tb_datapath.sv` | Pass, `INT32 DATAPATH PASS` |
| `tb_weights.sv` | Pass, `INT32 WEIGHTS PASS` for both weight byte orders across four phases |
| `fw/int32` replay test | Pass, 337920 of 337920 checks, 11 of 11 classifications |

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

The over-unity decay case proves the path from the wide decay result through the
FIRE clamp and the 32-bit commit. Saturation caused by weight accumulation
itself is covered by the weight path test.

## Weight path

The weight path harness instantiates `snn_hwpe` twice, once with `WEIGHTS_0213`
set and once cleared. Each instance has its own four-port TCDM memory model.
Grants are returned for every requested port, and each granted read is answered
one clock later with data looked up from the address that was requested. The
bench builds the spike list and both weight layers itself.

The first phase programs three input spike indices, 3, 17 and 42, and serves the
spike list through the FETCH_SPIKES index reads. It checks that `spike_buf_q`
holds exactly those indices and that the Layer-1 row addresses therefore use the
listed index rather than the position in the list. A wrong index would select an
empty weight row and change every hidden voltage.

Layer-1 rows are served in the packed four-int8-per-word layout. The test
checks every one of the 64 hidden voltages through the MMIO readback after the
step commits. Lane 0 fires from a sum of 30 against a threshold of 20 and
commits 10. Lane 1 sums to 6 and does not fire. Lane 2 sums to minus 30 and does
not fire. Lane 10 sums to 150, fires and commits 130. Lane 20 sums to 21, fires
by one count and commits 1. Lane 21 sums to 18 and does not fire. Lane 30 sums
to minus 300 and does not fire. The test checks `h_fired_q` against the expected
mask and checks that `h_mask_q` is drained to zero after Layer 2.

Layer-2 rows are served on ports 0 to 2. The test records the firing hidden set,
accumulates the corresponding 12-byte rows, and checks `V2_q`, `out_spikes_q`
and the output counters. Lanes 0, 2 and 4 cross the threshold of 100, lanes 1
and 3 do not, and the padding lane 11 is accumulated without firing or counting.

Both byte orders are built from the same logical lane values. The packing places
lane 1 and lane 2 in opposite raw byte positions for the two settings, so a
reversed permutation changes the per-lane hidden voltages. A scratch run with
the parameter forced against the packed data fails at `V1[1]`, which confirms
the check is sensitive to the permutation.

The clamp case preloads `V1[63]` to 2147483547 through the state aperture and
then adds three weight bytes of 127. The wide sum is 2147483928, which exceeds
the signed 32-bit range. The test checks that the committed value is 2147483627,
which is exactly one saturation at 2147483647 followed by the threshold
subtraction. Without the pre-threshold clamp the committed value would be
2147483647, so the equality separates the two behaviours.

## Counter saturation

A second phase runs after a reset with identity decay, `beta_scale_q` of 32768,
`th2` of 1 and `V2[0]` preloaded to 257 through the state aperture. The lane
fires while its voltage is above 1, so steps 1 to 256 all fire and an unsaturated
counter would reach 256. After 255 steps the test reads `V2[0]` equal to 2 and
the class 0 counter equal to 255. The 256th step fires, lowers `V2[0]` to 1 and
must leave the counter at 255. The 257th step does not fire and the counter still
reads 255. Every hidden lane reads zero and the other output lanes read zero at
the end of the phase, so the membrane stayed inside range. The check covers
saturation at the 8-bit limit and rules out a wrap to zero. A scratch run with
the saturation guard removed reads zero from the class 0 counter after the 256th
step, which confirms the check reaches the wrap boundary.

## Spike list refill

The refill phase programs 19 spike indices, which the fetch engine reads in three
batches at byte offsets 0, 16 and 32 from the spike pointer. The bench records
the first address of each batch and checks the three values against that pointer
arithmetic. The final batch returns positions 16 to 23, and the engine must use
only the listed positions 16, 17 and 18. Position 19 holds a sentinel index and
positions 20 to 23 hold padding indices. Every listed index has its own weight
row built with a small signed pattern, and the sentinel index has a row that adds
7 to every hidden lane. The four padding rows are empty.

After the step the bench checks the final spike buffer contents, every committed
hidden voltage against the sum of the 19 listed rows, the cleared firing mask,
the output spike register and all counters. A processed sentinel would raise
every hidden voltage by 7, so the equality proves that the over-fetched position
was ignored. The two full batches and the short final batch also prove that the
refill pointer advances by the number of consumed spikes. A scratch run that
lists 20 spikes processes the sentinel and reads 7 above every expected hidden
voltage, which confirms the check detects an over-fetched index.

## Negative saturation

The negative phase preloads `V1[0]` to `INT32_MIN` plus 300 through the state
aperture and serves four input spikes whose Layer-1 rows add minus 127 to lane 0.
The wide sum is `INT32_MIN` minus 208. The test checks that `V1[0]` commits as
0x80000000 and that no hidden or output neuron fires. Without the clamp a 32-bit
sum would wrap to 2147483440, cross the zero threshold and commit that positive
value, so the checked value separates one clamp at `INT32_MIN` from a missing
clamp. All other hidden and output voltages are checked at zero.

## Count semantics

The RTL counter is 8 bits and saturates at 255. The C runtime and the vector
exporter now apply the same limit, so the replay vectors and the hardware agree
at the top of the counter range. The int32 vector header was regenerated with
the replay method and is byte identical to the previous header because no
expected count in the recorded set exceeds 255.

## Not covered

The following behaviours are not covered by these testbenches.

- The h96 geometry is not covered. The RTL keeps 64 V1 lanes and 12 V2 lanes, so
  the h96 DVS vectors in `fw/int32` exercise the C runtime only.
- Vivado synthesis, timing, area and power are not covered. Vivado is not
  available in this environment.
