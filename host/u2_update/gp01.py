"""Exclusive WinUSB transport adapted from the board-qualified GP01 register client."""
import ctypes as c
from ctypes import wintypes as w
import secrets, struct, time, zlib, subprocess
from pathlib import Path

K=c.WinDLL('kernel32',use_last_error=True)
U=c.WinDLL('winusb',use_last_error=True)
H=c.c_void_p; P=c.POINTER(w.ULONG)
K.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,H,w.DWORD,w.DWORD,H]; K.CreateFileW.restype=H
K.CloseHandle.argtypes=[H]
U.WinUsb_Initialize.argtypes=[H,c.POINTER(H)]
U.WinUsb_Free.argtypes=[H]
U.WinUsb_SetPipePolicy.argtypes=[H,c.c_ubyte,w.ULONG,w.ULONG,H]
U.WinUsb_ReadPipe.argtypes=[H,c.c_ubyte,H,w.ULONG,P,H]
U.WinUsb_WritePipe.argtypes=[H,c.c_ubyte,H,w.ULONG,P,H]
class Setup(c.Structure):
    _pack_=1
    _fields_=[('kind',c.c_ubyte),('request',c.c_ubyte),('value',c.c_ushort),('index',c.c_ushort),('length',c.c_ushort)]
U.WinUsb_ControlTransfer.argtypes=[H,Setup,H,w.ULONG,P,H]
def check(ok):
    if not ok: raise c.WinError(c.get_last_error())

class Board:
    def __init__(self):
        listing=subprocess.check_output(['pnputil','/enum-interfaces','/enabled','/class','{F8F79424-22D5-4531-AEAE-8EBE7CE62A3D}']).decode(errors='replace')
        paths=[line[line.index('\\\\?\\'):].strip() for line in listing.splitlines() if '\\\\?\\' in line and 'vid_04b4&pid_00f1' in line.lower()]
        if len(paths)!=1: raise RuntimeError('Expected exactly one FX3 interface: '+repr(paths))
        self.path=paths[0];self.usb=H();self.pending=bytearray();self.seq=secrets.randbelow(1<<30)
        self.handle=K.CreateFileW(self.path,0xC0000000,0,None,3,0x40000080,None)
        if self.handle==H(-1).value: raise c.WinError(c.get_last_error())
        try:
            check(U.WinUsb_Initialize(self.handle,c.byref(self.usb)))
            for pipe in (0x86,0x02):
                timeout=w.ULONG(1000);check(U.WinUsb_SetPipePolicy(self.usb,pipe,3,4,c.byref(timeout)))
            self.diag={}
            for request in (0xb1,0xb0):
                buf=c.create_string_buffer(32); n=w.ULONG()
                check(U.WinUsb_ControlTransfer(self.usb,Setup(0xc0,request,0,0,32),buf,32,c.byref(n),None))
                if n.value!=32: raise RuntimeError('Short GP01 diagnostic')
                self.diag[hex(request)]=buf.raw.hex()
            if bytes.fromhex(self.diag['0xb1'])[:4]!=b'GP01':raise RuntimeError('Wrong GP01 signature')
        except BaseException:
            self.close()
            raise
    def command(self,address,value=None,count=1):
        self.seq+=1;mid=2 if value is None else 3
        values=[] if value is None else ([value] if isinstance(value,int) else value)
        if value is not None: count=len(values)
        if not 1<=count<=512: raise ValueError('Invalid word count')
        payload=struct.pack('<II',address,count)+struct.pack('<'+'I'*len(values),*values)
        header=struct.pack('<4sBBBBIIHHIQII',b'VLP1',1,0,1,10,44+len(payload),self.seq,1,mid,0,0,0,len(payload))
        frame=header+payload;frame+=struct.pack('<I',zlib.crc32(frame)); n=w.ULONG()
        check(U.WinUsb_WritePipe(self.usb,2,c.c_char_p(frame),len(frame),c.byref(n),None))
        if n.value!=len(frame):raise RuntimeError('Short USB write')
        deadline=time.monotonic()+4
        while time.monotonic()<deadline:
            while len(self.pending)>=40:
                size=struct.unpack_from('<I',self.pending,8)[0]
                if self.pending[:4]!=b'VLP1' or not 44<=size<=8236:raise RuntimeError('Bad VLP framing')
                aligned=(size+3)&~3
                if len(self.pending)<aligned:break
                f=bytes(self.pending[:size]);del self.pending[:aligned]
                if zlib.crc32(f[:-4])!=struct.unpack_from('<I',f,len(f)-4)[0]:raise RuntimeError('VLP CRC error')
                if f[4:6]!=b'\x01\x00' or f[7]!=10 or struct.unpack_from('<I',f,36)[0]!=len(f)-44: raise RuntimeError('Malformed VLP header')
                if struct.unpack_from('<I',f,12)[0]!=self.seq or f[6] not in (2,127):continue
                if struct.unpack_from('<HH',f,16)!=(1,mid):raise RuntimeError('Wrong ACK identity')
                status=struct.unpack_from('<I',f,40)[0]
                if status or f[6]!=2:raise RuntimeError(f'Register {address:04x} status={status}')
                if value is not None:
                    if len(f)!=48:raise RuntimeError('Wrong write ACK length')
                    return
                if len(f)!=56+4*count or struct.unpack_from('<II',f,44)!=(address,count):raise RuntimeError('Wrong read ACK range')
                return list(struct.unpack_from('<'+'I'*count,f,52))
            buf=c.create_string_buffer(65536);n=w.ULONG()
            ok=U.WinUsb_ReadPipe(self.usb,0x86,buf,len(buf),c.byref(n),None)
            if not ok and (c.get_last_error()!=121 or n.value):check(ok)
            if ok:self.pending.extend(buf.raw[:n.value])
        raise TimeoutError(f'No ACK for {address:04x}')
    def read(self,a,n=1):return self.command(a,count=n)
    def write(self,a,v):return self.command(a,v)
    def close(self):
        if self.usb: U.WinUsb_Free(self.usb); self.usb=H()
        if self.handle: K.CloseHandle(self.handle); self.handle=None
