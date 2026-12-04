#!/usr/bin/env python3
"""Exporte tous les indicateurs (KPI) des essais en CSV et produit des graphiques et une page de synthèse.

Usage : kpi.py DOSSIER_RESULTATS SORTIE
  ex.   kpi.py results/2026-12-03-protocole-v2-docker results/2026-12-03-protocole-v2-docker/kpi

Lit, pour chaque essai trouvé sous DOSSIER_RESULTATS (tout dossier qui contient analyse/resume.json) :
analyse/resume.json, analyse/delais.csv, analyse/manquants.csv et temps.env. Ne modifie aucun fichier d'essai.

Écrit dans SORTIE :
  kpi-essais.csv          une ligne par essai, tous les indicateurs de resume.json mis à plat
  kpi-scenarios.csv       une ligne par scénario (nombre d'essais, médiane, min, max des principaux indicateurs)
  pertes-par-phase.csv    pertes de chaque essai par phase (avant détection, après détection, ...)
  pertes-par-categorie.csv  lignes envoyées et reçues par catégorie (courte, accents, 2 Ko, 70 Ko, octet nul)
  plages-perdues.csv      chaque plage de lignes perdues, avec son heure relative à la panne
  delais-tous.csv         écart d'heure de chaque ligne reçue, tous essais (base des histogrammes)
  graphiques/*.png        graphiques (matplotlib)
  rapport.html            page autonome avec les tableaux et les graphiques
Dépendance : matplotlib (pip install matplotlib) ; sans elle, seuls les CSV sont écrits.
"""
import base64
import csv
import html
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

try:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
except ImportError:  # les CSV restent utiles sans graphiques
    plt = None


def aplatir(d, prefixe=""):
    out = {}
    for k, v in d.items():
        cle = f"{prefixe}{k}"
        if isinstance(v, dict):
            out.update(aplatir(v, cle + "."))
        elif isinstance(v, list):
            out[cle + ".nombre"] = len(v)
        else:
            out[cle] = v
    return out


def lire_env(p):
    env = {}
    if p.exists():
        for ligne in p.read_text(encoding="utf-8", errors="replace").splitlines():
            if "=" in ligne:
                k, v = ligne.split("=", 1)
                env[k.strip()] = v.strip().strip('"')
    return env


def lire_csv(p):
    if not p.exists():
        return []
    with open(p, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh))


def ecrire_csv(p, lignes, colonnes=None):
    colonnes = colonnes or sorted({k for l in lignes for k in l})
    with open(p, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=colonnes, extrasaction="ignore")
        w.writeheader()
        w.writerows(lignes)


def agg(xs):
    xs = [x for x in xs if isinstance(x, (int, float))]
    if not xs:
        return {"n": 0, "mediane": "", "min": "", "max": ""}
    return {"n": len(xs), "mediane": statistics.median(xs), "min": min(xs), "max": max(xs)}


def main(racine, sortie):
    racine, sortie = Path(racine), Path(sortie)
    (sortie / "graphiques").mkdir(parents=True, exist_ok=True)
    essais = []
    for rj in sorted(racine.rglob("analyse/resume.json")):
        d = rj.parent.parent
        if sortie in d.parents or d == sortie:
            continue
        r = json.loads(rj.read_text(encoding="utf-8"))
        env = lire_env(d / "temps.env")
        T0 = float(env["T0"]) if "T0" in env else None
        essais.append({"dossier": d, "res": r, "T0": T0,
                       "delais": lire_csv(rj.parent / "delais.csv"),
                       "manquants": lire_csv(rj.parent / "manquants.csv")})
    if not essais:
        sys.exit(f"aucun analyse/resume.json sous {racine}")
    essais.sort(key=lambda e: e["res"]["run"])

    # 1. Une ligne par essai, tout resume.json à plat
    lignes = []
    for e in essais:
        l = aplatir(e["res"])
        l["dossier"] = str(e["dossier"].relative_to(racine))
        l["experience"] = e["res"]["run"].split("-")[0]
        lignes.append(l)
    premieres = ["run", "experience", "scenario", "description", "panne", "duree_s", "action", "queue_size",
                 "completude_pct", "perdues", "modele.prevision_pertes", "modele.pertes_observees_fenetre", "modele.ecart"]
    autres = sorted({k for l in lignes for k in l} - set(premieres))
    ecrire_csv(sortie / "kpi-essais.csv", lignes, premieres + autres)

    # 2. Une ligne par scénario
    indicateurs = {
        "completude_pct": lambda r: r["completude_pct"],
        "perdues": lambda r: r["perdues"],
        "prevision_pertes": lambda r: r["modele"]["prevision_pertes"],
        "pertes_fenetre": lambda r: r["modele"]["pertes_observees_fenetre"],
        "ecart_modele": lambda r: r["modele"]["ecart"],
        "detection_s": lambda r: r["temps_rel_T0_s"]["detection"],
        "file_pleine_s": lambda r: r["temps_rel_T0_s"]["file_pleine"],
        "reconnexion_s": lambda r: r["temps_rel_T0_s"]["reconnexion"],
        "fenetre_effective_s": lambda r: r["temps_rel_T0_s"]["fenetre_effective_s"],
        "rattrapage_s": lambda r: r["rattrapage_s"],
        "ecart_heure_med_hors_s": lambda r: (r["ecart_horodatage_s"]["hors_fenetre"] or {}).get("mediane"),
        "ecart_heure_max_hors_s": lambda r: (r["ecart_horodatage_s"]["hors_fenetre"] or {}).get("max"),
        "ecart_heure_med_fen_s": lambda r: (r["ecart_horodatage_s"]["dans_fenetre"] or {}).get("mediane"),
        "ecart_heure_max_fen_s": lambda r: (r["ecart_horodatage_s"]["dans_fenetre"] or {}).get("max"),
        "doublons": lambda r: r["doublons"] if isinstance(r["doublons"], (int, float)) else len(r["doublons"] or []),
        "alterees": lambda r: r["alterees"],
        "alertes_buffer": lambda r: r["alertes_buffer"] if isinstance(r["alertes_buffer"], (int, float)) else len(r["alertes_buffer"] or []),
        "predecodeur_identique": lambda r: r["predecodeur_timestamp"]["identique"],
        "predecodeur_different": lambda r: r["predecodeur_timestamp"]["different"],
    }
    par_sc = defaultdict(list)
    for e in essais:
        par_sc[e["res"]["scenario"]].append(e["res"])
    lignes_sc = []
    for sc, rs in sorted(par_sc.items()):
        l = {"scenario": sc, "description": rs[0]["description"], "essais": len(rs),
             "runs": " ".join(r["run"] for r in rs)}
        for nom, f in indicateurs.items():
            def sur(r, f=f):
                try:
                    return f(r)
                except (KeyError, TypeError):
                    return None
            a = agg([sur(r) for r in rs])
            l[nom] = a["mediane"]
            l[nom + "_min"] = a["min"]
            l[nom + "_max"] = a["max"]
        lignes_sc.append(l)
    cols_sc = ["scenario", "description", "essais", "runs"] + [c for n in indicateurs for c in (n, n + "_min", n + "_max")]
    ecrire_csv(sortie / "kpi-scenarios.csv", lignes_sc, cols_sc)

    # 3. Tables longues
    phases, cats, plages, delais = [], [], [], []
    for e in essais:
        r = e["res"]
        for ph, n in (r.get("perdues_par_phase") or {}).items():
            phases.append({"run": r["run"], "scenario": r["scenario"], "phase": ph, "perdues": n})
        for c, v in (r.get("par_categorie") or {}).items():
            cats.append({"run": r["run"], "scenario": r["scenario"], "categorie": c, **v})
        for p in r.get("plages_perdues") or []:
            plages.append({"run": r["run"], "scenario": r["scenario"], **p})
        for d in e["delais"]:
            delais.append({"run": r["run"], "scenario": r["scenario"], **d})
    ecrire_csv(sortie / "pertes-par-phase.csv", phases, ["run", "scenario", "phase", "perdues"])
    ecrire_csv(sortie / "pertes-par-categorie.csv", cats)
    ecrire_csv(sortie / "plages-perdues.csv", plages)
    ecrire_csv(sortie / "delais-tous.csv", delais)

    graphes = graphiques(essais, sortie / "graphiques") if plt else []
    rapport(essais, lignes_sc, graphes, sortie)
    print(f"{len(essais)} essais, {len(lignes_sc)} scénarios -> {sortie}")


def graphiques(essais, dossier):
    faits = []
    runs = [e["res"]["run"] for e in essais]
    R = [e["res"] for e in essais]

    def sauver(fig, nom, titre):
        fig.tight_layout()
        fig.savefig(dossier / nom, dpi=130)
        plt.close(fig)
        faits.append((nom, titre))

    # Complétude par essai
    fig, ax = plt.subplots(figsize=(max(6, 0.6 * len(R)), 4))
    ax.bar(runs, [r["completude_pct"] or 0 for r in R], color="#3b6ea5")
    ax.set_ylabel("lignes reçues (%)"); ax.set_ylim(min([r["completude_pct"] or 0 for r in R] + [90]) - 2, 100.5)
    ax.tick_params(axis="x", rotation=60); ax.grid(axis="y", alpha=.3)
    sauver(fig, "completude.png", "Complétude par essai (hors lignes à octet nul)")

    # Pertes prévues et observées dans la fenêtre
    fig, ax = plt.subplots(figsize=(max(6, 0.6 * len(R)), 4))
    x = range(len(R))
    ax.bar([i - .2 for i in x], [r["modele"]["prevision_pertes"] for r in R], .4, label="prévues (modèle)", color="#bbbbbb")
    ax.bar([i + .2 for i in x], [r["modele"]["pertes_observees_fenetre"] for r in R], .4, label="observées", color="#c0392b")
    ax.set_xticks(list(x)); ax.set_xticklabels(runs, rotation=60, ha="right")
    ax.set_ylabel("lignes perdues dans la fenêtre"); ax.legend(); ax.grid(axis="y", alpha=.3)
    sauver(fig, "pertes-prevues-observees.png", "Pertes prévues par le modèle et pertes observées")

    # Pertes par phase (empilées)
    toutes = sorted({ph for r in R for ph in (r.get("perdues_par_phase") or {})})
    if toutes:
        fig, ax = plt.subplots(figsize=(max(6, 0.6 * len(R)), 4))
        bas = [0] * len(R)
        for ph in toutes:
            v = [(r.get("perdues_par_phase") or {}).get(ph, 0) for r in R]
            ax.bar(runs, v, bottom=bas, label=ph)
            bas = [a + b for a, b in zip(bas, v)]
        ax.set_ylabel("lignes perdues"); ax.legend(fontsize=8); ax.tick_params(axis="x", rotation=60); ax.grid(axis="y", alpha=.3)
        sauver(fig, "pertes-par-phase.png", "Où sont les pertes : moment d'écriture des lignes perdues")

    # Chronologie de chaque panne : détection, file pleine, fin de panne, reconnexion
    avec_panne = [r for r in R if r["panne"] != "none"]
    if avec_panne:
        fig, ax = plt.subplots(figsize=(8, 0.45 * len(avec_panne) + 1.5))
        marques = [("detection", "o", "détection", "#8e44ad"), ("file_pleine", "s", "file pleine", "#e67e22"),
                   ("fin_panne", "|", "fin de panne", "#c0392b"), ("reconnexion", "^", "reconnexion", "#27ae60")]
        vus = set()
        for i, r in enumerate(avec_panne):
            t = r["temps_rel_T0_s"]
            ax.hlines(i, 0, t.get("fenetre_effective_s") or 0, color="#dddddd", lw=6)
            for k, m, lab, coul in marques:
                if t.get(k) is not None:
                    ax.plot(t[k], i, m, ms=9, mew=2, color=coul, label=lab if lab not in vus else None)
                    vus.add(lab)
        ax.set_yticks(range(len(avec_panne))); ax.set_yticklabels([r["run"] for r in avec_panne])
        ax.set_xlabel("secondes après le début de la panne (T0)"); ax.legend(fontsize=8, loc="upper left", bbox_to_anchor=(1.01, 1)); ax.grid(axis="x", alpha=.3)
        sauver(fig, "chronologie-pannes.png", "Chronologie des pannes (barre grise : fenêtre effective)")

    # Pour chaque essai : retard de chaque ligne reçue et lignes perdues, en fonction de l'heure d'écriture
    for e in essais:
        r, T0 = e["res"], e["T0"]
        if not e["delais"] or T0 is None:
            continue
        xs = [float(d["ecriture_epoch"]) - T0 for d in e["delais"]]
        ys = [float(d["ecart_s"]) for d in e["delais"]]
        fig, ax = plt.subplots(figsize=(9, 3.6))
        ax.scatter(xs, ys, s=3, color="#3b6ea5", label="ligne reçue (retard)")
        mq = [float(m["t_rel_T0_s"]) for m in e["manquants"] if m.get("t_rel_T0_s") not in (None, "")]
        if mq:
            ax.scatter(mq, [0] * len(mq), s=6, marker="x", color="#c0392b", label=f"ligne perdue ({len(mq)})")
        t = r["temps_rel_T0_s"]
        if r["panne"] != "none":
            ax.axvspan(0, t.get("fin_panne") or 0, color="#f5b7b1", alpha=.4, label="panne")
            if t.get("reconnexion"):
                ax.axvline(t["reconnexion"], color="#27ae60", ls="--", label="reconnexion")
            if t.get("detection"):
                ax.axvline(t["detection"], color="#8e44ad", ls=":", label="détection")
        ax.set_xlabel("heure d'écriture, secondes après T0"); ax.set_ylabel("retard à l'arrivée (s)")
        ax.set_title(f"{r['run']} : {r['description']}", fontsize=9); ax.legend(fontsize=7, loc="upper right"); ax.grid(alpha=.3)
        sauver(fig, f"chronogramme-{r['run']}.png", f"Chronogramme {r['run']}")

    # Distribution des écarts d'heure (heure SIEM - heure d'écriture), hors fenêtre de panne
    hors = [float(d["ecart_s"]) for e in essais for d in e["delais"] if d.get("dans_fenetre") == "0"]
    fen = [float(d["ecart_s"]) for e in essais for d in e["delais"] if d.get("dans_fenetre") == "1"]
    if hors or fen:
        fig, axs = plt.subplots(1, 2, figsize=(10, 3.6))
        if hors:
            axs[0].hist(hors, bins=60, color="#3b6ea5"); axs[0].set_title(f"hors panne (n={len(hors)})", fontsize=9)
        if fen:
            axs[1].hist(fen, bins=60, color="#c0392b"); axs[1].set_title(f"écrites pendant la panne (n={len(fen)})", fontsize=9)
        for a in axs:
            a.set_xlabel("écart heure SIEM - heure d'écriture (s)"); a.grid(alpha=.3)
        sauver(fig, "ecarts-heure.png", "Écart entre l'heure du SIEM (champ timestamp) et l'heure d'écriture")
    return faits


def rapport(essais, lignes_sc, graphes, sortie):
    def table(lignes, cols):
        t = "<table><tr>" + "".join(f"<th>{html.escape(c)}</th>" for c in cols) + "</tr>"
        for l in lignes:
            t += "<tr>" + "".join(f"<td>{html.escape(str(l.get(c, '')))}</td>" for c in cols) + "</tr>"
        return t + "</table>"

    cols = ["scenario", "description", "essais", "completude_pct", "perdues", "prevision_pertes", "pertes_fenetre",
            "ecart_modele", "detection_s", "file_pleine_s", "reconnexion_s", "rattrapage_s",
            "ecart_heure_med_hors_s", "ecart_heure_max_fen_s", "alertes_buffer", "predecodeur_different"]
    resumes = "".join(
        f"<details><summary>{html.escape(e['res']['run'])}</summary><pre>"
        f"{html.escape((e['dossier'] / 'analyse' / 'resume.txt').read_text(encoding='utf-8', errors='replace') if (e['dossier'] / 'analyse' / 'resume.txt').exists() else '')}"
        f"</pre></details>" for e in essais)
    images = ""
    for nom, titre in graphes:
        b64 = base64.b64encode((sortie / "graphiques" / nom).read_bytes()).decode()
        images += f"<h3>{html.escape(titre)}</h3><img src='data:image/png;base64,{b64}' alt='{html.escape(titre)}'>"
    page = f"""<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Résultats du banc Wazuh</title>
<style>body{{font-family:system-ui,sans-serif;max-width:1100px;margin:2em auto;padding:0 1em;color:#222}}
table{{border-collapse:collapse;font-size:12px;margin:1em 0}}td,th{{border:1px solid #ccc;padding:3px 6px;text-align:right}}
th{{background:#f2f2f2}}td:nth-child(2){{text-align:left}}img{{max-width:100%;border:1px solid #eee}}pre{{font-size:11px;white-space:pre-wrap}}</style>
</head><body><h1>Résultats du banc Wazuh (protocole v2)</h1>
<p>{len(essais)} essais. Tableau par scénario : médiane sur les essais du scénario (détail min et max dans kpi-scenarios.csv).
Temps en secondes après le début de la panne (T0).</p>
{table(lignes_sc, cols)}
<h2>Graphiques</h2>{images}
<h2>Résumé de chaque essai (analyse.py)</h2>{resumes}
</body></html>"""
    (sortie / "rapport.html").write_text(page, encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
