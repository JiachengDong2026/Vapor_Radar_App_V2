"""GP01 VLP1 client supporting WinUSB and Cypress cyusb3.sys."""
import ctypes as c
from ctypes import wintypes as w
import secrets, struct, time, zlib, subprocess
WINUSB_GUID='{F8F79424-22D5-4531-AEAE-8EBE7CE62A3D}'; CYPRESS_GUID='{AE18AA60-7F6A-11D4-97DD-00010229B959}'
IOCTL_ADAPT_SEND_EP0_CONTROL_TRANSFER=0x00220020; IOCTL_ADAPT_SEND_NON_EP0_TRANSFER=0x00220024; IOCTL_ADAPT_ABORT_PIPE=0x00220044
SINGLE_TRANSFER=struct.Struct('<BBHHHIBBIIIIII')
if hasattr(c,'WinDLL'):
 K=c.WinDLL('kernel32',use_last_error=True); U=c.WinDLL('winusb',use_last_error=True); H=c.c_void_p; P=c.POINTER(w.ULONG)
 K.CreateFileW.argtypes=[w.LPCWSTR,w.DWORD,w.DWORD,H,w.DWORD,w.DWORD,H]; K.CreateFileW.restype=H; K.CloseHandle.argtypes=[H]
 class OVERLAPPED(c.Structure): _fields_=[('Internal',c.c_size_t),('InternalHigh',c.c_size_t),('Offset',w.DWORD),('OffsetHigh',w.DWORD),('hEvent',H)]
 K.CreateEventW.argtypes=[H,w.BOOL,w.BOOL,w.LPCWSTR]; K.CreateEventW.restype=H; K.WaitForSingleObject.argtypes=[H,w.DWORD]; K.WaitForSingleObject.restype=w.DWORD
 K.GetOverlappedResult.argtypes=[H,c.POINTER(OVERLAPPED),P,w.BOOL]; K.GetOverlappedResult.restype=w.BOOL; K.DeviceIoControl.argtypes=[H,w.DWORD,H,w.DWORD,H,w.DWORD,P,c.POINTER(OVERLAPPED)]; K.DeviceIoControl.restype=w.BOOL; K.ResetEvent.argtypes=[H]; K.ResetEvent.restype=w.BOOL
 U.WinUsb_Initialize.argtypes=[H,c.POINTER(H)]; U.WinUsb_Free.argtypes=[H]; U.WinUsb_SetPipePolicy.argtypes=[H,c.c_ubyte,w.ULONG,w.ULONG,H]; U.WinUsb_ReadPipe.argtypes=[H,c.c_ubyte,H,w.ULONG,P,H]; U.WinUsb_WritePipe.argtypes=[H,c.c_ubyte,H,w.ULONG,P,H]
 class Setup(c.Structure): _pack_=1; _fields_=[('kind',c.c_ubyte),('request',c.c_ubyte),('value',c.c_ushort),('index',c.c_ushort),('length',c.c_ushort)]
 U.WinUsb_ControlTransfer.argtypes=[H,Setup,H,w.ULONG,P,H]
else:
 K=U=None; H=object
 class OVERLAPPED: pass
 class Setup: pass
def check(ok):
 if not ok: raise c.WinError(c.get_last_error())
class _Cypress:
 def __init__(self,path):
  self.handle=K.CreateFileW(path,0xC0000000,0,None,3,0x40000080,None); check(self.handle!=c.c_void_p(-1).value); self.event=K.CreateEventW(None,True,False,None)
 def _io(self,code,data,size):
  buf=c.create_string_buffer(data,max(len(data),size)); ov=OVERLAPPED(); ov.hEvent=self.event; n=w.ULONG(); check(K.ResetEvent(self.event)); ok=K.DeviceIoControl(self.handle,code,buf,len(buf),buf,len(buf),c.byref(n),c.byref(ov))
  if not ok and c.get_last_error()!=997: check(ok)
  check(K.GetOverlappedResult(self.handle,c.byref(ov),c.byref(n),True)); out=buf.raw[:n.value]; check(len(out)>=38); check(struct.unpack_from('<I',out,14)[0]==0); return out
 def control_in(self,r):
  out=self._io(IOCTL_ADAPT_SEND_EP0_CONTROL_TRANSFER,SINGLE_TRANSFER.pack(0xc0,r,0,0,32,1000,0,0,0,0,0,0,38,32),70); p=out[38:70]; check(len(p)==32); return p
 def bulk_out(self,f):
  out=self._io(IOCTL_ADAPT_SEND_NON_EP0_TRANSFER,SINGLE_TRANSFER.pack(0,0,0,0,0,1000,0,2,0,0,0,0,38,len(f))+f,38+len(f))
  check(len(out)>=38 and struct.unpack_from('<I',out,34)[0]==len(f))
 def bulk_in(self):
  h=SINGLE_TRANSFER.pack(0,0,0,0,0,1000,0,0x86,0,0,0,0,38,65536); buf=c.create_string_buffer(h,38+65536); ov=OVERLAPPED(); ov.hEvent=self.event; n=w.ULONG(); check(K.ResetEvent(self.event)); ok=K.DeviceIoControl(self.handle,IOCTL_ADAPT_SEND_NON_EP0_TRANSFER,buf,len(buf),buf,len(buf),c.byref(n),c.byref(ov))
  if not ok and c.get_last_error()!=997: check(ok)
  if K.WaitForSingleObject(self.event,1000)==258:
   ab=c.create_string_buffer(b'\x86'); aov=OVERLAPPED(); aov.hEvent=K.CreateEventW(None,True,False,None); an=w.ULONG(); K.ResetEvent(aov.hEvent); K.DeviceIoControl(self.handle,IOCTL_ADAPT_ABORT_PIPE,ab,1,ab,1,c.byref(an),c.byref(aov)); K.WaitForSingleObject(aov.hEvent,1000); K.GetOverlappedResult(self.handle,c.byref(aov),c.byref(an),True); K.CloseHandle(aov.hEvent); K.GetOverlappedResult(self.handle,c.byref(ov),c.byref(n),True); return b''
  check(K.GetOverlappedResult(self.handle,c.byref(ov),c.byref(n),True)); return buf.raw[38:min(n.value,38+65536)]
 def close(self):
  if getattr(self,'event',None): K.CloseHandle(self.event); self.event=None
  if getattr(self,'handle',None): K.CloseHandle(self.handle); self.handle=None
class Board:
 def __init__(self):
  self.path,self.backend=self._discover_interface(); self.usb=H() if self.backend=='winusb' else None; self.handle=None; self.pending=bytearray(); self.seq=secrets.randbelow(1<<30)
  try:
   if self.backend=='winusb':
    self.handle=K.CreateFileW(self.path,0xc0000000,0,None,3,0x40000080,None); check(self.handle!=c.c_void_p(-1).value); check(U.WinUsb_Initialize(self.handle,c.byref(self.usb)))
    for p in (0x86,2): t=w.ULONG(1000); check(U.WinUsb_SetPipePolicy(self.usb,p,3,4,c.byref(t)))
   else: self.transport=_Cypress(self.path)
   self.diag={hex(r):self._control_in(r).hex() for r in (0xb1,0xb0)}; check(bytes.fromhex(self.diag['0xb1'])[:4]==b'GP01')
  except BaseException: self.close(); raise
 @staticmethod
 def _discover_interface():
  found=[]
  for guid,backend in ((WINUSB_GUID,'winusb'),(CYPRESS_GUID,'cypress')):
   out=subprocess.check_output(['pnputil','/enum-interfaces','/enabled','/class',guid]).decode(errors='replace')
   for line in out.splitlines():
    if '\\\\?\\' in line and 'vid_04b4&pid_00f1' in line.lower(): found.append((line[line.index('\\\\?\\'):].strip(),backend))
  d={};
  for p,b in found:
   d.setdefault(p.lower(),(p,b))
  if len(d)!=1: raise RuntimeError('Expected exactly one FX3 interface: '+repr(list(d.values())))
  return next(iter(d.values()))
 def _control_in(self,r):
  if self.backend=='cypress': return self.transport.control_in(r)
  buf=c.create_string_buffer(32); n=w.ULONG(); check(U.WinUsb_ControlTransfer(self.usb,Setup(0xc0,r,0,0,32),buf,32,c.byref(n),None)); check(n.value==32); return buf.raw
 def _bulk_out(self,f):
  if self.backend=='cypress': return self.transport.bulk_out(f)
  n=w.ULONG(); check(U.WinUsb_WritePipe(self.usb,2,c.c_char_p(f),len(f),c.byref(n),None)); check(n.value==len(f))
 def _bulk_in(self):
  if self.backend=='cypress': return self.transport.bulk_in()
  buf=c.create_string_buffer(65536); n=w.ULONG(); ok=U.WinUsb_ReadPipe(self.usb,0x86,buf,len(buf),c.byref(n),None)
  if not ok and (c.get_last_error()!=121 or n.value): check(ok)
  return buf.raw[:n.value] if ok else b''
 def command(self,address,value=None,count=1):
  self.seq+=1; mid=2 if value is None else 3
  vals=[] if value is None else ([value] if isinstance(value,int) else value)
  count=len(vals) if value is not None else count
  if not 1<=count<=512: raise ValueError('Invalid word count')
  payload=struct.pack('<II',address,count)+struct.pack('<'+'I'*len(vals),*vals)
  f=struct.pack('<4sBBBBIIHHIQII',b'VLP1',1,0,1,10,44+len(payload),self.seq,1,mid,0,0,0,len(payload))+payload
  self._bulk_out(f+struct.pack('<I',zlib.crc32(f))); end=time.monotonic()+4
  while time.monotonic()<end:
   while len(self.pending)>=40:
    size=struct.unpack_from('<I',self.pending,8)[0]
    if self.pending[:4]!=b'VLP1' or not 44<=size<=8236: raise RuntimeError('Bad VLP framing')
    aligned=(size+3)&~3
    if len(self.pending)<aligned: break
    x=bytes(self.pending[:size]); del self.pending[:aligned]
    if zlib.crc32(x[:-4])!=struct.unpack_from('<I',x,len(x)-4)[0]: raise RuntimeError('VLP CRC error')
    if x[4:6]!=b'\x01\x00' or x[7]!=10 or struct.unpack_from('<I',x,36)[0]!=len(x)-44: raise RuntimeError('Malformed VLP header')
    if struct.unpack_from('<I',x,12)[0]!=self.seq or x[6] not in (2,127): continue
    if struct.unpack_from('<HH',x,16)!=(1,mid): raise RuntimeError('Wrong ACK identity')
    status=struct.unpack_from('<I',x,40)[0]
    if status or x[6]!=2: raise RuntimeError(f'Register {address:04x} status={status}')
    if value is not None:
     if len(x)!=48: raise RuntimeError('Wrong write ACK length')
     return
    if len(x)!=56+4*count or struct.unpack_from('<II',x,44)!=(address,count): raise RuntimeError('Wrong read ACK range')
    return list(struct.unpack_from('<'+'I'*count,x,52))
   self.pending.extend(self._bulk_in())
  raise TimeoutError(f'No ACK for {address:04x}')
 def read(self,a,n=1): return self.command(a,count=n)
 def write(self,a,v): return self.command(a,v)
 def close(self):
  if getattr(self,'transport',None): self.transport.close(); self.transport=None
  if getattr(self,'usb',None): U.WinUsb_Free(self.usb); self.usb=None
  if getattr(self,'handle',None): K.CloseHandle(self.handle); self.handle=None










