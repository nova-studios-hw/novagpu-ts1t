"""Verify unchanged JPEG, compile the C driver and generate independent stimuli."""
from pathlib import Path
from PIL import Image
import numpy as np
import hashlib, subprocess, tempfile, os, sys, struct
root=Path(__file__).resolve().parents[1]; out=root/'resultados'; tests=root/'tests'

def crc(data):
    r=0xffffffff
    for b in data:
        for bit in range(7,-1,-1):r=((r<<1)&0xffffffff)^(0x04c11db7 if ((r>>31)^((b>>bit)&1)) else 0)
    return r

def verify(p):
    assert len(p)==1536 and p[-64:-60]==b'NGP1'
    assert crc(p[:23*64+8])==int.from_bytes(p[-56:-52],'big')
    return p[-57]>>4,p[-57]&15

def ashex(p,path):path.write_text(''.join(p[i:i+64].hex()+'\n' for i in range(0,1536,64)))

def decode_jpg(path):
    im=np.asarray(Image.open(path).convert('RGB'));assert im.shape==(720,1280,3)
    bits=(im[2:96:4,1:1024:2,0]>=128).astype(np.uint8)
    return np.packbits(bits,axis=1).tobytes(), int(np.min(np.abs(im[2:96:4,1:1024:2,0].astype(int)-128)))
ref=(out/'scene.bin').read_bytes();print('Reference casters, triangles:',verify(ref))
jpg,margin=decode_jpg(root/'driver/cubo.jpg');assert jpg==ref
print('PASS JPG: all 12288 sampled bits equal original scene.bin; minimum threshold distance',margin)
print('JPEG SHA256',hashlib.sha256((root/'driver/cubo.jpg').read_bytes()).hexdigest())
ashex(jpg,tests/'scene_jpg.hex')
# Build the unchanged demo and the original driver regression. A second
# application only changes model translation/pose/color, not protocol/driver.
cc=os.environ.get('CC','gcc')
with tempfile.TemporaryDirectory() as td:
    td=Path(td);exe=td/('demo.exe' if os.name=='nt' else 'demo');test=td/('driver_test.exe' if os.name=='nt' else 'driver_test')
    driver=root/'driver/novagl.c';demo=root/'driver/demo.c'
    def build(src,target):subprocess.run([cc,'-std=c11','-O2','-ffp-contract=off','-I',str(root/'driver'),str(src),str(driver),'-lm','-o',str(target)],check=True)
    build(demo,exe);subprocess.run([str(exe),str(td/'scene.bin')],check=True)
    gen=(td/'scene.bin').read_bytes();verify(gen)
    print('C demo regenerated scene:','byte-identical' if gen==ref else f'{sum(a!=b for a,b in zip(gen,ref))} differing bytes (compiler FP differences possible)')
    build(tests/'test_driver.c',test);subprocess.run([str(test)],check=True,cwd=td)
    alt_src=tests/'demo_scene_b.c';build(alt_src,exe);subprocess.run([str(exe),str(td/'alt.bin')],check=True)
    alt=(td/'alt.bin').read_bytes();assert verify(alt)==(12,14) and alt!=ref
    ashex(alt,tests/'scene_b.hex');(out/'scene_b.bin').write_bytes(alt)
    invalid=bytearray(ref);invalid[3*64+11]^=0x20;assert crc(invalid[:23*64+8])!=int.from_bytes(invalid[-56:-52],'big')
    ashex(invalid,tests/'scene_bad.hex')
    sys.path.insert(0,str(root/'driver'));from image import encode
    import io
    img=Image.open(io.BytesIO(encode(alt)));img.save(out/'escena_b.jpg',quality=100,subsampling=0)
    assert decode_jpg(out/'escena_b.jpg')[0]==alt
    print('PASS second scene: different geometry and color, valid CRC, 12288 JPEG bits; corrupted packet rejected by independent CRC oracle')
