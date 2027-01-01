#!/usr/bin/env python3
"""Replay the two local fixtures. No Python dependencies. Requires c++, ffmpeg and ffprobe."""
import argparse
import json
import math
from pathlib import Path
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
# Source range is exclusive at the end. Coordinates include the Live Photo clean-aperture margins.
CLIPS = {
    'rex': ('IMG_8212', 7, 60, '856:190:580:1250', 200),
    'china': ('IMG_8274', 0, 66, '1536:406:288:490', 260),
}
# Probes in the exported score strip, independent of the tracker's feature selection.
# Left, far, right, near. Empty leading positions and the green player index are excluded.
PROBES = {
    'rex': [([49,114,178,242],83,13,25), ([408,472,535,599],37,13,22),
            ([766,829,892,955],82,13,25), ([356,457,558,659],145,18,31)],
    'china': [([100,150,200],215,14,28), ([456,505,554],65,14,28),
              ([828,878,927],214,14,28), ([510,559],215,14,28)],
}
DIGITS = {''.join(sorted(segments)): str(i) for i, segments in enumerate(
    ['abcdef','bc','abged','abgcd','fgbc','afgcd','afgecd','abc','abcdefg','abcdfg'])}


def read_digits(rgb, kind):
    china = kind == 'china'
    text = ''
    for xs, y, w, h in PROBES[kind]:
        for x in xs:
            lit = ''
            for segment, (u, v) in zip('abcdefg', [(0,-1),(1,-.5),(1,.5),(0,1),(-1,.5),(-1,-.5),(0,0)]):
                cx = round(x + u*w - v*h*(.065 if china else .12))
                cy = round(y + v*h)
                level = 0
                for j in range(cy-2, cy+3):
                    for i in range(cx-2, cx+3):
                        k = 3*(1000*j+i)
                        r, g, b = rgb[k:k+3]
                        level += r - (b if china else (g+b)/2)
                if level/25 > (90 if china else 45):
                    lit += segment
            text += DIGITS.get(lit, '?')
    return text


def centroid(rgb, kind):
    # White printed 百 or 選手, never the blinking segments.
    x, y, radius = (697,184,14) if kind == 'rex' else (355,152,19)
    sx = sy = total = 0
    for j in range(y-radius,y+radius):
        for i in range(x-radius,x+radius):
            k = 3*(1000*j+i)
            weight = max(0, min(rgb[k:k+3])-110)
            sx += i*weight
            sy += j*weight
            total += weight
    return sx/total, sy/total


def pts(path):
    info = subprocess.check_output(['ffprobe','-v','error','-select_streams','v:0','-show_entries',
                                    'frame=best_effort_timestamp_time','-of','json',path])
    return [round(float(f['best_effort_timestamp_time'])*600) for f in json.loads(info)['frames']]


def export(path, video, height, times):
    # Both Live Photos have a 600 Hz time base, including dropped/long frames.
    expr = '20*N'
    for i in range(1, len(times)):
        delta = times[i]-times[i-1]-20
        if delta:
            expr += f'+({delta})*gte(N\\,{i})'
    subprocess.run(['ffmpeg','-n','-v','error','-f','rawvideo','-pixel_format','rgb24','-framerate','30',
                    '-video_size',f'1000x{height}','-i',path,'-vf',
                    'scale=out_color_matrix=bt709,format=yuv420p,settb=1/600,setpts='+expr,
                    '-c:v','libx264','-crf','11','-preset','fast','-bf','0','-colorspace','bt709',
                    '-color_primaries','bt709','-color_trc','bt709','-enc_time_base','1:600',
                    '-fps_mode','vfr','-video_track_timescale','600','-movflags','+faststart',video], check=True)
    if pts(video) != [t-times[0] for t in times]:
        raise ValueError(f'Timestamp mismatch in {video}')


def process(kind, movie, tmp, aligned, fused, skip=()):
    stem, first, end, crop, height = CLIPS[kind]
    filters = f'trim=start_frame={first}:end_frame={end},crop={crop}'
    if skip:
        filters += ',select=not(' + '+'.join(f'eq(n\\,{i})' for i in skip) + ')'
    args = ['ffmpeg','-v','error','-apply_cropping','none','-i',movie,'-vf', filters,
            '-pix_fmt','rgba','-fps_mode','passthrough','-f','rawvideo','pipe:1']
    with subprocess.Popen(args, stdout=subprocess.PIPE) as decoder:
        log = subprocess.check_output([tmp/'replay', kind, aligned, fused], stdin=decoder.stdout, text=True)
        decoder.stdout.close()
        if decoder.wait():
            raise RuntimeError('Decoding failed')
    entries = [row.split() for row in log.splitlines()]
    if len(entries) != end-first-len(skip):
        raise AssertionError(f'{stem}: unexpected frame count {len(entries)}')
    return entries


def replay(kind, src, output, tmp):
    stem, first, end, _, height = CLIPS[kind]
    movie = src / (stem+'.MOV')
    times = pts(movie)[first:end]
    aligned, fused = tmp/'aligned.rgb', tmp/'fused.rgb'
    entries = process(kind, movie, tmp, aligned, fused)
    live = [int(row[1]) for row in entries]
    # The CHECK edge is an expectation only. It is never passed to the native code.
    expected = ['0334021203690080']*31 + ['0334021703690080']*22 if kind == 'rex' else ['15113027048']*66
    if [i for i,c in enumerate(live) if c<=1] != ([0,31] if kind=='rex' else [0]):
        raise AssertionError(f'Unexpected reference resets: {live}')
    paths = [(aligned, 'stabilized'), (fused, 'deflickered')]
    for path, tag in paths:
        centers, readings = [], []
        with path.open('rb') as frames:
            for i in range(len(expected)):
                frame = frames.read(1000*height*3)
                centers.append(centroid(frame,kind))
                readings.append(read_digits(frame,kind))
        ready = [i for i,n in enumerate(live) if n==13]
        failures = [(i, readings[i]) for i in ready if readings[i]!=expected[i]]
        rms = math.hypot(*(statistics.pstdev(z) for z in zip(*centers)))
        print(f'{stem} {tag}: marker RMS {rms:.2f}px, all four correct after warm-up '
              f'{len(ready)-len(failures)}/{len(ready)}')
        if tag == 'deflickered' and (failures or rms > 1.5):
            raise AssertionError(f'Mismatched frames: {failures}, RMS: {rms}')
        if tag == 'stabilized' and kind == 'china':
            # Re-run the original frames without a single fully readable display.
            skip = [i for i,s in enumerate(readings) if '?' not in s]
            partial = tmp/'partial.rgb'
            subset = process(kind, movie, tmp, tmp/'partial-aligned.rgb', partial, skip)
            with partial.open('rb') as frames:
                results = [read_digits(frames.read(1000*height*3), kind) for _ in subset]
            if not skip or len(results) < 13 or any(s != expected[0] for s in results[12:]):
                raise AssertionError(f'Incomplete-only replay failed: {results}')
            print(f'{stem} incomplete-only: excluded {len(skip)}, verified {len(results)-12} after warm-up')
    print('Mean processing time %.2f ms/frame (C++ only)' % statistics.mean(float(row[2]) for row in entries))
    for path, tag in paths:
        export(path, output/f'{stem}-score-cpp-{tag}.mp4', height, times)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--table', choices=CLIPS)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        subprocess.run(['c++','-std=c++17','-O3','-I',ROOT/'shared/score',ROOT/'shared/score/ScorePanel.cpp',
                        ROOT/'tools/score-scan/replay.cpp','-o',tmp/'replay'],check=True)
        for name in ([args.table] if args.table else CLIPS):
            replay(name, args.source, args.output, tmp)
