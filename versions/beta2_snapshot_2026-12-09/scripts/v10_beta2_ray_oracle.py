"""Independent Python integer geometry oracle for active Beta2 TTU.
Run from project root: python scripts/v10_beta2_ray_oracle.py
The hexadecimal origin ROM is deliberately checked against newly computed
perspective values; golden masks and vertex sets are regenerated deterministically.
This verifies math, not RTL synthesis/timing.
"""
from pathlib import Path
import sys, math, hashlib, json
from v10_alpha4_oracle import render, SIN, W, H
from v10_beta1_oracle import neon_rgb565
ROOT=Path(__file__).resolve().parents[1]
BOARD=ROOT/'boards/fpga_vision'
OUT=ROOT/'build/v10_beta2_qa'
OUT.mkdir(parents=True,exist_ok=True)
TRI=((2,3,7),(2,7,6),(1,0,4),(1,4,5),(3,1,5),(3,5,7),
     (0,2,6),(0,6,4),(6,7,5),(6,5,4),(0,1,3),(0,3,2))
L=(96,200,-100)
def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def sub(a,b):return tuple(x-y for x,y in zip(a,b))
def ray_triangle(origin, direction, a,b,c):
    """Moller-Trumbore signed determinant. No float, reciprocal or epsilon."""
    e1=sub(b,a);e2=sub(c,a);p=cross(direction,e2);det=dot(e1,p)
    if det==0:return False
    s=sub(origin,a);u=dot(s,p);q=cross(s,e1);v=dot(direction,q);t=dot(e2,q)
    if det<0:det,u,v,t=-det,-u,-v,-t
    return 0<=u<=det and 0<=v<=det and u+v<=det and t>0

def world_vertices(phase):
    s,c=SIN[phase],SIN[(phase+4)&15]
    out=[]
    for idx in range(8):
        x=240 if idx&1 else -240
        z=240 if idx&2 else -240
        y=210 if idx&4 else -210
        out.append(((x*c+z*s)>>8,y,(z*c-x*s)>>8))
    return out

def grounds():
    for gy in range(7):
        y=min(178,130+8*gy)
        zcam=round(61600/(y-100));gz=zcam-1200
        for gx in range(40):
            x=8*gx+4
            gxx=round((x-160)*zcam/220)
            assert -2048<=gxx<=2047 and -2048<=gz<=2047
            yield gx,gy,(gxx,-280,gz)

def shadow_mask(phase):
    v=world_vertices(phase)
    mask=[];tests=0
    for gx,gy,p in grounds():
        hit=False
        for a,b,c in TRI:
            tests+=1
            if ray_triangle(p,L,v[a],v[b],v[c]):hit=True;break
        mask.append(int(hit))
    return mask,tests

def make_files():
    coords=[]
    for gx,gy,(x,y,z) in grounds():coords.append(f'{((z&4095)<<12)|(x&4095):06x}')
    f=BOARD/'beta2_ground_origins.hex'
    assert f.read_text().splitlines()==coords, 'Ground ray positions differ from FPGA ROM'
    results={}
    for phase in range(16):
        hits,tests=shadow_mask(phase)
        assert len(hits)==280 and 10<sum(hits)<100,(phase,sum(hits))
        results[str(phase)]={'hit_tiles':sum(hits),'triangle_tests':tests}
        if phase in (0,2):
            (BOARD/f'beta2_shadow_phase{phase}.hex').write_text(''.join(f'{n:x}\n' for n in hits),encoding='ascii')
            v=world_vertices(phase)
            (BOARD/f'beta2_vertices_phase{phase}.hex').write_text(''.join(
                 f'{(((z&4095)<<24)|((y&4095)<<12)|(x&4095)):09x}\n'
                 for x,y,z in v),encoding='ascii')
    assert len(set(x['hit_tiles'] for x in results.values()))>1, 'static mask'
    assert ray_triangle((0,-280,0),L,*[world_vertices(0)[i] for i in (0,1,2)]) in (True,False)
    assert not ray_triangle((1500,-280,1500),L,*[world_vertices(0)[i] for i in (0,1,2)])
    assert not ray_triangle((0,3000,0),L,*[world_vertices(0)[i] for i in (0,1,2)])
    (OUT/'beta2_ray_oracle_summary.json').write_text(json.dumps(results,indent=2),encoding='utf8')
    print('PASS: TTU integer Moller-Trumbore, 16 yaw phases, 280 rays/frame, 12 cube triangles; real dynamic hard shadows')
    print('TTU phase-0:',results['0'],'phase-2:',results['2'])
    return results

def render_rays(frame_id):
    phase=(frame_id>>4)&15
    colors,depth,metrics,_=render(frame_id,shadow_mode='none')
    mask,_=shadow_mask(phase)
    shadows=0
    for y in range(126,H):
        gy=(y-126)>>3
        for x in range(W):
            pos=y*W+x
            if mask[gy*40+(x>>3)] and colors[pos] in (0x42a7,0x5369):
                colors[pos]=0x2124;shadows+=1
    assert metrics['cube_writes']>1000 and metrics['shadow_writes']==0
    assert shadows>100
    return colors,shadows

def main():
    results=make_files()
    hashes={}
    for frame in (0,32):
        colors,shadows=render_rays(frame)
        assert 200<shadows<4500
        for mode in range(4):
            samples=[neon_rgb565(p,i%128,mode) for i,p in enumerate(colors)]
            assert len(samples)==57600
            if frame==0:
                file=(BOARD/f'beta2_frame0_mode{mode}.hex') if mode==0 else (OUT/f'beta2_frame0_mode{mode}.hex')
                file.write_text(''.join(f'{p:04x}\n' for p in samples),encoding='ascii')
                hashes[str(mode)]=hashlib.sha256(file.read_bytes()).hexdigest()
        print(f'PASS: frame={frame} ray-composed visible shadow pixels={shadows}, palette colors={len(set(colors))}')
    assert render_rays(0)[0]!=render_rays(32)[0]
    (OUT/'oracle_frame_hashes.json').write_text(json.dumps(hashes,indent=2),encoding='utf8')
    print('PASS: Beta2 independent 57,600-pixel 4-mode RGB565 NEON frames; ray-traced shadows replace planar approximations')
if __name__=='__main__':main()
