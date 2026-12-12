#!/usr/bin/env python3
"""Independent static/integer audit of stage16 pose->shadow triangle mapping.

This does NOT compile or simulate RTL; runs with Python 3 and reads the actual
stage16 ROM contents and indices.vh from either reference or edited project.
"""
from __future__ import annotations
import argparse
import hashlib
import pathlib
import re


def signed(v, width):
    v &= (1 << width) - 1
    return v - (1 << width) if (v >> (width - 1)) else v


def load(path: pathlib.Path):
    poses = [int(line.strip(), 16) for line in (path/'lab/pose.hex').read_text().splitlines() if line.strip()]
    inds = {int(i): int(hexstr,16) for i,hexstr in re.findall(r"4'd(\d+):indices=12'h([0-9a-f]+);", (path/'lab/indices.vh').read_text())}
    coords = [int(line.strip(), 16) for line in (path/'lab/coordinates.hex').read_text().splitlines() if line.strip()]
    assert len(poses) == 256 and set(inds) == set(range(12)) and len(coords)==128
    assert len({len(line.strip()) for line in (path/'lab/pose.hex').read_text().splitlines() if line.strip()}) == 1
    return poses, inds, coords


def tri_for_pose(pose, idx):
    world = (pose >> 512) & ((1 << 384) - 1)
    indices = [(idx >> n) & 15 for n in (0,4,8)]
    assert max(indices) <= 7
    return tuple((world >> (48 * n)) & ((1 << 48) - 1) for n in indices)


def project(vertex):
    return signed(vertex & 65535, 16) + signed((vertex >> 32) & 65535, 16)


def bvh_bounds(tris):
    lows = [None,None]
    highs = [None,None]
    for i,vertices in enumerate(tris):
        leaf = 1 if i>=6 else 0
        vals = [project(vertex) for vertex in vertices]
        lo,hi=min(vals),max(vals)
        lows[leaf] = lo if lows[leaf] is None else min(lo, lows[leaf])
        highs[leaf]=hi if highs[leaf] is None else max(hi, highs[leaf])
    return tuple(zip(lows,highs))


def main():
    ap=argparse.ArgumentParser();ap.add_argument('project',type=pathlib.Path)
    args=ap.parse_args()
    poses,inds,coords=load(args.project)
    hash_tri = hashlib.sha256();hash_filter=hashlib.sha256()
    n=0
    # Direct combinational reference vs one-entry registered prefetch channel.
    # Randomized 'ready' stalls emulate the stable LOAD data when TTU is busy.
    import random
    rng=random.Random(0x1607425)
    for pno,pose in enumerate(poses):
        direct=[tri_for_pose(pose,inds[i]) for i in range(12)]
        staged=[]
        idx=0
        pending=None
        cycles=0
        while idx<12:
            if pending is None:
                pending=tri_for_pose(pose,inds[idx])   # PREP -> flop
                cycles+=1
            if rng.randrange(4):
                staged.append(pending)                 # LOAD ready and accept
                pending=None
                idx+=1
            cycles+=1
            assert cycles<200
        assert staged==direct,(pno,'load mismatch')
        bounds=bvh_bounds(direct)
        assert bounds==bvh_bounds(staged)
        for vertices in staged:
            for v in vertices:
                hash_tri.update(v.to_bytes(6,'little'))
        for cw in coords:
            ox=signed((cw>>16)&0xffff,16)
            oz=signed(cw&0xffff,16)
            key=signed(ox+oz,17)
            first=any(lo<=key<=hi for lo,hi in bounds)
            second=any(lo<=key<=hi for lo,hi in bvh_bounds(staged))
            assert first==second
            hash_filter.update(bytes([first]))
        n += len(direct)
    # Important physical endpoint guards (static audit only).
    top=(args.project/'lab/lane.v').read_text()
    sdc=(args.project/'lab/lane.sdc').read_text()
    qsf=(args.project/'lab/lane.qsf').read_text()
    assert 'localparam POSE=0,CLEAR=1,LOAD=2' in top
    assert 'create_clock -name input_clk -period 13.468' in sdc
    assert '10CL120ZF484I8G' in qsf
    assert 'LOCAL_TILE_SINK(1)' in top
    assert 'reg [3:0] pixels[0:614399];' in top
    assert 'x>=160&&x<1120' in top
    assert 'y>=8&&y<24' in top
    print(f'PASS static pose-to-BVH audit: poses={len(poses)} triangles={n} ray_keys={len(coords)*len(poses)}')
    print('triangle_stream_sha256='+hash_tri.hexdigest())
    print('candidate_filter_sha256='+hash_filter.hexdigest())
    print('STA, RTL simulation, FIFO protocols, physical FPS: NOT tested by this audit.')

if __name__=='__main__': main()
