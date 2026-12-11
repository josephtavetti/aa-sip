#!/usr/bin/env python3
"""NAT test: the registered Contact must be the public address the
registrar reports in Via received/rport (as Twilio does), not the local one,
otherwise incoming calls cannot reach the app (Twilio error 32011).

usage: test_nat_contact.py path/to/libsoftphone_core.so
"""
import ctypes as C
import re
import socket
import sys
import threading
import time

PUB = "203.0.113.7"
PUBPORT = 40123

lib = C.CDLL(sys.argv[1])
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", 0))
port = sock.getsockname()[1]
registers = []


def registrar():
    while True:
        data, addr = sock.recvfrom(65535)
        m = data.decode(errors="replace")
        if not m.startswith("REGISTER"):
            continue
        registers.append(m)
        h = lambda n: (re.search(r"^%s:.*$" % n, m, re.M | re.I) or [""])[0]
        via = h("Via").replace(";rport", ";rport=%d" % PUBPORT) + ";received=" + PUB
        to = h("To") + ";tag=t1"
        contacts = "\r\n".join(c for c in re.findall(r"^Contact:.*$", m, re.M)
                               if "expires=0" not in c)
        sock.sendto((
            "SIP/2.0 200 OK\r\n%s\r\n%s\r\n%s\r\n%s\r\n%s\r\n%s\r\n"
            "Content-Length: 0\r\n\r\n"
            % (via, h("From"), to, h("Call-ID"), h("CSeq"), contacts)).encode(), addr)


threading.Thread(target=registrar, daemon=True).start()
events = []
CB = C.CFUNCTYPE(None, C.c_void_p)


@CB
def on_event(p):
    events.append(C.string_at(p).decode())
    lib.sp_free_string(C.c_void_p(p))


lib.sp_default_config.restype = C.c_void_p
cfg = b"sip_listen 127.0.0.1:0\nnet_interface 127.0.0.1\nmodule g711.so\n"
assert lib.sp_start(cfg, b"nat-test", on_event) == 0
out = C.create_string_buffer(256)
line = ('<sip:user@example.com>;outbound="sip:127.0.0.1:%d";regint=600'
        % port).encode()
assert lib.sp_account_add(line, b"pw", out, 256) == 0
for _ in range(50):
    if len(registers) >= 2:
        break
    time.sleep(0.1)
time.sleep(0.5)
lib.sp_stop()

ok = True
def check(cond, what):
    global ok
    print(("ok   " if cond else "FAIL ") + what)
    ok &= bool(cond)

check(len(registers) >= 2, "re-registered after learning public address (%d REGISTERs)" % len(registers))
if len(registers) >= 2:
    last = registers[1]               # [0] local, [1] rewrite, [2] unregister on stop
    check(re.search(r"Contact: <sip:user@%s:%d>;expires=600" % (re.escape(PUB), PUBPORT), last), "Contact uses public %s:%d" % (PUB, PUBPORT))
    check(re.search(r"Contact: <sip:[^>]*@127\.0\.0\.1:\d+>;expires=0", last),
          "old local binding removed (expires=0)")
check(any('"REGISTER_OK"' in e for e in events), "REGISTER_OK event")
print("PASS: NAT contact rewrite" if ok else "FAILED")
sys.exit(0 if ok else 1)
