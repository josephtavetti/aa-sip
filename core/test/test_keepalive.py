#!/usr/bin/env python3
"""Keep-alive test for TCP/TLS registrations (runs over TCP; TLS uses the
same code). Checks that:
  1. the app sends CRLF keep-alive pings on its registration connection
     (so routers don't drop it and incoming calls can still arrive), and
  2. if the server/router closes that connection, the app registers again
     right away over a new one.
  3. after sp_network_changed() it registers again on a new connection
     within seconds.
  4. it registers again when the registration is due by the wall clock,
     even if its own timer hasn't fired (the timer clock can stop while the
     device sleeps or macOS App Nap holds the app back).
  5. after the device was asleep, it reconnects and registers again.
Takes about 2.5 minutes (pings every 25 s).

usage: test_keepalive.py path/to/libsoftphone_core.so
"""
import ctypes as C
import re
import socket
import sys
import threading
import time

lib = C.CDLL(sys.argv[1])
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
srv.listen(5)
port = srv.getsockname()[1]

conns = []          # dicts: sock, registers, pings


def serve(c):
    st = {"sock": c, "registers": 0, "pings": 0}
    conns.append(st)
    buf = b""
    while True:
        try:
            d = c.recv(65535)
        except OSError:
            return
        if not d:
            return
        buf += d
        while True:
            if buf.startswith(b"\r\n\r\n"):
                st["pings"] += 1
                buf = buf[4:]
                continue
            if buf.startswith(b"\r\n"):
                buf = buf[2:]
                continue
            i = buf.find(b"\r\n\r\n")
            if i < 0:
                break
            m, buf = buf[:i].decode(errors="replace"), buf[i + 4:]
            if not m.startswith("REGISTER"):
                continue
            st["registers"] += 1
            h = lambda n: (re.search(r"^%s:.*$" % n, m, re.M | re.I) or [""])[0]
            contacts = "\r\n".join(x for x in re.findall(r"^Contact:.*$", m, re.M)
                                   if "expires=0" not in x)
            c.sendall((
                "SIP/2.0 200 OK\r\n%s;received=127.0.0.1\r\n%s\r\n%s;tag=t1\r\n%s\r\n%s\r\n%s\r\n"
                "Expires: 100\r\nContent-Length: 0\r\n\r\n"
                % (h("Via"), h("From"), h("To"), h("Call-ID"), h("CSeq"), contacts)).encode())


def acceptor():
    while True:
        c, _ = srv.accept()
        threading.Thread(target=serve, args=(c,), daemon=True).start()


threading.Thread(target=acceptor, daemon=True).start()
events = []
CB = C.CFUNCTYPE(None, C.c_void_p)


@CB
def on_event(p):
    events.append(C.string_at(p).decode())
    lib.sp_free_string(C.c_void_p(p))


cfg = b"sip_listen 127.0.0.1:0\nnet_interface 127.0.0.1\nmodule g711.so\n"
assert lib.sp_start(cfg, b"ka-test", on_event) == 0
out = C.create_string_buffer(256)
line = ('<sip:user@example.com>;outbound="sip:127.0.0.1:%d;transport=tcp";regint=600'
        % port).encode()
assert lib.sp_account_add(line, b"pw", out, 256) == 0

ok = True
def check(cond, what):
    global ok
    print(("ok   " if cond else "FAIL ") + what, flush=True)
    ok &= bool(cond)

time.sleep(31)
check(len(conns) == 1 and conns[0]["registers"] >= 1, "registered over one connection")
check(conns and conns[0]["pings"] >= 1, "keep-alive ping sent (%d)" % (conns[0]["pings"] if conns else 0))

conns[0]["sock"].shutdown(socket.SHUT_RDWR)   # router/server drops it
conns[0]["sock"].close()
time.sleep(31)
check(len(conns) >= 2 and conns[-1]["registers"] >= 1,
      "registered again on a new connection after it was dropped")

# phone switched networks: the app is told and must reconnect right away
before = len(conns)
check(lib.sp_network_changed() == 0, "network change accepted")
time.sleep(3)
check(len(conns) > before and conns[-1]["registers"] >= 1,
      "registered again on a new connection right after a network change")

# registration due by the wall clock (server granted 100 s) before the
# app's own timer (90 % of 600 s) fires
c = conns[-1]
regs = c["registers"]
check(lib.sp_test_clock_skew(45) == 0, "clock moved on 45 s")
time.sleep(53)
check(conns[-1] is c and c["registers"] > regs,
      "registered again when due by the wall clock (%d -> %d)" % (regs, c["registers"]))

# the computer slept for 10 minutes and the timer clock stood still
before = len(conns)
check(lib.sp_test_clock_skew(600) == 0, "clock moved on 600 s")
time.sleep(28)
check(len(conns) > before and conns[-1]["registers"] >= 1,
      "reconnected and registered again after sleeping")

lib.sp_stop()
print("PASS: keep-alive" if ok else "FAILED")
sys.exit(0 if ok else 1)
