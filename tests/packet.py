from pathlib import Path
import struct
import zlib

root = Path(__file__).resolve().parents[1]
scene = (root / 'resultados/scene.bin').read_bytes()
assert len(scene) == 1536
rows = [scene[i:i+64] for i in range(0, len(scene), 64)]
assert rows[-1][:8] == bytes.fromhex('4e475031000000ce')
assert len(set(scene[960:1472])) > 1
png = (root / 'driver/cubo.png').read_bytes()
start = png.index(b'IDAT')
length = int.from_bytes(png[start-4:start], 'big')
pixels = zlib.decompress(png[start+4:start+4+length])
for line, row in enumerate(rows):
    offset = (4*line+2)*3841+1
    bits = [pixels[offset+(2*i+1)*3] >> 7 for i in range(512)]
    assert int(''.join(map(str, bits)), 2) == int.from_bytes(row, 'big')
(root / 'tests/scene.hex').write_text(''.join(row.hex()+'\n' for row in rows))
print('PASS independently decoded all 12288 command bits from PNG')
