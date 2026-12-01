#!/usr/bin/env python3
"""Écrit des lignes de log numérotées, au format syslog, à débit fixe.

Usage : python3 gen.py FICHIER DEBIT RUN_ID
Exemple : python3 gen.py /var/log/testgen/app.log 20 E01-h1-60s-r1

Ctrl+C pour arrêter. SIGHUP rouvre le fichier (rotation en mode create).
"""
import os, signal, socket, sys, time

path, rate, run = sys.argv[1], float(sys.argv[2]), sys.argv[3]
host, pid = socket.gethostname(), os.getpid()
f = open(path, "a", buffering=1)          # mode ajout : indispensable pour copytruncate

def reopen(*_):
    global f
    f.close()
    f = open(path, "a", buffering=1)

signal.signal(signal.SIGHUP, reopen)
signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt))

seq, t0 = 0, time.time()
try:
    while True:
        seq += 1
        now = time.time()
        stamp = time.strftime("%b %d %H:%M:%S", time.localtime(now))
        f.write(f"{stamp} {host} testgen[{pid}]: RUN={run} SEQ={seq} WRITTEN={now:.3f}\n")
        wait = t0 + seq / rate - time.time()
        if wait > 0:
            time.sleep(wait)
except KeyboardInterrupt:
    signal.signal(signal.SIGINT, signal.SIG_IGN)   # un 2e Ctrl+C ne coupe plus l'affichage
    f.flush()
    print(f"\nRUN={run} : dernier SEQ écrit = {seq}")
