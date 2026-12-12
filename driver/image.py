"""Convert a NovaGPU scene to a lossless 1280x720 RGB PNG with no dependencies."""
import argparse
import struct
import zlib
from pathlib import Path


def chunk(kind, payload):
    return (struct.pack('>I', len(payload)) + kind + payload +
            struct.pack('>I', zlib.crc32(kind + payload)))


def encode(scene):
    if len(scene) != 1536:
        raise ValueError('Expected 24 records of 64 bytes')
    rows = []
    for n in range(24):
        line = bytearray([0])
        for byte in scene[n*64:(n+1)*64]:
            for bit in range(7, -1, -1):
                line.extend(bytes([255 if byte & (1 << bit) else 0]) * 6)
        rows.extend([bytes(line) + bytes(256*3)] * 4)
    rows.extend([bytes(1 + 1280*3)] * (720-96))
    header = struct.pack('>IIBBBBB', 1280, 720, 8, 2, 0, 0, 0)
    return (bytes.fromhex('89504e470d0a1a0a') + chunk(b'IHDR', header) +
            chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + chunk(b'IEND', b''))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scene', type=Path)
    parser.add_argument('png', type=Path)
    args = parser.parse_args()
    args.png.write_bytes(encode(args.scene.read_bytes()))
