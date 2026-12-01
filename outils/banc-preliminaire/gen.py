#!/usr/bin/env python3
"""Write numbered syslog-style lines at a fixed rate. SIGHUP => reopen file (logrotate 'create' style).
usage: gen.py FILE RATE_PER_SEC SEQFILE"""
import os, sys, time, signal
path, rate, seqfile = sys.argv[1], float(sys.argv[2]), sys.argv[3]
seq = 0
f = open(path, "a", buffering=1)
def reopen(*_):
    global f
    f.close(); f = open(path, "a", buffering=1)
signal.signal(signal.SIGHUP, reopen)
period = 1.0 / rate
t0 = time.time()
while True:
    seq += 1
    now = time.time()
    f.write(time.strftime("%b %d %H:%M:%S", time.localtime(now)) + f" host app[1]: seq={seq} written={now:.3f}\n")
    if seq % 10 == 0:
        open(seqfile, "w").write(str(seq))
    nxt = t0 + seq * period
    d = nxt - time.time()
    if d > 0:
        time.sleep(d)
