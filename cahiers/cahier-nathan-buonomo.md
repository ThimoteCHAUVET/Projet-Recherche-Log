# Cahier de labo - Nathan Buonomo

Équipe : Thimoté Chauvet, Yassine Abbas et Nathan Buonomo
Autres cahiers : `cahier-thimote-chauvet.md`, `cahier-yassine-abbas.md`
Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-02

## Sommaire

| Page | Date | Titre |
|---|---|---|
| 01 | 2026-12-02 | Prise de connaissance du projet et vérification de l'étude préliminaire |
| 02 | 2026-12-02 | Fiches de lecture : guide ANSSI journalisation, et impasse sur les tickets Wazuh |
| 03 | 2026-12-02 | Relecture du protocole v2 et des outils de mesure (demandée en p. 05 du cahier de Yassine) |
| 04 | 2026-12-02 | Le modèle « file de 1024 lignes » confronté aux 16 essais 4.14 de l'étude préliminaire |
| 05 | 2026-12-02 | Banc n° 2 sous VMware : vérification des images, montage, incidents et lancement d'E10 |

---

## [p. 01] 2026-12-02 - Prise de connaissance du projet et vérification de l'étude préliminaire

**Cadre.** Je rejoins le travail le 2026-12-02. J'ai demandé à Claude (assistant IA d'Anthropic) de faire l'état des lieux à partir du dépôt, en lecture seule (branches `etude-preliminaire-2026-12-01` et `cahier-yassine-p01-p03`, téléchargées en ZIP), et de rédiger ces pages. Les vérifications ci-dessous ont été faites par Claude dans son propre environnement, pas dans nos VM.

Objectif :
Savoir où en est le projet, et vérifier que les résultats de l'étude préliminaire sont intacts et cohérents, avant de prendre une part du travail.

Hypothèse :
Aucune, c'est une prise de connaissance.

Protocole (version utilisée) :
Lecture de `fiche-projet.md`, `etat-de-l-art.md`, du cahier de Thimoté (p. 01 à 07), du cahier de Yassine (p. 01 à 06), de `references/wazuh-4.14.11.md` et de `outils/mesure-vm/`. Contrôle d'intégrité et relecture de quelques synthèses de l'étude préliminaire.

Environnement (versions, commandes) :
```
unzip Projet-Recherche-Log-etude-preliminaire-2026-12-01.zip
cd results/2026-12-01-etude-preliminaire
sha256sum -c SHA256SUMS                  # tous les fichiers : OK, 0 échec
head -25 syntheses/result_{s2,L30stop,b1,s4}.txt
```

Résultats bruts (fichiers dans results/) :
Aucun nouveau. Fichiers lus : `results/2026-12-01-etude-preliminaire/` (ceux de Thimoté).

Observations :

- **État du projet au 2026-12-02 :** fiche projet écrite (pas encore visée), étude préliminaire faite (Thimoté, p. 01 à 07, banc simulé), protocole v2 écrit (Yassine, p. 05, pas encore visé), banc VMware en cours de montage avec un essai de rodage E10 (Yassine, p. 06). Aucune mesure encore faite dans nos VM.
- **Intégrité :** `sha256sum -c SHA256SUMS` donne OK pour tous les fichiers de l'étude préliminaire. Le README des résultats signale déjà que ce sha256 a été calculé après les synthèses.
- **Synthèses relues (extraits) :**

| Essai | Écrites | Reçues | Perdues | Plage perdue | Message clé dans le journal de l'agent |
|---|---|---|---|---|---|
| s2 (arrêt 60 s, 50/s) | 6 001 | 3 524 | 2 477 | seq 2473 à 4949 | `(1137) Lost connection` à 09:49:47, `queue is full (1024)` à 09:50:08 |
| s4 (comme s2, file 220 000) | 6 001 | 6 001 | 0 | aucune | `(1137) Lost connection`, pas de `queue is full` |
| b1 (réseau coupé 60 s, 10/s) | 1 201 | 741 | 460 | seq 291 à 750 | `Server unavailable. Setting lock` à 09:50:33 |
| L30stop (arrêt 30 min, 10/s) | 18 601 | 1 522 | 17 079 | seq 1315 à 18393 | `queue is full (1024)` une seule fois |

- Dans b1, la panne commence vers seq 300 (30 s à 10/s) et la détection arrive 46 s plus tard, soit vers seq 760. La plage perdue (291 à 750) correspond donc aux lignes envoyées entre le début de la panne et sa détection, plus une seconde de lignes déjà en vol.

Interprétation :

- Les chiffres relus sont ceux des tableaux de Thimoté (p. 03), et le recalcul de Yassine (p. 04) tient : pendant une coupure, c'est la file du logcollector (1024 lignes) qui fixe les pertes, pas le `client_buffer` (5000).
- Deux mécanismes de perte différents, à bien séparer à l'oral :
  1. **Arrêt du manager :** détection immédiate, puis tout ce qui dépasse 1024 lignes en attente est jeté.
  2. **Réseau coupé sans réponse :** tout ce qui part avant la détection (environ 46 s) est perdu dans une connexion TCP morte, sans accusé de réception. Agrandir la file n'y change rien (b3).
- Limite rappelée par Thimoté et Yassine : un seul essai par cas, manager simulé, loopback. Rien n'est encore confirmé dans un vrai Wazuh.

Prochaine étape :
Fiches de lecture manquantes (p. 02), puis relecture du protocole v2 demandée par Yassine (p. 03).

Visa encadrant :            Date :

---

## [p. 02] 2026-12-02 - Fiches de lecture : guide ANSSI journalisation, et impasse sur les tickets Wazuh

Objectif :
Traiter les sources de la partie « À lire » de `etat-de-l-art.md` qui n'avaient pas encore de fiche.

Hypothèse :
Aucune, c'est de la lecture.

Protocole (version utilisée) :
Lecture faite par Claude à ma demande le 2026-12-02. Format de fiche du README : référence, question traitée, méthode, résultat principal, limites, ce qu'on en retient.

Environnement (versions, commandes) :
Guide téléchargé depuis `https://messervices.cyber.gouv.fr/documents-guides/anssi-guide-recommandations_securite_architecture_systeme_journalisation.pdf` (l'ancienne adresse cyber.gouv.fr redirige vers une page d'accueil). La version 1.0 de 2015 est indiquée comme obsolète sur la page du guide.

Résultats bruts (fichiers dans results/) :
Aucun.

Observations :

### Fiche 1 : guide ANSSI

**Référence :** ANSSI, *Recommandations de sécurité pour l'architecture d'un système de journalisation*, guide ANSSI-PA-012, version 2.0, 28/01/2022.

**Question traitée :** comment concevoir et configurer une chaîne de journalisation fiable et sûre (production, transfert, stockage).

**Méthode :** guide de bonnes pratiques (recommandations numérotées R1 à R31). Ce n'est pas une étude expérimentale.

**Ce qui concerne notre sujet :**

| Reco | Contenu (résumé) | Lien avec notre projet |
|---|---|---|
| §2.5.2 (p. 12) | Sous une charge anormale prolongée, si les ressources manquent, des événements peuvent être perdus. Dimensionner CPU, RAM, disque et verbosité. | Le guide admet la perte sans dire où elle a lieu. On mesure justement où (file de 1024 lignes). |
| R8 (p. 12) | Estimer l'espace de stockage local des journaux sur les équipements, y compris quand les serveurs de collecte sont indisponibles. | L'agent 4.14 ne stocke rien sur disque pendant une coupure : il garde 1024 lignes en mémoire. Le fichier surveillé lui-même fait office de stockage local, mais l'agent ne relit pas ce qu'il a sauté. |
| R11 (p. 14) | Collecteurs intermédiaires qui gardent une copie et renvoient quand le serveur central revient. | Ce que fait la 5.0 pour les coupures courtes (étude de Thimoté, p. 07), et pas la 4.14. |
| R12 (p. 15) | Contrôler régulièrement que tous les systèmes journalisent et transmettent, et superviser l'état des collecteurs. | H2 : avec le port ouvert et le manager bloqué, rien côté poste ne signale la perte. Le contrôle doit donc se faire côté manager. |
| R16 (p. 18) | Transférer en TCP, mais TCP seul n'empêche pas la perte : un cache et un acquittement au niveau applicatif améliorent la fiabilité. | C'est exactement le mécanisme de perte du réseau coupé (b1) : l'agent 4.14 envoie sans accusé de réception applicatif. |
| R3 à R5 (p. 9-10) | Horodater tous les événements, homogénéiser les paramètres d'horodatage, synchroniser les horloges (NTP). | H3 : même avec des horloges synchronisées, le SIEM date l'événement à sa réception. Le guide ne traite pas ce cas. |
| R24 (p. 22) | La rétention sur la source doit dépasser l'intervalle entre deux transferts. | Lien avec la rotation (S3) : un fichier tourné avant d'être lu est perdu. |

**Limites :** le guide reste générique, il ne parle d'aucun agent précis et ne donne pas de mesure. Il ne parle pas de RELP.

**Ce qu'on en retient :** un cadre officiel pour la discussion. Nos mesures montrent qu'une configuration Wazuh 4.14 par défaut ne remplit pas R8 et R16 en cas de coupure, et que R12 est indispensable pour voir H2. Le guide sert aussi à répondre à la question « et alors, que faut-il faire ? » à l'oral.

### Impasse : tickets GitHub Wazuh #23213 et #23446

- Les deux tickets n'ont pas pu être lus depuis l'environnement de Claude : accès à `github.com/wazuh/wazuh/issues` refusé, recherche web sans résultat sur ces numéros, et l'API GitHub demande un compte relié.
- Le ticket #23213 est cité par Yassine pour l'hypothèse HR (vitesse de rattrapage). **Il n'a toujours pas de fiche de lecture.**
- À faire par quelqu'un qui a un navigateur : ouvrir les deux tickets, noter le titre, la version, le constat et la conclusion des développeurs.

Interprétation :
Le guide ANSSI apporte la grille de lecture « bonne pratique » qui manquait à l'état de l'art. Les tickets restent un trou dans la bibliographie.

Prochaine étape :
Relecture du protocole v2 (p. 03). Faire lire les deux tickets.

Visa encadrant :            Date :

---

## [p. 03] 2026-12-02 - Relecture du protocole v2 et des outils de mesure (demandée en p. 05 du cahier de Yassine)

Objectif :
Faire la relecture du protocole v2 et des scripts `outils/mesure-vm/` demandée par Yassine (cahier de Yassine, p. 05, « Prochaine étape »). Repérer ce qui peut fausser les mesures avant les séries E11 à E13.

Hypothèse :
Aucune, c'est une relecture.

Protocole (version utilisée) :
Relecture faite par Claude à ma demande, sans exécution des scripts face à Wazuh. Documents lus : protocole v2 (cahier de Yassine, p. 05), `essai.sh`, `serie.sh`, `gen.py`, `analyse.py` (parties sur les horodatages et le modèle), `banc-manager.sh`, `scenarios.tsv`, `config/`, `vmware/README.md`, et la p. 06 du cahier de Thimoté.

Environnement (versions, commandes) :
Branche `cahier-yassine-p01-p03`, téléchargée en ZIP le 2026-12-02.

Résultats bruts (fichiers dans results/) :
Aucun.

Observations :

Ce qui est solide, à garder : remise à zéro de l'agent à chaque essai sans restaurer le poste (le compteur de messages de l'agent reste donc cohérent avec le manager), restauration des deux VM ensemble à chaque série, `cleanup` qui remet tout en état même en cas d'arrêt, `RUN` unique, `SHA256SUMS` calculé avant l'analyse, ordre des scénarios tiré au sort, essais à cheval sur minuit évités. Le générateur ouvre le fichier en mode ajout (`"a"`) : pas de piège de fichier creux avec `copytruncate`.

Points relevés (numérotés pour qu'on puisse y répondre dans les autres cahiers) :

1. **Contradiction entre deux documents du groupe sur `predecoder.timestamp`.**
   - Le cahier de Thimoté (p. 06) dit que l'heure d'origine reste dans `predecoder.timestamp`, « une chaîne syslog sans l'année ».
   - `references/wazuh-4.14.11.md` dit que le prédécodeur reconnaît notre format ISO 8601 et que l'heure doit se retrouver « telle quelle ».
   - `analyse.py` compte les lignes où `predecoder.timestamp` est « identique ». La condition de passage à E11 exige 100 % d'identiques.
   - Si Thimoté a raison, E10 bloquera alors que la chaîne de mesure est bonne. **À trancher en lisant un événement de S0 dans `archives.jsonl`**, avant de juger E10.

2. **H3 n'est mesurée que dans `archives.json`, pas dans l'indexeur.**
   - H3 parle du champ utilisé par le dashboard (`@timestamp`). Thimoté (p. 06) rappelle que Filebeat copie `timestamp` dans `@timestamp` et choisit l'index du jour avec.
   - `analyse.py` ne lit que `archives.jsonl`. L'archivage dans l'indexeur est activé (`vmware/manager-config.sh`), mais rien ne va y lire.
   - Proposition : une requête sur `wazuh-archives-*` pour une dizaine de `SEQ` rattrapés, au moins en S1c et S1cq. Avec 30 min de retard, on peut aussi vérifier le changement d'index de jour annoncé par Thimoté.

3. **`copytruncate` : une partie des pertes vient de la méthode de rotation, pas de l'agent.**
   - `essai.sh` fait `cp gen.log gen.log.1 ; : > gen.log`. Les lignes écrites entre la copie et la troncature ne sont dans aucun des deux fichiers. `sent.csv` les compte pourtant comme écrites, donc l'analyse les attribuera à l'agent.
   - `essai.sh` ne garde que la liste des fichiers (`fichiers-gen.txt`), pas leur contenu.
   - Proposition : à la collecte, enregistrer le dernier `SEQ` de `gen.log.1` et le premier `SEQ` de `gen.log`, par exemple avec un `grep -o 'SEQ=[0-9]*'` sur la première et la dernière ligne. Sans ça, on ne pourra pas distinguer les deux causes en S3t0 et S3t.

4. **S4 (`wazuh-analysisd` suspendu) : prévoir où regarder côté manager.**
   - Quand `analysisd` est suspendu, `remoted` continue d'accepter les événements et de les pousser dans la socket locale vers `analysisd`. Une partie peut attendre dans cette socket et repartir au `SIGCONT`, ce qui est justement le cas « réfutée si » du protocole.
   - Pour savoir où les lignes disparaissent, relever les fichiers d'état du manager avant et après la panne (`/var/ossec/var/run/wazuh-remoted.state` et `wazuh-analysisd.state`, qui contiennent des compteurs d'événements reçus et jetés), ainsi que les erreurs de `remoted` dans `ossec-manager.log`.
   - **À vérifier :** que ces fichiers existent bien sur l'OVA 4.14.11 avant de les ajouter à `banc-manager.sh`.
   - C'est aussi ce qu'il faut pour illustrer R12 de l'ANSSI (p. 02) : la perte ne se voit que côté manager.

5. **Le temps machine ne tient pas sur un seul banc.**
   - D'après le plan d'expériences du protocole v2 : E11 environ 7 h 30, E12 environ 10 h, E13 environ 5 h. Avec E10, ça fait plus de 23 h de machine, alors que S2 et S3 ne font que 8 h.
   - Deux solutions, à combiner : lancer des séries en dehors des séances (`serie.sh` dans `tmux`, comme prévu dans le README), et/ou monter un deuxième banc.
   - Avec le script VMware de Yassine, un deuxième banc serait sous le même hyperviseur. L'effet du banc reste à surveiller : noter le banc dans le cahier, et répartir les séries entre les bancs plutôt que donner E11 à l'un et E12 à l'autre.

6. **S2a : la fin de la fenêtre peut être plus tardive que prévu.**
   - Avec un `drop` dans les deux sens, TCP renvoie les données avec des délais qui doublent à chaque essai. Après la levée de la règle, les lignes en vol ne repartent qu'au renvoi suivant, ce qui peut prendre plusieurs dizaines de secondes.
   - Pas de perte attendue pour autant (prévision du protocole). Mais pour S2a, il ne faut pas lire le « rattrapage » comme une lenteur de l'agent.
   - `analyse.py` prend la fin de la commande de retour comme fin de fenêtre quand il n'y a pas de message de reconnexion, ce qui est le cas en S2a.

7. **Écart d'hyperviseur.** Le protocole v2 décrit VirtualBox, le banc réel est sous VMware (Yassine, p. 06, écart n° 1). Il faudra une ligne dans le protocole (ou une v3) qui dise lequel fait foi.

8. **Validation.** Ni la fiche projet, ni le protocole v2 ne sont encore visés. Yassine (p. 04) propose de vérifier avec l'encadrant que le travail fait avec Claude est accepté pour le module. Mon travail (p. 01 à 03) est dans le même cas.

Interprétation :
Aucun de ces points ne remet en cause le protocole v2. Les points 1 et 3 risquent de fausser une conclusion : le 1 peut bloquer E10 à tort, et le 3 peut attribuer à l'agent des pertes qui viennent de la méthode de rotation. Il faut les régler avant E11 et E13. Les points 2 et 4 renforcent H3 et H2. Le point 5 décide si le plan est faisable.

Prochaine étape :
- Monter mon propre banc (deuxième banc) avec les scripts VMware du dépôt, et vérifier ces points sur mes propres essais (p. 05 et suivantes).
- Faire lire les tickets #23213 et #23446 (p. 02).

Visa encadrant :            Date :

---

## [p. 04] 2026-12-02 - Le modèle « file de 1024 lignes » confronté aux 16 essais 4.14 de l'étude préliminaire

Objectif :
Le protocole v2 (Yassine, p. 05) prédit les pertes avec un modèle et réfute une hypothèse si l'écart dépasse 20 lignes. Avant de lancer E11 et E12, vérifier ce modèle sur **tous** les essais 4.14 de l'étude préliminaire, pas seulement sur s2 et L30stop, pour savoir si cette tolérance est réaliste.

Hypothèse :
Le modèle du protocole v2 prédit les pertes à moins de 20 lignes près dans chaque essai :
- arrêt du manager : pertes = max(0, lignes écrites entre T0 et la reconnexion − 1024) ;
- réseau coupé : pertes = lignes écrites entre T0 et la détection + max(0, lignes écrites entre la détection et la reconnexion − 1024).

Ce qui la réfute : un essai où l'écart dépasse 20 lignes, ou des pertes situées hors de la fenêtre prévue.

Protocole (version utilisée) :
Analyse faite par Claude à ma demande, sans nouvelle mesure. Pour chaque essai : relevé dans `syntheses/result_*.txt` des numéros perdus, de T0, et des heures de détection, de file pleine et de reconnexion dans le journal de l'agent. Conversion des heures du journal en secondes depuis T0. Repère : `OUTAGE_START` 1796114987,36 correspond à 09:49:47, vérifié sur trois essais (s3 → 09:55:00, r1 → 09:50:17, b4 → 09:59:52, qui sont aussi les heures de `Lost connection` ou de début de panne dans leurs journaux). Dans tous les essais, la panne commence 30 s après le générateur, donc le seq au début de la panne vaut 30 × débit.

Environnement (versions, commandes) :
```
cd results/2026-12-01-etude-preliminaire/syntheses
for f in result_{s1,s2,s3,s4,b1,b2,b3,b4,L30stop,L30bh,k1,st1,r0c,r0t,r1,r2}; do
  sed -n 1,7p $f.txt
  grep -E "Lost connection|Server unavailable|\(4102\)|Server responded|queue is full" $f.txt
done
```

Résultats bruts (fichiers dans results/) :
Aucun nouveau. Les fichiers lus sont ceux de Thimoté (intégrité vérifiée en p. 01).

Observations :

Temps en secondes depuis T0 (début de la panne). « Détect. » = `Lost connection` ou `Server unavailable` ; « Recon. » = `(4102) Connected` après la panne.

| Essai | Débit | Détect. | File pleine | Recon. | Prévu | Observé | Écart | Plage perdue (en s depuis T0) |
|---|---|---|---|---|---|---|---|---|
| s1, arrêt 60 s | 10/s | 0 | – | 70 | 0 | 0 | 0 | – |
| s2, arrêt 60 s | 50/s | 0 | 21 | 70 | 2 476 | 2 477 | +1 | 19,5 à 69,0 |
| s3, comme s2 + client_buffer 100 000 | 50/s | 0 | 21 | 70 | 2 476 | 2 476 | 0 | 19,5 à 69,0 |
| s4, comme s2 + file 220 000 | 50/s | 0 | – | 70 | 0 | 0 | 0 | – |
| L30stop, arrêt 30 min | 10/s | 0 | 103 | non relevé | – | 17 079 | – | 101,5 à 1809,3 |
| b1, réseau coupé 60 s | 10/s | 46 | – | 65 | 460 | 460 | 0 | −0,9 à 45,0 |
| b2, réseau coupé 60 s | 50/s | 46 | **67** | 65 | 2 300 | 2 308 | **+8** | −1,0 à 45,0, puis **66,8 à 67,0** |
| b3, comme b1 + file 220 000 | 10/s | 46 | – | 66 | 460 | 460 | 0 | −0,9 à 45,0 |
| b4, keep-alive court | 10/s | 11 | – | 80 | ≈ 109 | 101 | ≈ −8 | −0,9 à 9,1 |
| L30bh, réseau coupé 30 min | 10/s | 46 | 149 | 1 802 | 460 + 16 546 | 460 + 16 578 | **+32** | −0,9 à 45,0, puis 147,5 à **1 805,2** |

Précision : le journal de l'agent est daté à la seconde, donc chaque heure du tableau est à ±1 s près (±10 lignes à 10/s, ±50 à 50/s). Les écarts de b2 et de b4 sont dans cette marge. Ce qui compte pour b2, c'est **la position** des 8 lignes perdues, après la reconnexion, pas leur nombre. Le protocole v2 corrige ce problème avec `suivi_journal.py`, qui horodate chaque ligne du journal à la milliseconde.

Pour L30stop, la reconnexion n'apparaît pas dans l'extrait du journal de la synthèse. En inversant le modèle, les 17 079 pertes donnent une reconnexion vers T0 + 1 810 s, ce qui est cohérent avec le délai d'environ 10 s des autres essais, mais ce n'est pas une vérification.

Autres constats :
- **Début des pertes = file pleine.** Dans s2, L30stop et L30bh, la première ligne perdue a été écrite entre 1,5 et 2 s avant le message `queue is full (1024)`. Entre le début du blocage et la première perte, on retrouve à chaque fois 1 015 à 1 024 lignes gardées (L30bh : seq 751 à 1774, soit 1 024 lignes). La capacité de 1024 se vérifie donc à la ligne près.
- **Pertes après la reconnexion, seulement quand le réseau est coupé.**
  - b2 : 8 lignes perdues 1,8 s *après* la reconnexion, et le message `queue is full` arrive à 09:50:54, 2 s après `(4102) Connected`.
  - L30bh : les pertes continuent 3,2 s après la reconnexion (32 lignes).
  - Avec l'arrêt du manager, les pertes s'arrêtent *avant* la reconnexion (s2, s3 : dernière perte à 69,0 s, reconnexion à 70 s).
- **st1** (manager qui ne lit plus la socket) : les lignes des 23 premières secondes de la panne n'ont pas été perdues. Elles ont attendu dans les tampons TCP du loopback et sont arrivées jusqu'à 61 s plus tard. Seules celles écrites entre 23 s et la détection à 46 s sont perdues (220 lignes).
- **k1** (manager qui répond mais jette) : les 600 lignes perdues sont exactement celles de la panne (−0,9 à 59 s), et le journal de l'agent n'affiche aucun message après la connexion.
- **r0t et r2** (`copytruncate`) : les pertes commencent environ 9 lignes *avant* la rotation (seq 591 ou 592, alors que la rotation se fait à seq 600). Ces lignes étaient écrites mais pas encore lues (lecture toutes les 2 s). Elles ne sont que dans la copie `app.log.1`, que l'agent ne lit pas.

Interprétation :

- **Le modèle est excellent pour l'arrêt du manager** : écart de 0 ou 1 ligne. La tolérance de 20 lignes du protocole v2 est réaliste pour S1a, S1b et S1q.
- **Pour le réseau coupé, le modèle sous-estime les pertes après la reconnexion.** +8 lignes en 60 s à 50/s, +32 lignes en 30 min à 10/s.
  - Piste, *non vérifiée* : après `Releasing lock`, le logcollector ne redémarre son envoi qu'à la vérification suivante du fichier `.wait`, soit jusqu'à 5 s plus tard (`LOCK_LOOP 5`, Thimoté p. 01). Pendant ce temps, la file pleine continue de jeter.
  - À 20 lignes/s, ça représente jusqu'à 100 lignes. **S2c (réseau coupé 30 min) risque donc de « réfuter » HQ avec la règle des ±20 lignes, alors que le mécanisme est le bon.**
  - Proposition pour le protocole : pour les scénarios `drop`, prolonger la fenêtre de 5 s après la reconnexion dans `analyse.py`, ou mesurer le nombre de lignes perdues après la reconnexion et le rapporter à part.
- **Pourquoi l'arrêt et la coupure diffèrent après la reconnexion :** je n'ai pas d'explication vérifiée. C'est une question à poser à l'encadrant, ou à creuser dans le code (`wait_op.c`).
- **Les tampons TCP comptent (st1).** Sur le loopback, ils ont absorbé 23 s de lignes. Dans nos VM, leur taille sera différente : pour S4 et S2a, il faut s'attendre à des chiffres différents de l'étude préliminaire, sans que le mécanisme soit faux. Ça confirme la limite notée par Yassine (p. 04).
- **Rotation `copytruncate` :** les lignes écrites juste avant la troncature et pas encore lues sont perdues, en plus de l'effet de « regrossissement ». Ça renforce le point 3 de la p. 03 : sans le dernier `SEQ` de `gen.log.1`, on ne peut pas séparer les causes.
- **Verdict sur l'hypothèse de la page :** réfutée pour le réseau coupé long (L30bh, écart +32). Confirmée pour l'arrêt du manager.

Prochaine étape :
- Dans mes propres essais `drop`, compter à part les lignes perdues après `Server responded`.
- Dans E10 (S2b réel), regarder si des pertes apparaissent après `Server responded`.

Visa encadrant :            Date :

---

## [p. 05] 2026-12-02 - Banc n° 2 sous VMware : vérification des images, montage, incidents et lancement d'E10

**Cadre.** Les commandes de cette page ont été lancées par moi sur mon PC. Les sorties sont recopiées telles quelles. La préparation du dossier et la rédaction de la page ont été faites avec Claude.

Objectif :
Monter un deuxième banc identique à celui de Yassine (protocole v2, adaptation VMware décrite dans sa p. 06), pour partager les séries E11 à E13 (temps machine, voir p. 03, point 5). Ce montage se termine par l'essai de rodage E10.

Hypothèse :
En suivant exactement les scripts de `outils/mesure-vm/vmware/` (branche `cahier-yassine-p01-p03`), on obtient un banc aux versions identiques à celui de Yassine.

Protocole (version utilisée) :
Protocole v2 (Yassine, p. 05), avec les écarts VMware de sa p. 06. Scripts du dépôt utilisés tels quels au départ. Les corrections qu'il a fallu faire pendant le montage sont listées dans les observations et en fin de page. Ajouts locaux, hors dépôt :
- `secrets\poste.txt` et `secrets\manager.txt` : mots de passe générés aléatoirement (16 caractères alphanumériques). Ils ne sont pas recopiés ici et ne doivent pas aller dans le dépôt.
- `seed-poste-01.iso`, fabriqué avec `fabriquer-seed.py user-data.template <empreinte SHA-512 du mot de passe> seed-poste-01.iso`. sha256 de l'ISO : `930470816c94e792edebedfdfc61f40335fa283476c6ad02f3eaf4a0e2728b5a`.

Environnement (versions, commandes) :
- Hôte : PC Windows, VMware Workstation Pro (version exacte : voir `journal.txt` au lancement).
- Présence d'OVFTool :
```
PS> Test-Path "C:\Program Files (x86)\VMware\VMware Workstation\OVFTool\ovftool.exe"
True
```
- Images téléchargées le 2026-12-02 dans `C:\Users\Naiii\Downloads` :
```
PS> dir *.ova, *.iso
02/12/2026  10:01   5717852160 wazuh-4.14.11.ova
02/12/2026  10:05   4080486400 ubuntu-24.04.5-live-server-amd64.iso

PS> certutil -hashfile wazuh-4.14.11.ova SHA512
407652ecb7505cb6cf91df076d1257f33038f6dfb6b867bcad491b109c26bedc2ebda880acda5ea1252d9b29b68e83b722ab64de41cbc7869807a3b87918b6c8

PS> certutil -hashfile ubuntu-24.04.5-live-server-amd64.iso SHA256
97f3d7ffb032c3eb3b23d2c8be9cc76e60c2c1f2c0146ba5ba9fe01cafae0fd8

PS> curl.exe -s https://releases.ubuntu.com/24.04.5/SHA256SUMS
[...]
3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e *ubuntu-24.04.4-desktop-amd64.iso
e907d92eeec9df64163a7e454cbc8d7755e8ddc7ed42f99dbc80c40f1a138433 *ubuntu-24.04.4-live-server-amd64.iso
9b2f7730dc68227dd04a9f3e5eab86ad85caf556b8606ad94f1f29ff5c4fd3f5 *ubuntu-24.04.4-wsl-amd64.wsl
97f3d7ffb032c3eb3b23d2c8be9cc76e60c2c1f2c0146ba5ba9fe01cafae0fd8 *ubuntu-24.04.5-live-server-amd64.iso
[...]
```

Résultats bruts (fichiers dans results/) :
`journal.txt`, `journaux\poste-install.log`, `journaux\ovftool.txt` du banc n° 2, à archiver dans `results/2026-12-02-banc-nathan/`. **`journal.txt` contient les deux mots de passe en clair** (le script les recopie quand une étape échoue) : il faut les masquer avant de déposer le fichier.

Observations :

**Images.**
- OVA : taille (5 717 852 160 octets) et SHA512 identiques à ceux relevés par Yassine (p. 06). Lui les avait comparés au fichier `.sha512` officiel de Wazuh.
- ISO : taille identique à celle de Yassine (4 080 486 400 octets), et SHA256 **identique à la ligne officielle** `ubuntu-24.04.5-live-server-amd64.iso` du fichier `SHA256SUMS` d'Ubuntu.
- Écart avec le cahier de Yassine : sa p. 06 note l'empreinte de l'ISO comme `97f3d7ff…5c4fd3f5`. Le début est juste, mais la fin `5c4fd3f5` est celle de la ligne `ubuntu-24.04.4-wsl-amd64.wsl`, qui se trouve deux lignes au-dessus dans le même fichier.

**Déroulé du montage (heures UTC, tirées de `journal.txt`).** VMware Workstation 25.0.0 build-24995812.

| Heure | Étape | Ce qui s'est passé | Cause trouvée | Correction |
|---|---|---|---|---|
| 09:08:53 | import | `ECHEC : import de l'OVA rate`. `ovftool.txt` : `Failed to read from file: wazuh-4.14.11.ova` | Le dossier du banc était dans un sous-dossier en trop (`Downloads\banc-wazuh-nathan\banc-wazuh`). Le script cherche l'OVA dans le dossier parent du sien. | Dossier déplacé en `Downloads\banc-wazuh`. Import réussi ensuite. |
| ≈ 09:25 | installation | L'installateur Ubuntu s'arrête : `Malformed autoinstall in 'late-commands' section` | Dans `user-data.template`, la commande `echo 'banc ALL=(ALL) NOPASSWD: ALL' > …` n'est pas entre guillemets. Le `: ` la fait lire comme une paire clé/valeur YAML au lieu d'une chaîne. Vérifié avec un parseur YAML : 1re commande = `dict`, les 2 autres = `str`. | Ligne mise entre guillemets doubles dans une copie locale (`user-data-corrige.template`), ISO seed refaite (sha256 `67b75855c40f876ed2cdae9745cca34e10ff9839aa70090a23a088aa3491ee39`). Après correction : 3 × `str`, empreinte du mot de passe vérifiée. |
| 09:37 → 09:44:33 | installation | Installation automatique terminée en 7 min 30 | | |
| 09:44:43 | config | `ECHEC: cartes réseau introuvables` | Le script a cherché la route par défaut 5 s après le démarrage de la VM, avant la fin du DHCP (hypothèse). | Simple relance. L'étape passe le cap du réseau. |
| 09:51:09 | config | `ECHEC: changement du mot de passe`. Journal : `chpasswd: line 1: missing new password` | Le script envoie à `sudo -S` l'ancien mot de passe puis la ligne `wazuh-user:<nouveau>`. Sur l'OVA, `sudo` ne demande pas de mot de passe à `wazuh-user` : il ne lit pas la 1re ligne, et `chpasswd` reçoit l'ancien mot de passe seul. | Mot de passe de `wazuh-user` changé par une commande SSH lancée par moi (`echo wazuh-user:<nouveau> \| chpasswd`). Sortie : `MDP-OK`. Le script trouve ensuite le nouveau mot de passe et saute ce changement. |
| ≈ 09:53 | (manager) | `chronyd` ne redémarre pas : `ln: failed to create symbolic link '/run/chrony.d/ntp-pool.sources': File exists` | Le service d'Amazon Linux recrée ce lien à chaque démarrage, sauf si `/run/chrony.d/.configured` existe. Au redémarrage demandé par `manager-config.sh`, le lien existait déjà. | `touch /run/chrony.d/.configured` puis redémarrage : `chronyc tracking` donne `Stratum 10`. `/run` est vidé au démarrage de la VM, donc le problème ne devrait pas se reposer après une restauration d'instantané. |
| ≈ 09:56 | (réseau) | Carte du banc du manager `eth1` : `DOWN`, `no-carrier` alors que `10.10.10.10/24` est bien configuré | Dans VMware, la « Carte réseau 2 » des deux VM était **non connectée** avec un segment LAN vide. Le `pvnID` écrit dans les `.vmx` par le script n'a pas été repris par VMware 25.0.0. | Segment LAN `banc-wazuh` créé dans l'interface de VMware, « Connecté » coché sur la carte 2 des deux VM. Vérification : `eth1 UP 10.10.10.10/24`, ping de `10.10.10.20` : 2/2 reçus, 0,3 à 0,6 ms. |
| 10:02:03 | config | `ECHEC: banc-manager.sh via 10.10.10.10`. Journal : `Permission denied (publickey,…)` | Journal SSH du manager : `userauth_pubkey: signature algorithm ssh-ed25519 not in PubkeyAcceptedAlgorithms`. L'OVA refuse les clés ed25519, et le script en crée une. | Clé du poste remplacée par une clé ECDSA 256 bits au même emplacement (`ssh-keygen -t ecdsa -b 256 -f /root/.ssh/banc_ed25519`). Le manager n'est pas modifié. |
| 10:06:44 → 10:09:24 | config | `banc configure` | | |
| 10:09:50 | instantané | `instantanes base-v2 pris` (les deux VM) | | |
| 10:15:19 | e10 | Après restauration et 5 min d'attente, cartes NAT débranchées : `chronyc tracking` du poste → source `10.10.10.10` (stratum 10), `System time : 0.000005260 seconds slow`, `RMS offset : 0.000010225 s`, `+/- 168us` | | |
| 10:15:20 | e10 | `serie E10 lancee (S0, S1b, S2b)` | | |

Autre constat :
- Avant les corrections, le ping du poste vers `10.10.10.10` répondait avec `ttl=127`. Pour vérifier que c'était bien le manager qui répondait, j'ai relevé la route du poste (`10.10.10.10 dev ens192`, la carte du banc) et l'empreinte de la clé SSH vue à cette adresse (`SHA256:riMS2d06bAm/…`, identique à celle du manager vue sur le NAT). C'est donc bien le manager.

Interprétation :
- Les images sont les images officielles et sont identiques à celles de Yassine. L'écart sur l'ISO est une erreur de recopie, pas une différence de fichier.
- Les scripts du protocole v2 n'avaient jamais tourné face à un vrai Wazuh (README de `mesure-vm`). Le montage a révélé **cinq défauts** qui n'apparaissaient pas en simulation : guillemets YAML, `sudo` sans mot de passe sur l'OVA, redémarrage de `chronyd` sur Amazon Linux, segment LAN non pris par VMware 25, clés ed25519 refusées par l'OVA. Aucun ne change ce qu'on mesure, mais chacun aurait bloqué n'importe quel banc monté avec ces scripts.
- Horloges : décalage du poste de 5 µs au départ d'E10, très en dessous du seuil de 5 ms du protocole v2.
- **Écarts au protocole v2 sur ce banc** (en plus de ceux de la p. 06 de Yassine) : modèle d'installation corrigé, mot de passe changé à la main, segment LAN configuré dans l'interface, clé ECDSA au lieu d'ed25519, correctif `chronyd` pendant le montage seulement. Les versions de Wazuh, de l'OS et du noyau ne changent pas.

Prochaine étape :
Attendre la fin d'E10 (S0, S1b, S2b), puis récupérer `resultats\E10.tgz`. Vérifier les conditions de passage à E11 du protocole v2 (p. 06).

Visa encadrant :            Date :

---
