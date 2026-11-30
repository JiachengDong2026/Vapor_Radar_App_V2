"""Independent closed-form oracle for the 700 fractional WMS DAC samples."""
from math import pi, sin
from pathlib import Path

U32 = 1 << 32
D = 100_000_000 * 1000
P = 137

def product_q31(a, b):
    return (a * b + (1 << 30)) >> 31

def saturate(value):
    return min((1 << 31) - 1, max(-(1 << 31), value))

def vectors():
    for n in range(700):
        saw = n * 1_234_567 * P * U32 // D
        phase = ((n * 43_211_234 * P * U32 + D // 2) // D + 0x12345678) % U32
        lut = saturate(round(sin(2 * pi * (phase >> 20) / 4096) * (1 << 31)))
        value = (0x18765432 + product_q31(saw % U32 - (1 << 31), 0x37098765)
                 + product_q31(lut, -0x5a876543))
        yield f'{saturate(value) % U32:08x} {phase:08x} {1 + saw // U32:08x}\n'

if __name__ == '__main__':
    output = Path(__file__).parent / 'vectors' / 'wms_fractional.txt'
    output.write_text(''.join(vectors()), encoding='ascii')
