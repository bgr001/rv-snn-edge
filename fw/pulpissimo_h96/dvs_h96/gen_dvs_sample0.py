#!/usr/bin/env python3
"""Extract DVS Gesture Sample 0 (256 steps) + L2-placed h96 weights for PULPissimo 320 KB L2."""
import re
from pathlib import Path

SRC = Path("/Users/kaankarabiyik/.gemini/antigravity/brain/3e7f19bd-151f-4597-a4dd-6f02eb899817/scratch/dvs_test")
DST = Path("/Users/kaankarabiyik/.gemini/antigravity/brain/3e7f19bd-151f-4597-a4dd-6f02eb899817/scratch/pulp_dvs_h96")
DST.mkdir(parents=True, exist_ok=True)

# 1. Copy snn_params.h placing W1 and W2 in .l2_intl_ro (256 KB Interleaved L2)
params_txt = (SRC / "snn_params.h").read_text()
params_txt = params_txt.replace(
    "static const int8_t W1[196608] __attribute__((aligned(4)))",
    'static const int8_t W1[196608] __attribute__((section(".l2_intl_ro"), aligned(16)))',
)
params_txt = params_txt.replace(
    "static const int8_t W2[1152] __attribute__((aligned(4)))",
    'static const int8_t W2[1152] __attribute__((section(".l2_intl_ro"), aligned(16)))',
)
(DST / "snn_params_l2.h").write_text(params_txt)

# 2. Extract Sample 0 from snn_dvs_vectors.h
lines = (SRC / "snn_dvs_vectors.h").read_text().splitlines()

def parse_ints(line):
    m = re.search(r"\{(.*)\}", line)
    return [int(x) for x in m.group(1).split(",") if x.strip()]

nm_start = parse_ints(lines[4])
nm_step = parse_ints(lines[5])
nm_off = parse_ints(lines[6])
nm_events = parse_ints(lines[7])
nm_label = parse_ints(lines[8])

s0, s1 = nm_start[0], nm_start[1] # 0..256
n_steps = s1 - s0
ev0, ev1 = nm_off[s0], nm_off[s1]
s0_steps = nm_step[s0:s1]
s0_off = [nm_off[i] - ev0 for i in range(s0, s1 + 1)]
s0_events = nm_events[ev0:ev1]

# Final step (index s1-1 = 255) golden V1, V2, COUNTS
v1_final_line = lines[9 + (s1 - 1)]
v2_final_line = lines[2825 + (s1 - 1)]
cnt_final_line = lines[5641 + (s1 - 1)]
v1_final = parse_ints(v1_final_line)
v2_final = parse_ints(v2_final_line)
cnt_final = parse_ints(cnt_final_line)
nm_pred = parse_ints(lines[8457])
pred_s0 = nm_pred[s0:s1]

assert len(v1_final) == 96, len(v1_final)
assert len(v2_final) == 12, len(v2_final)
assert len(cnt_final) == 11, len(cnt_final)
assert len(pred_s0) == n_steps, len(pred_s0)

out = []
out.append("#pragma once")
out.append("#include <stdint.h>")
out.append(f"#define DVS0_STEPS {n_steps}")
out.append(f"#define DVS0_N_EVENTS {len(s0_events)}")
out.append(f"#define DVS0_LABEL {nm_label[0]}")
out.append(f"static const uint16_t DVS0_STEP[{n_steps}] = {{{','.join(map(str, s0_steps))}}};")
out.append(f"static const uint32_t DVS0_OFF[{n_steps + 1}] = {{{','.join(map(str, s0_off))}}};")
out.append(f'static const uint16_t DVS0_EVENTS[{len(s0_events)}] __attribute__((section(".l2_intl_ro"), aligned(4))) = {{{",".join(map(str, s0_events))}}};')
out.append(f"static const int16_t DVS0_FINAL_V1[96] = {{{','.join(map(str, v1_final))}}};")
out.append(f"static const int16_t DVS0_FINAL_V2[12] = {{{','.join(map(str, v2_final))}}};")
out.append(f"static const uint16_t DVS0_FINAL_COUNTS[11] = {{{','.join(map(str, cnt_final))}}};")
out.append(f"static const uint8_t DVS0_FINAL_PRED = {pred_s0[-1]};")
(DST / "dvs_sample0.h").write_text("\n".join(out) + "\n")
print(f"Generated dvs_sample0.h: {n_steps} steps, {len(s0_events)} events ({len(s0_events)*2} B), label={nm_label[0]}, pred={pred_s0[-1]}, counts={cnt_final}")
