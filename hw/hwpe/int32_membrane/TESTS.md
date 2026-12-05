# Int32 HWPE tests

Tests run with Verilator 5.048 on the host.

| Test | Result |
|---|---|
| `verilator --lint-only --Wno-fatal` on `hwpe_int32.sv` | Pass, exit 0, 25 warnings |
| `verilator --cc --Wno-fatal` elaboration | Pass, exit 0 |
| Warning comparison against the 16/20-bit HWPE | 37 warnings there and 25 here, same warning types |
| `tb_state_aperture.sv` | Pass, `INT32 STATE APERTURE PASS` |
| `tb_datapath.sv` | Pass, `INT32 DATAPATH PASS` |
| `tb_weights.sv` | Pass, `INT32 WEIGHTS PASS` for both weight byte orders across five phases |
| `fw/int32` replay test | Pass, 337920 of 337920 checks, 11 of 11 classifications, five directed cases |
| DVS duplicate replay | Pass, duplicated events leave V1, V2, counts and predictions unchanged over 2816 steps |

## State aperture

The state aperture test writes distinct 32-bit patterns into `V1[0]`, `V1[63]`
and `V2[11]` through the MMIO aperture. It reads each value back and checks
that unwritten neighbours `V1[1]` and `V1[62]` stay zero. It also checks that
an address beyond the twelve output lanes reads zero, and that a second output
lane does not disturb `V2[11]` or the lane beyond it. The 16/20-bit hardware
would truncate these patterns.

The read helper waits for `periph_r_valid_o` and fails on a timeout, so a read
that never completes cannot pass on stale data. The test then starts a step,
issues a raw APB write while the engine is busy, waits for the single DONE event
and a return to IDLE, and checks that the busy write was ignored. A write
decoder that aliases lanes or a read decoder that ignores the lane index cannot
pass these checks.

A clear command is honoured only while the engine is idle. A clear that arrives
during a step is ignored, so it cannot wipe `V1_acc_q` or `V2_acc_q` while weight
data is still landing and corrupt the in-flight result. The driver waits for
IDLE before issuing a clear for the same reason.

## Datapath

The datapath test supplies a minimal TCDM model that grants every request and
returns zero data one clock later. Each step can therefore drain ACCUM_L2 and
FIRE_L2 and reach DONE. The step helper polls until the engine is back in IDLE
and requires exactly one DONE event within the cycle limit, so a case cannot
pass while the engine is stuck in the middle of a step.

The test checks that positive and negative voltages of 1000 decay to 875 and
minus 875 with beta 7/8 under Q31 rounding. It checks that every lane decays and
that the Q31 rounding constant is applied: `V1[0]` and `V1[1]` start at 1001,
whose exact scaled value is 875.875, so a missing round reads 875 while the
specified path reads 876. The remaining 62 hidden lanes and all 12 output lanes
carry distinct preloads and are compared with an independent Q31 reference, so a
decay loop that only touches the first lane of each group fails.

`beta_scale_q` equal to 32768 is checked as unity for both signs, so the sign is
not inverted. A beta one Q15 LSB above unity, 32769, grows a maximum positive
voltage above the int32 range. The test checks that the 36-bit accumulator holds
the over-range value and the FIRE clamp saturates it, and that the threshold
subtraction then leaves 2147450880 with the hidden mask bit set. A value just
below the int32 limit, 2147483500, is checked to stay inside the clamp band and
then lose exactly the threshold.

The threshold comparison is strict, so a voltage exactly equal to `th1` must not
fire and must not be reset. The final case checks a threshold reset from the
maximum positive voltage. Saturation caused by weight accumulation itself is
covered by the weight path test.

## Weight path

The weight path harness instantiates `snn_hwpe` twice, once with `WEIGHTS_0213`
set and once cleared. Each instance has its own reset line, so one instance can
reset without disturbing the other. Each instance also has its own four-port
TCDM memory model of 262144 words, addressed by `tcdm_add[19:2]`. The guard
rejects any address with `tcdm_add[31:20]` set or with a non-zero byte offset, so
a pointer above the modelled range fails instead of aliasing a low cell. The
second instance withholds one grant port per cycle in a rotating pattern, so the
engine has to keep `req_pending_q` and `rem_mask` across retries.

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
The directed padding case gives lane 11 a row value that takes its voltage above
the threshold and requires the full accumulated value to survive. It also checks
that lane 11 is absent from the spike mask and the counters.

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

## Aperture phase

The fifth phase writes distinct values into all 64 hidden lanes and all 12 output
lanes, reads every lane back before the step, runs one identity-beta step with no
spikes and thresholds at the maximum, and reads all 76 lanes back again. All
firing masks, output spikes and counters must stay zero. A decoder that aliases
two addresses, or a bench that only compares zero with zero, cannot pass.

## Counter saturation

A phase runs after a reset with identity decay, `beta_scale_q` of 32768, `th2`
of 1 and `V2[0]` preloaded to 257 through the state aperture. The lane fires
while its voltage is above 1, so steps 1 to 256 all fire and an unsaturated
counter would reach 256. After 255 steps the test reads `V2[0]` equal to 2 and
the class 0 counter equal to 255. The 256th step fires, lowers `V2[0]` to 1 and
must leave the counter at 255. The 257th step does not fire and the counter still
reads 255. Every hidden lane reads zero and the other output lanes read zero at
the end of the phase, so the membrane stayed inside range. A scratch run with the
saturation guard removed reads zero from the class 0 counter after the 256th
step, which confirms the check reaches the wrap boundary.

## LIF component saturation

The 16-bit HWPE drivers clamp the LIF component-test sum to the signed 16-bit
range before writing the voltage register. The software reference applies the
same saturation, so a sum that leaves the range saturates instead of wrapping.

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

The RTL counter is 8 bits and saturates at 255. The 16-bit C runtime in
`fw/src/snn.c`, the int32 runtime, and both vector exporters apply the same
limit. The DVS headers contain one count at 255, so removing the guard in a
replay produces 256 and fails the comparison. The int32 test also has a directed
case that preloads a count of 255, fires the same lane and requires the count to
stay at 255.

## Padding policy

The output layer has 11 real lanes and one padding lane. Every lane is decayed
and accumulated, but only lanes 0 to 10 are thresholded. The padding lane keeps
its accumulated value and never fires, resets or counts. The RTL encodes this
with the loop bound in FIRE_L2. The 16-bit and int32 C runtimes call their fire
helper with `N_OUT`, and both Python exporters pass the real lane count to the
layer helper. The weight bench and both C test programs carry directed cases
where the padding lane is above the threshold.

The 16-bit DVS runtime decodes the event x and y fields as 5-bit values with a
mask of 0x1F, matching the int32 runtime and the 32x32 pooled model. The event
index is therefore bounded by `p*1024 + 31*32 + 31`, so it cannot run past the
2048-entry bitmap or the W1 rows. The DVS replay compares every stored V2 lane,
including the padding lane, at every step, and a mismatch in a padding lane is a
failure like any other lane.

The N-MNIST harnesses in `hw/hwpe`, `hw/custom_isa` and `hw/simd` compare all
twelve stored V2 lanes, so the two padded output slots are checked as well. The
N-MNIST runtimes decode x and y as 6-bit fields and reject an event outside the
34 by 34 grid before computing an index, because 34 is not a power of two and a
mask cannot bound a 6-bit field.

## Mutation coverage

Each row lists a deliberate defect, the test that fails, and the previous audit
outcome. All nine defects that the earlier audit could not catch now fail.

| Mutation | Caught by | Result |
|---|---|---|
| Set address bit 18 on the Layer-1 weight pointer | `tb_weights.sv`, wrong `V1[0]` | Caught |
| Remove the Q31 rounding constant, 1073741824 becomes 0 | `tb_datapath.sv`, 1001 reads 875 instead of 876 | Caught |
| Mask the decay loop to one lane per 16-lane group | `tb_datapath.sv`, `V1[1]` keeps its preload | Caught |
| Change the threshold comparison from greater than to greater or equal | `tb_datapath.sv`, equality case fires | Caught |
| Alias the V1 write decoder by dropping address bit 2 | `tb_state_aperture.sv`, `V1[63]` reads zero | Caught |
| Remove the 255 counter guard | `tb_weights.sv`, counter wraps to zero | Caught |
| Treat a zero gap as a gap of one | `fw/int32` directed zero-gap case, `fw/src` runtime case and the Python model check | Caught |
| Remove the wide clamp before the threshold comparison | `tb_weights.sv`, `V1[63]` reads 0x7fffffff instead of 0x7fffffeb | Caught |
| Move the decay cutoff four entries early | `fw/int32` and `fw/src` boundary cases and the Python model check | Caught |

The counter guard was also mutated in the int32 runtime and in the Python
exporter. The int32 directed case and the Python counter check both fail, so the
limit is covered in software as well as in the RTL.

## Not covered

The following behaviours are not covered by these testbenches.

- The h96 geometry is not covered. The RTL keeps 64 V1 lanes and 12 V2 lanes, so
  the h96 DVS vectors in `fw/int32` exercise the C runtime only.
- Vivado synthesis, timing, area and power are not covered. Vivado is not
  available in this environment.
