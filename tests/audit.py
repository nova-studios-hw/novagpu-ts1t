from pathlib import Path
import re
import struct
import sys

root = Path(__file__).resolve().parents[1]
lab = root / 'lab'
qsf = (lab / 'lane.qsf').read_text()
for name in re.findall(r'^set_global_assignment -name VERILOG_FILE (.+)$', qsf, re.M):
    assert (lab / name.strip()).is_file(), name
assert '10CL120ZF484I8G' in qsf
assert 'set_global_assignment -name TOP_LEVEL_ENTITY lane' in qsf
sdc = (lab / 'lane.sdc').read_text()
assert 'period 13.468' in sdc
assert not re.search(r'^set_(false_path|multicycle_path)', sdc, re.M)
rows = [int(s, 16) for s in (root/'tests/scene.hex').read_text().splitlines()]
def get(n, lo, width):
    return (n >> lo) & ((1 << width)-1)
def fl(n):
    return struct.unpack('>f', n.to_bytes(4, 'big'))[0]
assert len(rows) == 24
for row in rows[1:13]:
    for component in range(9):
        f = fl(get(row, 32*component, 32))
        q = get(row, 304+16*component, 16)
        q = q if q < 32768 else q-65536
        assert abs(q/64-f) <= 0.5/64
    assert get(row, 448, 1)==0
assert all(get(row,448,1)==1 for row in rows[13:15])
assert get(rows[1],449,3)==4
assert (rows[23]>>448)==0x4e475031000000ce
print('PASS source manifest, device, SDC, geometry consistency XYZ FP32 / TTU fixed, materials and NEON field')
