# Résultats : protocole v2 sur le banc Docker, plan réduit du 3 décembre 2026

Ces résultats ont été produits par Claude Code (agent IA d'Anthropic, session autonome) à la demande de Yassine Abbas, sur le
PC de Yassine, avec le banc `outils/mesure-docker/` (deux conteneurs : manager Wazuh 4.14.11-1 et poste avec l'agent
4.14.11-1) et les scripts de `outils/mesure-vm/`, en suivant `outils/mesure-docker/MODE-OPERATOIRE-AGENT.md`. Le contexte,
les hypothèses et l'interprétation sont dans `cahiers/cahier-yassine-abbas.md`, p. 05 et p. 07.

Ce sont des essais de rodage : le protocole v2 et le passage à Docker n'ont pas encore été validés par Thimoté, Nathan et
l'encadrant.

## Contenu

Un dossier par série (`E10-r01/`, `E11-r01/`, `E13-r01/`), copié tel quel depuis le dossier de résultats de
`lancer-serie.sh` :

- un dossier par essai (`<EXP>-<scénario>-r01/`) : fichiers bruts décrits dans `outils/mesure-vm/README.md` (« Ce que
  contient le dossier d'un essai »), leur `SHA256SUMS` calculé par `essai.sh` sur le poste avant toute analyse, et
  `analyse/` (sorties d'`analyse.py`, `resume.txt` à lire en premier) ;
- `journal-<série>.txt` : journal de `lancer-serie.sh` (versions de Docker et du noyau, empreintes des images) ;
- `serie.txt`, `serie-<série>.log` : déroulé de la série et sortie de chaque essai ;
- `versions-poste.txt`, `versions-manager.txt` : versions relevées au début de la série ;
- `archives-manager-complet.tgz` : `archives/` et `ossec.log` du manager à la fin de la série ;
- `synthese.md`, `synthese.csv` : sortie de `synthese.py` (un seul essai par scénario : médiane = min = max).

`kpi/` : indicateurs et graphiques calculés par `outils/mesure-vm/kpi.py` à partir de tous les essais (recalculable, hors
des `SHA256SUMS` des essais).

`SHA256SUMS` (à la racine) : empreintes de tous les fichiers des séries, calculées à l'import dans le dépôt, après la
vérification `sha256sum -c` de chaque dossier d'essai. Il ne couvre pas `kpi/` ni ce README.

## Correspondance des noms

Les scénarios sont ceux de `outils/mesure-vm/scenarios.tsv` (protocole v2, p. 05, partie « Scénarios et prévisions »).
Un nom de dossier `E11-S2b-r01` se lit : expérience E11, scénario S2b, répétition 1.

## Écarts

1. **Lancement depuis Git Bash au lieu de WSL.** Le PC n'a pas de distribution Linux sous WSL (seulement `docker-desktop`).
   `lancer-serie.sh` a été lancé avec Git Bash (MSYS2) sous Windows, avec `MSYS_NO_PATHCONV=1` (sinon les chemins
   `/root/...` passés à `docker exec` sont réécrits en chemins Windows) et `RESULTATS=C:/Users/yassi/banc-resultats`.
   Conséquences : la ligne « dépôt » du journal est vide (`git -C` reçoit un chemin `/c/...` non converti) ; le commit
   utilisé est `af1926b2c471ba55878f93139b086fcf7a509b0f` pour les trois séries ; les lignes « hôte » et « WSL » du
   journal décrivent Git Bash, pas WSL.
2. **Fins de ligne.** Le premier clone sous Windows (`core.autocrlf=true`) avait mis des fins de ligne CRLF dans les
   scripts de `outils/mesure-vm/`, que les images copient tels quels. Le clone a été extrait à nouveau en LF
   (`core.autocrlf=false`) avant toute construction d'image : les fichiers sont identiques à ceux du dépôt.
3. **Empreintes des images.** Les trois séries ont utilisé les mêmes images, construites le 2026-12-03 à 13:50 et 13:51 UTC
   (constructions suivantes entièrement en cache). L'identifiant affiché dans le journal de E10 (`5d497e7c…`, `971f28aa…`)
   diffère de celui des séries suivantes (`06e332a8…`, `b6811b0d…`) : le magasin d'images containerd de Docker Desktop
   réécrit l'identifiant à chaque export ; la date de création, elle, n'a pas changé.
4. **Durée réelle des arrêts du manager.** `wazuh-control stop` met environ 29 s à rendre la main dans le conteneur, et
   `essai.sh` n'attend la durée de la panne qu'après. Les pannes « 15 s » durent donc environ 44 s et les pannes « 60 s »
   environ 89 s (`T0_FIN_COMMANDE` et `T1` dans `temps.env`). `analyse.py` calcule la prévision avec la fenêtre réelle.
5. **Un seul essai par scénario** (deux pour S0, S1b et S2b, avec E10). Pas de E12, ni de répétitions 2 à 5 (plan réduit,
   cahier p. 07).
