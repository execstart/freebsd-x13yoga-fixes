#!/usr/local/bin/python3 -I
"""Run one PAM authentication for a service, as the lock screen would. Usage: pam-test.py SERVICE"""
import ctypes as C, getpass, sys
pam, libc = C.CDLL("libpam.so"), C.CDLL(None)
libc.calloc.restype = C.c_void_p
class Msg(C.Structure): _fields_ = [("style", C.c_int), ("msg", C.c_char_p)]
CONV = C.CFUNCTYPE(C.c_int, C.c_int, C.POINTER(C.POINTER(Msg)), C.POINTER(C.c_void_p), C.c_void_p)
def talk(n, msgs, resp, _):
    for i in range(n):
        print("  module says:", msgs[i].contents.msg.decode(errors="replace"))
        if msgs[i].contents.style in (1, 2):
            return 6  # this test never types a password
    resp[0] = libc.calloc(n, 16)
    return 0
class Conv(C.Structure): _fields_ = [("conv", CONV), ("data", C.c_void_p)]
conv, handle = Conv(CONV(talk), None), C.c_void_p()
pam.pam_strerror.restype = C.c_char_p
rc = pam.pam_start(sys.argv[1].encode(), getpass.getuser().encode(), C.byref(conv), C.byref(handle))
assert rc == 0, rc
rc = pam.pam_authenticate(handle, 0)
print("result", rc, pam.pam_strerror(handle, rc).decode())
pam.pam_end(handle, rc)
