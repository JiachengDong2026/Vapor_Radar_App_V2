"""Create release metadata from a qualified build and its compressed Vivado export."""
import argparse
import json
import math
from pathlib import Path
import re

from update import ABI, ID, SLOT, digest, intel_hex


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('qualification', type=Path)
    ap.add_argument('export_log',type=Path)
    ap.add_argument('directory',type=Path)
    ap.add_argument('--revision',required=True)
    a=ap.parse_args()
    if not re.fullmatch(r'[a-f0-9]{40}',a.revision): raise ValueError('Use full source revision')
    q=json.loads(a.qualification.read_text(encoding='utf-8-sig'))
    for field in ('pass','cdc_inventory_match','cdc_structure_pass'):
        if q.get(field) is not True: raise ValueError('Missing qualification: '+field)
    for field in ('wns_ns','whs_ns','bus_skew_min_slack_ns'):
        slack=q.get(field)
        if type(slack) not in (float,int) or not math.isfinite(slack) or slack<0: raise ValueError(field)
    if q['route_errors']!=0 or not q['bus_skew_checks'] or q['source_main_commit']!=a.revision:
        raise ValueError('Route, bus skew or source revision mismatch')
    native=Path(q['bit']).resolve(); checkpoint=native.with_name('routed.dcp')
    if digest(native.read_bytes())!=q['bit_sha256']: raise ValueError('Qualified BIT mismatch')
    dcp_hash = digest(checkpoint.read_bytes())
    if q.get('routed_dcp_sha256') != dcp_hash:
        raise ValueError('Routed DCP differs from the recorded signoff hash')
    log=a.export_log.read_text(errors='replace').replace('\\','/').lower()
    if ('command: open_checkpoint '+checkpoint.as_posix().lower() not in log or
            'set_property bitstream.general.compress true' not in log or
            not re.search(r'^flash_image_ready\s*$',log,re.M) or 'error:' in log):
        raise ValueError('Export does not match the qualified checkpoint/configuration')
    folder=a.directory.resolve(); bit=folder/'vapor_lidar_top_spi4.bit'; binfile=bit.with_suffix('.bin'); mcs=bit.with_suffix('.mcs')
    if 'command: write_bitstream '+bit.as_posix().lower() not in log: raise ValueError('Unexpected export destination')
    b=binfile.read_bytes(); bits=bit.read_bytes(); hdr=len(bits)-len(b)
    if (not 0<len(b)<=SLOT or hdr<5 or bits[hdr-5]!=ord('e') or
            int.from_bytes(bits[hdr-4:hdr],'big')!=len(b) or bits[hdr:]!=b or intel_hex(mcs)!=b):
        raise ValueError('SPIx4 BIT/MCS/BIN content mismatch')
    doc=dict(revision=a.revision,abi=ABI,jedec=ID,start=0,compress=True,
             qualified_bit_sha256=q['bit_sha256'],qualified_dcp_sha256=dcp_hash,
             bit_sha256=digest(bits),bin=binfile.name,bin_sha256=digest(b),mcs=mcs.name,
             mcs_sha256=digest(mcs.read_bytes()),bytes=len(b),qualification_sha256=digest(a.qualification.read_bytes()))
    path=folder/'release.json'
    with path.open('x',encoding='utf-8') as f: json.dump(doc,f,indent=2)
    print(path,digest(path.read_bytes()))


if __name__=='__main__': main()
