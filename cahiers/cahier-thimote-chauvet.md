# Cahier de labo - Thimoté Chauvet

Équipe : Thimoté Chauvet, Yassine Abbas et Nathan Buonomo
Autres cahiers : `cahier-yassine-abbas.md`, `cahier-nathan-buonomo.md`
Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

## Sommaire

| Page | Date | Titre |
|---|---|---|
| 01 | 2026-12-01 | Étude préliminaire avec Claude : cadre, et lecture du code de l'agent 4.14 |
| 02 | 2026-12-01 | Construction du banc préliminaire (agent compilé, manager simulé) |
| 03 | 2026-12-01 | EP1 : coupures avec l'agent 4.14 (arrêt du service, réseau coupé, 1 et 30 min) |
| 04 | 2026-12-01 | EP2 : rotation du fichier pendant une coupure (4.14) |
| 05 | 2026-12-01 | EP3 : serveur bloqué mais port ouvert (4.14 et 5.0) |
| 06 | 2026-12-01 | EP4 : horodatage des logs rattrapés (lecture du code et de la doc) |
| 07 | 2026-12-01 | EP5 : agent 5.0-rc2 comparé au 4.14, et bilan des hypothèses |

---

## [p. 01] 2026-12-01 - Étude préliminaire avec Claude : cadre, et lecture du code de l'agent 4.14

**Cadre (à lire en premier).** Les pages 01 à 07 rendent compte d'une étude préliminaire que j'ai demandée à Claude (assistant IA d'Anthropic) le 2026-12-01, entre 9 h 39 et 10 h 50.

- Les lectures de code, la compilation, les scripts et les mesures ont été faits **par Claude**, dans un conteneur Ubuntu dans le cloud. Ils n'ont **pas** été faits dans nos VM.
- Le manager Wazuh était **simulé**. Il n'y avait pas de vrai serveur, d'indexeur ni de dashboard.
- Cette étude ne remplace donc pas les expériences prévues dans `fiche-projet.md`. Elle sert à affiner nos hypothèses et notre protocole avant la séance 2.

Objectif :
Trouver, dans le code source, ce que fait l'agent 4.14 quand le manager est injoignable, pour prévoir ce qu'on va mesurer.

Hypothèse :
Celles de la fiche projet (H1 à H4).

Protocole (version utilisée) :
Lecture du code source, sans exécution. Fichiers lus :

- `src/client-agent/buffer.c`, `sendmsg.c`, `start_agent.c`, `agentd.c`, `notify.c`, `receiver.c`
- `src/shared/wait_op.c`, `mq_op.c`
- `src/logcollector/logcollector.c`, `read_syslog.c`
- `src/remoted/manager.c`, `secure.c`
- `src/analysisd/cleanevent.c`, `format/json_extended.c`

Environnement (versions, commandes) :
`git clone --depth 1 --branch v4.14.11 https://github.com/wazuh/wazuh.git` (commit `8305693956b88042917970c8d22b1277d41865cf`).

Résultats bruts (fichiers dans results/) :
Aucun (lecture seule).

Observations (ce que dit le code) :

- **Verrou de déconnexion.** Quand l'agent perd le manager, `reconnect_to_server()` appelle `os_setwait()`, qui crée le fichier `queue/sockets/.wait`. Les autres processus qui envoient à l'agent passent par `SendMSG()`, qui appelle `os_wait()`. `os_wait()` attend tant que ce fichier existe, en revérifiant toutes les 5 s (`LOCK_LOOP 5`).
- **Le logcollector continue de lire.** Seul son thread d'envoi (`w_output_thread`) reste bloqué. Les threads de lecture continuent de lire le fichier et d'empiler les lignes dans une file de `logcollector.queue_size` lignes (1024 par défaut, de 128 à 220 000). Quand la file est pleine, `w_msg_queue_push()` jette la ligne. L'avertissement « Target 'agent' message queue is full » n'est écrit qu'**une fois par vie du processus** (variable `static reported`).
- **Le buffer de l'agent ne joue pas pendant la coupure.** Le thread `dispatch_buffer` (le `client_buffer` de 5000 événements) appelle aussi `os_wait()` avant d'envoyer. Pendant ce temps, le thread principal est occupé à se reconnecter et ne lit plus ce qui arrive du logcollector.
- **Pas d'accusé de réception.** `send_msg()` envoie dans la socket TCP sans attendre de confirmation. Si l'envoi échoue, le message est libéré : il n'y a pas de nouvel essai.
- **Détection de la panne.**
  - Si le manager ferme la connexion, `receive_msg()` renvoie -1 et l'agent se reconnecte tout de suite.
  - Sinon, `run_notify()` déclenche la reconnexion quand le dernier ACK a plus de `time-reconnect` secondes (60 par défaut). L'agent envoie un keep-alive toutes les `notify_time` secondes (l'installeur écrit 20).
  - S'ajoutent un keepalive TCP (60 + 15 × 4 s) et un timeout d'envoi de 30 s, ajoutés dans les dernières 4.14.x.
- **Côté manager**, `remoted` envoie l'ACK du keep-alive dans `validate_control_msg()`, avant tout accès à wazuh-db ou à analysisd.
- **Horodatage côté manager.** `analysisd` écrit `lf->time = gettime()` à la réception (`cleanevent.c`). Le champ `timestamp` de l'alerte vient de là (`W_JSON_AddTimestamp`).

Interprétation :

- Prévision pour **H1** : elle devrait être **fausse**. L'agent ne s'arrête pas de lire. Il garde environ 1024 lignes, puis il jette les suivantes, et il ne les relira jamais puisque sa position dans le fichier a avancé.
- La perte devrait dépendre du **nombre de lignes** écrites pendant la coupure, plutôt que de la durée.
- Si le réseau est coupé sans réponse, il faut s'attendre à une perte supplémentaire : tout ce qui est envoyé entre le début de la panne et sa détection, soit environ 40 à 60 s.
- Prévision pour **H2** : elle devrait être **vraie** tant que `remoted` répond. **H3** aussi, pour la 4.14.
- Augmenter `client_buffer` ne devrait rien changer. Augmenter `logcollector.queue_size` devrait aider.

Prochaine étape :
Vérifier ces prévisions par la mesure (p. 02 et suivantes).

Visa encadrant :            Date :

---

## [p. 02] 2026-12-01 - Construction du banc préliminaire (agent compilé, manager simulé)

Objectif :
Avoir un vrai agent 4.14, et le module de transport de l'agent 5.0, face à un manager dont on contrôle les pannes.

Hypothèse :
Un faux manager qui parle exactement le protocole 4.x suffit pour mesurer le comportement de l'agent. L'agent ne voit que le réseau.

Protocole (version utilisée) :
Banc v0-préliminaire, décrit dans `outils/banc-preliminaire/README.md`.

- **Agent 4.14.11** : `wazuh-agentd` et `wazuh-logcollector` compilés depuis les sources, et installés dans `/opt/<essai>` avec `mkinst.sh`.
  - Configuration : `notify_time` 20, `time-reconnect` 60, `client_buffer` 5000 / 500 eps, un `localfile` syslog.
  - Plusieurs agents tournent en parallèle, chacun sur son port.
- **Faux manager 4.x** (`fakemgr.py`) : il déchiffre, enregistre chaque événement avec l'heure de réception (`events.tsv`) et répond `#!-agent ack` aux messages de contrôle.
- **Générateur** (`gen.py`) : une ligne `seq=N written=<epoch>` à débit fixe.
- **Déroulé d'un essai** (`run.sh`) : 30 s normales, la panne, 30 s après la fin, arrêt du générateur, 120 s d'attente, puis comptage avec `analyze.py`.
- **5.0.0-rc2** : vraie bibliothèque `libhttps_client`, pilotée par `drv50.c`. Le pilote reproduit ce que fait le logcollector d'après le code 5.0 : une file de 1024 lignes qui jette les nouvelles quand elle est pleine, et un blocage pendant la « pause producteur » (fichier `.wait`), revérifié toutes les 5 s. En face, `mock50.py`, dérivé du mock de démo fourni par Wazuh.

Environnement (versions, commandes) :
Ubuntu 24.04.5, gcc 13.3.0, Python 3.13.18, OpenSSL 3.0.13, libcurl 8.5.0. Commandes exactes de compilation dans `outils/banc-preliminaire/README.md`.

Résultats bruts (fichiers dans results/) :
Essai de contrôle : il n'a pas été archivé. Il a donné 111 lignes reçues sur 111 en 11 s, connexion `(4102): Connected to the server`.

Observations :

- **Impasses :**
  - `docker pull wazuh/wazuh-manager` : refusé, Docker Hub est bloqué par le proxy.
  - `packages.wazuh.com` est bloqué aussi.
  - Premier essai de compilation : 125 fichiers sur 150 en échec, faute de `../external/zlib/zlib.h`. Corrigé avec des liens vers les en-têtes système. Ensuite 7 échecs, faute de `router.h`, corrigés avec un `-I` en plus.
- L'agent compilé se connecte au faux manager et envoie bien les lignes du fichier, au format `1:/tmp/t1/app.log:<ligne>`.

Interprétation :
Le banc est utilisable pour mesurer le côté agent.

Limites :

- Pas de vrai `remoted`, `analysisd` ni d'indexeur.
- Tout passe par le loopback, donc les tampons TCP sont plus gros que sur un vrai réseau.
- Pour la 5.0, seul le transport est réel. La chaîne complète logcollector → agentd n'a pas tourné.

Prochaine étape :
Lancer les essais (p. 03 à 07).

Visa encadrant :            Date :

---

## [p. 03] 2026-12-01 - EP1 : coupures avec l'agent 4.14 (arrêt du service, réseau coupé, 1 et 30 min)

Objectif :
Tester H1, et voir l'effet du type de panne, de sa durée et du débit.

Hypothèse :
H1 (rien n'est perdu). Prévision de la p. 01 : on perd tout ce qui dépasse environ 1024 lignes, plus la fenêtre de détection quand le réseau est coupé.

Protocole (version utilisée) :
Banc v0-préliminaire (p. 02).

- Pannes : `stop` (SIGTERM au manager, puis relance) et `blackhole` (`iptables -I INPUT -p tcp --dport P -j DROP` et `--sport P`).
- Durées : 60 s et 1800 s. Débits : 10 et 50 lignes/s.
- Variantes : `client_buffer` queue_size=100000 ; `logcollector.queue_size=220000` ; `notify_time` 5 avec `time-reconnect` 15.
- **Un seul essai par cas.**

Environnement (versions, commandes) :
Agent 4.14.11 compilé (p. 02). Exemple de commande : `./run.sh s2 1512 stop 60 50 none 120`.

Résultats bruts (fichiers dans results/) :
`results/2026-12-01-etude-preliminaire/` : s1, s2, s3, s4, b1, b2, b3, b4, L30stop, L30bh (dans `brut/` et `syntheses/`).

Observations :

| Essai | Panne | Lignes écrites pendant la panne | Perdues | Doublons | Retard max |
|---|---|---|---|---|---|
| s1 | arrêt 60 s, 10/s | 600 | 0 | 0 | 72 s |
| s2 | arrêt 60 s, 50/s | 3 000 | 2 477 (seq 2473 à 4949) | 0 | 72 s |
| s3 | comme s2 + client_buffer 100000 | 3 000 | 2 476 | 0 | 72 s |
| s4 | comme s2 + logcollector.queue_size 220000 | 3 000 | 0 | 0 | 72 s |
| L30stop | arrêt 1800 s, 10/s | 18 000 | 17 079 (seq 1315 à 18393) | 0 | 1812 s |
| b1 | réseau coupé 60 s, 10/s | 600 | 460 (seq 291 à 750) | 0 | 22 s |
| b2 | réseau coupé 60 s, 50/s | 3 000 | 2 308 (2300 + 8) | 0 | 22 s |
| b3 | comme b1 + logcollector.queue_size 220000 | 600 | 460 | 0 | 22 s |
| b4 | comme b1 + notify 5 / reconnect 15 | 600 | 101 | 0 | 72 s |
| L30bh | réseau coupé 1800 s, 10/s | 18 000 | 17 038 (460 + 16 578) | 0 | 1762 s |

- **Arrêt du service :** `Lost connection with manager. Setting lock` apparaît dans la seconde qui suit l'arrêt.
- **Réseau coupé :** `Server unavailable. Setting lock` apparaît 46 s après le début de la panne, puis `Process locked due to agent is offline`.
- La reconnexion arrive environ 10 s après le retour du manager (tentative toutes les 10 s).
- Dans L30stop, `message queue is full (1024)` est apparu **une seule fois** (09:51:30). Il n'y a eu aucun autre message pendant les 28 minutes suivantes.
- Aucun doublon dans aucun essai.

Interprétation :

- **H1 est réfutée, dans ce banc.** L'agent garde environ 1024 lignes pendant la coupure (la file du logcollector). Au-delà, il les perd, et il ne les relit pas.
- **Ce qui compte, c'est le nombre de lignes, pas la durée.** À 10 lignes/s, une coupure de 1 min ne perd rien ; à 50 lignes/s, elle perd 83 %. 30 min à 10 lignes/s perdent 95 %.
- **Réseau coupé sans réponse :** on perd en plus tout ce qui est envoyé avant la détection (46 s ici). Les lignes partent dans une connexion TCP morte et l'agent n'a aucun accusé de réception pour s'en rendre compte. Raccourcir `notify_time` et `time-reconnect` réduit cette fenêtre (101 lignes au lieu de 460). Agrandir la file du logcollector n'y change rien.
- `client_buffer` ne sert à rien pendant une coupure. `logcollector.queue_size` est le bon réglage : il a supprimé la perte dans s4.
- Il n'y a pas de doublons parce que l'agent 4.14 envoie chaque ligne au plus une fois, sans jamais renvoyer.

Prochaine étape :
Refaire S1 et S2 de la fiche projet dans nos VM, avec un vrai manager, 20 lignes/s et 5 répétitions. Ajouter les variantes `logcollector.queue_size` et keep-alive court.

Visa encadrant :            Date :

---

## [p. 04] 2026-12-01 - EP2 : rotation du fichier pendant une coupure (4.14)

Objectif :
Tester le scénario S3 : est-ce qu'une rotation pendant la coupure fait perdre ou doubler des lignes ?

Hypothèse :
D'après le code, le logcollector continue de lire pendant la coupure. La rotation devrait donc se comporter comme hors coupure.

Protocole (version utilisée) :
Banc v0-préliminaire, panne `stop` de 60 s à 10 lignes/s. La rotation a lieu au milieu de la panne :

- mode `create` : `mv app.log app.log.1`, puis SIGHUP au générateur, qui rouvre `app.log` ;
- mode `copytruncate` : `cp app.log app.log.1 ; : > app.log`.

Témoins identiques sans panne (r0c, r0t). Un essai par cas.

Environnement (versions, commandes) :
`./run.sh r1 1521 stop 60 10 create 150` (de même pour r2, r0c et r0t).

Résultats bruts (fichiers dans results/) :
r0c, r0t, r1, r2.

Observations :

| Essai | Panne | Rotation | Perdues | Doublons |
|---|---|---|---|---|
| r0c | aucune | create | 0 | 0 |
| r1 | arrêt 60 s | create | 0 | 0 |
| r0t | aucune | copytruncate | 595 (seq 591 à 1185) | 0 |
| r2 | arrêt 60 s | copytruncate | 595 (seq 592 à 1186) | 0 |

- En mode `create`, l'agent envoie le message `File rotated (inode changed)`.
- En mode `copytruncate`, il n'y a aucun message `File size reduced`.

Interprétation :

- La coupure n'ajoute rien de particulier : les résultats sont les mêmes avec et sans panne.
- `create` ne perd rien.
- `copytruncate` perd environ autant de lignes que le fichier en contenait au moment de la troncature, **même sans panne**. Ma lecture du code : la troncature n'est vérifiée que toutes les `vcheck_files` boucles (64 × 2 s, soit environ 2 min). Entre-temps, le fichier a regrossi au-delà de l'ancienne position de lecture. L'agent ne voit donc pas la troncature et saute le début du nouveau fichier. C'est une interprétation : je ne l'ai pas vérifiée en traçant l'agent.
- Le code de rotation du logcollector 5.0-rc2 est identique, seul le préfixe du message change. Il n'a pas été testé.

Prochaine étape :
Dans nos VM, refaire S3 avec la vraie configuration logrotate du poste. Ajouter un essai `copytruncate` sans panne comme témoin.

Visa encadrant :            Date :

---

## [p. 05] 2026-12-01 - EP3 : serveur bloqué mais port ouvert (4.14 et 5.0)

Objectif :
Tester H2 (scénario S4).

Hypothèse :
H2 : l'agent continue d'envoyer et perd des logs sans s'en rendre compte.

Protocole (version utilisée) :
Banc v0-préliminaire, panne de 60 s à 10 lignes/s.

- **4.14, mode `sink`** : le manager garde la connexion, répond aux keep-alives et jette les événements. Ça imite un `remoted` vivant derrière lequel `analysisd` ou le disque est bloqué.
- **4.14, mode `stall`** : le manager ne lit plus du tout la socket.
- **5.0, mode `drop`** : le manager répond 202 mais jette les événements. Ça imite une file du moteur pleine (voir l'observation sur le code 5.0).
- **5.0, mode `503`** : moteur injoignable, en 60 s à 10/s (e1) puis en 300 s à 200/s (e2).

Environnement (versions, commandes) :
`./run.sh k1 1515 sink 60 10`, `./run.sh st1 1516 stall 60 10`, `./run50.sh f1 27916 drop 60 10`, `./run50.sh e1 27915 503 60 10`, `./run50.sh e2 27923 503 300 200 240`.

Résultats bruts (fichiers dans results/) :
k1, st1, f1, e1, e2.

Observations :

| Essai | Agent | Panne | Écrites | Perdues | Alerte côté poste |
|---|---|---|---|---|---|
| k1 | 4.14 | sink | 600 | 600 | aucune |
| st1 | 4.14 | stall | 600 | 220 | `Server unavailable` au bout de 46 s |
| f1 | 5.0 | 202 puis jeté | 600 | 603 | aucune |
| e1 | 5.0 | 503, 60 s | 600 | 0 | aucune |
| e2 | 5.0 | 503, 300 s à 200/s | 60 000 | 13 238 | niveaux de buffer 1 (90 %), 2 (plein), 3 (saturé) |

- Dans f1, 603 lignes perdues pour 600 écrites pendant la panne : le premier lot jeté contenait aussi des lignes écrites juste avant la panne, car un lot part toutes les 10 s.

Observations dans le code :

- 4.14, `remoted/manager.c` : l'ACK du keep-alive est envoyé avant tout accès à wazuh-db ou à analysisd.
- 5.0, `remoted_module/.../statelessEndpoint.cpp` : le manager répond 202 dès que le moteur a répondu 2xx ; un commentaire précise « accepted/enqueued, it does not fully process it here ».
- 5.0, `engine/source/router/src/orchestrator.cpp` : si la file du moteur est pleine, `postEvent()` compte l'événement comme jeté, mais l'API répond quand même 200. Seul un avertissement est écrit dans le journal du manager.
- 5.0, connecteur vers l'indexeur : sa file a une taille maximale (`max_queue_bytes`) et il jette après plusieurs essais. C'est une lecture du code, sans test.

Interprétation :

- **H2 est confirmée dans ce banc**, pour la 4.14 comme pour la 5.0 : quand le manager accepte puis jette, le poste ne voit rien.
- Si le manager ne lit plus du tout, la 4.14 finit par s'en rendre compte. Elle perd seulement ce qui était déjà parti dans la socket.
- La 5.0 garde ses événements quand le manager répond 503. Mais sa mémoire tampon est limitée à 4 Mo, et au-delà elle jette les nouveaux (e2).
- Limite importante : je n'ai pas reproduit un **vrai disque plein** sur un vrai manager. Le mode `sink` est un modèle de ce que l'agent voit.

Prochaine étape :
Dans nos VM, tester un vrai S4 : remplir le disque du manager, ou suspendre `wazuh-analysisd` avec `kill -STOP`, puis compter dans `archives.json`.

Visa encadrant :            Date :

---

## [p. 06] 2026-12-01 - EP4 : horodatage des logs rattrapés (lecture du code et de la doc)

Objectif :
Tester H3.

Hypothèse :
H3 : les logs envoyés en retard prennent l'heure de réception.

Protocole (version utilisée) :
Lecture du code et de la doc. Mesure du retard de livraison avec le banc préliminaire : différence entre l'heure de réception au faux manager et le champ `written=` de chaque ligne. Il n'y avait pas d'indexeur, donc on n'a pas mesuré `@timestamp` lui-même.

Environnement (versions, commandes) :
Code 4.14.11 et 5.0.0-rc2. Doc 5.0-rc, page « How Wazuh uses WCS fields » (documentation.wazuh.com/5.0-rc/user-manual/reference/wazuh-common-schema/how-wazuh-uses-wcs-fields.html).

Résultats bruts (fichiers dans results/) :
Colonne « retard max » des synthèses : L30stop 1812 s, L50stop 1860 s.

Observations :

- **4.14 :** `analysisd/cleanevent.c` écrit `lf->time = gettime()` au traitement. `W_JSON_AddTimestamp` en tire le champ `timestamp`. Le pipeline Filebeat (`extensions/filebeat/7.x/wazuh-module/alerts/ingest/pipeline.json`) copie `timestamp` dans `@timestamp`, et choisit l'index du jour à partir de lui (`date_index_name`). L'heure du log ne reste que dans `full_log` et dans `predecoder.timestamp`, une chaîne syslog sans l'année.
- **5.0 :** `engine/source/router/src/worker.cpp` écrit `@timestamp` avec l'heure de réception (`receivedAtNs`). La doc 5.0 dit que le moteur fixe `@timestamp` à la réception, avant tout décodeur, et que les décodeurs doivent mettre l'heure trouvée dans le log dans `event.start`.
- Dans le banc, les lignes rattrapées sont arrivées jusqu'à 1812 s (4.14) et 1860 s (5.0) après leur écriture.

Interprétation :

- **H3 est confirmée par le code et par la doc**, pour les deux versions. Elle n'a pas encore été mesurée dans un vrai SIEM.
- Conséquence : des logs rattrapés après 30 min apparaîtront 30 min trop tard dans le dashboard. Ils peuvent même tomber dans l'index du jour suivant.

Prochaine étape :
Dans nos VM, mesurer l'écart entre `@timestamp` et l'heure de la ligne dans l'indexeur. Regarder aussi si on peut récupérer l'heure d'origine, avec `predecoder.timestamp` en 4.14 et `event.start` en 5.0.

Visa encadrant :            Date :

---

## [p. 07] 2026-12-01 - EP5 : agent 5.0-rc2 comparé au 4.14, et bilan des hypothèses

Objectif :
Tester H4 (scénario S5).

Hypothèse :
H4 : la 5.0 se comporte différemment de la 4.14 sur au moins un scénario.

Protocole (version utilisée) :
Banc v0-préliminaire, partie 5.0 (p. 02). Le module `libhttps_client` est réel ; le logcollector est reproduit.

- Réglages par défaut du module : batch de 1 MiB, envoi toutes les 10 s, mémoire tampon de 4 × la taille du batch, timeout de 10 s, pause producteur après 2 échecs de connexion. `notify` toutes les 10 s.
- Pannes `stop`, `blackhole` et `slow` (le manager répond au bout de 12 s, au-delà du timeout de 10 s).
- Un essai par cas.

Environnement (versions, commandes) :
5.0.0-rc2 (commit `0a951d08`), par exemple `./run50.sh a2 27912 stop 60 50 200`. La 5.0 est encore une release candidate.

Résultats bruts (fichiers dans results/) :
a1, a2, c1, c2, d1, g1, g2, L50stop (en plus de e1, e2 et f1, vus en p. 05).

Observations :

| Panne | 4.14 perdues | 5.0 perdues | 5.0 doublons |
|---|---|---|---|
| arrêt 60 s, 10/s | 0 (s1) | 0 (a1) | 0 |
| arrêt 60 s, 50/s | 2 477 (s2) | 0 (a2) | 0 |
| réseau coupé 60 s, 10/s | 460 (b1) | 0 (c1) | 0 |
| réseau coupé 60 s, 50/s | 2 308 (b2) | 0 (c2) | 0 |
| arrêt 300 s, 10/s | non testé | 1 776 sur 3 000 (g1) | 0 |
| réseau coupé 300 s, 10/s | non testé | 950 sur 3 000 (g2) | 0 |
| arrêt 1800 s, 10/s | 17 079 (L30stop) | 16 477 (L50stop) | 0 |
| manager lent, 60 s | non testé | 0 (d1) | **500** |

- **Pause producteur :** elle a démarré 40 à 53 s après le début de la panne quand le service était arrêté (g1, a2, L50stop), et 133 s après quand le réseau était coupé (g2). Pendant une coupure réseau de 60 s, elle n'a jamais démarré (c1, c2).
- Dans d1, le même lot (seq 203 à 302) a été reçu 6 fois : l'agent l'a renvoyé après chaque timeout.
- D'après le code 5.0, l'avertissement « message queue is full » est maintenant répété, avec le nombre de lignes perdues depuis le précédent. Ce n'est pas vérifié par la mesure : le pilote reproduit le logcollector, il n'est pas le vrai.

Interprétation :

- **H4 est confirmée.** La 5.0 garde chaque lot jusqu'à ce que le manager réponde OK. Les coupures courtes ne perdent donc plus rien, même avec le réseau coupé.
- Pour les coupures longues, rien ne change vraiment. Une fois la pause démarrée, on retombe sur la file de 1024 lignes du logcollector : 16 477 lignes perdues sur 30 min, contre 17 079 en 4.14.
- **Nouveau en 5.0 :** des doublons deviennent possibles quand le manager répond lentement. Il faudra donc garder la métrique « doublons ».

Bilan des hypothèses après l'étude préliminaire (banc simulé, un essai par cas) :

| Hypothèse | Verdict provisoire | Ce qu'il reste à faire |
|---|---|---|
| H1 : aucune perte en 4.14 | **réfutée** | confirmer dans nos VM avec un vrai manager |
| H2 : perte silencieuse si le port reste ouvert | **confirmée** (modèle sink / drop) | vrai disque plein ou analysisd suspendu |
| H3 : heure de réception | **confirmée par le code et la doc** | mesurer `@timestamp` dans l'indexeur |
| H4 : la 5.0 est différente | **confirmée** | refaire S0 à S3 avec un vrai agent 5.0 complet |

Propositions pour le protocole v1 (séance 2) :

1. Ajouter des débits où la coupure produit plus de 1024 lignes. À 20 lignes/s, ça arrive au bout d'environ 51 s : 1 min suffit déjà à dépasser.
2. Ajouter les variantes `logcollector.queue_size=220000` et keep-alive court (`notify_time` 5, `time-reconnect` 15).
3. Garder un témoin `copytruncate` sans panne.
4. Noter, pour chaque essai, l'heure de détection lue dans le journal de l'agent (`Setting lock` / `Releasing lock`).
5. Ajouter S6 (redémarrage de l'agent pendant la coupure) : la file du logcollector et la mémoire tampon 5.0 sont en mémoire, donc on s'attend à les perdre.

Prochaine étape :
Présenter cette étude à l'équipe et à l'encadrant, puis écrire le protocole v1.

Visa encadrant :            Date :

---
