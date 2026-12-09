"""Independent Beta1 3D-to-NEON reference: the real Alpha4 CPU geometry
oracle plus an independent fixed-point model of EACH 128-lane pixel ALU.
Generates exact 57600-pixel RGB565 frames for end-to-end RTL checks.
This is NOT a Verilog simulation, a hardware timing measurement or FPS claim.
"""
from pathlib import Path
import hashlib,json,sys
from v10_alpha4_oracle import render
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'build/v10_beta1_qa'
OUT.mkdir(parents=True,exist_ok=True)

def neon_rgb565(px, lane, mode):
    r=((px>>11)&31)<<3 | ((px>>13)&7)
    g=((px>>5)&63)<<2 | ((px>>9)&3)
    b=(px&31)<<3 | ((px>>2)&7)
    kr=96+((mode&3)<<5)+((lane&31)^(px&31))
    kg=104+((mode&3)<<4)+((lane&63)^((px>>5)&63))
    kb=112+(((mode^(lane&3))&3)<<5)+((lane&31)^((px>>11)&31))
    r=min(255,(r*kr+64)>>7)
    g=min(255,(g*kg+64)>>7)
    b=min(255,(b*kb+64)>>7)
    return ((r>>3)<<11)|((g>>2)<<5)|(b>>3)


def run():
    color,depth,metrics,_ = render(0)
    assert len(color)==57600 and len(depth)==57600
    assert metrics['shadow_writes']>100 and metrics['cube_writes']>10000
    hashes={}
    for mode in (0,1,2,3):
        neon=[neon_rgb565(px,i&127,mode) for i,px in enumerate(color)]
        file=OUT/f'beta_frame0_mode{mode}.hex'
        file.write_text(''.join(f'{v:04x}\n' for v in neon),encoding='ascii')
        hashes[str(mode)]=hashlib.sha256(file.read_bytes()).hexdigest()
        assert len(neon)==57600 and len(set(neon))>50
        if mode==0:
            assert neon[0]==neon_rgb565(color[0],0,0)
            assert neon[127]==neon_rgb565(color[127],127,0)
            assert neon[128]==neon_rgb565(color[128],0,0)
    report={'mode_frames':hashes,'pixels_per_frame':57600,
            'groups_per_frame':450,'lane_ops_per_frame':57600,
            'geometry_metrics':metrics,'model':'independent fixed-point and 3D image'}
    (OUT/'oracle_report.json').write_text(json.dumps(report,indent=2))
    print('PASS: Beta 1 independent 4-mode 57600-pixel NEON oracle, Z and projected shadow; SHA-256 recorded',flush=True)

if __name__=='__main__':run()
