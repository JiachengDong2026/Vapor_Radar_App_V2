import io
import struct
import tempfile
import unittest
from pathlib import Path

from adc_replay import read_frame
from run_regression import model_key


class ReplayTests(unittest.TestCase):
    def frame(self, quality=0, second=50):
        payload = struct.pack('<4H4I2Q2I', 1, 32, 0, 24, 12, 1000000, 100, 100, 123, 1, quality, 2)
        payload += struct.pack('<4I', 0, 50, second, 50) + struct.pack('<100i', *range(-50, 50))
        header = struct.pack('<8sIII', b'VVRAWDAT', 2, 20, 5)
        return header + struct.pack('<4sIQIHHIQ', b'VWRD', 36, 0, len(payload), 5, 4, 0, 1) + payload

    def test_signed_fragments(self):
        meta, values = read_frame(io.BytesIO(self.frame()), 0, 12)
        self.assertEqual(meta['tick'], 123)
        self.assertEqual(values, tuple(range(-50, 50)))

    def test_invalid_frame(self):
        for data in (self.frame(quality=1), self.frame(second=49), self.frame(second=51), self.frame()[:-1]):
            with self.assertRaises(ValueError):
                read_frame(io.BytesIO(data), 0, None)
        with self.assertRaises(ValueError):
            read_frame(io.BytesIO(self.frame()), 1, 12)

    def test_cache_inputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'rtl').mkdir()
            header = root/'rtl/a.vh'
            launcher, bench = root/'launcher', root/'top.v'
            for path in (header, launcher, bench):
                path.touch()
            def key():
                return model_key(root, launcher, ['--binary'], [bench])
            first = key()
            (root/'adc.txt').write_text('different input')
            self.assertEqual(first, key())
            for path in (header, launcher, bench):
                before = key()
                path.write_text('changed')
                self.assertNotEqual(before, key())


if __name__ == '__main__':
    unittest.main()
