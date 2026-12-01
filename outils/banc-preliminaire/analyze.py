#!/usr/bin/env python3
"""Compare lines written vs received. usage: analyze.py EVENTS_TSV LAST_SEQ [t_cut_start t_cut_end]"""
import re, sys, collections
ev, last = sys.argv[1], int(sys.argv[2])
cut = (float(sys.argv[3]), float(sys.argv[4])) if len(sys.argv) > 4 else None
cnt = collections.Counter(); delay = {}; other = []
for line in open(ev):
    recv, payload = line.rstrip("\n").split("\t", 1)
    m = re.search(r"seq=(\d+) written=([\d.]+)", payload)
    if not m:
        other.append(payload[:160]); continue
    s = int(m.group(1)); cnt[s] += 1
    delay.setdefault(s, float(recv) - float(m.group(2)))
missing = [s for s in range(1, last + 1) if cnt[s] == 0]
dups = {s: c for s, c in cnt.items() if c > 1}
def ranges(xs):
    out = [];
    for x in xs:
        if out and x == out[-1][1] + 1: out[-1][1] = x
        else: out.append([x, x])
    return out
print(f"written={last} received_unique={len([s for s in cnt if s<=last])} missing={len(missing)} duplicates={sum(c-1 for c in dups.values())}")
print("missing ranges:", [(a, b, b - a + 1) for a, b in ranges(missing)][:20])
if dups: print("dup ranges:", [(a, b, b-a+1) for a, b in ranges(sorted(dups))][:20])
mx = max(delay.values()) if delay else 0
print(f"max delivery delay={mx:.1f}s")
if other: print("non-test events:", len(other)); [print("  ", o) for o in other[:15]]
