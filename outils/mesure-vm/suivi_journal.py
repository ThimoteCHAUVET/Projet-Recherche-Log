#!/usr/bin/env python3
"""Suit un journal (comme tail -F) et horodate chaque nouvelle ligne au moment où elle apparaît.

Le journal de l'agent Wazuh n'est daté qu'à la seconde. Ce suivi donne l'heure d'apparition de chaque
message (perte de connexion, file pleine, reconnexion...) avec une précision de l'ordre de 10 ms.

Usage : suivi_journal.py JOURNAL SORTIE      (s'arrête sur SIGTERM)
Format de SORTIE : "<epoch en secondes> <ligne d'origine>"
"""
import os
import signal
import sys
import time

src, dst = sys.argv[1], sys.argv[2]
stop = False


def arret(*_):
    global stop
    stop = True


signal.signal(signal.SIGTERM, arret)
signal.signal(signal.SIGINT, arret)

f = open(src, "rb")
f.seek(0, os.SEEK_END)
inode = os.fstat(f.fileno()).st_ino
reste = b""
with open(dst, "w", encoding="utf-8") as out:
    while not stop:
        bloc = f.read()
        if bloc:
            t = time.time()
            reste += bloc
            *lignes, reste = reste.split(b"\n")
            for l in lignes:
                out.write(f"{t:.6f} {l.decode('utf-8', 'replace')}\n")
            out.flush()
            continue
        try:  # le journal a tourné (rotation quotidienne de ossec.log)
            if os.stat(src).st_ino != inode:
                f.close()
                f = open(src, "rb")
                inode = os.fstat(f.fileno()).st_ino
        except FileNotFoundError:
            pass
        time.sleep(0.01)
