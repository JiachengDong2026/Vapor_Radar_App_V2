"""Prepare one complete signed 24-bit, 1 MS/s VaporView scan for DLIA simulation."""
import json
import struct


def read_frame(stream, channel, cycle):
    if stream.read(20) != struct.pack('<8sIII', b'VVRAWDAT', 2, 20, 5):
        raise ValueError('Expected VaporView v2 waveform.dat')
    while header := stream.read(36):
        magic, size, _, length, source, kind, flags, _ = struct.unpack('<4sIQIHHIQ', header)
        if (magic, size, source) != (b'VWRD', 36, 5) or length > 16*1024*1024:
            raise ValueError('Invalid waveform record')
        payload = stream.read(length)
        if len(payload) != length:
            raise ValueError('Truncated waveform record')
        if kind != 4:
            continue
        version, ch, fmt, bits, cid, rate, points, stored, tick, segment, quality, spans = struct.unpack_from('<4H4I2Q2I', payload)
        if ch != 0x20 + channel or (cycle is not None and cid != cycle):
            continue
        if (version, fmt, bits, rate) != (1, 0, 24, 1000000):
            raise ValueError('Expected signed 24-bit ADC at 1 MS/s')
        if flags or quality or stored != points or not 0 < points <= 409600 or points % 100:
            raise ValueError('Need a clean complete scan with a multiple of 100 samples')
        if not 1 <= spans <= 8192 or length != 48 + spans*8 + points*4:
            raise ValueError('Invalid ADC payload length')
        end = 0
        for first, count in struct.iter_unpack('<II', payload[48:48+8*spans]):
            if first != end or not count:
                raise ValueError('ADC fragment gap or overlap')
            end += count
        if end != points:
            raise ValueError('Incomplete ADC fragments')
        samples = struct.unpack_from(f'<{points}i', payload, 48+8*spans)
        if min(samples) < -8388608 or max(samples) > 8388607:
            raise ValueError('ADC code outside signed 24-bit range')
        return dict(channel=channel, cycle=cid, segment=segment, tick=tick, rate_hz=rate,
                    points=points, minimum=min(samples), maximum=max(samples)), samples
    raise ValueError('Requested ADC frame not found')


def prepare(path, channel, cycle, frequency, work):
    with path.open('rb') as stream:
        meta, samples = read_frame(stream, channel, cycle)
    meta.update(reference_hz=frequency, phase='reconstructed from zero at sample 0',
                output_rate_hz=10000, filter='RTL default, reset before scan')
    (work.parent/'replay.json').write_text(json.dumps(meta, indent=2))
    with (work/'adc.txt').open('w') as out:
        print(len(samples), meta['cycle'], meta['tick'], file=out)
        for i, code in enumerate(samples):
            phase = ((i*frequency << 32)//meta['rate_hz']) & 0xffffffff
            print(code, f'{phase:08x}', file=out)
