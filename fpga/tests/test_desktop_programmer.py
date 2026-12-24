"""Offline package tests. No Vivado or hardware access."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / 'scripts' / 'desktop_programmer'
sys.path.insert(0, str(SCRIPTS))
from program import check_qualification, validated_image


class PackageTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bit = self.root / 'source.bit'
        self.report = self.root / 'source.json'
        self.current = self.root / 'current.json'
        self.previous = self.root / 'previous.json'
        self.q = {'pass': True, 'bit': str(self.bit), 'wns_ns': 0, 'whs_ns': 0.003,
                  'route_errors': 0, 'cdc_inventory_match': True, 'cdc_structure_pass': True,
                  'bus_skew_checks': 12, 'bus_skew_min_slack_ns': 6.135}

    def publish(self, data, success=True):
        self.bit.write_bytes(data)
        self.q['bit_sha256'] = hashlib.sha256(data).hexdigest()
        self.report.write_text(json.dumps(self.q), encoding='utf-8-sig')
        proc = subprocess.run([sys.executable, '-B', str(SCRIPTS / 'publish.py'),
                               '--qualification', str(self.report), '--root', str(self.root),
                               '--desktop', str(self.root / 'desktop'), '--version', 'offline',
                               '--vivado', sys.executable], capture_output=True)
        self.assertEqual(proc.returncode == 0, success, proc.stderr)
        return self.root / 'versions' / self.q['bit_sha256']

    def test_inconsistent_reports(self):
        for key, value in [('wns_ns', float('nan')), ('whs_ns', True), ('wpws_ns', float('inf')),
                           ('tns_ns', -1), ('ths_ns', 1), ('adc_min_margin_ns', -0.1),
                           ('route_errors', False), ('bus_skew_checks', '12'), ('bus_skew_checks', -1),
                           ('bus_skew_min_slack_ns', None), ('cdc_structure_pass', 1),
                           ('range_boot_100mhz_pass', False), ('usb_boot_100mhz_pass', False)]:
            with self.subTest(key=key, value=value), self.assertRaisesRegex(ValueError, key):
                check_qualification(dict(self.q, bit_sha256='test', **{key: value}), 'test')

    def test_republish_preserves_rollback(self):
        self.publish(b'old')
        old = self.current.read_bytes()
        self.q.update(hardware_tested=False, tns_ns=0.0, ths_ns=0, range_boot_100mhz_pass=True)
        self.publish(b'new')
        self.publish(b'new')
        self.assertEqual(self.previous.read_bytes(), old)
        self.report.unlink()
        self.bit.unlink()
        self.assertEqual(validated_image(self.root, lambda *_: None)[1].read_bytes(), b'new')
        if sys.platform == 'win32':
            subprocess.run([sys.executable, '-B', str(self.root / 'program.py'), '--check'], check=True)

    def test_bad_archive_rejected_at_load_and_republish(self):
        archive = self.publish(b'first') / 'qualification.json'
        archive.write_text(json.dumps(dict(self.q, bit_sha256='0' * 64)), encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'hash mismatch'):
            validated_image(self.root, lambda *_: None)
        self.publish(b'second')
        current, previous = self.current.read_bytes(), self.previous.read_bytes()
        self.publish(b'first', success=False)
        self.q['range_boot_100mhz_pass'] = False
        self.publish(b'third', success=False)
        self.assertEqual((self.current.read_bytes(), self.previous.read_bytes()), (current, previous))

    def test_corrupt_image_and_missing_report(self):
        archive = self.publish(b'good')
        (archive / 'vapor_lidar_top.bit').write_bytes(b'bad')
        with self.assertRaisesRegex(ValueError, 'BIT hash mismatch'):
            validated_image(self.root, lambda *_: None)
        (archive / 'qualification.json').unlink()
        with self.assertRaises(FileNotFoundError):
            validated_image(self.root, lambda *_: None)


if __name__ == '__main__':
    unittest.main()
