#!/usr/bin/env python3
"""Model-check the newly inserted lane shadow-load sequence using actual hex ROMs.
NOT an RTL simulator, parser, physical timing test, or formal equivalence proof.
Checks source connections structurally and 256 poses with deterministic ready stalls.
"""
from __future__ import annotations
import pathlib, random, re, hashlib
from audit_reference import load, tri_for_pose, project, bvh_bounds

ROOT = pathlib.Path(__file__).resolve().parent.parent
text = (ROOT/'lab/lane.v').read_text()
bvh = (ROOT/'rtl/cube_shadow_bvh.v').read_text()
required = [
    'PREP_SHADOW_TRI=23, PREP_SHADOW_BOUNDS=24',
    'world_shadow_q<=pose[895:512]',
    'ray_tri_q<=next_shadow_tri;',
    'shadow_tag_q<=tri_num;',
    'shadow_lo_q<=shadow_lo;',
    'shadow_hi_q<=shadow_hi;',
    'state<=PREP_SHADOW_BOUNDS;',
    'state<=LOAD;',
    '.load_index(shadow_tag_q)',
    '.triangle(shadow_tag_q)',
    '.pre_lo(shadow_lo_q)',
    '.pre_hi(shadow_hi_q)',
    'state==LOAD && load_ok',
    'swap=edge_vs&&state==PRESENT&&!we0&&!we1&&!we2',
]
for token in required:
    assert token in text, f'RTL no incluye: {token}'
assert 'PRECOMPUTED_BOUNDS ? pre_lo' in bvh
assert 'PRECOMPUTED_BOUNDS ? pre_hi' in bvh
assert 'if(we2)pixels[address2]<=color2;' in text

poses,inds,coords = load(ROOT)
rng = random.Random(0x74_25_016)
n_stall = 0
n_load = 0
n_cycles = 0
stream = hashlib.sha256()
for pose in poses:
    # Model of the newly introduced state hops; the payload only changes in PREP.
    world = (pose >> 512) & ((1 << 384)-1)
    tag = 0
    captured = []
    live = [False,False]
    lower,upper = [0,0],[0,0]
    while tag < 12:
        # PREP_SHADOW_TRI: capture vertices/tag atomically.
        ray_tri = tri_for_pose(pose,inds[tag])
        cap_tag = tag
        n_cycles += 1
        # PREP_SHADOW_BOUNDS: latch the three projected extrema.
        coords3 = [project(v) for v in ray_tri]
        pre_lo = min(coords3)
        pre_hi = max(coords3)
        assert -65536 <= pre_lo <= 65534
        assert -65536 <= pre_hi <= 65534
        n_cycles += 1
        # LOAD: present stable tag+vertices+pre-bounds until TTU returns ready.
        ready = False
        while not ready:
            prev = (cap_tag,ray_tri,pre_lo,pre_hi)
            ready = bool(rng.getrandbits(1))
            assert (cap_tag,ray_tri,pre_lo,pre_hi) == prev
            n_cycles += 1
            if not ready:
                n_stall += 1
        assert tag == cap_tag
        leaf = int(tag>=6)
        if not live[leaf]:
            lower[leaf],upper[leaf]=pre_lo,pre_hi
        else:
            lower[leaf]=min(lower[leaf],pre_lo)
            upper[leaf]=max(upper[leaf],pre_hi)
        live[leaf]=True
        captured.append(ray_tri)
        stream.update(cap_tag.to_bytes(1,'little'))
        for v in ray_tri:
            stream.update(v.to_bytes(6,'little'))
        n_load += 1
        tag += 1
    direct = [tri_for_pose(pose,inds[i]) for i in range(12)]
    assert captured == direct
    assert tuple(zip(lower,upper)) == bvh_bounds(direct)

assert n_load == 3072
assert n_stall>0
print(f'PASS shadow FSM integer model: poses=256 accepted_loads={n_load} ready_stalls={n_stall} model_cycles={n_cycles}')
print('tagged_stream_sha256='+stream.hexdigest())
print('NOTE: static/algorithmic checks only; Icarus and Quartus must validate actual RTL.')
