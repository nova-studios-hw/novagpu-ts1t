"""NGP1 packet -> C10-compatible JPEG; verifies all sampled bits after compression.
Requires Pillow. Never use arbitrary photo conversions for command packets.
"""
from pathlib import Path
from io import BytesIO
from PIL import Image
from image import encode
import argparse

def crc(data):
    r=0xffffffff
    for b in data:
        for bit in range(7,-1,-1):
            r=((r<<1)&0xffffffff)^(0x04c11db7 if ((r>>31)^((b>>bit)&1)) else 0)
    return r

def decode(path):
    with Image.open(path) as im:
        if im.format!='JPEG' or im.size!=(1280,720):raise ValueError('Expected 1280x720 JPEG')
        red=im.convert('RGB').getchannel('R'); px=red.load(); out=bytearray()
        for row in range(24):
            for b in range(64):
                v=0
                for bit in range(8):v=(v<<1)|(px[2*(8*b+bit)+1,4*row+2]>=128)
                out.append(v)
    return bytes(out)

def validate(p):
    if len(p)!=1536 or p[1472:1476]!=b'NGP1':raise ValueError('Invalid packet length or magic')
    ctl=int.from_bytes(p[1476:1480],'big');n=ctl&15;c=(ctl>>4)&15
    if ctl>>8 or not 1<=n<=14 or c>min(12,n):raise ValueError('Invalid scene counts')
    if crc(p[:1480])!=int.from_bytes(p[1480:1484],'big'):raise ValueError('Invalid CRC')

def main():
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('packet',type=Path);ap.add_argument('jpg',type=Path);a=ap.parse_args()
    if a.jpg.suffix.lower() not in ('.jpg','.jpeg'):raise ValueError('Output must be .jpg or .jpeg')
    p=a.packet.read_bytes();validate(p)
    with Image.open(BytesIO(encode(p))) as im:im.save(a.jpg,format='JPEG',quality=100,subsampling=0)
    if decode(a.jpg)!=p:
        a.jpg.unlink(missing_ok=True);raise RuntimeError('JPEG altered the packet')
    print('PASS JPEG 1280x720, 12288 bits, NGP1 CRC valid:',a.jpg)
if __name__=='__main__':main()
