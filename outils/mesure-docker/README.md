# Banc du protocole v2 sous Docker

Remplace les deux VM du mode d'emploi (`../mesure-vm/README.md`) par deux conteneurs, à la demande de Yassine (2026-12-03),
pour un banc plus léger. Les scripts de mesure sont ceux de `../mesure-vm/` (générateur, `essai.sh`, `serie.sh`,
`analyse.py`, `synthese.py`), avec une seule adaptation : sans systemd, `essai.sh` et `banc-manager.sh` pilotent l'agent
et le manager avec `wazuh-control`, que l'unité systemd de Wazuh appelle elle-même.

| Fichier | Rôle |
|---|---|
| `docker-compose.yml` | deux conteneurs sur un réseau interne `10.10.10.0/24` : `banc-manager` (10.10.10.10) et `banc-poste` (10.10.10.20) |
| `manager/Dockerfile` | Ubuntu 24.04 + paquet officiel `wazuh-manager 4.14.11-1`, `logall_json` à `yes`, sshd et `banc-manager.sh` |
| `poste/Dockerfile` | Ubuntu 24.04 + `wazuh-agent 4.14.11-1`, le banc dans `/root/banc` |
| `lancer-serie.sh` | sous WSL ou Linux : construit les images, recrée les conteneurs, lance une série, copie les résultats et vérifie leur intégrité |
| `banc-docker.ps1`, `lancer-serie.bat` | la même chose depuis Windows (PowerShell) |
| `MODE-OPERATOIRE-AGENT.md` | consignes pour qu'une session Claude Code autonome mène E10 de bout en bout et remplisse le cahier |

## Lancer une série

Sous WSL (recommandé), Docker Desktop démarré avec l'intégration WSL :

```
bash outils/mesure-docker/lancer-serie.sh                         # E10 1 S0 S1b S2b, résultats dans ~/banc-resultats/
bash outils/mesure-docker/lancer-serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b
```

Depuis Windows, dépôt cloné dans un dossier `X\depot\` :

```
X\depot\outils\mesure-docker\lancer-serie.bat                    # E10 1 S0 S1b S2b
X\depot\outils\mesure-docker\lancer-serie.bat E11 1 S1q S4 S0 S2a S2b S2q S1a S1b
```

Les résultats arrivent dans `X\resultats\<EXP>-rNN\` (un dossier par essai, comme dans les VM), avec le journal de la
série, les versions et une copie complète des archives du manager. À recopier dans `results/<date>-protocole-v2-docker/`.

## Correspondance avec le banc VM

| VM (protocole v2) | Docker (ici) |
|---|---|
| OVA Wazuh 4.14.11 (Amazon Linux 2023, avec indexeur, dashboard, Filebeat) | paquet `wazuh-manager 4.14.11-1` seul, sur Ubuntu 24.04 |
| Ubuntu Server 24.04.5, noyau GA 6.8.0-149 | image `ubuntu:24.04`, noyau de Docker Desktop (relevé dans le journal) |
| `systemctl stop/start wazuh-manager`, `systemctl restart wazuh-agent` | `wazuh-control stop/start/restart` |
| chrony, le poste se cale sur le manager | une seule horloge (le noyau est partagé) |
| carte NAT débranchée | réseau Docker `internal: true` |
| instantanés `base-v2` | conteneurs et volume recréés depuis les images avant chaque série |
| ssh + sudo vers le manager | identique (clé générée par le poste, passée par un volume) |

## Limites de ce banc (à citer dans le rapport)

1. **Noyau partagé et différent.** Les deux conteneurs tournent sur le noyau WSL2 de Docker Desktop, pas sur le 6.8.0-149
   figé dans le protocole. La pile TCP est celle de ce noyau : la durée de détection d'une coupure `drop` et les pertes
   avant détection (HD, scénarios S2) en dépendent directement. Les résultats S2 ne valent que pour ce noyau.
2. **Réseau virtuel local.** Le réseau Docker passe par un pont et des paires veth dans le même noyau : latence quasi nulle,
   pas de vrai lien physique. C'était déjà vrai avec les VM, mais ce n'est pas le même réseau virtuel.
3. **Pas d'horloge propre.** Le poste et le manager lisent la même horloge : l'écart d'heure mesuré (H3) est exact, mais le
   banc ne dit rien d'un décalage d'horloge réel entre un poste et un SIEM. Le critère « chrony sous 5 ms » de E10 et les
   champs chrony d'`analyse.py` sont sans objet (vides).
4. **Manager sans indexeur ni Filebeat.** On ne mesure que ce qui arrive dans `archives.json` du manager, ce qui est aussi
   ce que mesurait le banc VM. Ce qui se passerait ensuite dans l'indexeur ou le dashboard n'est pas couvert.
5. **Pas de systemd.** Arrêts et redémarrages passent par `wazuh-control` au lieu de systemd. C'est la même commande que
   l'unité systemd, mais sans le délai d'arrêt et les relances de systemd (S1, S6).
6. **Système de base différent pour le manager.** Ubuntu 24.04 au lieu d'Amazon Linux 2023 (l'OVA). Le code Wazuh est le
   même (4.14.11), pas le noyau ni les bibliothèques.
7. **Charge de l'hôte.** Docker Desktop partage le PC avec Windows : ne rien faire d'autre pendant une série, comme pour les VM.
