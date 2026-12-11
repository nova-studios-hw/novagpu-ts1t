"""Independent mathematical oracle for Alpha 4 bounded cube 3D demo.

Software reference for fixed-point Y-rotation, camera projection, reciprocal
Z interpolation, directional flat Lambert shading and planar hard shadows.
It does NOT simulate RTL timing, prove SRAM inference, or imply 60 FPS.

Usage: python scripts/v10_alpha4_oracle.py [--write-hex]
"""
from __future__ import annotations
import hashlib
import sys
from pathlib import Path

W, H = 320, 180
SIN = (0,98,181,237,256,237,181,98,0,-98,-181,-237,-256,-237,-181,-98)
TRI = (
    (8,9,11),(8,11,10),
    (2,3,7),(2,7,6),
    (1,0,4),(1,4,5),
    (3,1,5),(3,5,7),
    (0,2,6),(0,6,4),
    (6,7,5),(6,5,4),
    (0,1,3),(0,3,2),
)
BASE = (0,0,0x4e9f,0x4e9f,0x4d7d,0x4d7d,0xf3a6,0xf3a6,
        0xac5e,0xac5e,0xffd0,0xffd0,0x79b0,0x79b0)

def truncdiv(a:int, b:int) -> int:
    assert b
    v = abs(a)//abs(b)
    return -v if (a<0)^(b<0) else v

def vertices(frame_id:int):
    phase=(frame_id>>4)&15
    s,c=SIN[phase],SIN[(phase+4)&15]
    result=[]
    for idx in range(12):
        shadow=bool(idx&8)
        wx=240 if idx&1 else -240
        wz=240 if idx&2 else -240
        wy=210 if (idx&4) or shadow else -210
        rx=(wx*c+wz*s)>>8
        rz=(wz*c-wx*s)>>8
        if shadow:
            rx+=245
            rz+=245
            wy=-280
        z=1200+rz
        assert z>32
        xp=160+truncdiv(rx*220,z)
        yp=100-truncdiv(wy*220,z)
        q=1048576//z
        result.append((xp,yp,q))
    return result,s,c

def edge(a,b,x,y):
    return (b[0]-a[0])*(y-a[1])-(b[1]-a[1])*(x-a[0])

def shade565(base,level):
    r=((base>>11)&31)*level>>8
    g=((base>>5)&63)*level>>8
    b=(base&31)*level>>8
    return (r<<11)|(g<<5)|b

def face_color(i,s,c):
    if i<2:
        return 0x2124
    dot_front=(s*96-c*100)>>8
    dot_side=(c*96+s*100)>>8
    face=i//2-1
    dot=(dot_front,-dot_front,dot_side,-dot_side,200,-200)[face]
    level=min(255,72+max(0,dot))
    return shade565(BASE[i],level)

def render(frame_id=0, shadow_mode="projected"):
    verts,s,c=vertices(frame_id)
    colors=[0]*(W*H)
    depth=[0]*(W*H)
    ground=0
    for y in range(H):
        for x in range(W):
            if y>=126:
                colors[y*W+x]=0x5369 if (x>>5&1)^(y>>4&1) else 0x42a7
                ground+=1
            else:
                colors[y*W+x]=0x325f
    shadow_writes=0
    cube_writes=0
    depth_replaces=0
    colored_faces=set()
    for i,ids in enumerate(TRI):
        if shadow_mode=="none" and i<2: continue
        aa,bb,cc=(verts[j] for j in ids)
        area=edge(aa,bb,cc[0],cc[1])
        if not area: continue
        shadow=i<2
        pixel_color=face_color(i,s,c)
        # Per-triangle signed quotients quantized to 8 fractional bits,
        # as in RTL. Pixel coverage uses direct cross-products; unlike RTL
        # this software does not use incremental raster edge state.
        gx=truncdiv(((bb[2]-aa[2])*(cc[1]-aa[1])-
                     (cc[2]-aa[2])*(bb[1]-aa[1]))*256,area)
        gy=truncdiv(((bb[0]-aa[0])*(cc[2]-aa[2])-
                     (cc[0]-aa[0])*(bb[2]-aa[2]))*256,area)
        for y in range(H):
            if shadow and y<126: continue
            q_row=aa[2]*256+gx*(-aa[0])+gy*(y-aa[1])
            for x in range(W):
                w0=edge(aa,bb,x,y)
                w1=edge(bb,cc,x,y)
                w2=edge(cc,aa,x,y)
                hit=(w0>=0 and w1>=0 and w2>=0) if area>0 else (w0<=0 and w1<=0 and w2<=0)
                if not hit: continue
                q=(1 if shadow else max(0,min(511,(q_row+gx*x)>>10)))
                pos=y*W+x
                if q>depth[pos]:
                    if depth[pos]:depth_replaces+=1
                    depth[pos]=q
                    colors[pos]=pixel_color
                    if shadow:shadow_writes+=1
                    else:
                        cube_writes+=1
                        colored_faces.add(i//2)
    return colors,depth,dict(shadow_writes=shadow_writes,cube_writes=cube_writes,
                             depth_replaces=depth_replaces,
                             colored_faces=len(colored_faces),ground=ground),verts

def main(write_hex=False):
    f0,d0,m0,v0=render(0)
    f4,d4,m4,v4=render(16)
    assert len(f0)==W*H and len(f4)==W*H
    assert m0['shadow_writes']>100 and m4['shadow_writes']>100, (m0,m4)
    assert m0['cube_writes']>1000 and m4['cube_writes']>1000, (m0,m4)
    assert m0['colored_faces']>=2 and m4['colored_faces']>=3, (m0,m4)
    assert m0['depth_replaces']>0 and m4['depth_replaces']>0, (m0,m4)
    assert f0!=f4 and v0!=v4, '3D yaw must produce different frames'
    assert len(set(f0))>=5 and len(set(f4))>=5
    for idx,v in enumerate(v0):
        assert 0<=v[0]<320 and 0<=v[1]<180 and 1<=v[2]<=4095, (idx,v)
    if write_hex:
        dest=Path(__file__).resolve().parents[1]/'build/v10_alpha4_qa'
        dest.mkdir(parents=True,exist_ok=True)
        (dest/'expected_alpha4_source_f0.hex').write_text(''.join(f'{v:04x}\n' for v in f0))
        (dest/'expected_alpha4_source_f16.hex').write_text(''.join(f'{v:04x}\n' for v in f4))
    h0=hashlib.sha256(bytes(v for color in f0 for v in (color&255,color>>8))).hexdigest()
    h4=hashlib.sha256(bytes(v for color in f4 for v in (color&255,color>>8))).hexdigest()
    print(f'PASS: 3D projection, signed yaw, flat Lambert lighting, 9-bit persistent reciprocal Z, hard planar shadows')
    print('frame 0',m0,'sha256',h0)
    print('frame 16',m4,'sha256',h4)
    print('RAM logical bits: existing color 1843200 + staging color 921600 + 9-bit Z 518400 = 3283200 / 3981312')

if __name__=='__main__':
    main('--write-hex' in sys.argv)
