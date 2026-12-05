#!/usr/bin/env python3
"""Export official recorded events and integer-reference states for C inference.
No training packages required. Uses the supplied quantized snn_params.h directly.
Framing matches train_snn.py's default Tonic ToFrame + binarize configuration:
7.8125 ms windows from the first event, no overlap, exclude incomplete final bin.
"""
import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent

def parse_events(content):
    if len(content)%5: raise ValueError('N-MNIST file length must be divisible by five')
    result = []
    overflow = 0
    for offset in range(0,len(content),5):
        x,y,flags,hi,lo = content[offset:offset+5]
        if y == 240:
            overflow += 8192
            continue
        timestamp = ((flags & 127)<<16) | (hi<<8) | lo
        timestamp += overflow
        polarity = flags>>7
        if not (x<34 and y<34): raise ValueError('Pixel outside 34x34 sensor')
        result.append((timestamp,polarity,y,x))
    if not result: raise ValueError('Empty recording')
    if any(a[0]>b[0] for a,b in zip(result,result[1:])): raise ValueError('Unsorted timestamps')
    return result

class IntegerReference:
    def __init__(self, text):
        def define(name):
            return int(re.search(r'^#define\s+'+name+r'\s+(\d+)',text,re.M)[1])
        def array(name):
            body = re.search(r'\b'+name+r'\s*\[[^;=]*=\s*\{(.*?)\};',text,re.S)[1]
            return list(map(int,re.findall(r'-?\d+',body)))
        self.ni,self.nh,self.no,self.pad = [define(n) for n in ('N_IN','N_HID','N_OUT','N_OUT_PAD')]
        if (self.ni,self.nh,self.no,self.pad)!=(2312,64,10,12): raise ValueError('Unexpected model dimensions')
        self.th1,self.th2,self.shift = [define(n) for n in ('TH1','TH2','STEP_SHIFT')]
        self.beta = array('BETA_POW')
        def unpack(name,width):
            packed=array(name)
            return [[packed[start+(j//4)*4+(0,2,1,3)[j%4]] for j in range(width)]
                    for start in range(0,len(packed),width)]
        self.w1,self.w2=unpack('W1',self.nh),unpack('W2',self.pad)
    def decay(self,voltage,gap):
        if gap==0: return voltage[:]
        if gap>=len(self.beta): return [0]*len(voltage)
        return [(v*self.beta[gap]+16384)//32768 for v in voltage]
    def layer(self,voltage,indices,weights,threshold,real=None):
        """Accumulate one layer; padding lanes are never thresholded or reset."""
        if real is None:
            real=len(voltage)
        sums=[v+sum(weights[i][j] for i in indices) for j,v in enumerate(voltage)]
        clamped=[max(-32768,min(32767,v)) for v in sums]
        spikes=[j for j,v in enumerate(clamped) if j<real and v>threshold]
        updated=[v-threshold if j<real and v>threshold else v
                 for j,v in enumerate(clamped)]
        return updated,spikes,max(map(abs,sums),default=0)

def frame_events(events,shift):
    # Exact rational arithmetic for 2^STEP_SHIFT / 32768 seconds in microseconds.
    # With shift=8, window = 15625/2 microseconds. Tonic drops the last partial bin.
    numerator=(1<<shift)*1000000
    denominator=32768
    origin=events[0][0]
    frame_count=max(((events[-1][0]-origin)*denominator)//numerator,1)
    frames=defaultdict(list)
    for timestamp,polarity,y,x in events:
        step=((timestamp-origin)*denominator)//numerator
        if step<frame_count:
            frames[step].append((polarity,y,x))
    return frame_count,dict(sorted(frames.items()))

def emit(name,values,ctype):
    if isinstance(values[0],list):
        dimensions=f'[{len(values)}][{len(values[0])}]'
        body=',\n'.join('{'+','.join(map(str,row))+'}' for row in values)
    else:
        dimensions=f'[{len(values)}]'
        body=','.join(map(str,values))
    return f'static const {ctype} {name}{dimensions} = {{{body}}};\n'

def export():
    data=HERE/'data/nmnist'
    manifest=json.loads((data/'manifest.json').read_text())
    parameter_text=(HERE/'snn_params.h').read_text()
    model=IntegerReference(parameter_text)
    starts,steps,offsets,packed_events=[0],[],[0],[]
    hidden_states,output_states,count_states,predictions=[],[],[],[]
    labels,recordings=[],[]
    for record in manifest['records']:
        path=data/record['member']
        content=path.read_bytes()
        if hashlib.sha256(content).hexdigest()!=record['sha256']: raise ValueError('Recording hash mismatch')
        events=parse_events(content)
        frame_count,frames=frame_events(events,model.shift)
        hidden=[0]*model.nh
        output=[0]*model.pad
        counts=[0]*model.no
        last=0
        unsafe_hidden=0
        max_raw_voltage=0
        max_voltage=0
        unique_total=0
        for step,frame in frames.items():
            active=sorted({polarity*34*34+y*34+x for polarity,y,x in frame})
            unique_total+=len(active)
            gap=step-last
            last=step
            hidden=model.decay(hidden,gap)
            output=model.decay(output,gap)
            if any(v-128*len(active)<-32768 or v+127*len(active)>32767 for v in hidden):
                unsafe_hidden+=1
            hidden,fired,peak1=model.layer(hidden,active,model.w1,model.th1)
            output,spikes,peak2=model.layer(output,fired,model.w2,model.th2,model.no)
            for j in spikes:
                # The hardware output counter is 8 bits and saturates at 255.
                if j<model.no and counts[j]<255:
                    counts[j]+=1
            max_raw_voltage=max(max_raw_voltage,peak1,peak2)
            max_voltage=max(max_voltage,max(map(abs,hidden)),max(map(abs,output)))
            steps.append(step)
            packed_events.extend(x|(y<<6)|(polarity<<12) for polarity,y,x in frame)
            offsets.append(len(packed_events))
            hidden_states.append(hidden[:]);output_states.append(output[:]);count_states.append(counts[:])
            predictions.append(max(range(model.no),key=lambda j:counts[j]))
        starts.append(len(steps))
        labels.append(record['label'])
        info=dict(member=record['member'],label=record['label'],prediction=predictions[-1],
                  raw_events=len(events),exported_events=offsets[-1]-offsets[starts[-2]],
                  unique_inputs_total=unique_total,frame_count=frame_count,active_steps=len(frames),
                  hidden_guard_fallback_steps=unsafe_hidden,max_abs_preclamp_sum=max_raw_voltage,
                  max_abs_postreset_voltage=max_voltage,sha256=record['sha256'])
        recordings.append(info)
        print(f"{info['member']}: label={info['label']} pred={info['prediction']} "
              f"events={info['exported_events']} active={info['active_steps']} "
              f"hidden guard fallback={unsafe_hidden}",flush=True)
    if not packed_events: raise ValueError('No events to export')
    header='// Recorded N-MNIST test subset; generated by export_nmnist.py.\n#pragma once\n#include <stdint.h>\n'
    header+=f'#define NM_SAMPLES {len(recordings)}\n'
    for name,values,ctype in [
        ('NM_START',starts,'uint32_t'),('NM_STEP',steps,'uint32_t'),('NM_OFF',offsets,'uint32_t'),
        ('NM_EVENTS',packed_events,'uint16_t'),('NM_LABEL',labels,'uint8_t'),
        ('NM_V1',hidden_states,'int16_t'),('NM_V2',output_states,'int16_t'),
        ('NM_COUNTS',count_states,'uint16_t'),('NM_PRED',predictions,'uint8_t')]:
        header+=emit(name,values,ctype)
    (HERE/'snn_nmnist_vectors.h').write_text(header)
    result=dict(dataset='N-MNIST test subset',selection=manifest['selection'],
                model='Supplied snn_params.h integer weights; checkpoint not retrained or re-exported',
                snn_params_sha256=hashlib.sha256(parameter_text.encode()).hexdigest(),
                preprocessing=dict(time_window_us=(1<<model.shift)*1000000/32768,
                    origin='first event timestamp',include_incomplete=False,both_polarities=True,
                    first_saccade_only=False,stabilize=False,
                    duplicate_handling='Raw duplicates retained for C; the C bitmap and the Python reference both deduplicate within a frame'),
                reference='Independent event-driven integer model, matching train_snn.py run_event semantics',
                training_metadata_limit='Original training flags were not supplied; preprocessing uses current script defaults.',
                source_url=manifest['url'],recordings=recordings,
                classification_correct=sum(r['label']==r['prediction'] for r in recordings))
    (HERE/'nmnist_manifest.json').write_text(json.dumps(result,indent=2)+'\n')
    print(f'Exported {len(recordings)} recordings, {len(steps)} active steps, {len(packed_events)} events.')

if __name__ == '__main__': export()
