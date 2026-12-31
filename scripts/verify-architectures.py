#!/usr/bin/env python3
"""Fail packaging if either requested arm64e slice is absent from a binary."""
# SPDX-License-Identifier: GPL-3.0-only
from pathlib import Path
import struct
import sys

ARM64 = 0x0100000C
REQUIRED = {(ARM64, 2), (ARM64, 12)}
THIN = {b'\xcf\xfa\xed\xfe': '<', b'\xfe\xed\xfa\xcf': '>'}
FAT = {
    b'\xca\xfe\xba\xbe': ('>', False), b'\xbe\xba\xfe\xca': ('<', False),
    b'\xca\xfe\xba\xbf': ('>', True), b'\xbf\xba\xfe\xca': ('<', True),
}


def thin_arch(f, offset):
    f.seek(offset)
    header = f.read(12)
    if len(header) != 12 or header[:4] not in THIN:
        raise ValueError(f'invalid 64-bit Mach-O header at {offset}')
    cpu, subtype = struct.unpack_from(THIN[header[:4]] + 'II', header, 4)
    return cpu, subtype & 0xFFFFFF


def read_architectures(path):
    with open(path, 'rb') as f:
        size = f.seek(0, 2)
        f.seek(0)
        prefix = f.read(8)
        if prefix[:4] in THIN:
            return {thin_arch(f, 0)}
        if prefix[:4] not in FAT or len(prefix) != 8:
            raise ValueError('not a supported Mach-O')
        order, wide = FAT[prefix[:4]]
        n, = struct.unpack_from(order + 'I', prefix, 4)
        width = 32 if wide else 20
        if not (0 < n <= 64) or 8 + n * width > size:
            raise ValueError('invalid fat architecture table')
        records = f.read(n * width)
        archs = set()
        for i in range(n):
            pos = i * width
            cpu, subtype = struct.unpack_from(order + 'II', records, pos)
            offset, length = struct.unpack_from(order + ('QQ' if wide else 'II'), records, pos + 8)
            if offset < 8 + n * width or length < 32 or offset + length > size:
                raise ValueError('invalid fat slice extent')
            expected = (cpu, subtype & 0xFFFFFF)
            if thin_arch(f, offset) != expected:
                raise ValueError('fat table and actual Mach-O slice disagree')
            archs.add(expected)
        return archs


def main(args):
    if not args:
        print('usage: verify-architectures.py MACHO ...', file=sys.stderr)
        return 2
    for p in args:
        try:
            actual = read_architectures(p)
            missing = REQUIRED - actual
            names = {(ARM64, 2): 'arm64e', (ARM64, 12): 'arm64e.x1'}
            if missing:
                raise ValueError('missing compiled slice(s): ' + ', '.join(names[a] for a in sorted(missing)))
            print(f'{Path(p).name}: arm64e and arm64e.x1 verified')
        except (OSError, ValueError, struct.error) as exc:
            print(f'{p}: {exc}', file=sys.stderr)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
