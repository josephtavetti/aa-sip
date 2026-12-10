#!/usr/bin/env python3
"""Regression test: editing/removing an account while its REGISTER is still
pending must not crash (heap-use-after-free in sipreg, seen on macOS).

A fake registrar answers 401 and then stays silent, so the authenticated
REGISTER is still in flight when the account is removed and re-added.
Run against an AddressSanitizer build; ASan aborts (non-zero exit) on error.

usage: regress_edit_while_registering.py path/to/libsoftphone_core.so
"""
import ctypes as C
import re
import socket
import sys
import threading
import time

lib = C.CDLL(sys.argv[1])

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", 0))
port = sock.getsockname()[1]


def registrar():
    while True:
        data, addr = sock.recvfrom(65535)
        m = data.decode(errors="replace")
        if not m.startswith("REGISTER") or "Authorization:" in m:
            continue                      # silent after the challenge
        h = lambda n: (re.search(r"^%s:.*$" % n, m, re.M | re.I) or [""])[0]
        to = h("To") if "tag=" in h("To") else h("To") + ";tag=t1"
        sock.sendto((
            "SIP/2.0 401 Unauthorized\r\n%s\r\n%s\r\n%s\r\n%s\r\n%s\r\n"
            'WWW-Authenticate: Digest realm="test", nonce="n1", algorithm=MD5\r\n'
            "Content-Length: 0\r\n\r\n"
            % (h("Via"), h("From"), to, h("Call-ID"), h("CSeq"))).encode(), addr)


threading.Thread(target=registrar, daemon=True).start()

CB = C.CFUNCTYPE(None, C.c_void_p)


@CB
def on_event(p):
    lib.sp_free_string(C.c_void_p(p))


cfg = b"sip_listen 127.0.0.1:0\nnet_interface 127.0.0.1\nmodule g711.so\n"
assert lib.sp_start(cfg, b"regress", on_event) == 0
out = C.create_string_buffer(256)
line = ('<sip:user@example.com>;outbound="sip:127.0.0.1:%d";regint=600'
        % port).encode()
assert lib.sp_account_add(line, b"pw", out, 256) == 0
aor = out.value
for i in range(6):                        # user edits the account repeatedly
    time.sleep(0.7 + i * 0.3)
    assert lib.sp_account_remove(aor) == 0
    assert lib.sp_account_add(line, b"pw%d" % i, out, 256) == 0
time.sleep(40)                            # let pending transactions time out
lib.sp_stop()
print("PASS: edit while registering")
