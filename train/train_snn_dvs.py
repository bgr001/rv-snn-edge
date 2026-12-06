"""
Train a small LIF SNN on the DVS Gesture dataset with the same fixed-point
scheme as train_snn.py (N-MNIST).

Hardware choices encoded here (change them here AND in the C code together):
  - input      = 128x128 DVS camera pooled PxP with P = --pool (1, 2, 4 or 8)
                 down to SxS where S = 128/P; 2 polarities -> 2*S*S inputs
                 (idx = p*S*S + y*S + x; P=4 -> 2048, P=8 -> 512)
  - network    = 2*S*S -> H -> 11, NO bias
  - neuron     = V = beta*V + I ; spike if V > threshold ; V -= threshold
  - beta       = --beta-num/--beta-den (default 7/8), threshold = 1.0
  - weights    = int8 with a power-of-two scale (quantization-aware training)
  - integer V  = 16-bit, decay with cv.mulsRN semantics: (V*B + 2^14) >> 15
  - time       = events are binned on the chip's 32.768 kHz timer. Frame k is
                 timer period k counted from stream start (tick 0), NOT from the
                 first event. The event tick is round(t_us * 32768 / 1e6) and
                 frame k = tick >> STEP_SHIFT, so a W ms window is exactly
                 W*32768/1000 ticks: 128, 192, 256 and 384 frames for
                 W = 1000, 1500, 2000 and 3000 ms (one step = 256 ticks =
                 7812.5 us). Events that round onto the first tick past the
                 window are dropped defensively (typically 0-2 per sample).
  - each sample is cropped to its first --window-ms milliseconds during
    evaluation; --random-window uses a random training-time window instead

The script:
  1. trains with fake-quantized weights,
  2. runs a bit-level integer golden model in two modes:
       clock-driven  (update every step)
       event-driven  (skip silent steps, apply beta^N on wake-up)
  3. exports the natural-layout snn_params header AND a snn.c-compatible
     header (flat [input][output], groups of 4 outputs stored 0,2,1,3,
     W2 padded to N_OUT_PAD).
"""
import argparse
import itertools
import math
import os
import random

import h5py
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset, Subset
import tonic
import tonic.transforms as T
from snntorch import surrogate
import snntorch.functional as SF

# ---------------------------------------------------------------- data source
# figshare.com sits behind an AWS WAF that answers 202/403 to tonic's downloader
# (giving a 0-byte file). The ndownloader.figshare.com subdomain serves the same
# files without the challenge; tonic keeps its own filenames and MD5s.
tonic.datasets.DVSGesture.train_url = "https://ndownloader.figshare.com/files/38022171"
tonic.datasets.DVSGesture.test_url = "https://ndownloader.figshare.com/files/38020584"

# ---------------------------------------------------------------- constants
BETA_NUM, BETA_DEN = 7, 8                        # --beta-num / --beta-den
BETA = BETA_NUM / BETA_DEN
THRESH = 1.0
STEP_SHIFT = 8                                   # 2^8 = 256 ticks of 32.768 kHz timer
STEP_US = (1 << STEP_SHIFT) * 1e6 / 32768        # 7812.5 microseconds
POOL = 4           # --pool: spatial pooling kernel (4 -> 32x32, 8 -> 16x16)
N_IN, N_HID, N_OUT = 2 * (128 // POOL) ** 2, 64, 11
MERGED = False     # --merged: collapse the two polarities into one channel
RANDOM_WINDOW = False  # --random-window: random 1 s training crop from raw events
V_BITS = 16                              # --v-bits: membrane accumulator width
V_MAX = (1 << (V_BITS - 1)) - 1           # 32767 at 16 bits
V_MIN = -(1 << (V_BITS - 1))              # -32768 at 16 bits
DECAY_FRAC = 15                          # Q15 at 16 and 20 bits, Q31 at 32 bits


def _nmax(beta, vmax=None):
    """First decay exponent that rounds to zero at the given V width."""
    vmax = V_MAX if vmax is None else vmax
    return math.ceil(math.log(0.5 / (vmax + 1)) / math.log(beta))


def decay_table(beta):
    qmax = (1 << DECAY_FRAC) - 1
    return [0] + [min(qmax, round(beta ** n * (1 << DECAY_FRAC)))
                  for n in range(1, _nmax(beta))]


def decay_table_q31_from_q15(beta):
    """Q15 table entries shifted into Q31, exactly as the int32 runtime and RTL.

    The runtime stores BETA_POW as Q15 and shifts each entry left by 16 before
    the Q31 multiply, so the cutoff is the Q15 cutoff (84 for 7/8) rather than
    the true Q31 cutoff (167).  Keeping the same table on the host makes the
    integer model bit-identical to the C runtime and the hardware.
    """
    q15 = [0] + [min(32767, round(beta ** n * 32768))
                 for n in range(1, _nmax(beta, 32767))]
    return [v << 16 for v in q15]


NMAX = _nmax(BETA)                       # 84 at 16 bits
BETA_POW = decay_table(BETA)             # Q15, index 0 unused
# --beta-mix: fraction of hidden-1 neurons on a slower membrane (15/16 = 84 ms
# half-life instead of 7/8 = 40 ms). Even neuron indices take the slow beta.
BETA_MIX = 0.0
BETA_SLOW_NUM, BETA_SLOW_DEN = 15, 16
BETA_SLOW = BETA_SLOW_NUM / BETA_SLOW_DEN
BETA_POW_SLOW = decay_table(BETA_SLOW)
NMAX_SLOW = len(BETA_POW_SLOW)           # 172 at 16 bits, no table margin
# --hidden2: neurons of a second spiking hidden LIF layer (0 = off)
HIDDEN2 = 0
FRAC_CAP = 0   # --frac-cap: cap per-layer weight frac bits (0 = uncapped)
DROPOUT = 0.0  # --dropout: dropout on hidden spikes (0 = off, exact baseline path)
RESET_ZERO = False  # --reset-mode zero: no leak and reset fired neurons to zero
VCONSTRAINT = 0.0  # --v-constraint: cap on per-neuron positive W1 sum (0 = off)
RSNN = False  # --rsnn: recurrent weight matrix on hidden layer 1
ALIF = False  # --alif: adaptive hidden threshold with slow decay
LATE_READOUT = False  # --late-readout: count output spikes in the second half only
FINAL_READOUT = False  # --final-readout: count only the last 10 percent of frames
WEIGHTED_READOUT = False  # --weighted-readout: linear time weights over the window
RCS = False  # --rcs: random consecutive slice train, two-crop vote at test
POLARITY_INVERT = False  # --polarity-invert: swap ON/OFF channels in training
TEMPORAL_DRIFT = False  # --temporal-drift: shift training frames by a small offset
MARGIN_LOSS = 0.0  # --margin-loss: weight on mirror-pair output margin
STOCH_ROUND = False  # --stoch-round: deterministic pseudo-stochastic Q15 decay
LTC = False  # --ltc: per-neuron decay rates spread across 0.78 to 0.95
LTC_POW = None  # [NMAX, N_HID] Q15 per-neuron decay table

MIRROR_LABELS = {9: 10, 10: 9, 3: 4, 4: 3, 5: 6, 6: 5}

ALIF_BETA = 0.984
ALIF_ALPHA = 3  # integer threshold increment per adaptation unit
ALIF_MAX = 64
ALIF_BETA_POW = []  # filled from --alif in main
ARCH = "dense"  # --arch: dense (default, unchanged path) or conv
CONV_OUT = 16   # --conv-out: conv channels (layer 1 output channels)
CONV_KERNEL = 5  # --conv-kernel: conv kernel size (valid, no padding)
CONV_POOL = 4   # --conv-pool: spatial pooling after the conv LIF layer
WBITS1 = 8      # --wbits1: bits for layer 1 (conv when --arch conv)
WBITS2 = 8      # --wbits2: bits for the remaining dense weight layer(s)
STATS = {"max_v": 0, "saturations": 0}
SLOW_MASK1 = None   # --beta-mix: bool [N_HID], true = slow neuron (set in main)
WINDOW_US = 1_000_000                              # crop each recording to its first second

spike_fn = surrogate.fast_sigmoid(slope=25)      # Heaviside forward, smooth backward


# ---------------------------------------------------------------- model
def qrange(bits):
    """Symmetric signed integer range for a weight stored in `bits` bits."""
    return -(1 << (bits - 1)), (1 << (bits - 1)) - 1


def frac_bits(w, bits=8):
    """Largest f such that max|w| * 2^f still fits in `bits` bits.

    For bits=8 this is the original int8 rule. FRAC_CAP (if > 0) lowers f: all
    inputs/voltages scale down by 2^(f - cap), which halves int16 V headroom
    usage per bit while the stored weight range stays the same."""
    qmax = qrange(bits)[1]
    m = w.abs().max().item()
    f = int(math.floor(math.log2(qmax / m))) if m > 0 else 7
    return min(f, FRAC_CAP) if FRAC_CAP > 0 else f


class QLinear(nn.Linear):
    """Bias-free linear layer that computes with low-bit-quantized weights."""

    def __init__(self, n_in, n_out, bits=8):
        super().__init__(n_in, n_out, bias=False)
        self.bits = bits

    def int_weights(self):
        qmin, qmax = qrange(self.bits)
        f = frac_bits(self.weight.detach(), self.bits)
        wq = torch.clamp(torch.round(self.weight.detach() * 2 ** f), qmin, qmax)
        return wq, f

    def forward(self, x):
        wq, f = self.int_weights()
        # straight-through estimator: forward uses quantized w, gradient flows to float w
        w = self.weight + (wq / 2 ** f - self.weight).detach()
        return F.linear(x, w)


class QConv2d(nn.Conv2d):
    """Bias-free conv layer that computes with low-bit-quantized weights."""

    def __init__(self, n_in, n_out, k, bits=8):
        super().__init__(n_in, n_out, k, bias=False)
        self.bits = bits

    def int_weights(self):
        qmin, qmax = qrange(self.bits)
        f = frac_bits(self.weight.detach(), self.bits)
        wq = torch.clamp(torch.round(self.weight.detach() * 2 ** f), qmin, qmax)
        return wq, f

    def forward(self, x):
        wq, f = self.int_weights()
        w = self.weight + (wq / 2 ** f - self.weight).detach()
        return F.conv2d(x, w)


def conv_hc():
    """Conv feature-map side after the valid (no padding) conv."""
    return S - CONV_KERNEL + 1


def conv_flat_size():
    """Flattened conv feature size after pooling (floor division)."""
    return CONV_OUT * (conv_hc() // CONV_POOL) ** 2


def lif_step(v, i):
    if RESET_ZERO:
        v = v + i
        s = spike_fn(v - THRESH)
        return v - s.detach() * v, s
    v = BETA * v + i
    s = spike_fn(v - THRESH)
    v = v - s.detach() * THRESH                  # reset by subtraction, same step
    return v, s


def lif_step_beta(v, i, beta):
    """lif_step with a per-neuron decay vector (beta broadcasts over [B, N]).

    Only reached with --beta-mix > 0; the default path keeps lif_step(BETA).
    """
    if RESET_ZERO:
        v = v + i
        s = spike_fn(v - THRESH)
        return v - s.detach() * v, s
    v = beta * v + i
    s = spike_fn(v - THRESH)
    v = v - s.detach() * THRESH
    return v, s


def lif_step_alif(v, i, a):
    """LIF with a slow adaptive threshold; a carries spike history."""
    v = BETA * v + i
    thr = THRESH + (ALIF_ALPHA / 128.0) * a
    s = spike_fn(v - thr)
    v = v - s.detach() * THRESH
    a = ALIF_BETA * a + s.detach()
    return v, s, a


def beta_mask(n):
    """Interleaved slow-beta mask: even neuron indices first, then odd ones.

    With F = 0.5 this is exactly "evens slow, odds fast", so the two groups are
    spread evenly through the weight matrix and carry no init-group bias.
    """
    slow = torch.zeros(n, dtype=torch.bool)
    n_slow = int(round(BETA_MIX * n))
    order = list(range(0, n, 2)) + list(range(1, n, 2))
    for i in order[:n_slow]:
        if 0 <= i < n:
            slow[i] = True
    return slow


def recurrent_input(net, s_prev):
    """Recurrent hidden-layer current with the same integer scale as W1."""
    _, f1 = net.fc1.int_weights()
    qmin, qmax = qrange(net.rec.bits)
    wq = torch.clamp(torch.round(net.rec.weight.detach() * 2 ** f1), qmin, qmax)
    w = net.rec.weight + (wq / 2 ** f1 - net.rec.weight).detach()
    return F.linear(s_prev, w)


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        if ARCH == "conv":
            self.conv = QConv2d(1 if MERGED else 2, CONV_OUT, CONV_KERNEL,
                                bits=WBITS1)
            # --wbits1 covers the conv first layer; --wbits2 covers the dense
            # readout (both linear layers after the conv).
            self.fc1 = QLinear(conv_flat_size(), N_HID, bits=WBITS2)
        else:
            self.fc1 = QLinear(N_IN, N_HID, bits=WBITS1)
        if HIDDEN2 > 0:
            # second spiking hidden layer: W2 = hidden x hidden2, W3 = readout
            self.fc2 = QLinear(N_HID, HIDDEN2, bits=WBITS2)
            self.fc3 = QLinear(HIDDEN2, N_OUT, bits=WBITS2)
        else:
            self.fc2 = QLinear(N_HID, N_OUT, bits=WBITS2)
        if RSNN:
            self.rec = QLinear(N_HID, N_HID, bits=WBITS1)
        if ALIF:
            self.register_buffer("a_decay", torch.tensor(ALIF_BETA), persistent=False)
        if LTC:
            betas = torch.linspace(0.78, 0.95, N_HID)
            self.register_buffer("beta1", betas, persistent=False)
        if BETA_MIX > 0:
            # per-neuron membrane decay for hidden layer 1 (non-persistent, so
            # the saved state dict is unchanged by this flag)
            mask = beta_mask(N_HID)
            self.register_buffer(
                "beta1",
                torch.where(mask, torch.tensor(BETA_SLOW), torch.tensor(BETA)),
                persistent=False)

    def forward(self, x):                        # x: [T, B, C, S, S]
        steps, b = x.shape[:2]
        out = []
        if ARCH == "conv":
            hc = conv_hc()
            vc = x.new_zeros(b, CONV_OUT, hc, hc)
            v1 = x.new_zeros(b, N_HID)
            v2 = x.new_zeros(b, N_OUT)
            for t in range(steps):
                vc, sc = lif_step(vc, self.conv(x[t]))
                pooled = F.avg_pool2d(sc, CONV_POOL)   # exact average, multiples of 1/area
                v1, s1 = lif_step(v1, self.fc1(pooled.flatten(1)))
                if DROPOUT > 0:
                    s1 = F.dropout(s1, DROPOUT, training=self.training)
                v2, s2 = lif_step(v2, self.fc2(s1))
                out.append(s2)
            return torch.stack(out)              # [T, B, N_OUT] output spikes

        mixed = BETA_MIX > 0
        if HIDDEN2 > 0:
            v1 = x.new_zeros(b, N_HID)
            v2 = x.new_zeros(b, HIDDEN2)
            v3 = x.new_zeros(b, N_OUT)
            for t in range(steps):
                i1 = self.fc1(x[t].flatten(1))
                if mixed:
                    v1, s1 = lif_step_beta(v1, i1, self.beta1)
                else:
                    v1, s1 = lif_step(v1, i1)
                if DROPOUT > 0:
                    s1 = F.dropout(s1, DROPOUT, training=self.training)
                v2, s2 = lif_step(v2, self.fc2(s1))
                v3, s3 = lif_step(v3, self.fc3(s2))
                out.append(s3)
            return torch.stack(out)              # [T, B, N_OUT] output spikes

        v1 = x.new_zeros(b, N_HID)
        v2 = x.new_zeros(b, N_OUT)
        s_prev = x.new_zeros(b, N_HID)
        a1 = x.new_zeros(b, N_HID)
        for t in range(steps):
            i1 = self.fc1(x[t].flatten(1))
            if RSNN:
                i1 = i1 + recurrent_input(self, s_prev)
            if ALIF:
                v1, s1, a1 = lif_step_alif(v1, i1, a1)
            elif LTC:
                v1, s1 = lif_step_beta(v1, i1, self.beta1)
            elif mixed:
                v1, s1 = lif_step_beta(v1, i1, self.beta1)
            else:
                v1, s1 = lif_step(v1, i1)
            if DROPOUT > 0:
                s1 = F.dropout(s1, DROPOUT, training=self.training)
            v2, s2 = lif_step(v2, self.fc2(s1))
            if RSNN:
                s_prev = s1
            out.append(s2)
        return torch.stack(out)                  # [T, B, N_OUT] output spikes


# ---------------------------------------------------------------- data
def pool_events(ev):
    """Pool POOLxPOOL pixel blocks of the 128x128 sensor into (128/POOL)^2."""
    shift = {1: 0, 2: 1, 4: 2, 8: 3}[POOL]
    ev = ev.copy()
    ev['x'] = ev['x'] >> shift
    ev['y'] = ev['y'] >> shift
    return ev


def crop_time(ev):
    """Keep only the first WINDOW_US microseconds of each recording."""
    return ev[ev['t'] < WINDOW_US]


def crop_time_random(ev):
    """Keep a uniformly random WINDOW_US slice (training augmentation)."""
    if len(ev) == 0:
        return ev
    t = ev['t']
    duration = int(t.max())
    if duration <= WINDOW_US:
        start = 0
    else:
        start = float(np.random.uniform(0, duration - WINDOW_US))
    return ev[(t >= start) & (t < start + WINDOW_US)]


def binarize(frames):
    if MERGED:
        frames = frames.sum(axis=1, keepdims=True)   # merge polarities -> one channel
    return (frames > 0).astype("float32")        # same as setting one bitmap bit


# ---------------------------------------------------------------- tick binning
# CHIP CONTRACT (must match the C runtime / test vectors):
#   - The chip's timer runs at 32768 Hz; STEP_SHIFT 8 -> one step = 256 ticks =
#     7812.5 us.
#   - Event time t is in microseconds (tonic converts ms->us, verified). Its
#     timer tick is tick = round(t * 32768 / 1e6), kept in int64.
#   - Frame k contains exactly the events whose tick lies in [256k, 256k+256),
#     with k counted from stream start (tick 0). There is NO anchoring at the
#     first event.
#   - A window of W ms = W*32768/1000 ticks (exact integers for W = 1000, 1500,
#     2000, 3000 -> 32768, 49152, 65536, 98304 ticks = 128, 192, 256, 384
#     frames).
#   - crop_time keeps events with t < W*1000 us; in tick terms that is
#     tick < W*32768/1000, so every kept event has frame index k < n_frames.
#     After computing k we still drop (and count) any rare event whose k lands
#     past the last frame because of rounding at the boundary.
DROP_STATS = {"samples": 0, "dropped": 0, "max": 0}
LEGACY_BINNING = False   # --legacy-binning: pre-tick-binning (first-event anchored)
LEGACY_DROP = {"samples": 0, "dropped": 0, "max": 0}


def n_frames_for(window_us=None):
    """Number of complete timer steps in the current window."""
    window_us = WINDOW_US if window_us is None else window_us
    return (window_us * 32768 // 1_000_000) >> STEP_SHIFT


def n_frames_binned(window_us=None):
    """Frame count of the active binning rule.

    Default (tick-anchored) = n_frames_for(). Legacy binning anchors the grid
    at each recording's first event t0 instead of at stream start, so within
    the 1 s crop only nf-1 complete steps fit (the trailing partial step is
    dropped): 127 frames for a 1000 ms window.
    """
    nf = n_frames_for(window_us)
    return nf - 1 if LEGACY_BINNING else nf


def to_frames(ev, anchor_random=False):
    """Tick-anchored replacement for tonic's T.ToFrame (see contract above).

    Output layout is exactly what T.ToFrame produced: (n_frames, 2, S, S)
    float32, with S = 128 // POOL and index p*S*S + y*S + x. binarize() then
    merges polarities when requested, unchanged.

    anchor_random is set only by the random-window training transform, which
    crops a slice from an arbitrary stream offset and must anchor its frames on
    the first event of that slice.  Evaluation always uses the stream start.
    """
    size = 128 // POOL
    n_inputs = 2 * size * size
    nf = n_frames_for()
    if len(ev) == 0:
        return np.zeros((nf, 1 if MERGED else 2, size, size), dtype=np.float32)

    t_tick = np.round(ev['t'].astype(np.float64) * 32768.0 / 1e6).astype(np.int64)
    if anchor_random:
        # Training augmentation crops a slice from an arbitrary stream offset.
        # The chip only ever sees the stream start, so anchor these slices on
        # the frame of their earliest event; the evaluation path is untouched.
        t_tick = t_tick - (int(t_tick.min()) >> STEP_SHIFT << STEP_SHIFT)
    k = t_tick >> STEP_SHIFT

    keep = (k >= 0) & (k < nf)
    n_drop = int((~keep).sum())
    DROP_STATS["samples"] += 1
    if n_drop:
        k, ev = k[keep], ev[keep]
        DROP_STATS["dropped"] += n_drop
        DROP_STATS["max"] = max(DROP_STATS["max"], n_drop)
        # Expected 0-2 events per sample (a few more in dense bursts): only
        # events rounding onto the very first tick past the window. Anything
        # larger means the tick maths is wrong, so stop instead of silently
        # building shifted frames.
        limit = max(32, len(ev) // 1000)
        if n_drop > limit:
            raise RuntimeError(
                f"tick binning dropped {n_drop} events at the window boundary "
                f"(limit {limit}); refusing to build shifted frames")

    idx = (ev['p'].astype(np.int64) * (size * size)
           + ev['y'].astype(np.int64) * size + ev['x'].astype(np.int64))
    counts = np.bincount(k * n_inputs + idx, minlength=nf * n_inputs)
    return binarize(counts.reshape(nf, 2, size, size))


def to_frames_random(ev):
    """Training-time random-window frames: anchor the crop on its first event."""
    return to_frames(ev, anchor_random=True)


def report_drops():
    print(f"binning: boundary drops {DROP_STATS['dropped']} over "
          f"{DROP_STATS['samples']} transformed samples "
          f"(max {DROP_STATS['max']}/sample)", flush=True)
    if LEGACY_BINNING:
        print(f"binning: legacy trailing-bin drops {LEGACY_DROP['dropped']} over "
              f"{LEGACY_DROP['samples']} transformed samples "
              f"(max {LEGACY_DROP['max']}/sample)", flush=True)


def to_frames_legacy(ev):
    """Old ('legacy') binning rule, for reproducing pre-tick-anchored runs.

    Bin k covers [t0 + k*STEP_US, t0 + (k+1)*STEP_US) where t0 is the timestamp
    of the first event of the cropped recording (not the stream start), and
    timestamps are used as-is (no rounding onto the 32.768 kHz timer grid --
    that is the tick-anchored default). Only the nf complete bins that fit in
    the window are emitted, so the trailing partial bin is dropped (127 frames
    for a 1000 ms window). Everything else (layout, binarize, polarity merge)
    is identical to to_frames().
    """
    size = 128 // POOL
    n_inputs = 2 * size * size
    nf = n_frames_binned()
    if len(ev) == 0:
        return np.zeros((nf, 1 if MERGED else 2, size, size), dtype=np.float32)

    t = ev['t'].astype(np.float64)
    # events are time sorted, so t[0] is the first-event anchor (as tonic's
    # ToFrame/SliceByTime used before the tick-anchored rewrite)
    k = np.floor((t - t[0]) / STEP_US).astype(np.int64)

    keep = (k >= 0) & (k < nf)
    n_drop = int((~keep).sum())
    LEGACY_DROP["samples"] += 1
    if n_drop:
        k, ev = k[keep], ev[keep]
        LEGACY_DROP["dropped"] += n_drop
        LEGACY_DROP["max"] = max(LEGACY_DROP["max"], n_drop)

    idx = (ev['p'].astype(np.int64) * (size * size)
           + ev['y'].astype(np.int64) * size + ev['x'].astype(np.int64))
    counts = np.bincount(k * n_inputs + idx, minlength=nf * n_inputs)
    return binarize(counts.reshape(nf, 2, size, size))


def cache_tag():
    """Transformed-frame cache tag.

    The '_tb' suffix marks tick-anchored binning; caches written before that
    change use different frame counts and must not be reused. The legacy rule
    (--legacy-binning) uses its own '_legacy' tag for the same reason.
    """
    tag = (f"dvs_merged_s{STEP_SHIFT}_w{WINDOW_US // 1000}"
           if MERGED else f"dvs_s{STEP_SHIFT}_w{WINDOW_US // 1000}")
    if POOL != 4:
        tag += f"_p{POOL}"       # the transformed cache is post-pool
    if POOL <= 2:
        tag += "_sp"             # sparse per-frame storage (not a dense frame cache)
    return tag + ("_legacy" if LEGACY_BINNING else "_tb")


class SparseFramesDataset(Dataset):
    """Per-frame sparse cache for the large input grids (pool 1/2).

    A dense float32 cache is T x 2 x S x S; at pool 1 that is 16x the p4
    cache. Each sample is stored as one HDF5 file with:
      counts[t]  number of active inputs in frame t
      idx[...]   flat input indices (uint16), grouped by frame
      target     class label
    The dense [T, C, S, S] float32 tensor is reconstructed on load, so the
    training loop and DataLoader collate are unchanged.
    """

    def __init__(self, base, cache_path, transform, n_frames, channels, size):
        self.base = base
        self.dataset = base      # lets the existing target/user helpers reach through
        self.cache_path = cache_path
        self.transform = transform
        self.n_frames = int(n_frames)
        self.channels = int(channels)
        self.size = int(size)
        os.makedirs(cache_path, exist_ok=True)

    def __len__(self):
        return len(self.base)

    def _path(self, item):
        return os.path.join(self.cache_path, f"{item}_0.hdf5")

    def _build(self, item):
        data, target = self.base[item]
        frames = np.asarray(self.transform(data))
        flat = frames.reshape(frames.shape[0], -1)
        active = flat > 0
        counts = active.sum(axis=1).astype(np.uint32)
        idx = np.nonzero(active)[1].astype(np.uint16)
        with h5py.File(self._path(item), "w") as fh:
            fh.create_dataset("counts", data=counts, compression="lzf")
            fh.create_dataset("idx", data=idx, compression="lzf")
            fh.create_dataset("target", data=np.int64(target))

    def __getitem__(self, item):
        path = self._path(item)
        if not os.path.exists(path):
            self._build(item)
        with h5py.File(path, "r") as fh:
            counts = fh["counts"][...]
            idx = fh["idx"][...]
            target = int(fh["target"][()])
        flat = np.zeros((self.n_frames, self.channels * self.size * self.size),
                        dtype=np.float32)
        rows = np.repeat(np.arange(self.n_frames, dtype=np.int64), counts)
        flat[rows, idx.astype(np.int64)] = 1.0
        return flat.reshape(self.n_frames, self.channels, self.size, self.size), target


def make_loaders(root, batch_size):
    frame_fn = to_frames_legacy if LEGACY_BINNING else to_frames
    first_tf = T.Compose([
        pool_events,
        crop_time,
        frame_fn,
    ])
    train_tf = first_tf
    if RANDOM_WINDOW:
        if LEGACY_BINNING:
            raise NotImplementedError("--random-window is not supported with --legacy-binning")
        train_tf = T.Compose([
            pool_events,
            crop_time_random,
            to_frames_random,
        ])

    nf = n_frames_binned()
    step_ticks = 1 << STEP_SHIFT
    if LEGACY_BINNING:
        print(f"binning: legacy (first-event anchored), {nf} frames per "
              f"{WINDOW_US // 1000} ms window (step {step_ticks} ticks = "
              f"{step_ticks / 32768 * 1000:.4f} ms), trailing partial bin dropped",
              flush=True)
    else:
        print(f"binning: tick-anchored, {nf} frames per {WINDOW_US // 1000} ms window "
              f"(step {step_ticks} ticks = {step_ticks / 32768 * 1000:.4f} ms)",
              flush=True)

    tag = cache_tag()
    size = 128 // POOL
    channels = 1 if MERGED else 2
    if POOL <= 2:
        if RANDOM_WINDOW:
            raise NotImplementedError("--random-window is not supported with --pool 1/2")
        # Sparse per-frame cache: a dense pool-1 frame cache would be 16x the p4
        # cache and is not needed because inputs are binary spikes.
        train_ds = SparseFramesDataset(
            tonic.datasets.DVSGesture(save_to=root, train=True, transform=None),
            f"{root}/cache/train_{tag}", first_tf, nf, channels, size)
        val_ds = train_ds
        test_ds = SparseFramesDataset(
            tonic.datasets.DVSGesture(save_to=root, train=False, transform=None),
            f"{root}/cache/test_{tag}", first_tf, nf, channels, size)
        print(f"cache: sparse per-frame, tag {tag}", flush=True)
    elif RANDOM_WINDOW:
        # The existing caches hold transformed frames, so a random window cannot
        # be applied on top. Build/read a second cache of raw events and apply
        # the window + pool + binarize transforms after loading it.
        raw_path = f"{root}/cache/train_dvs_raw"
        raw_base = tonic.datasets.DVSGesture(save_to=root, train=True, transform=None)
        train_ds = tonic.DiskCachedDataset(raw_base, cache_path=raw_path,
                                           transform=train_tf)
        # Validation/evaluation over held-out training subjects always uses the
        # first-second crop, matching the chip's runtime condition.
        val_ds = tonic.DiskCachedDataset(raw_base, cache_path=raw_path,
                                         transform=first_tf)
        test_ds = tonic.DiskCachedDataset(
            tonic.datasets.DVSGesture(save_to=root, train=False, transform=first_tf),
            cache_path=f"{root}/cache/test_{tag}")
        print(f"train cache: raw events at {raw_path} (window applied after cache)")
    else:
        train_ds = tonic.DiskCachedDataset(
            tonic.datasets.DVSGesture(save_to=root, train=True, transform=first_tf),
            cache_path=f"{root}/cache/train_{tag}")
        val_ds = train_ds
        test_ds = tonic.DiskCachedDataset(
            tonic.datasets.DVSGesture(save_to=root, train=False, transform=first_tf),
            cache_path=f"{root}/cache/test_{tag}")
    collate = tonic.collation.PadTensors(batch_first=False)   # -> [T, B, ...]
    return (DataLoader(train_ds, batch_size, shuffle=True, collate_fn=collate),
            DataLoader(test_ds, batch_size, shuffle=False, collate_fn=collate),
            val_ds)


def _dataset_attr(dataset, name):
    """Find an attribute (targets/labels/users) through tonic's wrappers."""
    d = dataset
    for _ in range(5):
        if hasattr(d, name):
            return list(getattr(d, name))
        if hasattr(d, "dataset"):
            d = d.dataset
        else:
            break
    return None


def _dataset_targets(dataset):
    """Find the label list through tonic's nested dataset wrappers."""
    for name in ("targets", "labels"):
        found = _dataset_attr(dataset, name)
        if found is not None:
            return found
    return None


def make_val_holdout(dataset, n_subjects, seed, subjects=None):
    """Split training samples into (train_idx, val_idx, info).

    IBM DVS Gesture filenames encode the subject (userNN...); tonic exposes that
    as dataset.users. Hold out whole subjects so validation measures unseen
    people. If subjects are unavailable, fall back to a class-stratified 13%
    random sample holdout (clearly marked in info).

    ``subjects`` (from --val-subjects) pins the exact held-out subject list. When
    it is None, the pick uses a FIXED generator seed, so the default holdout is
    identical for every --seed (only the model/shuffling should vary by seed).
    """
    targets = _dataset_targets(dataset)
    if targets is None:
        raise RuntimeError("cannot find labels for a validation holdout")
    users = _dataset_attr(dataset, "users")
    all_classes = set(targets)

    if users is not None and len(users) == len(targets) and n_subjects > 0:
        unique = sorted(set(users))
        if n_subjects >= len(unique):
            raise ValueError(f"--val-holdout {n_subjects} >= {len(unique)} available subjects")

        if subjects is not None:
            held = set(int(s) for s in subjects)
            missing = held - set(unique)
            if missing:
                raise ValueError(f"--val-subjects contains unknown subjects: {sorted(missing)}")
            if len(held) != len(subjects):
                raise ValueError("--val-subjects contains duplicate subjects")
            if len(held) != n_subjects:
                raise ValueError(f"--val-subjects has {len(held)} subjects but "
                                 f"--val-holdout is {n_subjects}")
            val_idx = [i for i, u in enumerate(users) if u in held]
            train_idx = [i for i, u in enumerate(users) if u not in held]
            val_classes = {targets[i] for i in val_idx}
            train_classes = {targets[i] for i in train_idx}
            if val_classes != all_classes or train_classes != all_classes:
                raise RuntimeError(f"pinned subjects {sorted(held)} do not preserve all "
                                   "classes in both train and val")
            return train_idx, val_idx, {"kind": "subject", "pinned": True,
                                         "subjects": sorted(held), "users": users}

        # Seed-independent rule: always use generator seed 0 for the default pick.
        g = torch.Generator().manual_seed(0)
        order = [unique[i] for i in torch.randperm(len(unique), generator=g).tolist()]
        for combo in itertools.combinations(order, n_subjects):
            held = set(combo)
            val_idx = [i for i, u in enumerate(users) if u in held]
            train_idx = [i for i, u in enumerate(users) if u not in held]
            val_classes = {targets[i] for i in val_idx}
            train_classes = {targets[i] for i in train_idx}
            if val_classes == all_classes and train_classes == all_classes:
                return train_idx, val_idx, {"kind": "subject", "pinned": False,
                                             "subjects": sorted(held),
                                             "users": users}
        raise RuntimeError("no subject holdout preserves all classes in train and val")

    # Fallback: stratified random sample holdout (~13% of the training set),
    # also with a fixed seed so --seed cannot move the holdout.
    g = torch.Generator().manual_seed(0)
    val_idx = []
    for c in sorted(all_classes):
        idxs = [i for i, t in enumerate(targets) if t == c]
        perm = torch.randperm(len(idxs), generator=g).tolist()
        k = max(1, int(round(0.13 * len(idxs))))
        val_idx += [idxs[j] for j in perm[:k]]
    val_set = set(val_idx)
    train_idx = [i for i in range(len(targets)) if i not in val_set]
    return train_idx, sorted(val_set), {"kind": "random_fallback", "users": users}


def class_counts(targets, indices):
    counts = {}
    for i in indices:
        counts[targets[i]] = counts.get(targets[i], 0) + 1
    return {c: counts.get(c, 0) for c in sorted(set(targets))}


def make_eval_subset(dataset, n_eval, seed):
    """Fixed-seed, class-balanced subset of the test set.

    Round-robin sampling keeps the classes balanced even when n_eval is not a
    multiple of the class count, and the same subset is used for float,
    integer clock-driven, and integer event-driven evaluation.
    """
    targets = _dataset_targets(dataset)
    if targets is None:
        raise RuntimeError("cannot find labels for a balanced evaluation subset")
    n_eval = min(int(n_eval), len(dataset))
    classes = sorted(set(targets))
    g = torch.Generator().manual_seed(int(seed))

    by_class = {c: [] for c in classes}
    for i, t in enumerate(targets):
        if t in by_class:
            by_class[t].append(i)

    pools = {}
    for c in classes:
        idxs = by_class[c]
        perm = torch.randperm(len(idxs), generator=g).tolist()
        pools[c] = [idxs[k] for k in perm]
    order = [classes[i] for i in torch.randperm(len(classes), generator=g).tolist()]

    picked = []
    while len(picked) < n_eval:
        progressed = False
        for c in order:
            if pools[c]:
                picked.append(pools[c].pop())
                progressed = True
                if len(picked) >= n_eval:
                    break
        if not progressed:
            break
    return Subset(dataset, sorted(picked))



# -------------------------------------------------------- symmetry augmentation
TIME_REVERSE_LABELS = {9: 10, 10: 9, 3: 4, 4: 3, 5: 6, 6: 5}
HFLIP_LABELS = {1: 2, 2: 1, 3: 6, 6: 3, 4: 5, 5: 4, 7: 8, 8: 7}


class SymmetryAugment(Dataset):
    """Apply training-only time reversal and horizontal flip with label swaps."""

    def __init__(self, base, time_reverse=0.0, hflip=0.0, seed=0):
        self.base = base
        self.time_reverse = float(time_reverse)
        self.hflip = float(hflip)
        self.rng = np.random.default_rng(seed + 10000)

    def __len__(self):
        return len(self.base)

    def __getitem__(self, i):
        x, y = self.base[i]
        y = int(y)
        if self.time_reverse > 0.0 and self.rng.random() < self.time_reverse:
            x = np.flip(x, axis=0).copy()
            if x.shape[1] == 2:
                x = np.flip(x, axis=1).copy()
            y = TIME_REVERSE_LABELS.get(y, y)
        if self.hflip > 0.0 and self.rng.random() < self.hflip:
            x = np.flip(x, axis=3).copy()
            y = HFLIP_LABELS.get(y, y)
        return x, y


class ShiftJitterAugment(Dataset):
    """Training-only spatial shift and temporal jitter on built frame tensors.

    x has shape [T, C, S, S]. --shift-px rolls the S x S grid by a uniform
    dx/dy in [-N, N] with wraparound; --time-jitter rolls the frame sequence by
    a uniform dt in [-N, N] along T and zero-fills the vacated frames. Labels
    are unchanged. A per-dataset generator seeded from --seed plus a fixed
    offset keeps the augmentation reproducible and consumes no RNG when off.
    """

    def __init__(self, base, shift_px=0, time_jitter=0, seed=0):
        self.base = base
        self.shift_px = int(shift_px)
        self.time_jitter = int(time_jitter)
        self.rng = np.random.default_rng(seed + 20000)

    def __len__(self):
        return len(self.base)

    def __getitem__(self, i):
        x, y = self.base[i]
        if self.shift_px > 0:
            dx = int(self.rng.integers(-self.shift_px, self.shift_px + 1))
            dy = int(self.rng.integers(-self.shift_px, self.shift_px + 1))
            if dx:
                x = np.roll(x, dx, axis=3)
            if dy:
                x = np.roll(x, dy, axis=2)
        if self.time_jitter > 0:
            dt = int(self.rng.integers(-self.time_jitter, self.time_jitter + 1))
            if dt:
                x = np.roll(x, dt, axis=0)
                if dt > 0:
                    x[:dt] = 0
                else:
                    x[dt:] = 0
        return x, y

# ---------------------------------------------------------------- training
@torch.no_grad()
def rcs_crops(xs):
    """Two disjoint half-window crops of a [T, ...] sample."""
    t = xs.shape[0]
    half = t // 2
    return [xs[:half], xs[t - half:]]


def readout_weight(t, n_steps):
    return max(1, round(256.0 * (t + 1) / max(n_steps, 1)))


def readout_start(n_steps):
    if FINAL_READOUT:
        return n_steps - max(1, n_steps // 10)
    if LATE_READOUT:
        return n_steps // 2
    return 0


def eval_float(net, loader, dev):
    net.eval()
    correct = total = 0
    for x, y in loader:
        if RCS:
            counts = None
            for crop in rcs_crops(x.to(dev)):
                c = net(crop).sum(0)
                counts = c if counts is None else counts + c
            correct += (counts.argmax(1).cpu() == y).sum().item()
            total += y.numel()
            continue
        spikes = net(x.to(dev))
        if WEIGHTED_READOUT:
            w = torch.arange(1, x.shape[0] + 1, device=spikes.device).double()
            w = w / max(x.shape[0], 1)
            counts = (spikes.double() * w[:, None, None]).sum(0)
        else:
            if LATE_READOUT or FINAL_READOUT:
                spikes = spikes[readout_start(x.shape[0]):]
            counts = spikes.sum(0)
        correct += (counts.argmax(1).cpu() == y).sum().item()
        total += y.numel()
    return correct / total


@torch.no_grad()
def _diag_confusion(net, loader, dev, n_classes=11):
    """Confusion matrix using the same readout as eval_float."""
    net.eval()
    cm = torch.zeros(n_classes, n_classes, dtype=torch.long)
    for x, y in loader:
        if RCS:
            counts = None
            for crop in rcs_crops(x.to(dev)):
                c = net(crop).sum(0)
                counts = c if counts is None else counts + c
        else:
            spikes = net(x.to(dev))
            if WEIGHTED_READOUT:
                w = torch.arange(1, x.shape[0] + 1, device=spikes.device).double()
                w = w / max(x.shape[0], 1)
                counts = (spikes.double() * w[:, None, None]).sum(0)
            else:
                if LATE_READOUT or FINAL_READOUT:
                    spikes = spikes[readout_start(x.shape[0]):]
                counts = spikes.sum(0)
        pred = counts.argmax(1).cpu()
        for t, p in zip(y.view(-1).tolist(), pred.tolist()):
            if 0 <= int(t) < n_classes:
                cm[int(t), int(p)] += 1
    return cm


@torch.no_grad()
def _diag_report(net, train_dl, val_dl, dev, grad_epochs):
    """Stage 0 diagnostics printed after training (--diagnose only)."""
    for ep, rec in enumerate(grad_epochs):
        for name in ("W1", "Wout"):
            if name not in rec:
                continue
            mean, mx, cnt = rec[name]
            print(f"DIAG grad-norm {name} epoch {ep}: mean {mean:.4e} "
                  f"max {mx:.4e} ({cnt} steps)", flush=True)

    def hidden_counts(max_batches):
        counts = None
        slots = 0
        batches = 0
        buf = []
        handle = net.fc2.register_forward_pre_hook(
            lambda module, inputs: buf.append(inputs[0].detach()))
        net.eval()
        loader = DataLoader(train_dl.dataset, train_dl.batch_size,
                            shuffle=False, collate_fn=train_dl.collate_fn)
        try:
            for x, _ in loader:
                buf.clear()
                net(x.to(dev))
                c = torch.zeros_like(buf[0][0], dtype=torch.double)
                for s in buf:
                    c += s.double().sum(0)
                counts = c if counts is None else counts + c
                slots += len(buf) * int(buf[0].shape[0])
                batches += 1
                if batches >= max_batches:
                    break
        finally:
            handle.remove()
        return counts, slots, batches

    if len(train_dl.dataset) > 0:
        counts, slots, batches = hidden_counts(1)
        rates = counts / max(slots, 1)
        print(f"DIAG hidden spikes (fixed train batch, {batches} batch, "
              f"{slots} neuron-timesteps): mean {float(rates.mean()):.4f} "
              f"spikes/neuron/timestep", flush=True)
        print(f"DIAG hidden never-fire fraction (fixed batch): "
              f"{float((counts == 0).float().mean()):.4f}", flush=True)
        print(f"DIAG hidden per-neuron rate min/median/max: "
              f"{float(rates.min()):.4f} / {float(rates.median()):.4f} / "
              f"{float(rates.max()):.4f}", flush=True)
        counts_all, slots_all, nbatches = hidden_counts(10 ** 9)
        H_all = int(counts_all.numel())
        dead_all = int((counts_all == 0).sum())
        print(f"DIAG dead hidden neurons over full train pass: {dead_all} of {H_all} "
              f"= {dead_all / H_all:.4f} ({nbatches} batches, "
              f"{slots_all} neuron-timesteps)", flush=True)
    else:
        print("DIAG hidden spikes: no training data available", flush=True)

    layers = [("W1", net.conv if ARCH == "conv" else net.fc1)]
    if HIDDEN2 > 0:
        layers += [("W2", net.fc2), ("Wout", net.fc3)]
    else:
        layers += [("Wout", net.fc2)]
    if RSNN:
        layers.append(("Wrec", net.rec))
    for name, mod in layers:
        wq, f = mod.int_weights()
        qmin, qmax = qrange(mod.bits)
        wabs = wq.float().abs()
        print(f"DIAG weights {name}: bits {mod.bits} frac_bits {f} "
              f"mean|w| {float(wabs.mean()):.4f} "
              f"max|w| {float(wabs.max()):.0f} "
              f"frac at +limit {float((wq == qmax).float().mean()):.4f} "
              f"frac at -limit {float((wq == qmin).float().mean()):.4f} "
              f"(limit {qmin}..{qmax})", flush=True)

    if val_dl is None:
        print("DIAG validation confusion matrix: skipped (no --val-holdout)",
              flush=True)
        return
    cm = _diag_confusion(net, val_dl, dev)
    print("DIAG validation confusion matrix (rows = true, cols = pred):",
          flush=True)
    for c in range(cm.shape[0]):
        print(f"DIAG cm {c:2d}: " + " ".join(str(int(v)) for v in cm[c]),
              flush=True)
    for c in range(cm.shape[0]):
        n = int(cm[c].sum())
        rec = int(cm[c, c]) / n if n else float("nan")
        print(f"DIAG recall {c}: {rec:.4f} ({int(cm[c, c])}/{n})", flush=True)


def train(net, train_dl, test_dl, epochs, dev, val_dl=None,
          lr_decay_epoch=0, lr_gamma=0.1, lr_cosine=False,
          diagnose=False, diag_seed=0, adamw=False, weight_decay=0.0):
    base_lr = 2e-3
    opt_cls = torch.optim.AdamW if adamw else torch.optim.Adam
    opt = opt_cls(net.parameters(), lr=base_lr, weight_decay=weight_decay)
    cos_sched = None
    if lr_cosine:
        cos_sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs)
        print(f"lr schedule: cosine annealing 2e-3 -> ~0 over {epochs} epochs", flush=True)
    loss_fn = SF.ce_rate_loss()
    best_state, best_acc, best_ep = None, -1.0, -1
    diag_loader = None
    grad_layers = []
    grad_epochs = []
    if diagnose:
        ds = train_dl.dataset
        n = min(512, len(ds))
        gen = torch.Generator().manual_seed(int(diag_seed) + 7919)
        idx = torch.randperm(len(ds), generator=gen)[:n].tolist()
        diag_loader = DataLoader(Subset(ds, idx), train_dl.batch_size,
                                 shuffle=False, collate_fn=train_dl.collate_fn)
        in_mod = net.conv if ARCH == "conv" else net.fc1
        out_mod = net.fc3 if HIDDEN2 > 0 else net.fc2
        grad_layers = [("W1", in_mod), ("Wout", out_mod)]
        print(f"DIAG train accuracy: fixed random subset of {n} of {len(ds)} "
              f"training samples", flush=True)
    for ep in range(epochs):
        ep_grads = {name: [0.0, 0.0, 0] for name, _ in grad_layers}
        if lr_decay_epoch > 0 and ep >= lr_decay_epoch:
            for g in opt.param_groups:
                g['lr'] = base_lr * lr_gamma
            if ep == lr_decay_epoch:
                print(f"lr decay: epochs >= {lr_decay_epoch} use lr "
                      f"{base_lr * lr_gamma:g}", flush=True)
        net.train()
        for x, y in train_dl:
            if RCS:
                t = x.shape[0]
                half = t // 2
                start = random.randint(0, t - half)
                x = x[start:start + half]
            if POLARITY_INVERT and random.random() < 0.5 and x.shape[2] == 2:
                x = x.flip(2)
            if TEMPORAL_DRIFT:
                shift = random.randint(-8, 8)
                if shift != 0:
                    x = torch.roll(x, shift, dims=0)
                    if shift > 0:
                        x[:shift] = 0
                    else:
                        x[shift:] = 0
            out = net(x.to(dev))
            loss = loss_fn(out, y.to(dev))
            if MARGIN_LOSS > 0.0:
                counts = out.sum(0)
                partner = torch.tensor([MIRROR_LABELS.get(int(t), int(t)) for t in y],
                                       device=dev)
                true_c = counts.gather(1, y.to(dev).view(-1, 1)).squeeze(1)
                part_c = counts.gather(1, partner.view(-1, 1)).squeeze(1)
                margin = torch.clamp(part_c - true_c + 2.0, min=0.0)
                loss = loss + MARGIN_LOSS * margin.mean()
            opt.zero_grad()
            loss.backward()
            if diagnose:
                for name, mod in grad_layers:
                    g = mod.weight.grad
                    if g is None:
                        continue
                    gn = float(g.detach().float().norm(2).item())
                    acc = ep_grads[name]
                    acc[0] += gn
                    acc[1] = max(acc[1], gn)
                    acc[2] += 1
            opt.step()
            if VCONSTRAINT > 0.0:
                with torch.no_grad():
                    wq, f = net.fc1.int_weights()
                    pos = wq.clamp(min=0).sum(dim=1)
                    scale = torch.clamp(VCONSTRAINT / pos.clamp(min=1), max=1.0)
                    wproj = torch.where(wq > 0, wq * scale[:, None], wq)
                    net.fc1.weight.copy_(wproj / (2 ** f))
        if cos_sched is not None:
            cos_sched.step()
        if diagnose:
            rec = {}
            for name, _ in grad_layers:
                s, mx, cnt = ep_grads[name]
                rec[name] = (s / cnt if cnt else float("nan"), mx, cnt)
            grad_epochs.append(rec)
            print(f"DIAG epoch {ep}: train accuracy = "
                  f"{eval_float(net, diag_loader, dev):.4f}", flush=True)
        if val_dl is not None:
            acc = eval_float(net, val_dl, dev)
            print(f"epoch {ep}: QAT float val accuracy = {acc:.4f}", flush=True)
            if acc > best_acc:
                best_acc, best_ep = acc, ep
                best_state = {k: v.detach().cpu().clone()
                              for k, v in net.state_dict().items()}
        else:
            print(f"epoch {ep}: QAT float test accuracy = {eval_float(net, test_dl, dev):.4f}",
                  flush=True)
    if val_dl is not None and best_state is not None:
        net.load_state_dict({k: v.to(dev) for k, v in best_state.items()})
        print(f"best val epoch {best_ep}: QAT float val accuracy = {best_acc:.4f}", flush=True)
    if diagnose:
        _diag_report(net, train_dl, val_dl, dev, grad_epochs)
    return best_ep, best_acc


# ---------------------------------------------------------------- integer golden model
def mulsRN(v, b):
    """Fixed-point decay multiply with round-to-nearest."""
    half = 1 << (DECAY_FRAC - 1)
    acc = v * b + half
    if STOCH_ROUND:
        noise = ((v.abs().long() * 2654435761 + b * 40503) & ((1 << DECAY_FRAC) - 1))
        acc = acc + noise
    return torch.div(acc, 1 << DECAY_FRAC, rounding_mode="floor")


def sat16(v):
    return v.clamp(V_MIN, V_MAX)


def decay(v, n):
    if RESET_ZERO:
        return v
    if n == 0:
        return v                                  # no time passed (table entry would overflow)
    if n >= NMAX:
        return torch.zeros_like(v)
    return mulsRN(v, BETA_POW[n])


def decay_vec(v, n, slow_mask):
    """Per-neuron decay with --beta-mix: slow table on the masked neurons.

    The fast (7/8) and slow (15/16) Q15 tables have different cutoffs, so each
    group is saturated to zero with its own NMAX.
    """
    if RESET_ZERO or n == 0:
        return v
    fast = torch.zeros_like(v) if n >= NMAX else mulsRN(v, BETA_POW[n])
    slow = torch.zeros_like(v) if n >= NMAX_SLOW else mulsRN(v, BETA_POW_SLOW[n])
    return torch.where(slow_mask, slow, fast)


def int_params(net):
    w1, f1 = net.fc1.int_weights()
    # transpose linear weights to [inputs][outputs]: one input spike -> one
    # contiguous row (good layout). Conv weights keep [out][in][ky][kx].
    p = dict(W1=w1.t().cpu().double(),
             th1=2 ** f1, f1=f1)
    if RSNN:
        qmin, qmax = qrange(net.rec.bits)
        wr = torch.clamp(torch.round(net.rec.weight.detach() * 2 ** f1), qmin, qmax)
        p.update(Wrec=wr.t().cpu().double())
    if HIDDEN2 > 0:
        w2, f2 = net.fc2.int_weights()
        w3, f3 = net.fc3.int_weights()
        p.update(W2=w2.t().cpu().double(), W3=w3.t().cpu().double(),
                 th2=2 ** f2, th3=2 ** f3, f2=f2, f3=f3)
    else:
        w2, f2 = net.fc2.int_weights()
        p.update(W2=w2.t().cpu().double(), th2=2 ** f2, f2=f2)
    if ARCH == "conv":
        wc, fc = net.conv.int_weights()
        p.update(Wc=wc.cpu().double(), thc=2 ** fc, fc=fc,
                 conv_pool=CONV_POOL)
    return p


def layer(v, i_int, th, th_tensor=None):
    """Integer LIF update after decay: add input, fire, reset.
    Also returns the largest |V| seen before clamping (to check 16-bit headroom)."""
    raw = v + i_int
    peak = int(raw.abs().max())
    STATS["max_v"] = max(STATS["max_v"], peak)
    STATS["saturations"] += int(((raw > V_MAX) | (raw < V_MIN)).sum())
    v = sat16(raw)
    thr = th if th_tensor is None else th_tensor
    s = (v > thr).long()
    if RESET_ZERO:
        return v - s * v, s, peak
    return v - s * th, s, peak


def mulsRN_vec(v, b):
    return torch.div(v * b + (1 << (DECAY_FRAC - 1)), 1 << DECAY_FRAC,
                     rounding_mode="floor")


def decay_ltc(v, n):
    if RESET_ZERO:
        return v
    if n <= 0 or LTC_POW is None:
        return v
    if n >= LTC_POW.shape[0] or LTC_POW[n].max() == 0:
        return torch.zeros_like(v)
    return mulsRN_vec(v, LTC_POW[n])


def decay_alif(a, n):
    if n <= 0:
        return a
    if n >= len(ALIF_BETA_POW) or ALIF_BETA_POW[n] == 0:
        return torch.zeros_like(a)
    return mulsRN(a, ALIF_BETA_POW[n])


def run_clock(p, x):
    """Clock-driven: update every step. x: [T, N_IN] of 0/1. Returns output spike counts."""
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    s_prev = torch.zeros(N_HID, dtype=torch.long)
    a1 = torch.zeros(N_HID, dtype=torch.long)
    start = readout_start(x.shape[0])
    n_steps = x.shape[0]
    mixed = BETA_MIX > 0
    for t in range(n_steps):
        i1 = x[t] @ p["W1"]
        if RSNN:
            i1 = i1 + (s_prev.double() @ p["Wrec"]).long()
        if ALIF:
            a1 = decay_alif(a1, 1)
            th_eff = p["th1"] + ALIF_ALPHA * a1
            d1 = decay_vec(v1, 1, SLOW_MASK1) if mixed else decay(v1, 1)
            v1, s1, _ = layer(d1, i1.long(), p["th1"], th_eff)
            a1 = torch.clamp(a1 + s1, 0, ALIF_MAX)
        elif LTC:
            v1, s1, _ = layer(decay_ltc(v1, 1), i1.long(), p["th1"])
        elif mixed:
            v1, s1, _ = layer(decay_vec(v1, 1, SLOW_MASK1), i1.long(), p["th1"])
        else:
            v1, s1, _ = layer(decay(v1, 1), i1.long(), p["th1"])
        v2, s2, _ = layer(decay(v2, 1), (s1.double() @ p["W2"]).long(), p["th2"])
        if RSNN:
            s_prev = s1
        if WEIGHTED_READOUT:
            cnt = torch.clamp(cnt + s2 * readout_weight(t, n_steps), max=255)
        elif not (LATE_READOUT or FINAL_READOUT) or t >= start:
            cnt = torch.clamp(cnt + s2, max=255)
    return cnt


def run_event(p, x):
    """Event-driven: skip silent steps (core in WFI), apply beta^N on wake-up."""
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    last, awake, peak, max_in = 0, 0, 0, 0
    s_prev = torch.zeros(N_HID, dtype=torch.long)
    a1 = torch.zeros(N_HID, dtype=torch.long)
    start = readout_start(x.shape[0])
    n_steps = x.shape[0]
    mixed = BETA_MIX > 0
    for t in range(n_steps):
        n_active = int(x[t].sum())
        if n_active == 0:
            continue                              # silent step: nothing computed
        n, last = t - last, t
        awake += 1
        max_in = max(max_in, n_active)
        d1 = decay_ltc(v1, n) if LTC else (decay_vec(v1, n, SLOW_MASK1) if mixed else decay(v1, n))
        i1 = x[t] @ p["W1"]
        if RSNN:
            i1 = i1 + (s_prev.double() @ p["Wrec"]).long()
        if ALIF:
            a1 = decay_alif(a1, n)
            th_eff = p["th1"] + ALIF_ALPHA * a1
            v1, s1, p1 = layer(d1, i1.long(), p["th1"], th_eff)
            a1 = torch.clamp(a1 + s1, 0, ALIF_MAX)
        else:
            v1, s1, p1 = layer(d1, i1.long(), p["th1"])
        v2, s2, p2 = layer(decay(v2, n), (s1.double() @ p["W2"]).long(), p["th2"])
        peak = max(peak, p1, p2)
        if RSNN:
            s_prev = s1
        if WEIGHTED_READOUT:
            cnt = torch.clamp(cnt + s2 * readout_weight(t, n_steps), max=255)
        elif not (LATE_READOUT or FINAL_READOUT) or t >= start:
            cnt = torch.clamp(cnt + s2, max=255)
    return cnt, awake, peak, max_in


def run_clock_h2(p, x):
    """Clock-driven integer model for the two-hidden-layer stack (--hidden2).

    Layer 2 keeps the fast 7/8 beta; --beta-mix applies to layer 1 only.
    """
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(HIDDEN2, dtype=torch.long)
    v3 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    mixed = BETA_MIX > 0
    for t in range(x.shape[0]):
        if mixed:
            v1, s1, _ = layer(decay_vec(v1, 1, SLOW_MASK1),
                              (x[t] @ p["W1"]).long(), p["th1"])
        else:
            v1, s1, _ = layer(decay(v1, 1), (x[t] @ p["W1"]).long(), p["th1"])
        v2, s2, _ = layer(decay(v2, 1), (s1.double() @ p["W2"]).long(), p["th2"])
        v3, s3, _ = layer(decay(v3, 1), (s2.double() @ p["W3"]).long(), p["th3"])
        cnt = torch.clamp(cnt + s3, max=255)
    return cnt


def run_event_h2(p, x):
    """Event-driven integer model for the stack; peaks tracked per layer."""
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(HIDDEN2, dtype=torch.long)
    v3 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    last, awake, peak, max_in = 0, 0, 0, 0
    pk1 = pk2 = pk3 = 0
    mixed = BETA_MIX > 0
    for t in range(x.shape[0]):
        n_active = int(x[t].sum())
        if n_active == 0:
            continue
        n, last = t - last, t
        awake += 1
        max_in = max(max_in, n_active)
        d1 = decay_vec(v1, n, SLOW_MASK1) if mixed else decay(v1, n)
        v1, s1, p1 = layer(d1, (x[t] @ p["W1"]).long(), p["th1"])
        v2, s2, p2 = layer(decay(v2, n), (s1.double() @ p["W2"]).long(), p["th2"])
        v3, s3, p3 = layer(decay(v3, n), (s2.double() @ p["W3"]).long(), p["th3"])
        pk1, pk2, pk3 = max(pk1, p1), max(pk2, p2), max(pk3, p3)
        peak = max(peak, p1, p2, p3)
        cnt = torch.clamp(cnt + s3, max=255)
    return cnt, awake, peak, max_in, pk1, pk2, pk3


def _conv_step(p, x_t, vc, v1, v2, n_decay):
    """One integer conv step: int8 conv, LIF, average pool, two dense LIF layers.

    The float path pools binary spikes with avg_pool2d, so the fc1 input is the
    exact average in [0, 1] (a multiple of 1/area). The integer model keeps the
    pooled sum in [0, area] and scales the MAC down by area with round-half-up,
    which reproduces the float input scale exactly, so th1 needs no rescaling.
    """
    i_c = F.conv2d(x_t.unsqueeze(0), p["Wc"]).squeeze(0).long()
    vc, sc, pc = layer(decay(vc, n_decay), i_c, p["thc"])
    area = p["conv_pool"] ** 2
    # Exact division by the pool area, rounding half up. --conv-pool accepts any
    # positive value, so a shift would only be correct for a power of two.
    pooled = torch.round(F.avg_pool2d(sc.double(), p["conv_pool"]) * area).long()
    mac = (pooled.flatten().double() @ p["W1"]).long()
    v1, s1, p1 = layer(decay(v1, n_decay),
                       torch.div(mac + (area // 2), area, rounding_mode="floor"),
                       p["th1"])
    v2, s2, p2 = layer(decay(v2, n_decay),
                       (s1.double() @ p["W2"]).long(), p["th2"])
    return vc, v1, v2, s1, s2, pc, p1, p2


def run_clock_conv(p, x):
    """Clock-driven integer conv model. x: [T, C, S, S] of 0/1."""
    hc = conv_hc()
    vc = torch.zeros(CONV_OUT, hc, hc, dtype=torch.long)
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    for t in range(x.shape[0]):
        vc, v1, v2, _s1, s2, _pc, _p1, _p2 = _conv_step(
            p, x[t], vc, v1, v2, 1)
        cnt = torch.clamp(cnt + s2, max=255)
    return cnt


def run_event_conv(p, x):
    """Event-driven integer conv model: skip steps with no input spikes."""
    hc = conv_hc()
    vc = torch.zeros(CONV_OUT, hc, hc, dtype=torch.long)
    v1 = torch.zeros(N_HID, dtype=torch.long)
    v2 = torch.zeros(N_OUT, dtype=torch.long)
    cnt = torch.zeros(N_OUT, dtype=torch.long)
    last, awake, peak, max_in = 0, 0, 0, 0
    for t in range(x.shape[0]):
        n_active = int(x[t].sum())
        if n_active == 0:
            continue
        n, last = t - last, t
        awake += 1
        max_in = max(max_in, n_active)
        vc, v1, v2, _s1, s2, pc, p1, p2 = _conv_step(p, x[t], vc, v1, v2, n)
        peak = max(peak, pc, p1, p2)
        cnt = torch.clamp(cnt + s2, max=255)
    return cnt, awake, peak, max_in


@torch.no_grad()
def eval_integer(p, loader, n_eval, dump_path=None):
    STATS["max_v"] = 0
    STATS["saturations"] = 0
    done = ok_clock = ok_event = agree = awake_steps = total_steps = 0
    peak_v = max_inputs = 0
    peak_l1 = peak_l2 = peak_l3 = 0
    sum_active = proc_active = all_steps = 0
    dump_rows = []
    if dump_path is not None:
        ds = loader.dataset
        dump_indices = (list(ds.indices) if isinstance(ds, Subset)
                        else list(range(len(ds))))
    for x, y in loader:
        # dense: [T, B, N_IN]; conv: [T, B, C, S, S]
        x = x.double() if ARCH == "conv" else x.flatten(2).double()
        for b in range(x.shape[1]):
            xs = x[:, b]
            xf = xs.reshape(xs.shape[0], -1)
            nz = xf.sum(1) > 0
            sum_active += int(xf.sum())
            all_steps += xf.shape[0]
            proc_active += int(xf[nz].sum())
            if RCS:
                c_clock = torch.zeros(N_OUT, dtype=torch.long)
                c_event = torch.zeros(N_OUT, dtype=torch.long)
                awake = peak = max_in = 0
                for crop in rcs_crops(xs):
                    cc = run_clock(p, crop)
                    ce, aw, pk, mi = run_event(p, crop)
                    c_clock += cc
                    c_event += ce
                    awake += aw
                    peak = max(peak, pk)
                    max_in = max(max_in, mi)
            elif ARCH == "conv":
                c_clock = run_clock_conv(p, xs)
                c_event, awake, peak, max_in = run_event_conv(p, xs)
            elif HIDDEN2 > 0:
                c_clock = run_clock_h2(p, xs)
                c_event, awake, peak, max_in, q1, q2, q3 = run_event_h2(p, xs)
                peak_l1, peak_l2, peak_l3 = (max(peak_l1, q1), max(peak_l2, q2),
                                             max(peak_l3, q3))
            else:
                c_clock = run_clock(p, xs)
                c_event, awake, peak, max_in = run_event(p, xs)
            peak_v, max_inputs = max(peak_v, peak), max(max_inputs, max_in)
            ok_clock += int(c_clock.argmax() == y[b])
            ok_event += int(c_event.argmax() == y[b])
            agree += int(torch.equal(c_clock, c_event))
            awake_steps += awake
            total_steps += int((xf.sum(1) > 0).nonzero().max()) + 1 if xf.sum() > 0 else 0
            if dump_path is not None:
                dump_rows.append((int(dump_indices[done]), int(y[b]),
                                  [int(v) for v in c_clock.tolist()],
                                  int(c_clock.argmax())))
            done += 1
            if done >= n_eval:
                break
        if done >= n_eval:
            break
    print(f"integer clock-driven accuracy : {ok_clock / done:.4f}")
    print(f"integer event-driven accuracy : {ok_event / done:.4f}")
    print(f"identical spike counts        : {agree / done:.4f} of samples")
    print(f"steps processed (event mode)  : {awake_steps / max(total_steps, 1):.3f} of all steps")
    print(f"largest |V| seen (limit {V_MAX}): {peak_v}  "
          f"(headroom x{V_MAX / max(peak_v, 1):.1f})")
    if HIDDEN2 > 0:
        print(f"peak |V| layer1 / layer2 / out : {peak_l1} / {peak_l2} / {peak_l3}  "
              f"(total {peak_v})")
        print(f"total clamps (saturations)    : {STATS['saturations']}")
    print(f"most active inputs in one step: {max_inputs}")
    print(f"avg active inputs / timestep  : {sum_active / max(all_steps, 1):.1f} of {N_IN}")
    print(f"avg active inputs / used step : {proc_active / max(awake_steps, 1):.1f} of {N_IN}")
    print(f"STATS                         : {STATS}")
    max_v = max(peak_v, STATS["max_v"])
    safe = max_v <= V_MAX and STATS["saturations"] == 0
    cmp = "<=" if max_v <= V_MAX else ">"
    print(f"{'hardware safe':<30}: {'PASS' if safe else 'FAIL'}  "
          f"(max_v {max_v} {cmp} {V_MAX}, saturations {STATS['saturations']})")
    if dump_path is not None:
        with open(dump_path, "w") as fh:
            fh.write("index label " + " ".join(f"s{k}" for k in range(N_OUT))
                     + " pred\n")
            for idx, lab, cnts, pred in dump_rows:
                fh.write(f"{idx} {lab} " + " ".join(str(c) for c in cnts)
                         + f" {pred}\n")
        print(f"wrote predictions: {dump_path} ({len(dump_rows)} samples)")


# ---------------------------------------------------------------- export
def write_header(p, path):
    """Natural layout: [input][output], unmodified, W2 has N_OUT entries."""
    def arr(name, t, ctype):
        vals = ",".join(str(int(v)) for v in t.flatten().tolist())
        return f"static const {ctype} {name}[{t.numel()}] = {{{vals}}};\n"

    with open(path, "w") as fh:
        fh.write("// Generated by train_snn_dvs.py -- do not edit by hand\n#pragma once\n#include <stdint.h>\n\n")
        fh.write(f"#define N_IN {N_IN}\n#define N_HID {N_HID}\n#define N_OUT {N_OUT}\n")
        fh.write(f"#define STEP_SHIFT {STEP_SHIFT}   // step = timer_ticks >> STEP_SHIFT\n")
        fh.write(f"#define NMAX {NMAX}          // N >= NMAX -> V = 0\n")
        fh.write(f"#define TH1 {p['th1']}       // threshold 1.0 = 2^{p['f1']}\n")
        fh.write(f"#define TH2 {p['th2']}       // threshold 1.0 = 2^{p['f2']}\n\n")
        fh.write("// weights: [input][output], int8\n")
        fh.write(arr("W1", p["W1"], "int8_t"))
        fh.write(arr("W2", p["W2"], "int8_t"))
        fh.write("\n// beta^N in Q15 for cv.mulsRN; index 0 unused (N = 0 means no decay)\n")
        fh.write(arr("BETA_POW", torch.tensor(BETA_POW), "int16_t"))
    print(f"wrote {path}")


STORED2NAT = (0, 2, 1, 3)    # stored byte p holds natural neuron base + STORED2NAT[p]


def reorder_pad_row(w):
    """snn.c layout: stored byte p of each 4-output group = natural base + STORED2NAT[p];
    rows padded up to a multiple of 4 with zeros."""
    n_out = len(w)
    n_pad = -(-n_out // 4) * 4
    nat = [int(v) for v in w] + [0] * (n_pad - n_out)
    out = []
    for base in range(0, n_pad, 4):
        out += [nat[base + k] for k in STORED2NAT]
    return out


def write_header_compat(p, path):
    """snn.c-compatible layout: flat [input][output] int8 with the 0,2,1,3
    reorder inside each 4-output group, W2 padded to N_OUT_PAD."""
    W1c = [reorder_pad_row(r) for r in p["W1"].tolist()]
    W2c = [reorder_pad_row(r) for r in p["W2"].tolist()]
    n_out_pad = len(W2c[0])

    def guard(name, val):
        return f"#ifndef {name}\n#define {name} {val}\n#endif\n"

    def flat(name, rows, ctype):
        vals = ",".join(str(v) for r in rows for v in r)
        return (f"static const {ctype} {name}[{len(rows) * len(rows[0])}]"
                f" __attribute__((aligned(4))) = {{{vals}}};\n")

    with open(path, "w") as fh:
        fh.write("// Generated by train_snn_dvs.py -- do not edit by hand\n"
                 "// Layout matches snn.c's accumulate(): [input][output] int8,\n"
                 "// groups of 4 outputs stored in byte order 0, 2, 1, 3; W2 padded.\n#pragma once\n#include <stdint.h>\n\n")
        for name, val in (("N_IN", N_IN), ("N_HID", N_HID), ("N_OUT", N_OUT),
                          ("N_OUT_PAD", n_out_pad), ("STEP_SHIFT", STEP_SHIFT),
                          ("NMAX", NMAX), ("TH1", int(p["th1"])), ("TH2", int(p["th2"])),
                          ("BITMAP_WORDS", "((N_IN + 31) / 32)")):
            fh.write(guard(name, val))
        fh.write("\n")
        fh.write("// weights: [input][output], int8, groups of 4 stored 0,2,1,3 (see snn.c)\n")
        fh.write(flat("W1", W1c, "int8_t"))
        fh.write("\n")
        fh.write(flat("W2", W2c, "int8_t"))
        fh.write("\n// beta^N in Q15 for cv.mulsRN; index 0 unused (N = 0 means no decay)\n")
    with open(path, "a") as fh:
        vals = ",".join(str(int(v)) for v in torch.tensor(BETA_POW).tolist())
        fh.write(f"static const int16_t BETA_POW[{NMAX}] = {{{vals}}};\n")
    print(f"wrote {path}")


# ---------------------------------------------------------------- main
if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="./data")
    ap.add_argument("--epochs", type=int, default=5)
    ap.add_argument("--batch", type=int, default=16)
    ap.add_argument("--hidden", type=int, default=64, help="hidden neurons, multiple of 4")
    ap.add_argument("--step-shift", type=int, default=8, choices=[7, 8, 9],
                    help="timer ticks shift; step = ticks >> STEP_SHIFT")
    ap.add_argument("--window-ms", type=int, default=1000,
                    help="crop every recording to its first this-many milliseconds")
    ap.add_argument("--pool", type=int, default=4, choices=[1, 2, 4, 8],
                    help="spatial pooling kernel (4 -> 32x32, 8 -> 16x16, "
                         "2 -> 64x64, 1 -> raw 128x128)")
    ap.add_argument("--arch", default="dense", choices=["dense", "conv"],
                    help="first layer: dense (default) or conv (conv -> LIF -> "
                         "avgpool -> dense)")
    ap.add_argument("--conv-out", type=int, default=16,
                    help="conv output channels (layer 1) for --arch conv")
    ap.add_argument("--conv-kernel", type=int, default=5,
                    help="conv kernel size (valid, no padding) for --arch conv")
    ap.add_argument("--conv-pool", type=int, default=4,
                    help="spatial avg-pool after the conv LIF layer")
    ap.add_argument("--wbits1", type=int, default=8, choices=[2, 3, 4, 5, 6, 7, 8],
                    help="weight bits for layer 1 (conv for --arch conv; default 8)")
    ap.add_argument("--wbits2", type=int, default=8, choices=[2, 3, 4, 5, 6, 7, 8],
                    help="weight bits for the remaining dense layer(s) (default 8)")
    ap.add_argument("--random-window", action="store_true",
                    help="use a random 1 s window per training sample (raw-event cache)")
    ap.add_argument("--legacy-binning", action="store_true",
                    help="bin frames on a grid anchored at each recording's first "
                         "event (pre-tick-binning rule, 127 frames at 1 s); uses a "
                         "separate _legacy frame cache")
    ap.add_argument("--merged", action="store_true",
                    help="merge the two polarities into one input channel")
    ap.add_argument("--val-holdout", type=int, default=0,
                    help="hold out this many training subjects for validation (0 = off)")
    ap.add_argument("--val-subjects", default=None,
                    help="comma-separated subject ids to pin as the holdout, e.g. 9,17,20 "
                         "(overrides the seed-independent default pick)")
    ap.add_argument("--max-train", type=int, default=0,
                    help="use only the first this-many training samples (0 = all)")
    ap.add_argument("--frac-cap", type=int, default=0,
                    help="cap per-layer weight frac bits; lowers V scale (0 = uncapped)")
    ap.add_argument("--dropout", type=float, default=0.0,
                    help="dropout probability on hidden spikes during training (0 = off)")
    ap.add_argument("--beta-mix", type=float, default=0.0,
                    help="fraction of hidden-layer-1 neurons on the slow membrane "
                         "beta 15/16 (0 = off); interleaved, even indices slow, "
                         "the rest keep beta 7/8")
    ap.add_argument("--alif", action="store_true",
                    help="adaptive hidden threshold with slow spike-history decay")
    ap.add_argument("--ltc", action="store_true",
                    help="spread hidden decay rates across 0.78 to 0.95")
    ap.add_argument("--stoch-round", action="store_true",
                    help="use deterministic pseudo-stochastic noise in Q15 decay")
    ap.add_argument("--margin-loss", type=float, default=0.0,
                    help="weight on a mirror-pair output-count margin penalty (0 = off)")
    ap.add_argument("--polarity-invert", action="store_true",
                    help="swap ON and OFF channels on half of training samples")
    ap.add_argument("--temporal-drift", action="store_true",
                    help="shift training frames by up to 8 steps, discarding wrapped frames")
    ap.add_argument("--rcs", action="store_true",
                    help="train on a random half-window slice and vote two crops at test")
    ap.add_argument("--weighted-readout", action="store_true",
                    help="weight output spikes by a linear ramp over the window")
    ap.add_argument("--final-readout", action="store_true",
                    help="classify from output spikes in the final 10 percent of the window")
    ap.add_argument("--late-readout", action="store_true",
                    help="classify from output spikes in the second half of the window")
    ap.add_argument("--rsnn", action="store_true",
                    help="add a recurrent weight matrix on hidden layer 1 "
                         "(plain recurrent LIF, dense non-stacked models only)")
    ap.add_argument("--v-constraint", type=float, default=0.0,
                    help="cap per-hidden-neuron positive W1 weight sum during QAT "
                         "(0 = off); bounds integrated excitation for the voltage gate")
    ap.add_argument("--reset-mode", choices=("sub", "zero"), default="sub",
                    help="sub keeps beta 7/8 and reset by subtraction; zero removes "
                         "leak and resets fired neurons to zero")
    ap.add_argument("--v-bits", type=int, choices=(16, 20, 32), default=16,
                    help="membrane accumulator width in bits; 16 keeps the shipped "
                         "hardware semantics, 20 models the HWPE guard-bit range")
    ap.add_argument("--hidden2", type=int, default=0,
                    help="neurons in a second spiking hidden LIF layer between "
                         "hidden-1 and the output (0 = off, dense arch only)")
    ap.add_argument("--time-reverse", type=float, default=0.0,
                    help="probability of reversing event time and polarity on "
                         "training samples, with label swap (0 = off)")
    ap.add_argument("--hflip", type=float, default=0.0,
                    help="probability of horizontally flipping training samples "
                         "with label swap (0 = off)")
    ap.add_argument("--shift-px", type=int, default=0,
                    help="training-only spatial shift: roll the frame grid by a "
                         "uniform dx/dy in [-N, N] with wraparound (0 = off)")
    ap.add_argument("--time-jitter", type=int, default=0,
                    help="training-only temporal jitter: roll the frame sequence "
                         "by a uniform dt in [-N, N], zero-filling vacated frames "
                         "(0 = off)")
    ap.add_argument("--adamw", action="store_true",
                    help="use torch.optim.AdamW instead of Adam")
    ap.add_argument("--weight-decay", type=float, default=0.0,
                    help="optimizer weight decay (default 0.0)")
    ap.add_argument("--dump-preds", default=None, metavar="PATH",
                    help="write per-sample labels, integer spike counts and "
                         "predictions for ensembling (usable with --eval-only)")
    ap.add_argument("--n-eval", type=int, default=10000,
                    help="class-balanced evaluation subset size (clamped to test size)")
    ap.add_argument("--seed", type=int, default=0,
                    help="random seed for python/numpy/torch (default 0)")
    ap.add_argument("--beta-num", type=int, default=7,
                    help="membrane decay numerator N; beta = N/D must be < 1 (default 7)")
    ap.add_argument("--beta-den", type=int, default=8,
                    help="membrane decay denominator D; beta = N/D must be < 1 (default 8)")
    ap.add_argument("--lr-decay-epoch", type=int, default=0,
                    help="decay lr by --lr-gamma at this epoch and after (0 = off)")
    ap.add_argument("--lr-gamma", type=float, default=0.1,
                    help="lr multiplier applied at --lr-decay-epoch (default 0.1)")
    ap.add_argument("--lr-cosine", action="store_true",
                    help="cosine-anneal lr from base to ~0 over --epochs (default off)")
    ap.add_argument("--eval-seed", type=int, default=0,
                    help="fixed seed for the shared balanced evaluation subset")
    ap.add_argument("--eval-only", action="store_true",
                    help="skip training; load --checkpoint and only evaluate")
    ap.add_argument("--checkpoint", default=None,
                    help="saved .pt state dict for --eval-only")
    ap.add_argument("--diagnose", action="store_true",
                    help="Stage 0 diagnostics: per-epoch train accuracy, "
                         "gradient norms, hidden spike/dead-neuron and weight "
                         "stats, and a validation confusion matrix (default off)")
    args = ap.parse_args()
    if args.beta_den == 0:
        ap.error("--beta-den must be non-zero")
    if not (0 < args.beta_num < args.beta_den):
        ap.error("beta = --beta-num/--beta-den must satisfy 0 < N/D < 1")
    if not (0.0 <= args.beta_mix <= 1.0):
        ap.error("--beta-mix must be within [0, 1]")
    if args.margin_loss < 0.0:
        ap.error("--margin-loss must be >= 0")
    if args.v_constraint < 0.0:
        ap.error("--v-constraint must be >= 0")
    if not (0.0 <= args.time_reverse <= 1.0):
        ap.error("--time-reverse must be within [0, 1]")
    if not (0.0 <= args.hflip <= 1.0):
        ap.error("--hflip must be within [0, 1]")
    if args.shift_px < 0:
        ap.error("--shift-px must be >= 0")
    if args.time_jitter < 0:
        ap.error("--time-jitter must be >= 0")
    if args.weight_decay < 0.0:
        ap.error("--weight-decay must be >= 0")
    if args.hidden2 < 0:
        ap.error("--hidden2 must be >= 0")
    if args.hidden2 > 0:
        if args.arch != "dense":
            ap.error("--hidden2 is only supported with --arch dense")
        if args.hidden2 % 4 != 0:
            ap.error("--hidden2 must be a multiple of 4 (4 neurons per hardware loop)")
    if args.rsnn and (args.arch != "dense" or args.hidden2 > 0):
        ap.error("--rsnn is only supported with --arch dense and --hidden2 0")
    if args.ltc and (args.arch != "dense" or args.hidden2 > 0 or args.rsnn or args.alif or args.beta_mix > 0):
        ap.error("--ltc is only supported on the plain dense model without --rsnn, --alif or --beta-mix")
    if (args.polarity_invert or args.temporal_drift) and (args.rcs or args.late_readout
                                                         or args.final_readout or args.weighted_readout):
        ap.error("event augmentation cannot be combined with other training or readout flags")
    if args.polarity_invert and MERGED:
        ap.error("--polarity-invert requires separate polarity channels")
    if args.rcs and (args.late_readout or args.final_readout or args.weighted_readout):
        ap.error("--rcs is mutually exclusive with the other readout flags")
    if args.rcs and (args.arch != "dense" or args.hidden2 > 0 or args.rsnn or args.alif):
        ap.error("--rcs is only supported on the plain dense model")
    if args.weighted_readout and (args.late_readout or args.final_readout):
        ap.error("--weighted-readout is mutually exclusive with --late-readout and --final-readout")
    if args.final_readout and args.late_readout:
        ap.error("--final-readout and --late-readout are mutually exclusive")
    if args.alif and (args.arch != "dense" or args.hidden2 > 0):
        ap.error("--alif is only supported with --arch dense and --hidden2 0")
    if args.alif and args.beta_mix > 0:
        ap.error("--alif cannot be combined with --beta-mix (the float forward "
                 "uses the global beta while the integer model applies the "
                 "mixed decay)")
    if (args.late_readout or args.final_readout or args.weighted_readout) and (
            args.hidden2 > 0 or args.arch == "conv"):
        ap.error("--late-readout, --final-readout and --weighted-readout are not "
                 "supported with --hidden2 or --arch conv (the integer models "
                 "ignore them)")
    BETA_MIX = args.beta_mix
    VCONSTRAINT = args.v_constraint
    if VCONSTRAINT > 0.0:
        print(f"voltage constraint: positive W1 row sum <= {VCONSTRAINT}", flush=True)
    RESET_ZERO = args.reset_mode == "zero"
    if RESET_ZERO:
        print("reset mode: no leak, reset to zero", flush=True)
    HIDDEN2 = args.hidden2
    RSNN = args.rsnn
    ALIF = args.alif
    LATE_READOUT = args.late_readout
    FINAL_READOUT = args.final_readout
    WEIGHTED_READOUT = args.weighted_readout
    RCS = args.rcs
    POLARITY_INVERT = args.polarity_invert
    TEMPORAL_DRIFT = args.temporal_drift
    MARGIN_LOSS = args.margin_loss
    STOCH_ROUND = args.stoch_round
    LTC = args.ltc
    ALIF_BETA = 0.984
    ALIF_ALPHA = 3
    ALIF_MAX = 64
    if LATE_READOUT:
        print("late readout: second half of the window", flush=True)
    if FINAL_READOUT:
        print("final readout: last 10 percent of the window", flush=True)
    if WEIGHTED_READOUT:
        print("weighted readout: linear ramp over the window", flush=True)
    if RCS:
        print("RCS: random half-window training crop, two-crop vote at test", flush=True)
    if POLARITY_INVERT:
        print("event augmentation: polarity inversion at p 0.5", flush=True)
    if TEMPORAL_DRIFT:
        print("event augmentation: temporal drift within plus or minus 8 frames", flush=True)
    if args.shift_px > 0 or args.time_jitter > 0:
        print(f"frame augmentation: shift-px {args.shift_px}, "
              f"time-jitter {args.time_jitter}, training only", flush=True)
    if args.adamw or args.weight_decay != 0.0:
        print(f"optimizer: {'AdamW' if args.adamw else 'Adam'}, "
              f"weight decay {args.weight_decay:g}", flush=True)
    if MARGIN_LOSS > 0.0:
        print(f"margin loss: mirror pairs, weight {MARGIN_LOSS}", flush=True)
    if STOCH_ROUND:
        print("stochastic rounding: pseudo-random Q15 decay noise", flush=True)
    V_BITS = args.v_bits
    V_MAX = (1 << (V_BITS - 1)) - 1
    V_MIN = -(1 << (V_BITS - 1))
    # 16 and 20 bits keep the Q15 table.  At 32 bits the int32 runtime, the RTL
    # and the exporter all derive the multiplier from the Q15 entries and shift
    # them into Q31, so the host model must use the same Q15-derived table with
    # cutoff 84; a true Q31 table (cutoff 167) would diverge.  Exported vectors
    # only ever see gaps of 0 or 1, where both tables agree exactly for beta
    # 7/8 and 15/16, so this changes no exported replay result.
    DECAY_FRAC = 31 if V_BITS == 32 else 15
    BETA = args.beta_num / args.beta_den
    if V_BITS == 32:
        BETA_POW = decay_table_q31_from_q15(BETA)
        BETA_POW_SLOW = decay_table_q31_from_q15(BETA_SLOW)
        NMAX = len(BETA_POW)
        NMAX_SLOW = len(BETA_POW_SLOW)
    else:
        NMAX = _nmax(BETA)
        BETA_POW = decay_table(BETA)
        BETA_POW_SLOW = decay_table(BETA_SLOW)
        NMAX_SLOW = len(BETA_POW_SLOW)
    # ALIF and LTC tables use the final DECAY_FRAC: Q15 at 16/20 bits, Q31 at
    # 32 bits.  Build them after the width has been resolved.
    ALIF_NMAX = _nmax(ALIF_BETA)
    ALIF_BETA_POW = [0] + [min((1 << DECAY_FRAC) - 1,
                               round(ALIF_BETA ** n * (1 << DECAY_FRAC)))
                           for n in range(1, ALIF_NMAX)]
    if ALIF:
        print(f"alif: beta {ALIF_BETA}, alpha {ALIF_ALPHA}, decay cutoff {ALIF_NMAX}",
              flush=True)
    if V_BITS == 32:
        print(f"32-bit membrane model: limit {V_MAX}, Q15-derived Q31 decay "
              f"cutoff {NMAX}", flush=True)
    FRAC_CAP = args.frac_cap
    DROPOUT = args.dropout
    assert args.hidden % 4 == 0, "--hidden must be a multiple of 4 (hardware handles 4 neurons per loop)"
    POOL = args.pool
    assert POOL in (1, 2, 4, 8), "pool must be one of 1, 2, 4, 8"
    assert 128 % POOL == 0, "pool must divide 128"
    ARCH = args.arch
    CONV_OUT = args.conv_out
    CONV_KERNEL = args.conv_kernel
    CONV_POOL = args.conv_pool
    WBITS1 = args.wbits1
    WBITS2 = args.wbits2
    STEP_SHIFT = args.step_shift
    STEP_US = (1 << STEP_SHIFT) * 1e6 / 32768
    WINDOW_US = args.window_ms * 1000
    N_HID = args.hidden
    if LTC:
        ltc_betas = np.linspace(0.78, 0.95, N_HID)
        ltc_nmax = max(_nmax(float(b)) for b in ltc_betas)
        ltc_scale = 1 << DECAY_FRAC
        ltc_qmax = ltc_scale - 1
        LTC_POW = torch.tensor([[0 if b ** n * ltc_scale < 0.5
                                 else min(ltc_qmax, round(b ** n * ltc_scale))
                                 for b in ltc_betas] for n in range(ltc_nmax)],
                               dtype=torch.long)
        print(f"LTC: decay rates 0.78 to 0.95 over {N_HID} neurons, cutoff {ltc_nmax}", flush=True)
    if RSNN:
        print(f"recurrent weights: {N_HID * N_HID} bytes", flush=True)
    if BETA_MIX > 0:
        SLOW_MASK1 = beta_mask(N_HID)
        q15_shift = DECAY_FRAC - 15
        print(f"--beta-mix {BETA_MIX:g}: {int(SLOW_MASK1.sum())} of {N_HID} "
              f"hidden-1 neurons use beta {BETA_SLOW_NUM}/{BETA_SLOW_DEN} "
              f"(Q15 {BETA_POW_SLOW[1] >> q15_shift}), rest beta "
              f"{args.beta_num}/{args.beta_den} "
              f"(Q15 {BETA_POW[1] >> q15_shift})", flush=True)
    MERGED = args.merged
    RANDOM_WINDOW = args.random_window
    LEGACY_BINNING = args.legacy_binning
    S = 128 // POOL
    N_IN = S * S if MERGED else 2 * S * S
    if HIDDEN2 > 0:
        wbytes = N_IN * N_HID + N_HID * HIDDEN2 + HIDDEN2 * N_OUT
        print(f"--hidden2: W1 {N_IN}x{N_HID} + W2 {N_HID}x{HIDDEN2} + "
              f"W3 {HIDDEN2}x{N_OUT} = {wbytes} weight bytes "
              f"(warn > 230000, refuse > 262144)", flush=True)
        if wbytes > 262144:
            ap.error(f"--hidden2 needs {wbytes} weight bytes, over the 262144 "
                     f"scratchpad limit")
        if wbytes > 230000:
            print("WARNING: --hidden2 weight bytes exceed the 230000 soft limit",
                  flush=True)
    if ARCH == "conv":
        if CONV_OUT <= 0:
            ap.error("--conv-out must be positive")
        if CONV_KERNEL <= 0 or CONV_KERNEL > S:
            ap.error("--conv-kernel must fit inside the input grid")
        if CONV_POOL <= 0:
            ap.error("--conv-pool must be positive")
        hc = S - CONV_KERNEL + 1
        if hc < CONV_POOL:
            ap.error(f"conv feature map {hc}x{hc} is smaller than --conv-pool "
                     f"{CONV_POOL}")

    # Deterministic seeding: python random, numpy, and torch (DataLoader shuffling
    # uses torch's RNG, so it becomes reproducible as well).
    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(args.seed)

    dev = "cuda" if torch.cuda.is_available() else "cpu"
    train_dl, test_dl, val_base_ds = make_loaders(args.root, args.batch)

    holdout = args.val_holdout > 0 and not args.eval_only
    val_loader = None
    train_idx = list(range(len(train_dl.dataset)))
    if holdout:
        targets_all = _dataset_targets(train_dl.dataset)
        pinned = None
        if args.val_subjects is not None:
            pinned = [int(s) for s in args.val_subjects.split(",") if s.strip()]
            if not pinned:
                ap.error("--val-subjects was given but is empty")
        train_idx, val_idx, info = make_val_holdout(train_dl.dataset,
                                                    args.val_holdout, args.seed,
                                                    subjects=pinned)
        val_loader = DataLoader(Subset(val_base_ds, val_idx), args.batch,
                                shuffle=False, collate_fn=train_dl.collate_fn)
        counts = class_counts(targets_all, val_idx)
        if info["kind"] == "subject":
            print(f"val holdout: subject-based, {len(info['subjects'])} subjects "
                  f"{info['subjects']}, {len(val_idx)} samples")
        else:
            print(f"val holdout: RANDOM FALLBACK (subjects not identifiable), "
                  f"{len(val_idx)} samples")
        print("val class counts: " + " ".join(f"{c}:{counts[c]}" for c in sorted(counts)),
              flush=True)

    if args.max_train > 0 and not args.eval_only:
        n = min(args.max_train, len(train_idx))
        train_idx = train_idx[:n]
        print(f"train subset: {n} samples")
    if not args.eval_only:
        frame_aug = args.shift_px > 0 or args.time_jitter > 0
        if holdout or args.max_train > 0:
            train_base = Subset(train_dl.dataset, train_idx)
        elif args.time_reverse > 0.0 or args.hflip > 0.0 or frame_aug:
            train_base = train_dl.dataset
        else:
            train_base = None
        if train_base is not None:
            if args.time_reverse > 0.0 or args.hflip > 0.0:
                train_base = SymmetryAugment(train_base, args.time_reverse,
                                             args.hflip, args.seed)
                print(f"symmetry augmentation: time_reverse={args.time_reverse}, "
                      f"hflip={args.hflip}", flush=True)
            if frame_aug:
                train_base = ShiftJitterAugment(train_base, args.shift_px,
                                                args.time_jitter, args.seed)
            train_dl = DataLoader(train_base, args.batch,
                                  shuffle=True, collate_fn=train_dl.collate_fn)

    eval_ds = make_eval_subset(test_dl.dataset, args.n_eval, args.eval_seed)
    eval_loader = DataLoader(eval_ds, args.batch, shuffle=False,
                             collate_fn=test_dl.collate_fn)
    print(f"eval subset: {len(eval_ds)} samples, eval-seed {args.eval_seed}", flush=True)

    net = Net().to(dev)
    if args.eval_only:
        if args.checkpoint is None:
            ap.error("--eval-only requires --checkpoint")
        net.load_state_dict(torch.load(args.checkpoint, map_location=dev))
        print(f"loaded checkpoint: {args.checkpoint}")
        print(f"QAT float accuracy (same subset) : {eval_float(net, eval_loader, dev):.4f}")
        params = int_params(net)
        eval_integer(params, eval_loader, len(eval_ds),
                     dump_path=args.dump_preds)
        report_drops()
        raise SystemExit(0)

    train(net, train_dl, test_dl, args.epochs, dev,
          val_dl=val_loader if holdout else None,
          lr_decay_epoch=args.lr_decay_epoch, lr_gamma=args.lr_gamma,
          lr_cosine=args.lr_cosine, diagnose=args.diagnose, diag_seed=args.seed,
          adamw=args.adamw, weight_decay=args.weight_decay)
    suffix = f"_dvs_p{POOL}_h{N_HID}_s{STEP_SHIFT}"
    if MERGED:
        suffix += "_merged"
    if ARCH == "conv":
        suffix += f"_conv{CONV_OUT}k{CONV_KERNEL}p{CONV_POOL}"
    suffix += f"_seed{args.seed}"
    if args.random_window:
        suffix += "_rw"
    if holdout:
        suffix += "_val"
    if FRAC_CAP > 0:
        suffix += f"_cap{FRAC_CAP}"
    if WBITS1 != 8 or WBITS2 != 8:
        suffix += f"_wb{WBITS1}{WBITS2}"
    if HIDDEN2 > 0:
        suffix += f"_h2{HIDDEN2}"
    if RSNN:
        suffix += "_rsnn"
    if ALIF:
        suffix += "_alif"
    if LATE_READOUT:
        suffix += "_late"
    if FINAL_READOUT:
        suffix += "_final"
    if WEIGHTED_READOUT:
        suffix += "_weighted"
    if RCS:
        suffix += "_rcs"
    if POLARITY_INVERT:
        suffix += "_pinv"
    if TEMPORAL_DRIFT:
        suffix += "_drift"
    if MARGIN_LOSS > 0.0:
        suffix += f"_margin{MARGIN_LOSS:g}"
    if STOCH_ROUND:
        suffix += "_stoch"
    if LTC:
        suffix += "_ltc"
    if BETA_MIX > 0:
        suffix += f"_bm{int(BETA_MIX * 100)}"
    if RESET_ZERO:
        suffix += "_rmzero"
    if V_BITS != 16:
        suffix += f"_v{V_BITS}"
    suffix += f"_w{WINDOW_US // 1000}"
    torch.save(net.state_dict(), f"snn_float{suffix}.pt")

    params = int_params(net)
    if holdout:
        print(f"{'QAT float val accuracy':<30}: "
              f"{eval_float(net, val_loader, dev):.4f}")
        print(f"{'QAT float test accuracy':<30}: "
              f"{eval_float(net, eval_loader, dev):.4f}")
    else:
        print(f"QAT float accuracy (same subset) : {eval_float(net, eval_loader, dev):.4f}")
    eval_integer(params, eval_loader, len(eval_ds),
                 dump_path=args.dump_preds)
    report_drops()
    if ARCH == "conv":
        print("header export: DEFERRED for conv models "
              "(no snn_params header written in screening)")
    elif HIDDEN2 > 0:
        print("header export: DEFERRED for --hidden2 (stacked two-layer) models "
              "(no snn_params header written in screening)")
    elif RSNN:
        print("header export: DEFERRED for --rsnn models "
              "(no snn_params header written in screening)")
    elif ALIF:
        print("header export: DEFERRED for --alif models "
              "(no snn_params header written in screening)")
    elif LATE_READOUT:
        print("header export: DEFERRED for --late-readout models "
              "(no snn_params header written in screening)")
    elif FINAL_READOUT:
        print("header export: DEFERRED for --final-readout models "
              "(no snn_params header written in screening)")
    elif WEIGHTED_READOUT:
        print("header export: DEFERRED for --weighted-readout models "
              "(no snn_params header written in screening)")
    elif RCS:
        print("header export: DEFERRED for --rcs models "
              "(no snn_params header written in screening)")
    elif POLARITY_INVERT or TEMPORAL_DRIFT:
        print("header export: DEFERRED for event-augmentation models "
              "(no snn_params header written in screening)")
    elif STOCH_ROUND:
        print("header export: DEFERRED for --stoch-round models "
              "(needs an RNG instruction on chip)")
    elif LTC:
        print("header export: DEFERRED for --ltc models "
              "(needs per-neuron decay parameters)")
    elif BETA_MIX > 0:
        print("header export: DEFERRED for --beta-mix models "
              "(needs per-neuron decay parameters)")
    elif RESET_ZERO:
        print("header export: DEFERRED for --reset-mode zero models "
              "(the firmware runtime uses reset by subtraction)")
    elif V_BITS == 20:
        print("header export: DEFERRED for --v-bits 20 models "
              "(needs the HWPE guard-bit datapath)")
    elif V_BITS == 32:
        print("header export: DEFERRED for --v-bits 32 models "
              "(needs a 32-bit membrane datapath)")
    else:
        print(f"header constants: N_IN={N_IN} N_HID={N_HID} N_OUT={N_OUT} "
              f"BITMAP_WORDS={(N_IN + 31) // 32} pool={POOL}")
        write_header(params, f"snn_params{suffix}.h")
        write_header_compat(params, f"snn_params_compat{suffix}.h")
