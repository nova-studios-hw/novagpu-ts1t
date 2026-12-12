#!/usr/bin/env python3
"""Verify the distributed 1.0 build and evidence; no HDL or Quartus execution."""
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[1]
SOF = 'd85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969'
EXPECTED = {'Setup': 0.618, 'Hold': 0.193, 'Recovery': 7.094,
            'Removal': 2.226, 'Minimum Pulse Width': 6.046}

def require(ok, message):
    if not ok:
        raise SystemExit('FAIL: ' + message)

def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

def main():
    manifest = ROOT / 'MANIFEST_SHA256.txt'
    require(manifest.is_file(), 'release manifest missing; full 1.0 import required')
    count = 0
    for line in manifest.read_text(encoding='utf-8').splitlines():
        expected, sep, rel = line.partition('  ')
        require(bool(sep) and bool(re.fullmatch(r'[0-9a-f]{64}', expected)),
                'malformed manifest entry')
        path = (ROOT / rel).resolve()
        require(ROOT in path.parents and path.is_file(), 'missing file: ' + rel)
        require(digest(path) == expected, 'hash mismatch: ' + rel)
        count += 1
    require(count >= 471, 'incomplete release manifest')
    p = ROOT / 'lab/output_files'
    require(digest(p / 'lane.sof') == SOF, 'not the published programming image')
    fit = (p / 'lane.fit.summary').read_text(errors='replace')
    require('Fitter Status : Successful' in fit and '10CL120ZF484I8G' in fit,
            'unexpected Fitter status/device')
    for value in ('86,077 / 119,088', '2,779,072 / 3,981,312', '212 / 576'):
        require(value in fit, 'unexpected resource value: ' + value)
    sta = (p / 'lane.sta.summary').read_text(errors='replace')
    entries = re.findall(r'Type\s*:\s*(.*?)\nSlack\s*:\s*([-\d.]+)\nTNS\s*:\s*([-\d.]+)', sta)
    require(len(entries) == 24, 'expected 24 TimeQuest entries')
    require(all(float(s) >= 0 and float(t) == 0 for _, s, t in entries), 'timing violation')
    for kind, expected in EXPECTED.items():
        slacks = [float(s) for name, s, _ in entries if ('Model ' + kind + ' ') in name]
        require(bool(slacks) and abs(min(slacks) - expected) < 1e-9,
                'unexpected worst slack: ' + kind)
        print(f'{kind}: {min(slacks):+.3f} ns')
    sta_report = (p / 'lane.sta.rpt').read_text(errors='replace')
    for label in ('Illegal Clocks', 'Unconstrained Clocks', 'Unconstrained Input Ports',
                  'Unconstrained Input Port Paths', 'Unconstrained Output Ports',
                  'Unconstrained Output Port Paths'):
        require(re.search(r';\s*' + label + r'\s*;\s*0\s*;\s*0\s*;', sta_report),
                'unconstrained paths or missing check: ' + label)
    require('13.468' in (ROOT / 'lab/lane.sdc').read_text(), 'clock period mismatch')
    require(len(list((ROOT / 'rtl').glob('*.v'))) == 37, 'RTL inventory mismatch')
    require(SOF.encode('ascii') in (ROOT / 'NOVAGPU_1.0_TIMING.txt').read_bytes().replace(b'\x00', b'').lower(),
            'SOF hash absent from raw timing export')
    provenance = json.loads((ROOT / 'RELEASE_PROVENANCE.json').read_text(encoding='utf-8'))
    require(len(provenance['input_files']) == 471, 'incomplete original archive inventory')
    for item in provenance['input_files']:
        require(digest(ROOT / item['preserved_path']) == item['sha256'],
                'original input not preserved: ' + item['preserved_path'])
    print(f'PASS: {count} manifest entries; all 471 original files preserved; SOF SHA-256 {SOF}')
    print('Timing evidence and file integrity only. This does not execute HDL or certify physical behavior.')

if __name__ == '__main__':
    main()
