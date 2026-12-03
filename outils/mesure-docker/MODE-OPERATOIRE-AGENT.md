# Mode opératoire : mener E10 sur le banc Docker (pour une session Claude Code autonome)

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
6. **Périmètre.** Faire E10 seulement (S0, S1b, S2b, une répétition). Ne lancer E11 que si la consigne de lancement le
   demande explicitement **et** que E10 remplit les conditions de la partie 4.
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

1. Copier `~/banc-resultats/E10-r01/` dans `results/<date du jour>-protocole-v2-docker/E10-r01/` (date au format
   AAAA-MM-JJ). Vérifier `sha256sum -c SHA256SUMS` dans chaque dossier d'essai après la copie.
2. Écrire `results/<date>-protocole-v2-docker/README.md` sur le modèle de `results/2026-12-01-etude-preliminaire/README.md`
   (branche `etude-preliminaire-2026-12-01`) : qui a produit les résultats et comment (agent Claude Code à la demande de
   Yassine, banc Docker), contenu des dossiers, correspondance des noms, écarts, et calculer un `SHA256SUMS` global.
3. Remplir la p. 07 du cahier : « Environnement » (versions réelles relevées : Docker, noyau, Windows, WSL, commit du
   dépôt, empreintes des images), « Résultats bruts » (chemins), « Observations » (le tableau de la partie 4, chiffres
   seulement), « Interprétation » (hypothèse par hypothèse : HQ, HD, H3, HL, HN, prévision tenue ou réfutée, avec les
   limites du banc qui comptent pour chacune), « Prochaine étape » (E11 si les conditions sont remplies, après validation
   par Thimoté, Nathan et l'encadrant ; sinon ce qu'il faut corriger).
4. Mettre à jour le sommaire du cahier si une page est ajoutée.
5. Commiter (résultats d'un côté, cahier de l'autre) et pousser sur `cahier-yassine-p01-p03`.

## 6. Compte rendu final

Terminer la session par un message court : E10 fait ou non, les conditions de passage remplies ou non (une ligne par
condition, avec le chiffre), les prévisions tenues ou réfutées, les écarts et incidents, le commit poussé.
