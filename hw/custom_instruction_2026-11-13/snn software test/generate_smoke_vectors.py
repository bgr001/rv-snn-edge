#!/usr/bin/env python3
"""Generate synthetic tests from the supplied weights using a Python reference.
No downloads/training; these are NOT N-MNIST accuracy samples. Semantics follow
train_snn.py: wide sums, one saturation per layer, event-driven decay.
"""
from pathlib import Path
import hashlib
import random
import re
HERE = Path(__file__).resolve().parent

def generate(output):
    text = (HERE / 'snn_params.h').read_text()
    def define(name):
        return int(re.search(r'^#define\s+' + name + r'\s+(\d+)', text, re.M)[1])
    def array(name):
        body = re.search(r'\b' + name + r'\s*\[[^;=]*=\s*\{(.*?)\};', text, re.S)[1]
        return [int(x) for x in re.findall(r'-?\d+', body)]
    ni, nh, no, pad = [define(n) for n in ('N_IN', 'N_HID', 'N_OUT', 'N_OUT_PAD')]
    th1, th2 = define('TH1'), define('TH2')
    beta = array('BETA_POW')
    assert (ni, nh, no, pad) == (2312, 64, 10, 12)
    def unpack(name, width):
        flat = array(name)
        rows = []
        for start in range(0, len(flat), width):
            row = flat[start:start+width]
            rows.append([row[(j//4)*4 + (0,2,1,3)[j%4]] for j in range(width)])
        return rows
    w1, w2 = unpack('W1', nh), unpack('W2', pad)
    def decay(v, gap):
        if gap == 0: return v[:]
        if gap >= len(beta): return [0]*len(v)
        return [(x*beta[gap]+16384)//32768 for x in v]
    def layer(v, currents, threshold):
        raw = [max(-32768, min(32767, a+b)) for a,b in zip(v,currents)]
        spikes = [j for j,x in enumerate(raw) if x > threshold]
        return [x-threshold if x > threshold else x for x in raw], spikes
    def pack(i):
        polarity, pixel = divmod(i,34*34)
        y,x = divmod(pixel,34)
        return x | (y<<6) | (polarity<<12)
    sparse = random.Random(401).sample(range(ni),96)
    dense = list(range(ni))
    schedules = [
        [(0,[0,33,34,1155,1156,2311]), (1,sparse), (4,sparse[:20]),
         (88,[1156,2311]), (89,sparse)],
        [(0,sparse+sparse[:48]), (1,sparse+sparse), (2,[]), (3,sparse[:12]), (90,sparse)],
        [(0,dense), (1,dense), (2,dense), (7,sparse), (91,dense)],
        [(0,dense), (1,sparse), (85,dense)],
    ]
    starts, steps, offsets, events = [0], [], [0], []
    initial1, initial2, out1, out2, counts_trace, predictions = [], [], [], [], [], []
    for case,schedule in enumerate(schedules):
        v1 = [32760 if j%2 == 0 else -32760 for j in range(nh)] if case == 3 else [0]*nh
        v2 = [32760 if j%2 == 0 else -32760 for j in range(no)] if case == 3 else [0]*no
        initial1.append(v1[:]); initial2.append(v2[:])
        counts, last = [0]*no, 0
        for step,indices in schedule:
            if not indices: continue  # event-driven model skips silent steps
            gap, last = step-last, step
            active = set(indices)
            v1,hidden = layer(decay(v1,gap), [sum(w1[i][j] for i in active) for j in range(nh)], th1)
            v2,fired = layer(decay(v2,gap), [sum(w2[i][j] for i in hidden) for j in range(no)], th2)
            for j in fired: counts[j] += 1
            steps.append(step); events.extend(pack(i) for i in indices); offsets.append(len(events))
            out1.append(v1[:]); out2.append(v2[:]); counts_trace.append(counts[:])
            predictions.append(max(range(no),key=lambda j:counts[j]))
        starts.append(len(steps))
    def emit(name,values,ctype):
        if isinstance(values[0],list):
            size = f'[{len(values)}][{len(values[0])}]'
            body = ',\n'.join('{' + ','.join(map(str,row)) + '}' for row in values)
        else:
            size,body = f'[{len(values)}]', ','.join(map(str,values))
        return f'static const {ctype} {name}{size} = {{{body}}};\n'
    result = '// Synthetic inputs, not N-MNIST accuracy samples. Generated; do not edit.\n'
    result += '// snn_params.h SHA-256: ' + hashlib.sha256(text.encode()).hexdigest() + '\n'
    result += '#pragma once\n#include <stdint.h>\n#define SM_CASES 4\n'
    for name,values,ctype in [
        ('SM_START',starts,'uint32_t'), ('SM_STEP',steps,'uint32_t'),
        ('SM_OFF',offsets,'uint32_t'), ('SM_EVENTS',events,'uint16_t'),
        ('SM_INIT1',initial1,'int16_t'), ('SM_INIT2',initial2,'int16_t'),
        ('SM_V1',out1,'int16_t'), ('SM_V2',out2,'int16_t'),
        ('SM_COUNTS',counts_trace,'uint16_t'), ('SM_PRED',predictions,'uint8_t')]:
        result += emit(name,values,ctype)
    Path(output).write_text(result)
    print(f'Generated {len(schedules)} synthetic cases / {len(steps)} active steps',flush=True)

if __name__ == '__main__':
    generate(HERE / 'snn_smoke_vectors.h')
