"""Read the lab operator credential with Windows DPAPI (CurrentUser)."""
import ctypes
from ctypes import wintypes


class Blob(ctypes.Structure):
    _fields_ = [('size', wintypes.DWORD), ('data', ctypes.POINTER(ctypes.c_ubyte))]


def load(path):
    encrypted = path.read_bytes()
    buf = (ctypes.c_ubyte * len(encrypted)).from_buffer_copy(encrypted)
    source, plain = Blob(len(buf), buf), Blob()
    decrypt = ctypes.WinDLL('crypt32', use_last_error=True).CryptUnprotectData
    decrypt.argtypes = [ctypes.POINTER(Blob), ctypes.c_void_p, ctypes.c_void_p,
                        ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(Blob)]
    if not decrypt(ctypes.byref(source), None, None, None, None, 1, ctypes.byref(plain)):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        if plain.size != 32:
            raise ValueError('Expected 32 operator credential bytes')
        return ctypes.string_at(plain.data, plain.size)
    finally:
        ctypes.memset(plain.data, 0, plain.size)
        free = ctypes.windll.kernel32.LocalFree
        free.argtypes = [ctypes.c_void_p]
        free.restype = ctypes.c_void_p
        free(plain.data)
