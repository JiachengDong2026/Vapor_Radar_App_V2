"""Read, compare and program the bounded U2 boot slot on the physically selected board."""
import argparse
from hashlib import sha256
import json
import os
import tempfile
from pathlib import Path
import struct
import sys
import time

SECTOR = 65536
BLOCK = 2048
SLOT = 360 * SECTOR
ID = 0x20BB19
ABI = 0x00010001
REG = 0xA000
DATA = 0xA800
CONTROLS = (4, 0x2004, 0x2104, 0x3004, 0x3104, 0x4004, 0x4104,
            0x5004, 0x5104, *range(0x6004, 0x6705, 0x100))
FACTORY_SHA = '60f2ef0f4cf4249f713191d827fa964e07bd29a692838ca50707b7292e28494c'
DESKTOP_RECOVERY = '9e86b71fd0c1db0d623f0d55b312a89b719f12c7a69427a5c03e294d8e84982c'


def digest(data):
    return sha256(data).hexdigest()


def intel_hex(path):
    data = bytearray()
    upper = 0
    eof = False
    with path.open('rb') as source:
        for line in source:
            if eof or not line.startswith(b':'):
                raise ValueError('Unexpected MCS record')
            row = bytes.fromhex(line[1:].strip().decode('ascii'))
            if len(row) < 5 or len(row) != row[0]+5 or sum(row) % 256:
                raise ValueError('Bad MCS checksum or length')
            size, offset, kind = struct.unpack_from('>BHB', row)
            if kind == 4 and offset == 0 and size == 2:
                upper = int.from_bytes(row[4:6], 'big') << 16
            elif kind == 0 and upper+offset == len(data) and offset+size <= SECTOR:
                data.extend(row[4:-1])
                if len(data) > SLOT:
                    raise ValueError('Payload exceeds qualified startup slot')
            elif kind == 1 and size == offset == 0:
                eof = True
            else:
                raise ValueError('MCS address discontinuity or unexpected record type')
    if not eof or not data:
        raise ValueError('Incomplete MCS')
    return bytes(data)


class VerifyHistory:
    """Last write on this station; other hosts/JTAG require a site history check."""

    def __init__(self, path, physical_board):
        self.path = path
        self.physical_board = physical_board

    def store(self, value):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=self.path.parent, delete=False, mode='w', encoding='utf-8') as f:
            tmp = Path(f.name)
            try:
                json.dump(value, f)
                f.flush()
                os.fsync(f.fileno())
            finally:
                f.close()
        try:
            os.replace(tmp, self.path)
        finally:
            tmp.unlink(missing_ok=True)

    def begin_write(self):
        self.store({'state': 'write_started'})

    def verified(self, log):
        self.store({'state': 'verified', 'log': str(log.resolve()), 'sha256': digest(log.read_bytes())})

    def match(self, target):
        try:
            pointer = json.loads(self.path.read_bytes())
            if pointer['state'] != 'verified':
                return None
            raw = checked(Path(pointer['log']), pointer['sha256'])
            first, last = [json.loads(line) for line in raw.splitlines()]
            expected = {k: target[k] for k in ('physical_board', 'board_path', 'target_start',
                                                  'target_bytes', 'target_sha256', 'jedec')}
            expected.update(verify_source='device_full_readback', verified_bytes=target['target_bytes'],
                            readback_sha256=target['target_sha256'])
            if (first['started_utc'] == last['started_utc'] and last['pass'] is True and
                    all(last.get(k) == v for k, v in expected.items())):
                return {'log': pointer['log'], 'sha256': pointer['sha256']}
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            pass
        return None


class Updater:
    def __init__(self, bus):
        self.bus = bus
        self.seconds = dict(prepare=0., upload=0., erase=0., program=0., verify=0.)

    def word(self, address):
        return self.bus.read(address)[0]

    def operation(self, op, timeout):
        seq = self.word(REG+28)
        self.bus.write(REG+28, op)
        until = time.monotonic()+timeout
        while time.monotonic() < until:
            status = self.word(REG+8)
            if not status & 1:
                if (status >> 16 or self.word(REG+28) != (seq+1) & 0xffffffff):
                    raise RuntimeError(f'U2 op {op} status={status:#010x}, flash={self.word(REG+36):#04x}')
                return
            time.sleep(.005 if op == 3 else .001)
        raise TimeoutError(f'U2 op {op} timed out; operation state unknown')

    def probe(self):
        if tuple(self.bus.read(REG, 2)) != (0x55325550, ABI):
            raise RuntimeError('Maintenance ABI unavailable; bootstrap the qualified SRAM image via JTAG')
        if self.word(REG+16) != SLOT or self.word(REG+8) & 5 != 4:
            raise RuntimeError('Unexpected slot, EOS or busy state')
        self.operation(1, 4)
        if self.word(REG+12) != ID:
            raise RuntimeError('JEDEC ID mismatch')

    def read_block(self, address):
        self.bus.write(REG+24, address)
        self.operation(2, 4)
        return struct.pack('<512I', *self.bus.read(DATA, 512))

    def quiet(self):
        active = {hex(a): v for a in CONTROLS if (v := self.word(a)) != 0}
        if active or not self.word(REG+8) & 8:
            raise RuntimeError(f'Outputs or acquisition active: {active}')

    def run(self, payload, recovery, record, operator_key, history=None, unchanged=False):
        if not 0 < len(payload) <= SLOT or len(recovery) != SLOT:
            raise ValueError('Invalid target or recovery slot')
        length = (len(payload)+SECTOR-1)//SECTOR*SECTOR
        prep = time.perf_counter()
        self.quiet()
        image = payload + recovery[len(payload):length]
        record.update(target_start=0, target_bytes=length, target_sha256=digest(image), jedec=ID,
                      sectors=length//SECTOR, board_path=self.bus.path.casefold(),
                      physical_board=history.physical_board if history else None,
                      last_sector_preserved=length-len(payload), programmed_bytes=0)
        evidence = history.match(record) if history and unchanged else None
        if evidence:
            record.update(verify_source='prior_full_readback', prior_verify=evidence, verified_bytes=0)
            self.seconds['prepare'] += time.perf_counter()-prep
            print('Reused complete Verify from', evidence['log'], flush=True)
            return
        # Check the identity of the live recovery image at both ends and verify
        # every byte that will survive the final erase. The full recovery MCS
        # and the board-specific last successful verify record supply rollback.
        for offset in sorted({0, SLOT-BLOCK, *range(len(payload)//BLOCK*BLOCK,length,BLOCK)}):
            if self.read_block(offset) != recovery[offset:offset+BLOCK]:
                raise ValueError(f'Installed image differs at {offset:#x}; capture current slot first')
        if history:
            history.begin_write()
        self.bus.write(REG+20, length)
        self.bus.write(REG+96, struct.unpack('>8I', operator_key))
        deadline=time.monotonic()+2
        while self.word(REG+8)&1:
            if time.monotonic()>deadline:
                raise TimeoutError('Maintenance login timed out')
        self.bus.write(REG+32, 0x55324152)
        self.seconds['prepare'] += time.perf_counter()-prep
        for base in range(0, length, SECTOR):
            self.bus.write(REG+24, base)
            t = time.perf_counter()
            self.operation(3, 8)
            self.seconds['erase'] += time.perf_counter()-t
            for offset in range(base, base+SECTOR, BLOCK):
                t = time.perf_counter()
                self.bus.write(REG+24, offset)
                self.bus.write(DATA, struct.unpack_from('<512I',image,offset))
                self.seconds['upload'] += time.perf_counter()-t
                t = time.perf_counter()
                self.operation(4, 5)
                self.seconds['program'] += time.perf_counter()-t
            record['programmed_bytes'] = base+SECTOR
            print(f'Programmed {base+SECTOR}/{length}',flush=True)
        self.bus.write(REG+32, 0)
        t = time.perf_counter()
        h = sha256()
        for offset in range(0,length,BLOCK):
            block = self.read_block(offset)
            if block != image[offset:offset+BLOCK]:
                raise ValueError(f'Full readback mismatch at {offset:#x}')
            h.update(block)
        self.seconds['verify'] = time.perf_counter()-t
        record['readback_sha256'] = h.hexdigest()
        record['verified_bytes'] = length
        record['verify_source'] = 'device_full_readback'


def checked(path, expected):
    data=path.read_bytes()
    if digest(data)!=expected:
        raise ValueError(f'SHA-256 mismatch for {path}')
    return data


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest='command',required=True)
    sub.add_parser('probe')
    inspect=sub.add_parser('inspect')
    inspect.add_argument('--recovery-mcs', type=Path, required=True)
    u = sub.add_parser('update')
    for name in ('manifest','factory-backup','recovery-mcs','log'):
        u.add_argument('--'+name, type=Path, required=True)
    u.add_argument('--installed-slot', type=Path, help='previous verified slot model for subsequent updates')
    u.add_argument('--installed-sha256', help='full-slot SHA-256 from previous successful update log')
    u.add_argument('--credential', type=Path,default=Path('D:/Project/Test/fx3_u2_credentials/operator.dpapi'))
    u.add_argument('--physical-board', required=True, help='stable physical board inventory label from the handover')
    u.add_argument('--unchanged-since-verify', action='store_true',
                   help='site records establish same board, no overlapping writes/recovery or boot anomaly')
    u.add_argument('--board-path', required=True, help='interface path obtained from probe on this board')
    u.add_argument('--manifest-sha256',required=True,help='digest from reviewed release record')
    args=ap.parse_args(argv)
    t=time.perf_counter()
    if args.command=='inspect':
        checked(args.recovery_mcs,DESKTOP_RECOVERY)
        recovery=intel_hex(args.recovery_mcs)
    if args.command=='update':
        from operator_key import load
        operator_key=load(args.credential)
        if not args.physical_board.strip():
            raise ValueError('Empty physical board inventory label')
        history=VerifyHistory(Path(os.environ['ProgramData'])/'VaporRadar'/'U2'/
                              (digest(operator_key)+'.json'), args.physical_board.strip())
        manifest=json.loads(checked(args.manifest,args.manifest_sha256))
        if manifest['abi']!=ABI or manifest['jedec']!=ID or manifest['start']!=0 or manifest['compress'] is not True:
            raise ValueError('Incompatible release manifest')
        payload=checked(args.manifest.parent/manifest['bin'],manifest['bin_sha256'])
        if intel_hex(args.manifest.parent/manifest['mcs'])!=payload or not 0<len(payload)<=SLOT:
            raise ValueError('SPIx4 MCS/BIN mismatch or oversize')
        checked(args.factory_backup, FACTORY_SHA)
        checked(args.recovery_mcs, DESKTOP_RECOVERY)
        recovery=intel_hex(args.recovery_mcs)
        if bool(args.installed_slot) != bool(args.installed_sha256):
            raise ValueError('Specify both previous slot file and digest')
        if args.installed_slot:
            recovery=checked(args.installed_slot,args.installed_sha256)
        next_path=args.log.with_suffix('.verified-slot.bin')
        if next_path.exists() or next_path==args.log:
            raise FileExistsError(next_path)
        log=args.log.open('x',encoding='utf-8',buffering=1)
        record={'manifest_sha256':args.manifest_sha256,'started_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())}
        log.write(json.dumps(record)+'\n')
    bus=None
    try:
        from gp01 import Board
        bus=Board()
        if args.command=='update' and bus.path.lower()!=args.board_path.lower():
            raise ValueError('Board interface path changed')
        updater=Updater(bus)
        updater.probe()
        print(f'GP01 maintenance ABI {ABI:#x}, U2 {ID:#x}; {bus.path}')
        if args.command=='inspect':
            for a in (0,0x00fff800,0x01000000,SLOT-BLOCK):
                block=updater.read_block(a)
                if block!=recovery[a:a+BLOCK]:
                    raise ValueError(f'Flash differs from installed desktop recovery at {a:#x}')
                print(f'{a:#010x} {len(block)} bytes SHA256 {digest(block)}')
        if args.command=='update':
            updater.seconds['prepare']=time.perf_counter()-t
            updater.run(payload,recovery,record,operator_key,history,args.unchanged_since_verify)
            slot=payload+recovery[len(payload):]
            with next_path.open('xb') as file:
                file.write(slot)
            record.update(verified_slot_model=str(next_path), slot_sha256=digest(slot))
            record['pass']=True
    except BaseException as e:
        if args.command=='update': record.update(error=repr(e), **{'pass':False})
        raise
    finally:
        try:
            if args.command=='update':
                record['elapsed_s']=time.perf_counter()-t
                if 'updater' in locals(): record['phase_s']=updater.seconds
                with log:
                    log.write(json.dumps(record)+'\n')
                    log.flush()
                    os.fsync(log.fileno())
                if record.get('pass') and record.get('verify_source')=='device_full_readback':
                    history.verified(args.log)
        finally:
            if bus is not None: bus.close()


if __name__=='__main__':
    main()
