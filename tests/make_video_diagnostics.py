"""Generate diagnostic input (not rendered GPU scenes). Run from any directory."""
from pathlib import Path
from PIL import Image, ImageDraw
import numpy as np
root=Path(__file__).resolve().parents[1]
out=root/'resultados/diagnostico_modelo'; out.mkdir(parents=True,exist_ok=True)
palette=[(0,0,0),(46,85,95)]+[(85*(i>>2),255*((i>>1)&1),255*(i&1)) for i in range(2,16)]
# The RTL's PVA LUT is used to select real RGB565 inputs for the writer.
def code(rgb):
    r,g,b=rgb>>11,(rgb>>5)&63,rgb&31
    p=((r*r//31)>>3)*4+((g*g//63)>>5)*2+((b*b//31)>>4)
    return p or int(rgb!=0)
representatives={}
for rgb in range(65536): representatives.setdefault(code(rgb),rgb)
assert len(representatives)==16
(root/'tests/palette_rgb565.hex').write_text(''.join(f'{representatives[i]:04x}\n' for i in range(16)))
# Unique bank signatures and a row-coded strip. Row labels are legible at 640x480.
for bank in range(2):
    im=Image.new('L',(640,480),3 if bank==0 else 12)
    d=ImageDraw.Draw(im)
    for y in range(480):
        d.line((0,y,19,y),fill=2+(y+bank*7)%14)
        for bit in range(9):
            d.line((24+bit*5,y,27+bit*5,y),fill=(15 if (y>>bit)&1 else 1))
        if y%20==0:
            d.line((70,y,639,y),fill=8 if bank==0 else 7)
            if y<460:d.text((74,y+2),f'ROW {y:03d}',fill=15 if bank==0 else 0)
    d.rectangle((140,110,639,329),fill=5 if bank==0 else 10)
    d.rectangle((140,330,639,479),fill=11 if bank==0 else 6)
    d.line((320,0,320,479),fill=14 if bank==0 else 9,width=3)
    d.text((270,60),f'BANK {"A" if bank==0 else "B"}',fill=15 if bank==0 else 0)
    for (x,y),c in zip(((0,0),(608,0),(0,448),(608,448)),(4,8,13,15) if bank==0 else (7,10,12,14)):
        # Keep x=0 row-coded in the center rows; corners stay unmistakable.
        d.rectangle((x,y,x+31,y+31),fill=c)
    a=np.asarray(im,dtype=np.uint8)
    (root/f'tests/pattern_{bank}.bin').write_bytes(a.tobytes())
    (root/f'tests/pattern_{bank}.hex').write_text(''.join(f'{i:x}\n' for i in a.ravel()))
    rgb=np.array(palette,dtype=np.uint8)[a]
    Image.fromarray(rgb).save(out/f'patron_{bank}_esperado.png')
print('PASS diagnostic inputs and 16 representable RGB565 palette indices')
