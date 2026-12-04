#!/usr/bin/env python3
"""Regroupe les résultats de tous les essais par scénario (médiane, min et max sur les répétitions).

Usage : synthese.py DOSSIER_DES_RESULTATS [PREFIXE_EXPERIENCE]
  ex.   synthese.py /root/mesures E05

Écrit synthese.md (tableau à recopier dans le cahier) et synthese.csv dans DOSSIER_DES_RESULTATS.
Ne lit que les fichiers analyse/resume.json produits par analyse.py.
"""
import csv
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def agg(xs):
    xs = [x for x in xs if x is not None]
    if not xs:
        return "-"
    m = statistics.median(xs)
    if min(xs) == max(xs):
        return f"{m:g}"
    return f"{m:g} [{min(xs):g} ; {max(xs):g}]"


def main(racine, prefixe=""):
    racine = Path(racine)
    groupes = defaultdict(list)
    for p in sorted(racine.glob(f"{prefixe}*/analyse/resume.json")):
        r = json.loads(p.read_text(encoding="utf-8"))
        groupes[r["scenario"]].append(r)

    colonnes = [
        ("Scénario", lambda rs: rs[0]["scenario"]),
        ("Description", lambda rs: rs[0]["description"]),
        ("Répét.", lambda rs: str(len(rs))),
        ("% reçues", lambda rs: agg([r["completude_pct"] for r in rs])),
        ("Perdues", lambda rs: agg([r["perdues"] for r in rs])),
        ("Prévues (modèle)", lambda rs: agg([r["modele"]["prevision_pertes"] for r in rs])),
        ("Perdues dans la fenêtre", lambda rs: agg([r["modele"]["pertes_observees_fenetre"] for r in rs])),
        ("Doublons", lambda rs: agg([r["doublons"] for r in rs])),
        ("Altérées", lambda rs: agg([r["alterees"] for r in rs])),
        ("Octet nul reçues", lambda rs: agg([r["lignes_nul"]["recues"] for r in rs])),
        ("Détection (s)", lambda rs: agg([r["temps_rel_T0_s"]["detection"] for r in rs])),
        ("Fenêtre effective (s)", lambda rs: agg([r["temps_rel_T0_s"]["fenetre_effective_s"] for r in rs])),
        ("Écart d'heure médian dans la fenêtre (s)",
         lambda rs: agg([(r["ecart_horodatage_s"]["dans_fenetre"] or {}).get("mediane") for r in rs])),
        ("Écart d'heure max (s)",
         lambda rs: agg([(r["ecart_horodatage_s"]["dans_fenetre"] or r["ecart_horodatage_s"]["hors_fenetre"] or {}).get("max") for r in rs])),
        ("Rattrapage (s)", lambda rs: agg([r["rattrapage_s"] for r in rs])),
    ]

    lignes = [[f(groupes[sc]) for _, f in colonnes] for sc in sorted(groupes)]
    md = ["| " + " | ".join(c for c, _ in colonnes) + " |", "|" + "---|" * len(colonnes)]
    md += ["| " + " | ".join(l) + " |" for l in lignes]
    md.append("")
    md.append("Valeurs : médiane sur les répétitions, [min ; max] quand elles diffèrent.")
    (racine / "synthese.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    with open(racine / "synthese.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow([c for c, _ in colonnes])
        w.writerows(lignes)
    print("\n".join(md))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "")
