#!/usr/bin/env python3
"""Regenerate a DVS vector header from its own event stream.

The raw cache is not needed: the packed NM_EVENTS, NM_STEP, NM_OFF, NM_START
and NM_LABEL arrays are the recorded input, and this tool replays them through
the integer model in export_dvs.Model. That makes the expected states
reproducible from the shipped artefact and lets a semantic change be audited
against the previous header.

Usage:
  replay_dvs.py --input fw/int32/snn_dvs_vectors_int32.h \
                --params fw/int32/snn_params.h --v-bits 32 \
                --output fw/int32/snn_dvs_vectors_int32.h
"""
import argparse
import re
from pathlib import Path

from export_dvs import Model, emit


def define(text, name):
    return int(re.search(r'^#define\s+' + name + r'\s+(\d+)', text, re.M)[1])


def flat(text, name):
    body = re.search(r'\b' + name + r'\s*\[[^;=]*=\s*\{(.*?)\};', text, re.S)[1]
    return [int(x) for x in re.findall(r'-?\d+', body)]


def rows(text, name, count, width):
    values = flat(text, name)
    if len(values) != count * width:
        raise SystemExit(f'{name} has {len(values)} values, expected {count * width}')
    return [values[i * width:(i + 1) * width] for i in range(count)]


def replay(model, start, step, off, event, samples, duplicate=False):
    """Replay every step, optionally duplicating each event first."""
    v1s, v2s, cnts, preds = [], [], [], []
    for s in range(samples):
        v1 = [0] * model.nh
        v2 = [0] * model.pad
        cnt = [0] * model.no
        last = 0
        for k in range(start[s], start[s + 1]):
            raw = event[off[k]:off[k + 1]]
            if duplicate:
                raw = [e for e in raw for _ in range(2)]
            idx = sorted({(e >> 12 & 1) * 1024 + (e >> 6 & 31) * 32 + (e & 31)
                          for e in raw})
            gap = step[k] - last
            last = step[k]
            v1 = model.decay(v1, gap)
            v2 = model.decay(v2, gap)
            if idx:
                v1, fired = model.layer(v1, idx, model.w1, model.th1)
                # Only the real output lanes are thresholded.
                v2, spikes = model.layer(v2, fired, model.w2, model.th2, model.no)
                for j in spikes:
                    model.bump(cnt, j)
            v1s.append(v1[:])
            v2s.append(v2[:])
            cnts.append(cnt[:])
            preds.append(max(range(model.no), key=lambda j: cnt[j]))
    return v1s, v2s, cnts, preds


def model_checks(model):
    """Directed checks for the semantics a recorded header cannot reach."""
    failures = []
    probe = [100, -100] + [0] * (model.no - 2)
    if model.decay(probe, 0) != probe:
        failures.append('zero gap decayed')
    if model.decay([32767], len(model.beta) - 3) != [1]:
        failures.append('decay table ends too early')
    if model.decay([32767], len(model.beta)) != [0]:
        failures.append('decay table does not clear at NMAX')
    pad = model.th2 + 1000
    voltages = [0] * model.pad
    voltages[-1] = pad
    updated, spikes = model.layer(voltages, [], model.w2, model.th2, model.no)
    if updated[-1] != pad or model.pad - 1 in spikes:
        failures.append('padding lane was thresholded')
    counter = [0] * model.no
    counter[0] = 255
    model.bump(counter, 0)
    if counter[0] != 255:
        failures.append('counter passed 255')
    if failures:
        raise SystemExit('model semantics: ' + ', '.join(failures))
    print('model semantics checks: 5 passed')


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--input', required=True, help='header whose event stream is replayed')
    ap.add_argument('--params', required=True, help='model parameter header')
    ap.add_argument('--output', help='destination header; omit to only check')
    ap.add_argument('--v-bits', type=int, choices=(16, 32), required=True)
    args = ap.parse_args()

    source = Path(args.input).read_text()
    model = Model(Path(args.params).read_text(), args.v_bits)

    start = flat(source, 'NM_START')
    step = flat(source, 'NM_STEP')
    off = flat(source, 'NM_OFF')
    event = flat(source, 'NM_EVENTS')
    label = flat(source, 'NM_LABEL')
    samples = define(source, 'NM_SAMPLES')
    if len(start) != samples + 1 or len(label) != samples:
        raise SystemExit('NM_START and NM_LABEL disagree with NM_SAMPLES')

    old_v1 = rows(source, 'NM_V1', len(step), model.nh)
    old_v2 = rows(source, 'NM_V2', len(step), model.pad)
    old_cnt = rows(source, 'NM_COUNTS', len(step), model.no)
    old_pred = flat(source, 'NM_PRED')

    model_checks(model)
    new_v1, new_v2, new_cnt, new_pred = replay(
        model, start, step, off, event, samples)
    # The C bitmap and this model both deduplicate inside a step. Retaining
    # every event twice must therefore leave V1, V2, the counters and the
    # prediction unchanged.
    dup_v1, dup_v2, dup_cnt, dup_pred = replay(
        model, start, step, off, event, samples, duplicate=True)
    for k in range(len(step)):
        if dup_v1[k] != new_v1[k] or dup_v2[k] != new_v2[k]:
            raise SystemExit(f'duplicate events changed the state at step {k}')
        if dup_cnt[k] != new_cnt[k] or dup_pred[k] != new_pred[k]:
            raise SystemExit(f'duplicate events changed the result at step {k}')
    print(f'duplicate-event replay matches over {len(step)} steps')

    mismatches = []
    for k in range(len(step)):
        if new_v1[k] != old_v1[k]:
            mismatches.append(('V1', k))
        # The stored header has the full padded width, so every V2 lane is a
        # required comparison, including the padding lanes. The int32 C
        # harness checks the same width.
        for j in range(model.pad):
            if new_v2[k][j] != old_v2[k][j]:
                mismatches.append(('V2', k, j))
        if new_cnt[k] != old_cnt[k]:
            mismatches.append(('COUNTS', k))
        if new_pred[k] != old_pred[k]:
            mismatches.append(('PRED', k))

    print(f'replayed {len(step)} steps, {len(event)} events, {samples} samples')
    print(f'V2 lanes compared: {model.pad} (padding lanes included)')
    print(f'unexpected mismatches: {len(mismatches)}')
    for item in mismatches[:8]:
        print('  DIFF', item)
    if mismatches:
        raise SystemExit('replay disagrees with the source')

    if args.output:
        header = (f'// Recorded DVS Gesture test subset; generated by export_dvs.py '
                  f'with {args.v_bits}-bit V.\n#pragma once\n#include <stdint.h>\n')
        header += f'#define NM_SAMPLES {samples}\n'
        ctype = 'int32_t' if args.v_bits == 32 else 'int16_t'
        for name, values, kind in [
            ('NM_START', start, 'uint32_t'), ('NM_STEP', step, 'uint32_t'),
            ('NM_OFF', off, 'uint32_t'), ('NM_EVENTS', event, 'uint16_t'),
            ('NM_LABEL', label, 'uint8_t'), ('NM_V1', new_v1, ctype),
            ('NM_V2', new_v2, ctype), ('NM_COUNTS', new_cnt, 'uint16_t'),
            ('NM_PRED', new_pred, 'uint8_t')]:
            header += emit(name, values, kind)
        Path(args.output).write_text(header)
        print(f'wrote {args.output}')


if __name__ == '__main__':
    main()
