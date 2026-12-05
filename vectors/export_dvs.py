#!/usr/bin/env python3
"""Export a small DVS Gesture test subset as C vectors for the core harness."""
import argparse
import glob
import json
import re
from pathlib import Path
import numpy as np

def define(text, name):
    return int(re.search(r'^#define\s+' + name + r'\s+(\d+)', text, re.M)[1])

def array(text, name):
    body = re.search(r'\b' + name + r'\s*\[[^;=]*=\s*\{(.*?)\};', text, re.S)[1]
    return list(map(int, re.findall(r'-?\d+', body)))

def unpack(packed, width):
    perm = (0, 2, 1, 3)
    return [[packed[start + (j // 4) * 4 + perm[j % 4]] for j in range(width)]
            for start in range(0, len(packed), width)]

class Model:
    def __init__(self, text, v_bits=16):
        self.v_bits = v_bits
        self.ni, self.nh, self.no, self.pad = [define(text, n) for n in
            ('N_IN', 'N_HID', 'N_OUT', 'N_OUT_PAD')]
        self.th1, self.th2 = define(text, 'TH1'), define(text, 'TH2')
        self.beta = array(text, 'BETA_POW')
        self.w1 = unpack(array(text, 'W1'), self.nh)
        self.w2 = unpack(array(text, 'W2'), self.pad)
        if self.v_bits == 32:
            # The C runtime and the RTL both shift the Q15 table into Q31, so
            # derive the wide table from the same entries instead of a float power.
            self.beta31 = [max(0, b) << 16 for b in self.beta]

    def decay(self, v, n):
        if n == 0:
            return v[:]
        if self.v_bits == 32:
            if n >= len(self.beta31) or self.beta31[n] == 0:
                return [0] * len(v)
            return [(x * self.beta31[n] + (1 << 30)) >> 31 for x in v]
        if n >= len(self.beta) or self.beta[n] == 0:
            return [0] * len(v)
        return [(x * self.beta[n] + 16384) // 32768 for x in v]

    def layer(self, v, idx, weights, th, real=None):
        """Accumulate one layer.

        Lanes at index >= real are padding: they are accumulated and clamped but
        never thresholded, fired or reset. The RTL behaves the same way.
        """
        if real is None:
            real = len(v)
        sums = [x + sum(weights[i][j] for i in idx) for j, x in enumerate(v)]
        if self.v_bits == 32:
            lo, hi = -(1 << 31), (1 << 31) - 1
        else:
            lo, hi = -32768, 32767
        clamped = [max(lo, min(hi, x)) for x in sums]
        spikes = [j for j, x in enumerate(clamped) if j < real and x > th]
        updated = [x - th if j < real and x > th else x
                   for j, x in enumerate(clamped)]
        return updated, spikes

    def bump(self, counts, j):
        """Count a real output spike, saturating at the 8-bit limit."""
        if j < self.no and counts[j] < 255:
            counts[j] += 1

def emit(name, values, ctype):
    if values and isinstance(values[0], list):
        dims = f'[{len(values)}][{len(values[0])}]'
        body = ',\n'.join('{' + ','.join(map(str, row)) + '}' for row in values)
    else:
        dims = f'[{len(values)}]'
        body = ','.join(map(str, values))
    return f'static const {ctype} {name}{dims} = {{{body}}};\n'

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default='test_dvs_s8_w2000_tb')
    ap.add_argument('--header', default='snn_params.h')
    ap.add_argument('--output', default='snn_dvs_vectors.h')
    ap.add_argument('--samples', type=int, default=11)
    ap.add_argument('--v-bits', type=int, choices=(16, 32), default=16)
    args = ap.parse_args()
    # Imported here so the module (and the replay tool) can be used on hosts
    # without h5py when only an already exported header is available.
    import h5py
    model = Model(Path(args.header).read_text(), args.v_bits)
    if (model.ni, model.nh, model.no, model.pad) != (2048, 96, 11, 12):
        raise ValueError('Expected the shipped h96 DVS header')

    files = sorted(glob.glob(str(Path(args.cache) / '*.hdf5')))
    by_label = {}
    for path in files:
        with h5py.File(path, 'r') as f:
            label = int(f['target/0'][()])
        by_label.setdefault(label, path)
    selected = [by_label[k] for k in sorted(by_label)[:args.samples]]
    if len(selected) != args.samples:
        raise SystemExit(
            f'Requested {args.samples} samples but selected {len(selected)} '
            f'from {len(files)} recordings')

    starts, steps, offsets, events = [0], [], [0], []
    labels, v1s, v2s, counts, preds = [], [], [], [], []
    for path in selected:
        with h5py.File(path, 'r') as f:
            label = int(f['target/0'][()])
            frames = list(f['data']['0'][()])
        v1, v2, cnt = [0] * model.nh, [0] * model.pad, [0] * model.no
        last = 0
        for t, frame in enumerate(frames):
            ys, xs = np.nonzero(frame[0] > 0)
            yn, xn = np.nonzero(frame[1] > 0)
            # Keep every recorded coordinate, including duplicates. The golden
            # model deduplicates exactly as the C bitmap does, so the expected
            # state is unchanged while the replay exercises in-step dedup.
            coords = [(int(p), int(y), int(x))
                      for p, yy, xx in ((0, ys, xs), (1, yn, xn))
                      for y, x in zip(yy, xx)]
            idx = sorted({p * 1024 + y * 32 + x for p, y, x in coords})
            if not idx:
                continue
            gap = t - last
            last = t
            v1 = model.decay(v1, gap)
            v2 = model.decay(v2, gap)
            v1, fired = model.layer(v1, idx, model.w1, model.th1)
            # Only the real output lanes are thresholded; lane 11 is padding.
            v2, spikes = model.layer(v2, fired, model.w2, model.th2, model.no)
            for j in spikes:
                # The hardware output counter is 8 bits and saturates at 255.
                model.bump(cnt, j)
            steps.append(t)
            for p, y, x in coords:
                events.append(int(x | (y << 6) | (p << 12)))
            offsets.append(len(events))
            v1s.append(v1[:]); v2s.append(v2[:]); counts.append(cnt[:])
            preds.append(max(range(model.no), key=lambda j: cnt[j]))
        starts.append(len(steps))
        labels.append(label)
        print(f'{Path(path).name}: label={label} active={len(steps)-starts[-2]} events={offsets[-1]-offsets[starts[-2]]}')

    if not steps:
        raise SystemExit('The selected recordings produced no active steps')
    empty = [i for i in range(len(labels)) if starts[i] == starts[i + 1]]
    if empty:
        raise SystemExit(
            f'Recordings at positions {empty} produced no active steps')

    header = f'// Recorded DVS Gesture test subset; generated by export_dvs.py with {args.v_bits}-bit V.\n#pragma once\n#include <stdint.h>\n'
    header += f'#define NM_SAMPLES {len(labels)}\n'
    for name, values, ctype in [
        ('NM_START', starts, 'uint32_t'), ('NM_STEP', steps, 'uint32_t'),
        ('NM_OFF', offsets, 'uint32_t'), ('NM_EVENTS', events, 'uint16_t'),
        ('NM_LABEL', labels, 'uint8_t'), ('NM_V1', v1s, 'int32_t' if args.v_bits == 32 else 'int16_t'),
        ('NM_V2', v2s, 'int32_t' if args.v_bits == 32 else 'int16_t'), ('NM_COUNTS', counts, 'uint16_t'),
        ('NM_PRED', preds, 'uint8_t')]:
        header += emit(name, values, ctype)
    Path(args.output).write_text(header)
    print(f'Exported {len(labels)} recordings, {len(steps)} active steps, {len(events)} events.')

if __name__ == '__main__':
    main()
