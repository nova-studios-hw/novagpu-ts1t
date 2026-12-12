"""Independent float64 clip/project/raster/depth oracle, NOT the RTL rasterizer.
Checks the driver packet's ground topology and Z, without AFA/TTU, fixed-point
reciprocal approximations, shader or PVA. Colors label surface identity only.
"""
from pathlib import Path
import struct
import numpy as np
from PIL import Image
root=Path(__file__).resolve().parents[1]
W,H=640,480
Y,X=np.mgrid[0:H,0:W]+0.5

def get(a,lo,n):return (a>>lo)&((1<<n)-1)
def fl(a,lo):return struct.unpack('>f',get(a,lo,32).to_bytes(4,'big'))[0]
def clip(poly):
    for plane in [(1,0,0,1),(-1,0,0,1),(0,1,0,1),(0,-1,0,1),(0,0,1,1),(0,0,-1,1)]:
        if not len(poly):break
        out=[];a=poly[-1];da=a@plane
        for b in poly:
            db=b@plane
            if (da>=0)!=(db>=0):out.append(a+(b-a)*(da/(da-db)))
            if db>=0:out.append(b)
            a,da=b,db
        poly=np.asarray(out)
    return poly

def project(v):
    a=v[:,:3]/v[:,3:4]
    return np.c_[(a[:,0]+1)*W/2,(1-a[:,1])*H/2,(a[:,2]+1)*.5]

def edge(a,b):return (b[0]-a[0])*(Y-a[1])-(b[1]-a[1])*(X-a[0])
def top_left(a,b):return b[1]<a[1] or (b[1]==a[1] and b[0]>a[0])
def cross(a,b):return a[0]*b[1]-a[1]*b[0]
def raster(a,b,c):
    area=cross(b[:2]-a[:2],c[:2]-a[:2])
    if abs(area)<1e-12:return np.zeros((H,W),bool),np.full((H,W),np.inf)
    if area<0:b,c=c,b;area=-area
    e=[edge(b,c),edge(c,a),edge(a,b)]
    inside=np.ones((H,W),bool)
    for v,p,q in zip(e,[b,c,a],[c,a,b]):inside&=(v>1e-9)|((abs(v)<=1e-9)&top_left(p,q))
    return inside,(e[0]*a[2]+e[1]*b[2]+e[2]*c[2])/area

def draw(name,path):
    rows=[int(x,16) for x in path.read_text().splitlines() if x.strip()]
    m=np.array([fl(rows[0],32*k) for k in range(16)]).reshape(4,4)
    z=np.full((H,W),np.inf);owner=np.zeros((H,W),np.int16);ground=np.zeros((H,W),bool)
    ground_tris=[]
    for i,row in enumerate(rows[1:15],1):
        xyz=np.array([[fl(row,32*(3*j+k)) for k in range(3)] for j in range(3)])
        vv=np.c_[xyz,np.ones(3)]@m.T
        poly=clip(vv)
        if len(poly)<3:continue
        p=project(poly)
        if get(row,448,1):ground_tris.append(vv)
        for j in range(1,len(p)-1):
            cov,depth=raster(p[0],p[j],p[j+1])
            if get(row,448,1):ground|=cov
            mask=cov&(depth<z)
            z[mask]=depth[mask];owner[mask]=i
    assert len(ground_tris)==2
    # The driver's quads have the common diagonal (v0,v2); independently
    # reconstruct the full convex quad and compare its coverage to both tris.
    a,b=ground_tris
    assert np.array_equal(a[0],b[0]) and np.array_equal(a[2],b[1])
    p=project(clip(np.array([a[0],a[1],a[2],b[2]])))
    # Convex-polygon coverage via intersection of half-planes, no fan split.
    area=sum(cross(p[(i+1)%len(p),:2]-p[i,:2],p[(i+2)%len(p),:2]-p[(i+1)%len(p),:2]) for i in range(len(p)))
    if area<0:p=p[::-1]
    polycov=np.ones((H,W),bool)
    for i in range(len(p)):
        a,b=p[i],p[(i+1)%len(p)];e=edge(a,b)
        polycov&=(e>1e-9)|((abs(e)<=1e-9)&top_left(a,b))
    gap=polycov&~ground;excess=ground&~polycov
    assert not gap.any() and not excess.any(),(gap.sum(),excess.sum())
    assert ((owner>=13)&~ground).sum()==0
    im=np.zeros((H,W,3),np.uint8);im[owner>0]=(240,160,70);im[owner>=13]=(70,195,220)
    out=root/'resultados/diagnostico_modelo';Image.fromarray(im).save(out/f'{name}_oraculo_geometria.png')
    print(f'{name} ground coverage={ground.sum()}, after Z={(owner>=13).sum()}, total colored={(owner>0).sum()}, diagonal gap={gap.sum()}, excess={excess.sum()}')
    # Actual received texture levels and the palette compression. Color-only
    # estimates, not a comparison to the RTL scene (shader/shadow not modeled).
    tex=[get(rows[15+i//32],16*(i%32),16) for i in range(256)]
    print(f'{name} texture levels={[hex(x) for x in sorted(set(tex))]}, ground UV={[get(rows[13],464+8*k,8) for k in range(6)]}')
    # Eroded by 3 pixels: exclude projected-edge rounding from the real
    # RTL ground-hole assertion. The oracle uses float64, not RTL fixed point.
    if name=='cubo_A':
        g=(owner>=13);interior=g.copy()
        for d in range(1,4):
            for axis in [0,1]:interior &= np.roll(g,d,axis)&np.roll(g,-d,axis)
        interior[:3,:]=interior[-3:,:]=False;interior[:,:3]=interior[:,-3:]=False
        (root/'tests/ground_A_interior.hex').write_text(''.join(f'{int(v)}\n' for v in interior.ravel()))
        print('A ground interior tested:',interior.sum(),'bounds:',np.where(g)[1].min(),np.where(g)[1].max(),np.where(g)[0].min(),np.where(g)[0].max())
    return owner
x=draw('cubo_A',root/'tests/scene_jpg.hex');y=draw('cubo_B',root/'tests/scene_b.hex')
print('PASS independent geometry/depth oracle; differing surface labels:',np.count_nonzero(x!=y))
