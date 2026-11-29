import contextlib
import hashlib
import io
from pathlib import Path
import struct
import tempfile
import unittest
from update import ABI, BLOCK, ID, REG, DATA, SECTOR, SLOT, Updater, intel_hex


class Model:
    path='offline'
    def __init__(self,slot):
        self.mem=bytearray(slot); self.state=12; self.sequence=0; self.address=0
        self.words=[0]*512; self.key=False; self.erased=[]; self.reads=[]; self.drop_at=None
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


if __name__=='__main__': unittest.main()
