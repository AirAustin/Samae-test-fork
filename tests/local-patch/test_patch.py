#!/usr/bin/env python3
"""Host-only regression tests for the local Samae patch; no iOS device required."""
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class LocalPatchTests(unittest.TestCase):
    def test_native_fastlock_embedded_js(self):
        path = ROOT / 'Sources/Access/Terminus/Tweaks/SamaeTerminusFastLockX.m'
        body = path.read_text().split('static const char *const kFastLockXNativeJS =', 1)[1]
        body = body.split('static uint64_t flx_build_unlock_invocation', 1)[0]
        source = ''.join(json.loads(s) for s in re.findall(r'^\s*("(?:\\.|[^"\\])*")\s*;?\s*$', body, re.M))
        self.assertIn('function flxTick()', source)
        subprocess.run(['node', str(Path(__file__).parent / 'fastlock.test.js')], input=source, text=True, check=True)

    def test_architecture_verifier(self):
        validator = ROOT / 'scripts/verify-architectures.py'
        arm64 = 0x0100000C
        def thin(subtype):
            return struct.pack('<8I', 0xfeedfacf, arm64, subtype | 0x80000000, 2, 0, 0, 0, 0)
        def fat(actual_second_subtype, wide=False):
            header = struct.pack('>II', 0xcafebabf if wide else 0xcafebabe, 2)
            records = b''
            for subtype, offset in [(2, 64 if not wide else 80), (12, 96 if not wide else 112)]:
                fmt = '>IIQQII' if wide else '>IIIII'
                args = (arm64, subtype | 0x80000000, offset, 32, 4)
                records += struct.pack(fmt, *(args + ((0,) if wide else ())))
            prefix = header + records
            prefix += bytes((80 if wide else 64) - len(prefix))
            return prefix + thin(2) + thin(actual_second_subtype)
        with tempfile.TemporaryDirectory() as d:
            for label, blob, should_pass in [
                ('thin', thin(2), False), ('fat32', fat(12), True),
                ('fat64', fat(12, True), True), ('bad-header', fat(2), False),
                ('truncated', fat(12)[:-6], False),
            ]:
                p = Path(d) / label
                p.write_bytes(blob)
                result = subprocess.run([sys.executable, str(validator), str(p)], capture_output=True, text=True)
                self.assertEqual(result.returncode == 0, should_pass, label + ': ' + result.stdout + result.stderr)

    def test_build_configuration(self):
        project = (ROOT / 'project.yml').read_text()
        generated = (ROOT / 'Samae.xcodeproj/project.pbxproj').read_text()
        script = (ROOT / 'scripts/build-ipa.sh').read_text()
        for value in (project, generated, script):
            self.assertIn('arm64e arm64e.x1', value)
        self.assertLess(script.index('codesign --verify'), script.index('python3 scripts/verify-architectures.py'))
        self.assertLess(script.index('python3 scripts/verify-architectures.py'), script.index('zip -qr'))

if __name__ == '__main__':
    unittest.main(verbosity=2)
