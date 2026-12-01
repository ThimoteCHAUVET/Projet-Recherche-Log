#!/usr/bin/env python3
"""Générateur de lignes de log numérotées pour le banc de mesure (protocole v2).

Écrit RATE lignes par seconde dans OUT (fichier surveillé par l'agent Wazuh) et
tient en parallèle SENT, la vérité terrain (un CSV hors du dossier surveillé).

Format d'une ligne (horodatage ISO 8601 à la microseconde, reconnu par le
prédécodeur Wazuh 4.14.11, voir src/analysisd/cleanevent.c) :

  2026-12-07T10:15:02.123456+00:00 poste-01 gen[812]: RUN=<run> SEQ=0000123 CAT=<cat> SHA=<sha256> MSG=<texte>

SHA = sha256("RUN|SEQ|HORODATAGE|CAT|MSG") en UTF-8.

Catégories (CAT), choisies selon le numéro de ligne :
  std     ligne courte en ASCII (le cas général)
  acc     ligne avec accents et symboles UTF-8 (une sur 10)
  l2k     ligne de 2 Ko (une sur 50)
  l70k    ligne de 70 Ko, au-delà de la limite de 65 536 octets (une sur 200)
  nul     ligne contenant un octet nul (une sur 500, désactivable avec --sans-nul)

SIGHUP : ferme et rouvre OUT (rotation logrotate en mode "create").
SIGTERM / SIGINT : arrêt propre, SENT est vidé sur le disque.

Usage :
  gen.py --run E05-S1b-r03 --rate 20 --out /var/log/gen/gen.log --sent /root/mesures/E05-S1b-r03/sent.csv
"""
import argparse
import datetime as dt
import hashlib
import os
import signal
import socket
import sys
import time

ACC = "Événement reçu : élève, garçon, cœur, Ærø, déjà vu, 10 €, «guillemets», naïveté"


def categorie(seq, avec_nul):
    if avec_nul and seq % 500 == 250:
        return "nul"
    if seq % 200 == 0:
        return "l70k"
    if seq % 50 == 0:
        return "l2k"
    if seq % 10 == 0:
        return "acc"
    return "std"


def message(cat, seq):
    if cat == "std":
        return f"ligne de test numero {seq}"
    if cat == "acc":
        return ACC
    if cat == "l2k":
        return ("abcdefghij" * 205)[:2048]
    if cat == "l70k":
        return ("0123456789" * 7200)[:71680]
    if cat == "nul":
        return "avant\x00apres"
    raise ValueError(cat)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--rate", type=float, required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sent", required=True)
    ap.add_argument("--host", default=socket.gethostname())
    ap.add_argument("--sans-nul", action="store_true")
    a = ap.parse_args()

    pid = os.getpid()
    state = {"f": open(a.out, "a", encoding="utf-8", newline="\n"), "stop": False}

    def reopen(*_):
        state["f"].close()
        state["f"] = open(a.out, "a", encoding="utf-8", newline="\n")

    def stop(*_):
        state["stop"] = True

    signal.signal(signal.SIGHUP, reopen)
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    sent = open(a.sent, "w", encoding="utf-8", newline="\n")
    sent.write("run,seq,cat,horodatage,epoch_ns,octets,sha\n")

    period = 1.0 / a.rate
    t0 = time.monotonic()
    seq = 0
    while not state["stop"]:
        seq += 1
        cat = categorie(seq, not a.sans_nul)
        msg = message(cat, seq)
        ns = time.time_ns()
        iso = dt.datetime.fromtimestamp(ns / 1e9, tz=dt.timezone.utc).isoformat(timespec="microseconds")
        sha = hashlib.sha256(f"{a.run}|{seq}|{iso}|{cat}|{msg}".encode("utf-8")).hexdigest()
        line = f"{iso} {a.host} gen[{pid}]: RUN={a.run} SEQ={seq:07d} CAT={cat} SHA={sha} MSG={msg}\n"
        state["f"].write(line)
        state["f"].flush()
        sent.write(f"{a.run},{seq},{cat},{iso},{ns},{len(line.encode('utf-8'))},{sha}\n")
        if seq % 20 == 0:
            sent.flush()
        delay = t0 + seq * period - time.monotonic()
        if delay > 0:
            time.sleep(delay)

    state["f"].close()
    sent.flush()
    os.fsync(sent.fileno())
    sent.close()
    print(f"gen: arrêt après {seq} lignes", file=sys.stderr)


if __name__ == "__main__":
    main()
