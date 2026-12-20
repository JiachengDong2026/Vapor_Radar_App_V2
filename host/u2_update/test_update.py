from unittest import mock
import contextlib
import hashlib
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
from update import ABI, BLOCK, ID, REG, DATA, SECTOR, SLOT, Updater, VerifyHistory, intel_hex


class Model:
    path='offline'
    def __init__(self,slot):
        self.mem=bytearray(slot); self.state=12; self.sequence=0; self.address=0
        self.words=[0]*512; self.key=False; self.programmed=[]; self.erased=[]; self.reads=[]; self.drop_at=None
    def read(self,a,n=1):
        if a==DATA: return self.words
        if a==REG: return [0x55325550,ABI]
        return [{REG+8:self.state,REG+12:ID,REG+16:SLOT,REG+28:self.sequence}.get(a,0)]
    def write(self,a,v):
        if a==REG+96: self.key=True
        if a==REG+32 and v and not self.key: raise ValueError('credential required')
        if a==REG+24: self.address=v
        if a==DATA: self.words=v
        if a!=REG+28: return
        self.sequence+=1; start=self.address
        if v==2:
            self.reads.append(start)
            self.words=struct.unpack_from('<512I',self.mem,start)
        if v==3:
            self.erased.append(start); self.mem[start:start+SECTOR]=b'\xff'*SECTOR
        if v==4:
            self.programmed.append(start)
            if self.drop_at==start: raise OSError('lost transfer')
            struct.pack_into('<512I',self.mem,start,*self.words)


class Tests(unittest.TestCase):
    def test_boundary_rollback_and_one_verify(self):
        original=bytes(range(256))*(SLOT//256); dev=Model(original); up=Updater(dev); record={}
        image=b'\x92'*(SECTOR+19); up.probe()
        with contextlib.redirect_stdout(io.StringIO()): up.run(image,original,record,bytes(32))
        self.assertEqual(dev.erased,[0,SECTOR]); self.assertEqual(dev.mem,image+original[len(image):])
        self.assertEqual(dev.reads[-64:],list(range(0,2*SECTOR,BLOCK)))
        self.assertEqual(record['verified_bytes'],2*SECTOR)
        self.assertEqual(record['readback_sha256'],hashlib.sha256(dev.mem[:2*SECTOR]).hexdigest())
    def test_full_verify_reuse_and_invalidation(self):
        original = bytes([0xff])*SLOT
        with tempfile.TemporaryDirectory() as d, contextlib.redirect_stdout(io.StringIO()):
            dev = Model(original)
            up = Updater(dev)
            history = VerifyHistory(Path(d)/'last.json', 'bench-board-1')
            log = Path(d)/'first.jsonl'
            record = {'started_utc': '2026-11-29T10:00:00Z'}
            up.run(b'A', original, record, bytes(32), history, True)
            self.assertEqual((len(dev.erased),len(dev.programmed)), (1, 32))
            self.assertEqual(record['verify_source'], 'device_full_readback')
            record['pass'] = True
            log.write_text(json.dumps({'started_utc':record['started_utc']})+'\n'+json.dumps(record)+'\n')
            history.verified(log)
            current = bytes(dev.mem)
            dev.reads.clear()
            reused = {}
            up.run(b'A', current, reused, bytes(32), history, True)
            self.assertEqual((len(dev.erased),len(dev.programmed),dev.reads), (1,32,[]))
            self.assertEqual((reused['verify_source'],reused['verified_bytes'],reused['programmed_bytes']),
                             ('prior_full_readback',0,0))
            for field, value in [('physical_board','other'),('target_start',SECTOR),('board_path','other'),
                                 ('target_bytes',2*SECTOR),('target_sha256','wrong')]:
                with self.subTest(field=field): self.assertIsNone(history.match({**record,field:value}))
            for field, value in [('verified_bytes',BLOCK),('verify_source','prior_full_readback'),('pass',False)]:
                altered = {**record,field:value}
                log.write_text(json.dumps({'started_utc':record['started_utc']})+'\n'+json.dumps(altered)+'\n')
                history.verified(log)
                self.assertIsNone(history.match(record))
            log.write_text(json.dumps({'started_utc':record['started_utc']})+'\n'+json.dumps(record)+'\n')
            history.verified(log)
            changed = {}
            up.run(b'B', current, changed, bytes(32), history, True)
            self.assertEqual((len(dev.erased),len(dev.programmed)), (2,64))
            self.assertEqual((changed['verify_source'],changed['verified_bytes']), ('device_full_readback',SECTOR))
            self.assertIsNone(history.match(record))
            history.verified(log)
            dev.mem[32]=0x5a
            up.run(b'A', bytes(dev.mem), {}, bytes(32), history, True)
            self.assertEqual((len(dev.erased),len(dev.programmed)), (3,96))
            history.verified(log)
            log.write_text('damaged')
            self.assertIsNone(history.match(record))

    def test_disconnect_stops_before_next_erase(self):
        original=b'\xff'*SLOT; dev=Model(original); dev.drop_at=BLOCK; record={}
        with self.assertRaises(OSError): Updater(dev).run(b'A'*(2*SECTOR),original,record,bytes(32))
        self.assertEqual(dev.erased,[0]); self.assertNotIn('verified_bytes',record)
    def test_wrong_recovery(self):
        original=b'\xff'*SLOT; dev=Model(original); dev.mem[100]=0
        with self.assertRaises(ValueError): Updater(dev).run(b'A',original,{},bytes(32))
        self.assertFalse(dev.erased)
    def test_crc_and_gaps(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'test.mcs'; p.write_bytes(b':0100000011EE\n:00000001FF\n')
            self.assertEqual(intel_hex(p),b'\x11')
            for line in (b':0100000011FF',b':0100010011ED',b':020000040201F7'):
                p.write_bytes(line+b'\n:00000001FF\n')
                with self.assertRaises(ValueError): intel_hex(p)




class CypressTests(unittest.TestCase):
    def test_discovery_variants(self):
        import gp01
        path='\\\\?\\usb#vid_04b4&pid_00f1#abc'
        with mock.patch.object(gp01.subprocess, 'check_output', return_value=(path+'\n').encode()):
            self.assertEqual(gp01.Board._discover_interface(), (path, 'winusb'))
        with mock.patch.object(gp01.subprocess, 'check_output', side_effect=[b'', (path+'\n').encode()]):
            self.assertEqual(gp01.Board._discover_interface(), (path, 'cypress'))
        with mock.patch.object(gp01.subprocess, 'check_output', return_value=b''):
            with self.assertRaises(RuntimeError): gp01.Board._discover_interface()
        with mock.patch.object(gp01.subprocess, 'check_output', side_effect=[(path+'\n').encode(), (path+'2\n').encode()]):
            with self.assertRaises(RuntimeError): gp01.Board._discover_interface()

    def test_cypress_constants_and_header(self):
        import gp01
        self.assertEqual(gp01.SINGLE_TRANSFER.size, 38)
        self.assertEqual(gp01.IOCTL_ADAPT_SEND_EP0_CONTROL_TRANSFER, 0x220020)
        self.assertEqual(gp01.IOCTL_ADAPT_SEND_NON_EP0_TRANSFER, 0x220024)
        self.assertEqual(gp01.IOCTL_ADAPT_ABORT_PIPE, 0x220044)

    def test_board_roundtrip_mock_transport(self):
        import gp01
        b=gp01.Board.__new__(gp01.Board); b.backend='cypress'; b.pending=bytearray(); b.seq=0
        class T:
            def control_in(self,r): return b'GP01'+bytes(28)
            def bulk_out(self,f): self.frame=f
            def bulk_in(self):
                seq=struct.unpack_from('<I',self.frame,12)[0]; mid=struct.unpack_from('<H',self.frame,18)[0]
                payload=(struct.pack('<I',0)+struct.pack('<II',0x10,1)+struct.pack('<I',7)) if mid==2 else struct.pack('<I',0)
                h=struct.pack('<4sBBBBIIHHIQII',b'VLP1',1,0,2,10,44+len(payload),seq,1,mid,0,0,0,len(payload))+payload
                return h+struct.pack('<I',hashlib.crc32(h) if False else __import__('zlib').crc32(h))
        b.transport=T(); b.diag={'0xb1':(b'GP01'+bytes(28)).hex(),'0xb0':bytes(32).hex()}
        self.assertEqual(b.read(0x10), [7])
        b.write(0x10,7)

if __name__=='__main__': unittest.main()

