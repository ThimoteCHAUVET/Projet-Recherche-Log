#!/usr/bin/env python3
"""Compare les lignes écrites sur le poste et celles reçues par Wazuh (archives.json).

Usage : python3 compare.py RUN_ID archives.json app.log [app.log.1 ...]
Le fichier source (et le fichier tourné s'il y a eu rotation) est la vérité terrain.
"""
import collections, json, re, statistics, sys
from datetime import datetime

run, archives, sources = sys.argv[1], sys.argv[2], sys.argv[3:]
pat = re.compile(r"RUN=(\S+) SEQ=(\d+) WRITTEN=([\d.]+)")

# 1. Ce qui a été écrit sur le poste
written = {}
for path in sources:
    for line in open(path, errors="replace"):
        m = pat.search(line)
        if m and m.group(1) == run:
            written[int(m.group(2))] = float(m.group(3))

# 2. Ce que Wazuh a reçu
received = collections.Counter()
ecart = {}
for line in open(archives, errors="replace"):
    if f"RUN={run} " not in line:
        continue
    ev = json.loads(line)
    m = pat.search(ev.get("full_log", ""))
    if not m or m.group(1) != run:
        continue
    seq = int(m.group(2))
    received[seq] += 1
    ts = datetime.strptime(ev["timestamp"], "%Y-%m-%dT%H:%M:%S.%f%z").timestamp()
    ecart.setdefault(seq, ts - float(m.group(3)))

def plages(nums):
    out = []
    for n in sorted(nums):
        if out and n == out[-1][1] + 1:
            out[-1][1] = n
        else:
            out.append([n, n])
    return out

missing = [s for s in written if received[s] == 0]
dups = sum(c - 1 for c in received.values() if c > 1)
extra = [s for s in received if s not in written]

print(f"RUN={run}")
print(f"écrites            : {len(written)}")
print(f"reçues (distinctes): {len(written) - len(missing)}")
print(f"perdues            : {len(missing)}")
for a, b in plages(missing)[:20]:
    print(f"   SEQ {a} à {b} ({b - a + 1} lignes), écrites entre {written[a]:.1f} et {written[b]:.1f} (epoch)")
print(f"doublons           : {dups}")
if extra:
    print(f"reçues mais absentes du fichier source : {len(extra)}")
if ecart:
    v = sorted(ecart.values())
    print(f"écart timestamp Wazuh - heure d'écriture : min {v[0]:.1f} s, "
          f"médiane {statistics.median(v):.1f} s, max {v[-1]:.1f} s")
    print(f"lignes avec un écart > 5 s : {sum(1 for x in v if x > 5)}")
