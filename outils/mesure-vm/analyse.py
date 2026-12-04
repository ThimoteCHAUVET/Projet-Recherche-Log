#!/usr/bin/env python3
"""Analyse d'un essai du protocole v2.

Usage : analyse.py DOSSIER_DE_L_ESSAI

Lit les fichiers bruts de l'essai (temps.env, sent.csv, archives.jsonl, ossec-agent.log,
chrony-poste-*.txt) sans jamais les modifier, et écrit dans DOSSIER/analyse/ :
  resume.json   toutes les mesures (lu par synthese.py)
  resume.txt    la même chose, lisible
  manquants.csv chaque ligne perdue, avec sa catégorie, son heure d'écriture et la phase où elle a été écrite
  delais.csv    pour chaque ligne reçue : heure d'écriture, heure de réception (champ timestamp), écart
  alterees.csv  chaque ligne reçue dont le contenu ne correspond pas à l'original

Vocabulaire :
  T0                 début de la panne (avant la commande)
  détection          premier message de perte de connexion dans le journal de l'agent après T0
                     ("(1137): Lost connection with manager" ou "Server unavailable. Setting lock.")
  reconnexion        premier "(4102): Connected to the server" ou "Server responded" après la fin de panne
  fenêtre effective  de T0 à la reconnexion (à défaut, jusqu'à la fin de la commande de retour)
  lignes de file     toutes les lignes sauf la catégorie "nul" (le logcollector les jette à la lecture,
                     avant la file : src/logcollector/read_syslog.c)
"""
import csv
import datetime as dt
import hashlib
import json
import re
import statistics
import sys
from collections import Counter
from pathlib import Path

LIGNE = re.compile(
    r"^(?P<iso>\S+) (?P<host>\S+) gen\[(?P<pid>\d+)\]: RUN=(?P<run>\S+) SEQ=(?P<seq>\d+) "
    r"CAT=(?P<cat>\S+) SHA=(?P<sha>[0-9a-f]{64}) MSG=(?P<msg>.*)$",
    re.S,
)
JOURNAL = re.compile(r"^(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}) (.*)$")
CHRONY = re.compile(r"System time\s*:\s*([\d.]+) seconds (fast|slow)")


def lire_env(p):
    env = {}
    for l in p.read_text(encoding="utf-8").splitlines():
        if "=" in l:
            k, v = l.split("=", 1)
            env[k] = v.strip().strip('"')
    return env


def ts_wazuh(s):
    # ex. 2026-12-07T10:15:04.512+0000
    return dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%S.%f%z").timestamp()


def journal_agent(p, tz):
    sign = 1 if tz[0] == "+" else -1
    off = dt.timezone(sign * dt.timedelta(hours=int(tz[1:3]), minutes=int(tz[3:5])))
    evs = []
    if not p.exists():
        return evs
    for l in p.read_text(encoding="utf-8", errors="replace").splitlines():
        m = JOURNAL.match(l)
        if m:
            t = dt.datetime.strptime(m.group(1), "%Y/%m/%d %H:%M:%S").replace(tzinfo=off).timestamp()
            evs.append((t, m.group(2)))
    return evs


def journal_horodate(p):
    """ossec-agent-horodate.log : "<epoch> <ligne>" (précision de l'ordre de la milliseconde)."""
    evs = []
    for l in p.read_text(encoding="utf-8", errors="replace").splitlines():
        t, _, reste = l.partition(" ")
        try:
            evs.append((float(t), reste))
        except ValueError:
            pass
    return evs


def premier(evs, apres, motifs, precis):
    for t, msg in evs:
        # journal d'origine à la seconde : on accepte un événement daté de la seconde de T
        if (t >= apres if precis else t >= int(apres)) and any(mo in msg for mo in motifs):
            return t
    return None


def stats(xs):
    if not xs:
        return None
    xs = sorted(xs)
    return {
        "n": len(xs),
        "min": round(xs[0], 3),
        "mediane": round(statistics.median(xs), 3),
        "p95": round(xs[min(len(xs) - 1, int(0.95 * len(xs)))], 3),
        "max": round(xs[-1], 3),
    }


def horloge(p):
    if not p.exists():
        return None
    m = CHRONY.search(p.read_text(encoding="utf-8", errors="replace"))
    if not m:
        return None
    v = float(m.group(1))
    return v if m.group(2) == "fast" else -v


def plages(seqs):
    out = []
    for s in seqs:
        if out and s == out[-1][1] + 1:
            out[-1][1] = s
        else:
            out.append([s, s])
    return out


def main(d):
    d = Path(d)
    env = lire_env(d / "temps.env")
    f = lambda k: float(env[k]) if k in env else None
    T0, T1, T1f = f("T0"), f("T1"), f("T1_FIN_COMMANDE")
    Tact = f("T_ACTION")
    panne, action = env["PANNE"], env["ACTION"]
    Q = int(env["QUEUE"])

    # Vérité terrain
    envoyees = {}
    with open(d / "sent.csv", encoding="utf-8", newline="") as fh:
        for r in csv.DictReader(fh):
            envoyees[int(r["seq"])] = {
                "cat": r["cat"], "iso": r["horodatage"], "t": int(r["epoch_ns"]) / 1e9,
                "octets": int(r["octets"]), "sha": r["sha"],
            }

    # Ce que le SIEM a archivé
    recues = Counter()
    premiere = {}
    non_reconnues = 0
    alterees = []
    pred_ok = pred_diff = pred_absent = 0
    for l in (d / "archives.jsonl").read_text(encoding="utf-8").splitlines():
        if not l.strip():
            continue
        j = json.loads(l)
        full = j.get("full_log", "")
        m = LIGNE.match(full)
        if not m or m.group("run") != env["RUN"]:
            non_reconnues += 1
            continue
        s = int(m.group("seq"))
        recues[s] += 1
        if s in premiere:
            continue
        t_recv = ts_wazuh(j["timestamp"])
        premiere[s] = t_recv
        e = envoyees.get(s)
        if e is None:
            non_reconnues += 1
            continue
        sha = hashlib.sha256(
            f"{m.group('run')}|{s}|{m.group('iso')}|{m.group('cat')}|{m.group('msg')}".encode("utf-8")
        ).hexdigest()
        longueur = len(full.encode("utf-8"))
        if sha != e["sha"] or longueur != e["octets"] - 1:
            alterees.append((s, e["cat"], e["octets"] - 1, longueur, sha == e["sha"]))
        p = (j.get("predecoder") or {}).get("timestamp")
        if p is None:
            pred_absent += 1
        elif p == e["iso"]:
            pred_ok += 1
        else:
            pred_diff += 1

    # Journal de l'agent
    precis = (d / "ossec-agent-horodate.log").exists()
    if precis:
        evs = journal_horodate(d / "ossec-agent-horodate.log")
    else:
        evs = journal_agent(d / "ossec-agent.log", env.get("TZ_POSTE", "+0000"))
    t_detect = t_full = t_recon = None
    if panne != "none":
        t_detect = premier(evs, T0, ["(1137)", "Server unavailable"], precis)
        t_full = premier(evs, T0, ["message queue is full"], precis)
        t_recon = premier(evs, T1, ["(4102)", "Server responded"], precis)
    alertes_buffer = [(round(t - T0, 1), m) for t, m in evs if T0 and t >= int(T0) and "Agent buffer" in m]
    gros_messages = sum(1 for _, m in evs if "Large message size" in m)

    fin_fenetre = t_recon or T1f or T1
    dans = lambda t: panne != "none" and T0 <= t <= fin_fenetre

    def phase(t):
        if panne == "none" or t < T0:
            return "avant panne" if panne != "none" else "pas de panne"
        if t > fin_fenetre:
            return "après reconnexion"
        if t_detect and t < t_detect:
            return "avant détection"
        if Tact and t >= Tact:
            return "après action"
        return "après détection"

    file_ = [s for s, e in envoyees.items() if e["cat"] != "nul"]
    manquants = sorted(s for s in file_ if recues[s] == 0)
    nul_envoyees = [s for s, e in envoyees.items() if e["cat"] == "nul"]
    nul_recues = sum(1 for s in nul_envoyees if recues[s])
    doublons = sum(c - 1 for c in recues.values() if c > 1)

    par_phase = Counter(phase(envoyees[s]["t"]) for s in manquants)
    par_cat = {}
    for c in sorted({e["cat"] for e in envoyees.values()}):
        tot = [s for s, e in envoyees.items() if e["cat"] == c]
        par_cat[c] = {"envoyees": len(tot), "recues": sum(1 for s in tot if recues[s])}

    # Modèle à tester (file du logcollector de Q lignes, étude préliminaire de Thimoté)
    n_fen = sum(1 for s in file_ if dans(envoyees[s]["t"]))
    n_pre = sum(1 for s in file_ if dans(envoyees[s]["t"]) and t_detect and envoyees[s]["t"] < t_detect)
    perdues_fen = sum(1 for s in manquants if dans(envoyees[s]["t"]))
    if panne == "drop":
        prevision = n_pre + max(0, n_fen - n_pre - Q)
        modele = "lignes envoyées avant la détection + max(0, lignes bloquées après la détection - Q)"
    elif panne == "stop":
        prevision = max(0, n_fen - Q)
        modele = "max(0, lignes écrites dans la fenêtre effective - Q)"
    elif panne == "sigstop":
        prevision = sum(1 for s in file_ if T0 <= envoyees[s]["t"] <= T1)
        modele = "H2 : toutes les lignes écrites pendant la suspension, perdues sans alerte"
    else:
        prevision, modele = 0, "aucune perte attendue (pas de panne)"

    # Horodatage dans le SIEM
    ecarts_hors = [premiere[s] - envoyees[s]["t"] for s in file_ if s in premiere and not dans(envoyees[s]["t"])]
    ecarts_fen = [premiere[s] - envoyees[s]["t"] for s in file_ if s in premiere and dans(envoyees[s]["t"])]
    rattrapage = None
    if t_recon:
        recues_fen = [premiere[s] for s in file_ if s in premiere and dans(envoyees[s]["t"])]
        if recues_fen:
            rattrapage = round(max(recues_fen) - t_recon, 1)

    res = {
        "run": env["RUN"], "scenario": env["SCENARIO"], "description": env.get("DESCRIPTION"),
        "panne": panne, "duree_s": int(env["DUREE"]), "action": action, "queue_size": Q,
        "notify": int(env["NOTIFY"]), "reconnect": int(env["RECONNECT"]), "only_future_events": env["OFE"],
        "debit": float(env["RATE"]),
        "lignes_envoyees": len(envoyees), "lignes_de_file_envoyees": len(file_),
        "lignes_de_file_recues": len(file_) - len(manquants),
        "completude_pct": round(100 * (len(file_) - len(manquants)) / len(file_), 3) if file_ else None,
        "perdues": len(manquants), "perdues_par_phase": dict(par_phase),
        "plages_perdues": [
            {"de": a, "a": b, "n": b - a + 1,
             "t_rel_debut_s": round(envoyees[a]["t"] - T0, 1) if T0 else None,
             "t_rel_fin_s": round(envoyees[b]["t"] - T0, 1) if T0 else None}
            for a, b in plages(manquants)
        ][:50],
        "par_categorie": par_cat,
        "lignes_nul": {"envoyees": len(nul_envoyees), "recues": nul_recues},
        "doublons": doublons,
        "alterees": len(alterees),
        "alterees_par_categorie": dict(Counter(a[1] for a in alterees)),
        "non_reconnues": non_reconnues,
        "predecodeur_timestamp": {"identique": pred_ok, "different": pred_diff, "absent": pred_absent},
        "temps_rel_T0_s": {
            "detection": round(t_detect - T0, 1) if t_detect else None,
            "file_pleine": round(t_full - T0, 1) if t_full else None,
            "fin_panne": round(T1 - T0, 1) if T1 and T0 else None,
            "reconnexion": round(t_recon - T0, 1) if t_recon else None,
            "fenetre_effective_s": round(fin_fenetre - T0, 1) if panne != "none" else 0,
        },
        "modele": {"formule": modele, "Q": Q, "lignes_fenetre": n_fen, "lignes_avant_detection": n_pre,
                   "prevision_pertes": prevision, "pertes_observees_fenetre": perdues_fen,
                   "ecart": perdues_fen - prevision},
        "ecart_horodatage_s": {"hors_fenetre": stats(ecarts_hors), "dans_fenetre": stats(ecarts_fen)},
        "rattrapage_s": rattrapage,
        "alertes_buffer": alertes_buffer,
        "messages_large_message_size": gros_messages,
        "journal_agent_precis": precis,
        "horloge_poste_vs_manager_s": {"avant": horloge(d / "chrony-poste-avant.txt"),
                                       "apres": horloge(d / "chrony-poste-apres.txt")},
    }

    out = d / "analyse"
    out.mkdir(exist_ok=True)
    (out / "resume.json").write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
    with open(out / "manquants.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["seq", "cat", "horodatage", "t_rel_T0_s", "phase"])
        for s in manquants:
            e = envoyees[s]
            w.writerow([s, e["cat"], e["iso"], round(e["t"] - T0, 3) if T0 else "", phase(e["t"])])
    with open(out / "delais.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["seq", "cat", "ecriture_epoch", "reception_epoch", "ecart_s", "dans_fenetre"])
        for s in sorted(premiere):
            if s in envoyees:
                e = envoyees[s]
                w.writerow([s, e["cat"], f"{e['t']:.6f}", f"{premiere[s]:.3f}",
                            f"{premiere[s] - e['t']:.3f}", int(dans(e["t"]))])
    with open(out / "alterees.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["seq", "cat", "longueur_envoyee", "longueur_recue", "sha_identique"])
        w.writerows(alterees)

    t = res["temps_rel_T0_s"]
    eh = res["ecart_horodatage_s"]
    fmt = lambda s: "-" if not s else f"médiane {s['mediane']} s, max {s['max']} s (n={s['n']})"
    txt = [
        f"Essai {res['run']} ({res['scenario']}) : {res['description']}",
        f"Panne {panne} de {res['duree_s']} s, action {action}, file du logcollector {Q}, "
        f"notify {res['notify']} s, reconnexion {res['reconnect']} s, only-future-events {res['only_future_events']}",
        "",
        f"Complétude : {res['lignes_de_file_recues']} / {res['lignes_de_file_envoyees']} lignes ({res['completude_pct']} %)",
        f"Perdues : {res['perdues']}, par phase : {res['perdues_par_phase']}",
        f"Plages perdues : {[(p['de'], p['a'], p['n']) for p in res['plages_perdues'][:10]]}",
        f"Doublons : {doublons}",
        f"Lignes altérées : {len(alterees)} {res['alterees_par_categorie']}",
        f"Lignes avec octet nul reçues : {nul_recues} / {len(nul_envoyees)}",
        f"Prédécodeur, heure d'origine retrouvée : {pred_ok} identiques, {pred_diff} différentes, {pred_absent} absentes",
        "",
        f"Détection {t['detection']} s, file pleine {t['file_pleine']} s, fin de panne {t['fin_panne']} s, "
        f"reconnexion {t['reconnexion']} s (fenêtre effective {t['fenetre_effective_s']} s, "
        f"journal {'horodaté à la ms' if precis else 'à la seconde seulement'})",
        f"Modèle : {modele}",
        f"  prévu {prevision}, observé {perdues_fen} (écart {perdues_fen - prevision}) "
        f"sur {n_fen} lignes écrites dans la fenêtre, dont {n_pre} avant détection",
        "",
        f"Écart heure SIEM - heure d'écriture, hors fenêtre : {fmt(eh['hors_fenetre'])}",
        f"Écart heure SIEM - heure d'écriture, dans la fenêtre : {fmt(eh['dans_fenetre'])}",
        f"Rattrapage après reconnexion : {rattrapage} s",
        f"Alertes buffer : {alertes_buffer}",
        f"Messages 'Large message size' : {gros_messages}",
        f"Horloge du poste par rapport au manager (chrony) : {res['horloge_poste_vs_manager_s']}",
    ]
    (out / "resume.txt").write_text("\n".join(txt) + "\n", encoding="utf-8")
    print("\n".join(txt))


if __name__ == "__main__":
    main(sys.argv[1])
