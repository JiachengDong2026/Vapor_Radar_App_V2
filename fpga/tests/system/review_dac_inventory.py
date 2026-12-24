"""Check the original approved inventory plus the exact DAC 1.6 and ADC 1.2 additions.

Run review_cdc.py with the approved baseline first. Pass this script its
comparison JSON and the same routed report. No replaced/removed endpoints
or unrelated additions are allowed. Then run review_dac_netlist.tcl on the
same checkpoint, along with review_cdc_netlist.tcl and review_adc_netlist.tcl.
"""
from pathlib import Path
import argparse
import collections
import hashlib
import json
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from review_cdc import parse, key

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('comparison', type=Path)
parser.add_argument('report', type=Path)
args = parser.parse_args()
out = args.comparison.parent
comparison = json.loads(args.comparison.read_text())
if (comparison['removed'] or not comparison['baseline_rows'] or
        hashlib.sha256(args.report.read_bytes()).hexdigest() != comparison['current_sha256']):
    parser.error('Removed baseline entries, empty baseline, or mismatched report')
rows = parse(args.report)
expected = [key(row) for row in comparison['baseline_rows']]
entries = []
for channel in range(2):
    base = f'u_member2/channels[{channel}].channel/dac/'

    def row(rule, src, dst, depth=0, back=False):
        a, b = 'sys_raw', 'g_hw.serial_raw'
        if back:
            a, b = b, a
        src = base + src + '/C'
        dst = base + dst + ('/CLR' if rule == 9 else '/D')
        exception = 'False Path' if rule == 9 else 'Max Delay Datapath Only'
        severity = 'Warning' if rule == 17 else 'Info'
        expected.append((f'CDC-{rule}', severity, a, b, 'Safely Timed', depth, exception, src, dst))
        entries.append('  {%d %d {%s} {%s} {%s} {%s} %d}' % (channel, rule, src, dst, a, b, depth))

    # half_units is a multiple of 50. AD5791 command bits 23:22 are always 00.
    for lhs, rhs, indices in [('half_units', 'half', range(1, 34)),
                              ('frame_mode', 'mode', range(2)),
                              ('mailbox', 'word', range(22))]:
        for bit in indices:
            row(17, f'{lhs}_reg[{bit}]', f'link/captured_{rhs}_reg[{bit}]')
    row(9, 'link_reset_n_reg', 'link/release_pipe_reg[0]', 3)
    row(3, 'posted_reg', 'link/req_reg[0]', 3)
    for sig in ('taken', 'finished'):
        row(3, 'link/' + sig + '_reg', sig + '_sys_reg[0]', 2, True)

# Each input delay is referenced to both clocks. Only the *other* engine's
# reference is ignored. The pad checker must independently cover both engines.
adc = 'u_member1/g_dual.u_adc_dual/'
sys_clock, fast_clock = 'sys_raw', 'g_hw.adc_raw'


def adc_io(rule, source, destination, depth=0, back=False):
    a, b = (fast_clock, sys_clock) if back else (sys_clock, fast_clock)
    expected.append((f'CDC-{rule}', 'Warning' if rule == 15 else 'Info', a, b,
                     'User Ignored', depth, 'False Path', source, adc + destination))


adc_io(9, adc+'u_fast/fast_reset_n_reg/C', 'u_fast/release_pipe_reg[0]/CLR', 3)
adc_io(3, 'ADC_AD4630_BUSY', 'u_fast/busy_meta_reg/D', 2)
for lane in range(8):
    source = f'ADC_AD4630_SDO[{lane}]'
    suffix = f'{lane//4}_reg[{3-lane%4}]/D'
    adc_io(15, source, 'u_fast/fast_shift'+suffix)
    adc_io(15, source, 'shift_word'+suffix, back=True)
adc_io(15, 'ADC_AD4630_SDO[0]', 'u_spi/read_data_reg[0]/D', back=True)

actual = collections.Counter(map(key, rows))
wanted = collections.Counter(expected)
if actual != wanted:
    parser.error(f'CDC mismatch: unexpected {actual-wanted}, missing {wanted-actual}')
(out/'dac_expected.tcl').write_text('set dac_entries {\n' + '\n'.join(entries) + '\n}\n')
print(f'DAC_INVENTORY_PASS rows={len(rows)} original={len(comparison["baseline_rows"])}')
