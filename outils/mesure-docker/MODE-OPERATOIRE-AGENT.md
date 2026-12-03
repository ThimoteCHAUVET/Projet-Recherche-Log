# Mode opératoire : mener le plan réduit (E10, E11 r01, E13 r01) sur le banc Docker (pour une session Claude Code autonome)

Ce fichier dit à un agent (Claude Code lancé sous WSL sur le PC de Yassine) comment mener l'expérience de bout en bout,
sans intervention humaine. Il complète, sans les remplacer :

- le protocole v2 : `cahiers/cahier-yassine-abbas.md`, p. 05 (hypothèses, prévisions chiffrées, plan d'expériences, critères) ;
- le banc Docker et ses limites : `outils/mesure-docker/README.md` et la p. 07 du même cahier ;
- les scripts de mesure : `outils/mesure-vm/README.md` (partie « Lancer les essais » et contenu d'un dossier d'essai).

Lire ces trois documents avant de commencer.

## 1. Règles

1. **Branche.** Tout se fait sur `cahier-yassine-p01-p03`. Ne jamais pousser sur `main`, ne jamais faire de `push --force`,
   ne jamais réécrire l'historique.
2. **Cahier.** Écrire uniquement dans `cahiers/cahier-yassine-abbas.md`, au nom de Yassine Abbas, en français, dans le même
   format que les pages existantes (Objectif, Statut, Protocole, Environnement, Résultats bruts, Observations,
   Interprétation, Prochaine étape). Ne pas toucher aux cahiers de Thimoté et de Nathan. Ne jamais modifier une page
   ancienne sauf pour remplir les champs « À venir » de la p. 07 ; une correction se fait par une nouvelle page.
   Style : pas de tirets longs (utiliser virgules, deux-points, parenthèses), pas de renvois du type « §2.2 » (nommer la
   partie). Chaque chiffre du cahier doit venir d'un fichier de résultats du dépôt.
3. **Commits.** Auteur : `Yassine Abbas <166219559+YassKoKoNut@users.noreply.github.com>`. Messages en français. Terminer
   chaque message par la ligne `Co-Authored-By: Claude <noreply@anthropic.com>`.
4. **Fichiers bruts.** Ne jamais modifier un fichier listé dans un `SHA256SUMS`. Vérifier `sha256sum -c` avant de copier.
5. **Protocole.** Ne changer ni les versions (Wazuh 4.14.11-1), ni les paramètres de `banc.conf`, ni les scénarios, ni
   `gen.py`, `analyse.py`, `synthese.py`. Si un script de mesure a un bug qui empêche l'essai, le corriger au plus petit,
   le commiter seul avec un message qui explique le bug, et le noter dans le cahier comme écart.
6. **Périmètre : plan réduit du 2026-12-03 (rendu le 2026-12-04).** Tout doit tenir en 4 h 30 depuis le début de la
   session, rédaction comprise. Suivre la partie 3 bis (ordre, points de contrôle horaires, ce qu'on abandonne). Ne pas
   lancer E12, ni de deuxième série de E11 ou E13. Garder 30 min à la fin pour les indicateurs, les graphiques et le cahier.
7. **Essai invalide** (p. 05, « Quand un essai ne compte pas », adaptée au banc Docker) : manager inactif au départ, agent
   non connecté, essai à cheval sur minuit UTC, intervention sur le PC pendant l'essai. Un essai invalide est gardé, noté
   dans le cahier, et refait avec la répétition suivante (`lancer-serie.sh E10 2 <scénario>`).
8. **Honnêteté.** Si un résultat contredit une prévision, l'écrire tel quel : c'est un résultat. Si une étape échoue sans
   solution, s'arrêter, l'écrire dans le cahier (p. 07, « Observations » et « Prochaine étape »), pousser, et le dire dans
   le compte rendu final.

## 2. Préparation (sous WSL)

```
docker version && docker compose version        # Docker Desktop démarré, intégration WSL activée pour cette distribution
git clone -b cahier-yassine-p01-p03 https://github.com/ThimoteCHAUVET/Projet-Recherche-Log ~/Projet-Recherche-Log
cd ~/Projet-Recherche-Log
git config user.name "Yassine Abbas"; git config user.email "166219559+YassKoKoNut@users.noreply.github.com"
git push --dry-run origin cahier-yassine-p01-p03  # vérifier qu'on a le droit de pousser
```

Cloner dans le système de fichiers de WSL (`~`), pas sous `/mnt/c` (lent, et fins de ligne). Si `docker` n'est pas
trouvé sous WSL, c'est l'intégration WSL de Docker Desktop qui est à activer : le noter et s'arrêter.

## 3. Lancer E10

La série dure environ une heure (construction des images comprise). La lancer de façon à ce qu'elle survive à une coupure
de la session :

```
cd ~/Projet-Recherche-Log
nohup bash outils/mesure-docker/lancer-serie.sh E10 1 S0 S1b S2b > ~/banc-e10.out 2>&1 &
tail -f ~/banc-resultats/journal-E10-r01.txt          # suivre ; la ligne « ===== fin » marque la fin
```

Résultats : `~/banc-resultats/E10-r01/` (un dossier par essai `E10-S0-r01`, `E10-S1b-r01`, `E10-S2b-r01`, chacun avec
`analyse/resume.txt`), plus `versions-*.txt`, `serie.txt`, le journal et `archives-manager-complet.tgz`.

Pannes connues et quoi faire :

| Symptôme | Cause probable | Action |
|---|---|---|
| `apt-get` échoue pendant la construction | réseau ou dépôt Wazuh indisponible | relancer une fois ; sinon s'arrêter et le noter |
| `wazuh-agent=4.14.11-1` ou `wazuh-manager=4.14.11-1` introuvable | version retirée du dépôt | s'arrêter, ne pas changer de version, le noter |
| « manager inactif ou ssh refusé » | `wazuh-control start` lent ou sshd absent | lire `docker logs banc-manager` et le journal, corriger `outils/mesure-docker/` seulement |
| `nft` : « Operation not permitted » ou « No such file or directory » | capacité `NET_ADMIN` ou module `nf_tables` absent du noyau WSL2 | vérifier `cap_add`, tester `docker exec banc-poste nft list ruleset` ; si le noyau n'a pas nf_tables, S2b est impossible sur ce banc : le noter et garder S0 et S1b |
| « agent non connecté après 60 s » | enrôlement refusé (port 1515) ou nom en double | vérifier que les conteneurs ont bien été recréés (`docker compose down -v`) |

## 3 bis. Plan réduit et horaires (prioritaire sur le plan d'expériences de la p. 05)

Noter l'heure de début de session (H0). Les séries se lancent l'une après l'autre avec `lancer-serie.sh`, chacune avec
des conteneurs recréés, dans cet ordre et seulement si le point de contrôle est tenu :

| Ordre | Commande | Durée estimée | Hypothèses | Condition pour la lancer |
|---|---|---|---|---|
| 1 | `lancer-serie.sh E10 1 S0 S1b S2b` | 45 min (images comprises) | vérification de la chaîne, H3, HL, HN | toujours |
| 2 | `lancer-serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b` | 1 h 30 | HQ, HD, H2, H3 | E10 terminé avant H0 + 2 h, S0 à 100 % hors octet nul et prédécodeur identique (sinon la chaîne est fausse : déboguer, ne pas mesurer) |
| 3a | `lancer-serie.sh E13 1 S3c S6 S2k S3t S3t0` | 55 min | H5, H6, HD, HC | E11 terminé avant H0 + 3 h |
| 3b | `lancer-serie.sh E13 1 S6 S3t0` | 25 min | H6, HC | E11 terminé entre H0 + 3 h et H0 + 3 h 30 |
| | rien de plus | | | E11 terminé après H0 + 3 h 30 |

À H0 + 3 h 45 au plus tard, quoi qu'il arrive, arrêter les mesures en cours (`docker compose down` après avoir copié ce
qui existe) et passer à la rédaction (parties 4 à 6). Une série interrompue est notée comme telle.

Si la condition « S1b avec pertes et message de file pleine » de la partie 4 n'est pas remplie, ce n'est pas un défaut de
la chaîne : on continue quand même (c'est un résultat, à écrire).

Abandonné faute de temps, à écrire dans le cahier : E12 (coupures de 30 min : S1c, S1cq, S2c, donc HR et le rattrapage
d'une grosse file), les répétitions 2 à 5 de E11 et E13, donc aucune médiane ni dispersion : chaque scénario a un seul
essai (deux pour S0, S1b et S2b, avec E10). Les validations par Thimoté, Nathan et l'encadrant n'ont pas eu lieu avant
E11. La synthèse se fait quand même avec `python3 outils/mesure-vm/synthese.py <dossier> <EXP>` (min = max = médiane).

## 4. Vérifier E10

Pour chaque essai, lire `analyse/resume.txt` et relever dans un tableau : complétude, perdues (par phase), doublons,
lignes altérées par catégorie, lignes à octet nul reçues, prédécodeur (identiques, différentes, absentes), temps de
détection, file pleine, reconnexion, fenêtre effective, prévu et observé du modèle, écart d'heure (médiane et max, hors
fenêtre et dans la fenêtre), alertes buffer, messages « Large message size ».

Conditions de passage à E11 (p. 05, adaptées au banc Docker à la p. 07, critère chrony retiré) :

| Condition | Où la lire |
|---|---|
| S0 à 100 % hors octet nul | `E10-S0-r01/analyse/resume.txt`, ligne « Complétude » |
| `predecoder.timestamp` identique pour toutes les lignes reçues | « Prédécodeur » : 0 différentes, 0 absentes, dans les trois essais |
| écart d'heure médian sous 1 s | « Écart heure SIEM - heure d'écriture, hors fenêtre » |
| S1b : des pertes, et le message de file pleine | « Perdues » > 0 ; `grep "message queue is full (1024)" E10-S1b-r01/ossec-agent.log` |

Comparer aussi aux prévisions de la p. 05 : S0 (0 perte hors octet nul, lignes de 70 Ko reçues à 65 278 octets, 0 ligne à
octet nul reçue), S1b (au moins 176 pertes, écart au modèle de plus de 20 lignes = réfuté), S2b (environ 920 lignes perdues
avant la détection). Pour S2b, rappeler que la détection dépend du noyau (limite 1 de la p. 07).

## 5. Ranger et écrire

1. Copier chaque série (`~/banc-resultats/E10-r01/`, `E11-r01/`, `E13-r01/` selon ce qui a tourné) dans
   `results/<date du jour>-protocole-v2-docker/<série>/` (date au format
   AAAA-MM-JJ). Vérifier `sha256sum -c SHA256SUMS` dans chaque dossier d'essai après la copie.
2. Écrire `results/<date>-protocole-v2-docker/README.md` sur le modèle de `results/2026-12-01-etude-preliminaire/README.md`
   (branche `etude-preliminaire-2026-12-01`) : qui a produit les résultats et comment (agent Claude Code à la demande de
   Yassine, banc Docker), contenu des dossiers, correspondance des noms, écarts, et calculer un `SHA256SUMS` global.
3. **Indicateurs et graphiques.** Une fois toutes les séries copiées, lancer :
   ```
   sudo apt-get install -y python3-matplotlib   # ou : pip install --user matplotlib
   python3 outils/mesure-vm/kpi.py results/<date>-protocole-v2-docker results/<date>-protocole-v2-docker/kpi
   ```
   Cela écrit dans `kpi/` : `kpi-essais.csv` (une ligne par essai, tous les indicateurs de `resume.json`),
   `kpi-scenarios.csv` (médiane, min et max par scénario), `pertes-par-phase.csv`, `pertes-par-categorie.csv`,
   `plages-perdues.csv`, `delais-tous.csv`, des graphiques dans `kpi/graphiques/` (complétude, pertes prévues et
   observées, pertes par phase, chronologie des pannes, un chronogramme par essai, écarts d'heure) et `rapport.html`
   (page autonome avec tableaux et graphiques). Lancer aussi `synthese.py` sur chaque dossier de série. Regarder chaque
   graphique avant de l'utiliser : un graphique vide ou incohérent signale un problème d'analyse, à noter. Commiter le
   dossier `kpi/` avec les résultats (il est recalculable, il n'entre pas dans les `SHA256SUMS` des essais).
   Dans la p. 07 du cahier, insérer les graphiques principaux avec des liens Markdown relatifs
   (`![titre](../results/<date>-protocole-v2-docker/kpi/graphiques/completude.png)`) : complétude, pertes prévues et
   observées, chronologie des pannes, et les chronogrammes de S1b, S2b, S4 et S6.
4. Pour E11 et E13, faire le même tableau qu'en partie 4, scénario par scénario, avec la prévision de la p. 05 et le
   verdict (tenue, réfutée, sans objet).
5. Remplir la p. 07 du cahier : « Environnement » (versions réelles relevées : Docker, noyau, Windows, WSL, commit du
   dépôt, empreintes des images), « Résultats bruts » (chemins), « Observations » (le tableau de la partie 4, chiffres
   seulement), « Interprétation » (hypothèse par hypothèse : HQ, HD, H3, HL, HN, prévision tenue ou réfutée, avec les
   limites du banc qui comptent pour chacune), « Prochaine étape » (E11 si les conditions sont remplies, après validation
   par Thimoté, Nathan et l'encadrant ; sinon ce qu'il faut corriger).
   Ajouter à la fin de la p. 07 un tableau « Bilan pour le rendu » : une ligne par hypothèse (HQ, HD, H2, H3, H5, HC, H6,
   HL, HN, HR), avec le scénario, le nombre d'essais, le verdict et la limite principale. HR et tout ce qui n'a pas été
   mesuré : « non testé (temps) ».
6. Mettre à jour le sommaire du cahier si une page est ajoutée.
7. Commiter (résultats d'un côté, cahier de l'autre) et pousser sur `cahier-yassine-p01-p03`.

## 6. Compte rendu final

Terminer la session par un message court : séries faites ou non (et lesquelles abandonnées), E10 fait ou non, les conditions de passage remplies ou non (une ligne par
condition, avec le chiffre), les prévisions tenues ou réfutées, les écarts et incidents, le commit poussé.
