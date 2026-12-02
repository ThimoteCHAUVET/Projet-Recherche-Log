# Cahier de labo - Thimoté Chauvet

Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

Ce cahier est le seul document du projet pour ma partie : tout ce qu'il faut pour comprendre et refaire les essais est dedans (commandes, configurations, code des outils en annexe, sorties). Les fichiers bruts (app.log, archives.json, journaux de l'agent) sont trop gros pour être recopiés : ils restent sur mon PC, dans le dossier partagé Labo-Wazuh, et leurs empreintes SHA-256 sont notées à chaque essai.

## Sommaire

| Page | Date | Titre |
|---|---|---|
| - | - | Le projet en bref, le trajet d'une ligne de log, le glossaire (juste après ce sommaire) |
| 01 | 2026-12-01 | Fiche de lecture : documentation Wazuh (file de l'agent, localfile) |
| 02 | 2026-12-01 | Fiche de lecture : réponses du forum Wazuh sur l'agent déconnecté |
| 03 | 2026-12-01 | Fiche de lecture : Arnus (2017) |
| 04 | 2026-12-01 | Sources écartées |
| 05 | 2026-12-01 | Fiche projet |
| 06 | 2026-12-01 | Protocole v1 |
| 07 | 2026-12-01 | Installation des deux VM (Ubuntu, réseau, dossier partagé) |
| 08 | 2026-12-01 | Installation de Wazuh 4.14.11 sur siem-01 |
| 09 | 2026-12-01 | Agent sur poste-01, fichier surveillé, horloges, premiers tests |
| 10 | 2026-12-01 | Coupure d'Internet et snapshot témoin |
| 11 | 2026-12-01 | E00 : témoin sans coupure |
| 12 | 2026-12-01 | E01 : serveur arrêté 1 min (r1) |
| 13 | 2026-12-01 | E01 : serveur arrêté 2 min (r1) |
| 14 | 2026-12-01 | E01 : serveur arrêté 6 min (r1) et bilan de la série E01 |
| 15 | 2026-12-01 | E02 : prédictions avant les essais (réseau coupé) |
| 16 | 2026-12-02 | E02 : réseau coupé 1 min (r1) |
| 17 | 2026-12-02 | E02 : réseau coupé 2 min (r1), mesure du tampon TCP |
| 18 | 2026-12-02 | E02 : réseau coupé 6 min (r1) et bilan de la série E02 |
| 19 | 2026-12-02 | E03 : serveur arrêté 6 min avec client_buffer à 20 000 (r1) |
| 20 | 2026-12-02 | E03b : serveur arrêté 6 min, file du logcollector à 10 000 (r1) |
| 21 | 2026-12-02 | E03c : serveur arrêté 6 min, file du logcollector à 10 000, client_buffer par défaut (r1) |
| 22 | 2026-12-02 | Protocole v2 et prédictions pour E04 |
| 23 | 2026-12-02 | E04-yes : agent redémarré pendant la panne, only-future-events = yes (r1) |
| 24 | 2026-12-02 | E04-no : agent redémarré pendant la panne, only-future-events = no (r1), bilan de E04 |
| 25 | 2026-12-02 | E05 et E06 : rotation du fichier, mise en place et prédictions |
| 26 | 2026-12-02 | E05-create : rotation en mode create pendant une panne de 2 min (r1) |
| 27 | 2026-12-02 | E05-copytruncate : rotation en mode copytruncate pendant une panne de 2 min (r1) |
| 28 | 2026-12-02 | E06-create : rotation en mode create sans panne (r1) |
| 29 | 2026-12-02 | E06-copytruncate : rotation en mode copytruncate sans panne (r1), bilan de E05 et E06 |
| 30 | 2026-12-02 | Bilan final |
| B | 2026-12-02 | Pistes et explications écartées |
| A | - | Annexes : code de gen.py et compare.py, configurations |


## Le projet en bref

Un **SIEM** est un serveur qui rassemble les journaux (les « logs ») de toutes les machines d'un réseau. Il sert à repérer une attaque pendant qu'elle a lieu, et à reconstituer après coup ce qui s'est passé. Sur chaque poste, un petit programme, l'**agent**, lit les journaux et les envoie au serveur. Nous utilisons Wazuh, un SIEM libre très répandu.

**La question :** que deviennent les lignes de log écrites sur un poste pendant que le serveur est injoignable (panne, maintenance, coupure réseau) ? Est-ce qu'elles arrivent toutes au retour du serveur, une seule fois, avec la bonne heure ? C'est important parce qu'une ligne perdue, c'est une action qui n'apparaîtra jamais dans l'enquête. Un attaquant qui agit pendant une coupure pourrait passer inaperçu.

**La méthode :** deux machines virtuelles (un serveur Wazuh, un poste avec l'agent). Un petit programme écrit sur le poste des lignes numérotées (1, 2, 3...) à vitesse fixe. On provoque une panne, puis on regarde quels numéros manquent côté serveur, lesquels sont arrivés deux fois, et avec quel retard.

## Le trajet d'une ligne de log

Pour suivre les essais, il faut avoir en tête les étapes que traverse une ligne entre le poste et le serveur. Les noms en `wazuh-...` sont les programmes qui composent l'agent et le serveur.

```
POSTE-01 (le poste surveillé)
  gen.py écrit une ligne numérotée dans /var/log/testgen/app.log
      |
      v
  wazuh-logcollector : lit le fichier ligne par ligne
      |   file d'attente interne du logcollector
      v
  wazuh-agentd : prépare l'envoi vers le serveur
      |   client_buffer : 5 000 événements, envoyés à 500 par seconde au maximum
      v
  tampon d'envoi TCP du système (Send-Q)
      |
      |   réseau privé "labo", TCP port 1514
      v
SIEM-01 (le serveur)
  wazuh-manager : reçoit l'événement et lui donne une heure (timestamp)
      |
      v
  /var/ossec/logs/archives/archives.json : tout ce qui a été reçu
```

## Glossaire

| Terme | Explication |
|---|---|
| SIEM | Serveur qui centralise les journaux des machines pour détecter les attaques et enquêter. |
| Wazuh | Le SIEM libre utilisé ici (version 4.14.11). |
| Agent | Programme installé sur le poste, qui lit les journaux et les envoie au serveur. |
| Manager | Partie du serveur Wazuh qui reçoit et analyse les événements des agents. |
| Log, journal | Fichier texte où un programme note ce qu'il fait, une ligne par événement. |
| syslog | Format classique d'une ligne de log sous Linux : date, nom de la machine, programme, message. |
| VM | Machine virtuelle : un ordinateur simulé par un logiciel (VMware Workstation) sur un PC. |
| Snapshot | Photo de l'état d'une VM. Y revenir remet la VM exactement dans cet état. |
| LAN segment | Réseau privé virtuel de VMware qui ne relie que les VM choisies. |
| NAT, host-only | Deux modes de carte réseau VMware : NAT donne Internet, host-only ne relie la VM qu'au PC. |
| SSH | Ouvrir un terminal sur une machine à distance, ici depuis Windows vers les VM. |
| chrony, NTP | Programme et protocole qui mettent les horloges des machines à la même heure. |
| Epoch | Façon d'écrire une heure en nombre de secondes depuis le 1er janvier 1970 (ex. 1796204528.924). Pratique pour calculer des durées. |
| Timestamp | L'heure que Wazuh attache à un événement, celle qui sert à trier dans le SIEM. |
| full_log | Le texte complet de la ligne reçue, tel qu'il a été écrit sur le poste. |
| archives.json | Fichier du serveur où Wazuh écrit tous les événements reçus (une fois logall_json activé). |
| File d'attente, buffer, tampon | Zone où des données attendent avant d'être traitées. Quand elle est pleine, les nouvelles sont refusées. |
| logcollector | Programme de l'agent qui lit les fichiers surveillés. |
| agentd | Programme de l'agent qui envoie les événements au serveur. |
| client_buffer | File d'attente de l'agent décrite par la documentation (5 000 places par défaut). |
| TCP | Protocole réseau qui transporte les données de façon fiable : chaque envoi est confirmé par le destinataire. |
| Port 1514 | « Numéro de porte » sur lequel le serveur Wazuh attend les agents. |
| Send-Q | Quantité de données envoyées par un programme mais pas encore confirmées par le destinataire. |
| nftables, nft | Le pare-feu de Linux. Une règle « drop » jette des paquets en silence. |
| notify_time, time-reconnect | Réglages de l'agent : intervalle des signes de vie envoyés au serveur (20 s), et temps sans réponse avant d'abandonner une connexion (60 s). |
| only-future-events | Réglage de l'agent : au démarrage, ne lire que les nouvelles lignes (yes, par défaut) ou reprendre celles écrites pendant son arrêt (no). |
| Rotation, logrotate | Remplacement régulier d'un fichier de log par un fichier vide, pour qu'il ne grossisse pas sans fin. |
| SHA-256 | Empreinte d'un fichier : un code qui change complètement si un seul caractère du fichier change. Sert à prouver qu'il n'a pas été modifié. |
| Hypothèse réfutable | Hypothèse qui fait une prédiction précise, qu'une expérience peut contredire. |
| Témoin | Essai sans panne, pour vérifier que le dispositif lui-même ne perd rien. |
| Blocage | Temps pendant lequel l'agent n'a pas de connexion au serveur. Il peut être plus long que la panne, le temps que le serveur redémarre. |
| Médiane | Valeur du milieu : la moitié des lignes a un écart plus petit, l'autre moitié plus grand. |
| r1, r2... | Numéro de répétition d'un essai. |

---

## [p. 01] 2026-12-01 - Fiche de lecture : documentation Wazuh (file de l'agent, localfile)

> **En bref :** la documentation officielle explique que l'agent garde les événements dans une file d'attente avant de les envoyer. C'est de là que vient le chiffre de 5 000 de notre hypothèse H1.

Référence :
Documentation officielle Wazuh, consultée le 2026-12-01.
- Wazuh agent queue : https://documentation.wazuh.com/current/user-manual/agent/agent-management/antiflooding.html
- client_buffer : https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/client-buffer.html
- localfile : https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html
- agent 5.0 : https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/agent.html

Question traitée :
Comment l'agent met les événements en attente avant de les envoyer au serveur, et comment il lit les fichiers surveillés.

Méthode :
Documentation de référence, pas d'expérience.

Ce qu'on y trouve :
- L'agent garde les événements dans une file en mémoire (le "leaky bucket"). Par défaut elle contient 5 000 événements (queue_size, de 1 à 100 000) et se vide à 500 événements par seconde maximum (events_per_second).
- Quand la file est pleine, les nouveaux événements sont jetés. Le serveur reçoit une alerte à 90 %, puis quand elle est pleine.
- La doc présente cette file comme un moyen d'éviter de saturer le réseau et le serveur, pas comme une réserve en cas de panne.
- Option only-future-events (défaut yes) : quand le logcollector démarre, il ne lit que les lignes écrites à partir de ce moment. Avec no, il reprend ce qui a été écrit pendant qu'il était arrêté.
- Pour la 5.0 : l'agent envoie en HTTPS (port 1517) et la section <batch> remplace <client_buffer>. La page ne dit pas ce qui se passe quand le serveur ne répond pas.

Pour comprendre :
Une file d'attente fonctionne comme une salle d'attente : les événements y patientent avant d'être envoyés au serveur. Si la salle est pleine, les nouveaux arrivants sont refusés, donc perdus. La documentation présente cette file comme un régulateur de débit (le « leaky bucket », un seau percé qui se vide à vitesse constante) pour ne pas inonder le serveur. Elle ne dit pas qu'elle sert de réserve pendant une panne. Toute la question est de savoir si, en pratique, elle joue aussi ce rôle.

Limites annoncées :
Aucune sur notre question.

Limites que je vois :
- Aucune page ne dit ce que fait l'agent des lignes écrites pendant une coupure du serveur.
- La doc 5.0 est celle d'une version pas encore sortie.

Ce que j'en retiens pour le projet :
- La valeur de 5 000 donne une prédiction chiffrée pour H1 : on devrait commencer à perdre au-delà de 5 000 lignes en attente.
- Si on agrandit queue_size et que les pertes disparaissent, ça confirme que c'est bien cette file qui joue.
- only-future-events est une variable naturelle pour H2.

---

## [p. 02] 2026-12-01 - Fiche de lecture : réponses du forum Wazuh sur l'agent déconnecté

> **En bref :** sur le forum d'entraide de Wazuh, plusieurs personnes ont posé notre question. Les réponses se contredisent et aucune ne s'appuie sur une mesure : c'est ce qui rend le sujet intéressant.

Référence :
Liste de diffusion Wazuh (Google Groups) et ancienne liste OSSEC, consultées le 2026-12-01.
- 2021 : https://groups.google.com/g/wazuh/c/kohKf5vMmj8
- 2023 : https://groups.google.com/g/wazuh/c/iBKKOx63-cc
- 2024 : https://groups.google.com/g/wazuh/c/Rr9fDCdDcLY
- 2025 : https://groups.google.com/g/wazuh/c/R3a7ahQyd0M
- OSSEC : https://groups.google.com/g/ossec-list/c/F_izIq3zEi4

Question traitée :
Que fait l'agent des événements produits pendant qu'il n'arrive pas à joindre le serveur ?

Méthode :
Réponses d'utilisateurs et de membres de l'équipe Wazuh, sans expérience publiée.

Ce qu'on y trouve :
- 2021 (réponse d'un membre de l'équipe Wazuh) : la file garde ce qui n'a pas été envoyé, mais aucun nouvel événement n'y est ajouté tant que l'agent est déconnecté.
- 2023 : l'agent arrête de surveiller les fichiers pendant la déconnexion, mais les lignes écrites pendant ce temps devraient être envoyées au retour.
- 2024 : la conservation est limitée par la file (5 000 par défaut), au-delà c'est perdu, et la file disparaît si l'agent redémarre. Une demande d'amélioration est ouverte (ticket wazuh/wazuh#23446).
- 2025 : après une panne du serveur de plusieurs heures, des logs n'ont pas été renvoyés. Un utilisateur signale aussi un serveur bloqué (disque plein) avec le port toujours ouvert : les agents continuent d'envoyer sans que rien ne vérifie l'enregistrement.
- OSSEC : quand le serveur est hors ligne, l'agent arrête de traiter les nouveaux événements et reprend la lecture au retour, donc rien ne serait perdu.

Pour comprendre :
Ce sont des listes de diffusion publiques (Google Groups) où les utilisateurs posent des questions et où d'autres utilisateurs, ou parfois des employés de Wazuh, répondent. Ces réponses n'ont pas la valeur d'un article : on ne sait pas toujours qui écrit, ni pour quelle version. On s'en sert seulement pour formuler des hypothèses. Chaque version du forum devient une prédiction qu'une expérience peut confirmer ou contredire.

Limites :
Pas de version précise, pas d'expérience reproductible, statut des auteurs souvent inconnu.

Limites que je vois :
Les réponses se contredisent : certaines disent que tout est récupéré, d'autres que rien n'est ajouté pendant la coupure.

Ce que j'en retiens pour le projet :
- C'est la contradiction qui justifie notre sujet : une mesure peut trancher.
- H1 est construite pour ça : si rien n'est ajouté pendant la coupure, on perdra presque tout dès la première minute, sinon seulement au-delà de 5 000 lignes.
- Ce n'est pas une source scientifique, on la présente comme motivation.

---

## [p. 03] 2026-12-01 - Fiche de lecture : Arnus (2017)

> **En bref :** le travail le plus proche du nôtre : un mémoire de master qui mesure les pertes de logs pendant des pannes, mais avec d'autres outils et sans SIEM. On reprend sa méthode.

Référence :
Sander Arnus, Providing Reliable Log Delivery and Integrity of Logs, mémoire de master, Tallinn University of Technology, 2017.
https://digikogu.taltech.ee/en/Download/cf17ba97-4850-4fde-a64f-3c61713c9a35

Question traitée :
Comment envoyer les logs de plusieurs machines vers un collecteur central sans en perdre, et comment garantir leur intégrité ?

Méthode et environnement :
- 3 émetteurs et 1 collecteur sur Amazon EC2, RHEL 7.3
- rsyslog 8.25, syslog-ng et Fluentd
- 8 scénarios : référence sans panne, redémarrage du démon émetteur ou collecteur, arrêt d'une minute de l'émetteur ou du collecteur, perte réseau d'une minute (iptables), redémarrage de l'OS émetteur ou collecteur
- deux configurations : par défaut, puis avec tampons et transport fiable
- on compte les messages perdus

Résultat principal :
- En configuration par défaut, toutes les solutions perdent des messages.
- Avec la configuration renforcée, plus aucune perte quand la source est un fichier. Il reste des pertes quand la source est le journal systemd ou le socket.

Pour comprendre :
rsyslog, syslog-ng et Fluentd sont des programmes qui transportent les logs d'une machine à une autre, comme l'agent Wazuh, mais sans la partie détection d'attaques. Un « tampon » est une zone où on stocke temporairement les messages qu'on ne peut pas envoyer tout de suite. Le résultat qui nous intéresse : avec les réglages par défaut, tous perdent des messages, alors qu'avec des réglages adaptés on peut ne rien perdre. On se demande si c'est pareil pour l'agent Wazuh.

Limites annoncées :
Messages générés artificiellement, petit labo, interruptions déclenchées à la main, Linux uniquement.

Limites que je vois :
- Pas d'UDP ni de TLS.
- Pas d'agent de SIEM comme Wazuh.
- Coupures d'une minute au maximum.
- Versions de 2017.

Ce que j'en retiens pour le projet :
- La méthode marche bien : messages numérotés, on compte ceux qui manquent. On fait pareil avec gen.py.
- L'idée de comparer config par défaut et config modifiée : c'est ce qu'on fait avec client_buffer et only-future-events.
- Ses coupures sont courtes, nous on va jusqu'à 6 min pour dépasser le seuil de 5 000.

---

## [p. 04] 2026-12-01 - Sources écartées

> **En bref :** trois sources trouvées pendant la recherche, mais qui ne répondent pas à notre question. Je note pourquoi je les écarte, pour qu'on ne perde pas de temps à les relire.

1. **Dörre et Ottenhues, *Security Analysis of Forward Secure Log Sealing in Journald* (KIT, 2023).**
   - De quoi ça parle : du « scellement » des journaux de journald, le système de logs de Linux. Le scellement ajoute une signature cryptographique qui permet de détecter si quelqu'un a modifié ou effacé des lignes après coup. L'article cherche des failles dans ce mécanisme.
   - Pourquoi je l'écarte : il traite de la falsification de logs stockés sur la machine, par quelqu'un qui veut cacher ses traces. Nous étudions des lignes qui se perdent en route vers le SIEM, sans que personne n'y touche. Le problème n'est pas le même, et la méthode non plus (analyse cryptographique, pas de mesure de pertes).
   - Pourrait servir plus tard si on étudie l'intégrité des logs gardés sur le poste pendant une coupure.

2. **Scheer, *Distributed Logging Transport for Unreliable and Lossy Networks* (Université de Liège, 2022).**
   - De quoi ça parle : faire passer des logs syslog par un relais installé sur un routeur 4G, sur un réseau mobile qui coupe souvent.
   - Pourquoi je l'écarte : le matériel (un routeur embarqué), le réseau (mobile, instable en permanence) et le logiciel (un système de relais spécifique) n'ont rien à voir avec un agent Wazuh sur un poste de travail en réseau local. Ses chiffres ne se transposent pas à notre cas.

3. **Articles de blog qui comparent des « log shippers »** (programmes qui transportent des logs).
   - Pourquoi je les écarte : ce sont des avis ou des présentations commerciales. Il n'y a ni protocole ni chiffres qu'on pourrait vérifier, et ils portent souvent sur des versions anciennes. On ne peut pas s'appuyer dessus dans un travail de recherche.

---

## [p. 05] 2026-12-01 - Fiche projet

> **En bref :** la page qui résume le projet : la question, les quatre hypothèses à tester, ce qu'on mesure et avec quoi.

Équipe et titre provisoire :
Thimoté Chauvet, Yassine Abbas et Nathan Buonomo.
Que deviennent les logs d'un poste quand le SIEM est hors ligne ?

Question de recherche :
Quand le serveur Wazuh est injoignable, est-ce que les logs écrits sur le poste remontent tous une fois le serveur revenu, sans perte, sans doublon, avec le bon contenu et la bonne heure ? Est-ce que ça dépend du type de panne, de sa durée et de la configuration de l'agent ?

Hypothèses réfutables :
- H1 (capacité) : pendant une coupure, l'agent continue de lire et garde jusqu'à 5 000 événements, puis jette les nouveaux. Pertes ≈ max(0, débit × durée - 5 000).
- H2 (redémarrage) : un redémarrage de l'agent pendant la coupure fait perdre ce qui attendait dans la file. Les lignes écrites pendant l'arrêt sont perdues avec only-future-events à yes, récupérées avec no.
- H3 (rotation) : une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné. Dépend de H1.
- H4 (horodatage) : le timestamp utilisé par le dashboard est l'heure de réception, décalée de la durée de la coupure. L'heure d'origine reste seulement dans full_log ou le prédécodeur.

Les hypothèses expliquées :

Une hypothèse « réfutable » fait une prédiction précise (par exemple un nombre de lignes perdues) qu'une expérience peut contredire. Si le résultat contredit la prédiction, l'hypothèse est réfutée. C'est un résultat aussi utile qu'une confirmation : on sait alors que l'idée de départ était fausse et on cherche ce qui se passe vraiment.

- **H1, la capacité.** Pendant la coupure, l'agent continue de lire le fichier et met les lignes de côté dans sa file (5 000 places d'après la documentation, p. 01). Tant que la file n'est pas pleine, rien n'est perdu : tout part au retour du serveur. Une fois pleine, les nouvelles lignes sont jetées. Exemple : à 20 lignes par seconde, 6 min de coupure font 7 200 lignes ; 5 000 sont gardées, 2 200 perdues. H1 est réfutée si on perd des lignes alors que la coupure en produit moins de 5 000, ou si on n'en perd aucune au-delà.
- **H2, le redémarrage.** Les lignes en attente sont gardées en mémoire vive, pas sur le disque. Si l'agent redémarre pendant la coupure (mise à jour, redémarrage du poste), on s'attend à ce qu'elles soient perdues. Au redémarrage, l'agent peut ensuite soit reprendre le fichier là où il s'était arrêté, soit ne lire que les nouvelles lignes : c'est le réglage only-future-events. Avec yes (le défaut), les lignes écrites pendant que l'agent était arrêté ne seraient jamais lues.
- **H3, la rotation.** Sur un vrai système, les fichiers de log sont régulièrement remplacés par un fichier vide pour ne pas grossir sans fin (rotation). Soit app.log est renommé en app.log.1 et un nouvel app.log est créé (mode create), soit il est copié puis vidé (mode copytruncate). Si l'agent est bloqué par la coupure au moment de la rotation, les lignes qu'il n'a pas encore lues dans l'ancien fichier risquent d'être oubliées. Ça dépend de H1, puisque c'est la capacité de la file qui dit jusqu'où l'agent a lu.
- **H4, l'horodatage.** Chaque ligne a deux heures possibles : celle où elle a été écrite sur le poste, et celle où le serveur l'a reçue. En temps normal, elles diffèrent d'une seconde environ. Après une coupure, les lignes gardées arrivent en retard. Si le SIEM les range à l'heure de réception, une action faite à 10:42 apparaîtra à 10:48, et la chronologie de l'enquête sera fausse. L'heure d'origine reste lisible dans le texte de la ligne (full_log), mais ce n'est pas elle qui sert à trier.

Métriques envisagées :
Lignes perdues, doublons, écart entre timestamp Wazuh et heure d'écriture, heures de déconnexion et de reconnexion.

Les métriques expliquées :
- lignes perdues : numéros écrits sur le poste mais jamais arrivés sur le serveur
- doublons : lignes arrivées deux fois (ça fausserait les comptages et pourrait déclencher de fausses alertes)
- écart d'horodatage : timestamp donné par Wazuh moins heure réelle d'écriture ; il mesure le retard et teste H4
- heures de déconnexion et de reconnexion : écrites par l'agent dans son propre journal, elles disent quand il a vu la panne

Environnement et outils :
2 VM Ubuntu 24.04 sur réseau isolé (Wazuh 4.14 tout-en-un et un poste avec l'agent), chrony, nftables, logrotate, gen.py et compare.py.

Trois sources clés :
1. Documentation Wazuh, file de l'agent et localfile (p. 01)
2. Arnus, 2017 (p. 03)
3. Réponses du forum Wazuh sur l'agent déconnecté (p. 02), comme motivation

Risques et plan de repli :
- Wazuh trop lourd : on coupe le dashboard pendant les mesures, ou on remplace le SIEM par un serveur rsyslog.
- Pas le temps de tout faire : H1 en priorité (E00, E01, E02).
- Horloges désynchronisées : chrony, décalage noté avant chaque essai.

Visa encadrant :            Date :

---

## [p. 06] 2026-12-01 - Protocole v1

> **En bref :** le protocole écrit avant de commencer : quels essais, dans quel ordre, ce qu'on attend, et comment se déroule chaque essai. Le fixer à l'avance évite d'adapter la méthode aux résultats.

Objectif :
Écrire le protocole avant de toucher aux VM, pour tester H1 à H4 (p. 05).

Environnement prévu :
- siem-01 : Ubuntu Server 24.04, 4 vCPU, 8 Go, 50 Go, Wazuh 4.14 tout-en-un, logall_json activé
- poste-01 : Ubuntu Server 24.04, 2 vCPU, 2 Go, 20 Go, agent Wazuh de la même version
- réseau interne "labo" isolé (10.10.10.10 et 10.10.10.20), carte NAT seulement pour l'installation
- horloges : chrony, siem-01 sert de référence pour poste-01
- snapshot témoin des deux VM pris avant le premier essai
(les versions exactes seront notées à l'installation)

Fichier surveillé : /var/log/testgen/app.log, format syslog.
Générateur : gen.py (code complet en annexe A1), une ligne par événement avec l'identifiant de l'essai, un numéro et l'heure d'écriture :
Dec 01 10:15:02 poste-01 testgen[812]: RUN=E01-stop-2min-r1 SEQ=123 WRITTEN=1796119382.242

Variables :
- testées : type de panne (serveur arrêté / réseau coupé), durée de coupure, taille du client_buffer, only-future-events, mode de rotation
- fixées : débit de 20 lignes/s, même fichier, même config d'agent sauf la variable testée
- contrôle : décalage d'horloge entre les VM, relevé avant chaque essai

Métriques (calculées par compare.py, code complet en annexe A2) :
- lignes écrites, reçues, perdues (avec les numéros)
- doublons
- écart entre le timestamp Wazuh et l'heure d'écriture (min, médiane, max)
- heures de déconnexion et de reconnexion lues dans /var/ossec/logs/ossec.log de l'agent

Essais prévus :

| ID | Hypothèse | Ce qu'on fait |
|---|---|---|
| E00 | témoin | 3 min sans coupure |
| E01 | H1 | serveur arrêté 1 min, 2 min, 6 min |
| E02 | H1 | réseau coupé (nft) 1 min, 2 min, 6 min |
| E03 | H1 | serveur arrêté 6 min avec client_buffer à 20 000 |
| E04 | H2 | coupure 3 min, agent arrêté de 1 min à 1 min 30, only-future-events yes puis no |
| E05 | H3 | coupure 2 min, rotation à 1 min, en create puis en copytruncate |
| E06 | H3 (témoin) | mêmes rotations sans coupure |

Pourquoi ces choix :
- **20 lignes par seconde** : un débit modeste pour un poste, mais suffisant pour atteindre 5 000 lignes en un peu plus de 4 min. Le même débit pour tous les essais permet de les comparer.
- **1, 2 et 6 min** : deux durées où, d'après H1, la coupure produit moins de 5 000 lignes (0 perte attendue), et une où elle en produit plus (environ 2 200 pertes attendues).
- **Deux types de panne.** « Serveur arrêté » correspond à une maintenance ou un plantage du serveur : sa connexion est fermée proprement et l'agent est prévenu tout de suite. « Réseau coupé » correspond à un câble débranché, un pare-feu ou un lien qui tombe : les paquets disparaissent sans que personne ne prévienne l'agent. On s'attend à ce que l'agent ne réagisse pas de la même façon.
- **E03** change une seule chose par rapport à E01 6 min : la taille du client_buffer. Si les pertes disparaissent avec 20 000 places, c'est cette file qui limitait.
- **E05 et E06** : la rotation testée avec et sans coupure, pour séparer l'effet de la rotation de celui de la coupure.

H4 est mesurée dans tous les essais.

Prédictions pour E01 et E02 à 20 lignes/s (seuil de 5 000 lignes atteint vers 4 min 10) :

| Durée | Lignes écrites | Si H1 est vraie | Si rien n'est ajouté pendant la coupure |
|---|---|---|---|
| 1 min | 1 200 | 0 perdue | presque tout |
| 2 min | 2 400 | 0 perdue | presque tout |
| 6 min | 7 200 | environ 2 200 | presque tout |

Déroulé d'un essai :
1. restaurer le snapshot témoin des deux VM
2. noter le décalage d'horloge (chronyc tracking)
3. lancer gen.py à 20 lignes/s avec l'identifiant de l'essai
4. attendre 2 min de fonctionnement normal
5. lancer la panne et noter l'heure (date +%s.%N)
6. attendre la durée prévue
7. rétablir et noter l'heure
8. attendre 5 min, arrêter le générateur, attendre encore 2 min sans nouvel événement
9. récupérer app.log (et app.log.1 s'il y a eu rotation), archives.json et ossec.log de l'agent dans le dossier partagé, sous Labo-Wazuh/results/<ID>/
10. calculer les sha256 avant tout traitement
11. lancer compare.py et noter le résultat dans le cahier

Pourquoi ce déroulé :
- le retour au snapshot fait partir chaque essai du même état (même configuration, file vide), pour qu'un essai n'influence pas le suivant
- les 2 min avant la panne vérifient que tout marche normalement ; les 5 min après laissent arriver tout ce qui a été gardé
- les empreintes sha256 sont calculées avant de toucher aux fichiers, pour pouvoir prouver plus tard que les données brutes n'ont pas été modifiées
- les 5 répétitions servent à voir si les chiffres varient d'un essai à l'autre ; un essai seul peut tomber sur un hasard

Pannes :
- serveur arrêté : sudo systemctl stop wazuh-manager, puis start
- réseau coupé : règle nft sur le poste qui jette les paquets vers le port 1514, puis suppression de la table. nft est le pare-feu de Linux ; « jeter » (drop) veut dire que les paquets disparaissent sans aucune réponse. Pour l'agent, c'est comme si le câble était débranché.

Répétitions : un premier essai par cas pour vérifier que tout marche, puis 5 répétitions. On garde aussi les essais ratés.

Nommage : E<numéro>-<panne>-<durée>-r<répétition>, par exemple E01-stop-2min-r3. Le même nom sert dans gen.py, pour le dossier des fichiers bruts et dans le cahier.

Risques :
- si le témoin E00 perd des lignes, on arrête et on corrige la config avant le reste
- si siem-01 manque de mémoire, on coupe le dashboard pendant les mesures

Prochaine étape :
Installer les deux VM et faire le témoin E00.

Visa encadrant :            Date :

---

## [p. 07] 2026-12-01 - Installation des deux VM (Ubuntu, réseau, dossier partagé)

> **En bref :** création des deux machines virtuelles, siem-01 (le serveur) et poste-01 (le poste surveillé), reliées par un réseau privé, avec un dossier partagé avec le PC pour les outils et les résultats.

Objectif :
Préparer l'environnement prévu dans le protocole v1 (p. 06) : deux VM Ubuntu Server reliées par un réseau isolé.

Environnement :
- Hyperviseur : VMware Workstation (version à noter : Help > About)
- Image : ISO Ubuntu Server 24.04 LTS (live server, amd64)
- siem-01 : 4 vCPU, 8 Go de RAM, disque 50 Go
- poste-01 : 2 vCPU, 2 Go de RAM, disque 20 Go

Pour comprendre :
Une machine virtuelle est un ordinateur simulé par un logiciel (VMware Workstation) sur mon PC. Chaque VM a deux cartes réseau. La première (NAT) donne accès à Internet pour installer les logiciels ; elle sera coupée avant les essais. La seconde est branchée sur un « LAN segment », un réseau privé virtuel qui ne relie que les deux VM : c'est par là que passent les logs. Le dossier partagé permet d'échanger des fichiers entre le PC et les VM sans passer par le réseau : les outils y sont posés, et les résultats y sont écrits directement. On travaille sans interface graphique (Ubuntu Server), en ligne de commande.

Création de chaque VM dans VMware :
1. File > New Virtual Machine > Typical, image ISO ci-dessus, nom siem-01 (ou poste-01), taille du disque comme ci-dessus.
2. Customize Hardware : processeurs et mémoire comme ci-dessus. Network Adapter 1 en NAT (pour l'installation, il passera en host-only en p. 10). Add > Network Adapter 2 > LAN segment, créer le segment "labo" et le choisir.

Choix dans l'installeur Ubuntu Server :
- langue English, clavier French
- réseau : ens33 en DHCP ; ens34 en IPv4 manuelle, sous-réseau 10.10.10.0/24, adresse 10.10.10.10 (siem-01) ou 10.10.10.20 (poste-01), sans passerelle ni DNS
- disque : tout le disque, case "Set up this disk as an LVM group" décochée
- profil : utilisateur labo, nom de machine siem-01 ou poste-01
- OpenSSH server coché

Après le premier démarrage (sur chaque VM) :
```
sudo apt update && sudo apt upgrade -y
sudo apt install -y open-vm-tools chrony nftables
sudo timedatectl set-timezone Europe/Paris      # fuseau Europe/Paris
```

Réseau obtenu :

| VM | ens33 (NAT, DHCP) | ens34 (LAN segment "labo", fixe) |
|---|---|---|
| siem-01 | 192.168.142.144/24 | 10.10.10.10/24 |
| poste-01 | 192.168.142.146/24 | 10.10.10.20/24 |

Dossier partagé :
Sur le PC, un dossier Labo-Wazuh avec deux sous-dossiers outils et results. Dans VMware, pour chaque VM : VM > Settings > Options > Shared Folders > Always enabled > Add, nom du partage "Labo-Wazuh". Puis dans la VM :
```
vmware-hgfsclient                     # doit afficher Labo-Wazuh
sudo mkdir -p /mnt/hgfs
echo ".host:/ /mnt/hgfs fuse.vmhgfs-fuse defaults,allow_other,nofail 0 0" | sudo tee -a /etc/fstab
sudo systemctl daemon-reload
sudo mount -a
ls /mnt/hgfs/Labo-Wazuh               # doit afficher outils et results
```
gen.py et compare.py (annexes A1 et A2) sont copiés dans Labo-Wazuh/outils, ce qui les rend accessibles dans les deux VM sous /mnt/hgfs/Labo-Wazuh/outils/.

Commandes de relevé (sur chaque VM) :
```
mkdir -p /mnt/hgfs/Labo-Wazuh/results/install
ip a | tee /mnt/hgfs/Labo-Wazuh/results/install/$(hostname)-ip.txt
{ hostnamectl; uname -r; timedatectl; } | tee /mnt/hgfs/Labo-Wazuh/results/install/$(hostname)-systeme.txt
```

Relevés :

<details><summary>siem-01 : ip a</summary>

```
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: ens33: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
    link/ether 00:0c:29:26:c3:ba brd ff:ff:ff:ff:ff:ff
    altname enp2s1
    inet 192.168.142.144/24 metric 100 brd 192.168.142.255 scope global dynamic ens33
       valid_lft 1632sec preferred_lft 1632sec
    inet6 fe80::20c:29ff:fe26:c3ba/64 scope link 
       valid_lft forever preferred_lft forever
3: ens34: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
    link/ether 00:0c:29:26:c3:c4 brd ff:ff:ff:ff:ff:ff
    altname enp2s2
    inet 10.10.10.10/24 brd 10.10.10.255 scope global ens34
       valid_lft forever preferred_lft forever
    inet6 fe80::20c:29ff:fe26:c3c4/64 scope link 
       valid_lft forever preferred_lft forever
```

</details>

<details><summary>siem-01 : hostnamectl, uname -r, timedatectl</summary>

```
 Static hostname: siem-01
       Icon name: computer-vm
         Chassis: vm 🖴
      Machine ID: 2d6d04ad2e9c4330a2de354ab753e070
         Boot ID: 56280e4c11ea4c5b99679e7cb1944b1d
  Virtualization: vmware
Operating System: Ubuntu 24.04.5 LTS
          Kernel: Linux 6.8.0-151-generic
    Architecture: x86-64
 Hardware Vendor: VMware, Inc.
  Hardware Model: VMware Virtual Platform
Firmware Version: 6.00
   Firmware Date: Thu 2020-11-12
    Firmware Age: 6y 2w 5d
6.8.0-151-generic
               Local time: Tue 2026-12-01 15:03:39 CET
           Universal time: Tue 2026-12-01 14:03:39 UTC
                 RTC time: Tue 2026-12-01 14:03:39
                Time zone: Europe/Paris (CET, +0100)
System clock synchronized: yes
              NTP service: active
          RTC in local TZ: no
```

</details>

<details><summary>poste-01 : ip a</summary>

```
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: ens33: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
    link/ether 00:0c:29:74:3a:b8 brd ff:ff:ff:ff:ff:ff
    altname enp2s1
    inet 192.168.142.146/24 metric 100 brd 192.168.142.255 scope global dynamic ens33
       valid_lft 972sec preferred_lft 972sec
    inet6 fe80::20c:29ff:fe74:3ab8/64 scope link 
       valid_lft forever preferred_lft forever
3: ens34: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
    link/ether 00:0c:29:74:3a:c2 brd ff:ff:ff:ff:ff:ff
    altname enp2s2
    inet 10.10.10.20/24 brd 10.10.10.255 scope global ens34
       valid_lft forever preferred_lft forever
    inet6 fe80::20c:29ff:fe74:3ac2/64 scope link 
       valid_lft forever preferred_lft forever
```

</details>

<details><summary>poste-01 : hostnamectl, uname -r, timedatectl</summary>

```
 Static hostname: poste-01
       Icon name: computer-vm
         Chassis: vm 🖴
      Machine ID: 1a2c60d359584a9bad8c3ac8bff393d8
         Boot ID: b393b3b4caaf4dd3a9d9da930ae249bd
  Virtualization: vmware
Operating System: Ubuntu 24.04.5 LTS
          Kernel: Linux 6.8.0-151-generic
    Architecture: x86-64
 Hardware Vendor: VMware, Inc.
  Hardware Model: VMware Virtual Platform
Firmware Version: 6.00
   Firmware Date: Thu 2020-11-12
    Firmware Age: 6y 2w 5d
6.8.0-151-generic
               Local time: Tue 2026-12-01 14:59:23 CET
           Universal time: Tue 2026-12-01 13:59:23 UTC
                 RTC time: Tue 2026-12-01 13:59:23
                Time zone: Europe/Paris (CET, +0100)
System clock synchronized: yes
              NTP service: active
          RTC in local TZ: no
```

</details>

En résumé : Ubuntu 24.04.5 LTS, noyau 6.8.0-151-generic, fuseau Europe/Paris, "System clock synchronized: yes" et "NTP service: active" sur les deux VM.

Observations :
- La deuxième carte s'appelle ens34 et pas ens37 comme je pensais.
- Sur poste-01, sudo mount -a a d'abord donné "Error -107 cannot open connection!", et vmware-hgfsclient n'affichait rien. Le dossier partagé n'était pas encore activé dans les réglages VMware de la VM. Après l'avoir activé, vmware-hgfsclient affiche Labo-Wazuh et le montage fonctionne.
- J'avais d'abord ajouté la ligne fstab sans nofail. Je l'ai corrigée avec sed, parce qu'un partage absent au démarrage aurait pu bloquer le boot.
- Le copier-coller ne marche pas dans la console VMware d'Ubuntu Server. Je passe par SSH depuis Windows (ssh labo@<adresse ens33>).
- Les deux VM sont synchronisées en NTP pour l'instant, tant que la carte NAT donne accès à Internet.

Interprétation :
L'environnement correspond au protocole v1. Les horloges sont synchronisées pour l'instant grâce à Internet. Il faudra configurer chrony avec siem-01 comme référence avant de couper la carte NAT.

Prochaine étape :
Vérifier le ping dans les deux sens sur 10.10.10.0/24, puis installer Wazuh 4.14 sur siem-01.

Visa encadrant :            Date :

---

## [p. 08] 2026-12-01 - Installation de Wazuh 4.14.11 sur siem-01

> **En bref :** installation du serveur Wazuh sur siem-01 avec le script officiel, et activation de l'enregistrement de tous les événements reçus.

Objectif :
Installer le serveur Wazuh tout-en-un (manager, indexer, dashboard) sur siem-01 et activer l'archivage de tous les événements, comme prévu dans le protocole v1 (p. 06).

Pour comprendre :
L'installation « tout-en-un » regroupe trois parties sur la même machine : le manager (reçoit et analyse les événements des agents), l'indexer (la base de données qui les stocke pour les recherches) et le dashboard (l'interface web). Par défaut, Wazuh ne garde que les événements qui déclenchent une alerte. Avec le réglage logall_json, il écrit aussi tous les autres dans archives.json : c'est ce fichier qui nous permet de compter exactement ce qui est arrivé. tmux garde un terminal ouvert sur la VM même si la connexion SSH tombe : utile pour une installation de 30 min.

Commandes :
```
curl -sO https://packages.wazuh.com/4.14/wazuh-install.sh && sudo bash ./wazuh-install.sh -a | tee wazuh-install.log
```
puis, après l'incident décrit plus bas, dans une session tmux :
```
tmux new -s install
sudo bash ./wazuh-install.sh -a -o | tee wazuh-install.log
```
Activation de l'archivage :
```
sudo sed -i 's#<logall_json>no</logall_json>#<logall_json>yes</logall_json>#' /var/ossec/etc/ossec.conf
sudo systemctl restart wazuh-manager
```

Vérifications :
```
sudo /var/ossec/bin/wazuh-control info
sudo sed -n 8,13p /var/ossec/etc/ossec.conf
```

Relevés :

<details><summary>Journal de l'assistant, 2e tentative (le mot de passe admin a été retiré)</summary>

```
01/12/2026 15:23:04 INFO: Starting Wazuh installation assistant. Wazuh version: 4.14.11
01/12/2026 15:23:04 INFO: Verbose logging redirected to /var/log/wazuh-install.log
01/12/2026 15:23:07 INFO: --- Removing existing Wazuh installation ---
01/12/2026 15:23:07 INFO: Removing Wazuh manager.
01/12/2026 15:23:17 INFO: Wazuh manager removed.
01/12/2026 15:23:17 INFO: Removing Wazuh indexer.
01/12/2026 15:23:25 INFO: Wazuh indexer removed.
01/12/2026 15:23:25 INFO: Installation cleaned.
01/12/2026 15:28:03 INFO: Verifying that your system meets the recommended minimum hardware requirements.
01/12/2026 15:28:03 INFO: Wazuh web interface port will be 443.
01/12/2026 15:37:15 INFO: Wazuh repository added.
01/12/2026 15:37:15 INFO: --- Configuration files ---
01/12/2026 15:37:15 INFO: Generating configuration files.
01/12/2026 15:37:16 INFO: Generating the root certificate.
01/12/2026 15:37:16 INFO: Generating Admin certificates.
01/12/2026 15:37:17 INFO: Generating Wazuh indexer certificates.
01/12/2026 15:37:17 INFO: Generating Filebeat certificates.
01/12/2026 15:37:17 INFO: Generating Wazuh dashboard certificates.
01/12/2026 15:37:18 INFO: --- Wazuh indexer ---
01/12/2026 15:37:18 INFO: Starting Wazuh indexer installation.
01/12/2026 15:37:44 INFO: Wazuh indexer installation finished.
01/12/2026 15:37:44 INFO: Wazuh indexer post-install configuration finished.
01/12/2026 15:37:44 INFO: Starting service wazuh-indexer.
01/12/2026 15:38:02 INFO: wazuh-indexer service started.
01/12/2026 15:38:02 INFO: Initializing Wazuh indexer cluster security settings.
01/12/2026 15:38:05 INFO: Wazuh indexer cluster security configuration initialized.
01/12/2026 15:38:05 INFO: Wazuh indexer cluster initialized.
01/12/2026 15:38:05 INFO: --- Wazuh server ---
01/12/2026 15:38:05 INFO: Starting the Wazuh manager installation.
01/12/2026 15:40:43 INFO: Wazuh manager installation finished.
01/12/2026 15:40:43 INFO: Wazuh manager vulnerability detection configuration finished.
01/12/2026 15:40:43 INFO: Starting service wazuh-manager.
01/12/2026 15:40:59 INFO: wazuh-manager service started.
01/12/2026 15:40:59 INFO: Starting Filebeat installation.
01/12/2026 15:41:09 INFO: Filebeat installation finished.
01/12/2026 15:41:11 INFO: Filebeat post-install configuration finished.
01/12/2026 15:41:11 INFO: Starting service filebeat.
01/12/2026 15:41:13 INFO: filebeat service started.
01/12/2026 15:41:13 INFO: --- Wazuh dashboard ---
01/12/2026 15:41:13 INFO: Starting Wazuh dashboard installation.
01/12/2026 15:47:08 INFO: Wazuh dashboard installation finished.
01/12/2026 15:47:08 INFO: Wazuh dashboard post-install configuration finished.
01/12/2026 15:47:08 INFO: Starting service wazuh-dashboard.
01/12/2026 15:47:09 INFO: wazuh-dashboard service started.
01/12/2026 15:47:11 INFO: Updating the internal users.
01/12/2026 15:47:30 INFO: A backup of the internal users has been saved in the /etc/wazuh-indexer/internalusers-backup folder.
01/12/2026 15:49:31 INFO: Initializing Wazuh dashboard web application.
01/12/2026 15:49:31 INFO: Wazuh dashboard web application initialized.
01/12/2026 15:49:31 INFO: --- Summary ---
01/12/2026 15:49:31 INFO: You can access the web interface https://<wazuh-dashboard-ip>:443
    User: admin
01/12/2026 15:49:31 INFO: Installation finished.
```

</details>

<details><summary>wazuh-control info sur siem-01</summary>

```
WAZUH_VERSION="v4.14.11"
WAZUH_REVISION="rc2"
WAZUH_TYPE="server"
```

</details>

Début de la section global de /var/ossec/etc/ossec.conf après modification (le reste du fichier est la configuration par défaut de Wazuh 4.14.11, voir annexe A4) :
```
  <global>
    <jsonout_output>yes</jsonout_output>
    <alerts_log>yes</alerts_log>
    <logall>no</logall>
    <logall_json>yes</logall_json>
```

Observations :
- 1re tentative (15:13) : l'assistant annonce Wazuh 4.14.11. L'indexer s'installe, puis à 15:15:58, pendant l'installation du manager, la connexion SSH tombe ("client_loop: send disconnect: Connection reset"). L'installation s'arrête avec la session. Je ne connais pas la cause de la coupure.
- 2e tentative (15:23) dans tmux, avec -o : l'assistant supprime d'abord le manager et l'indexer installés à moitié ("Installation cleaned").
- De 15:28 à environ 15:38, rien ne s'affiche. Dans /var/log/wazuh-install.log, apt update réessaie plusieurs fois security.ubuntu.com ("Ign:5 ... noble-security InRelease"). L'installation repart toute seule ensuite.
- Manager démarré à 15:40:59, Filebeat à 15:41:13, dashboard à 15:47:09, "Installation finished" à 15:49:31.
- wazuh-control info : WAZUH_VERSION="v4.14.11", WAZUH_REVISION="rc2", WAZUH_TYPE="server".
- Après modification : ligne 11 <logall>no</logall>, ligne 12 <logall_json>yes</logall_json>.
- Le mot de passe admin est noté hors du dépôt.

Interprétation :
Le serveur est installé dans la version prévue. Avec logall_json, tous les événements reçus seront écrits dans /var/ossec/logs/archives/archives.json, pas seulement les alertes : c'est ce qui permettra de compter les lignes reçues. Pour les opérations longues, je passe maintenant par tmux pour ne plus dépendre de la connexion SSH.

Prochaine étape :
Vérifier l'accès au dashboard et la présence d'archives.json, puis installer l'agent 4.14.11 sur poste-01.

Visa encadrant :            Date :

---

## [p. 09] 2026-12-01 - Agent sur poste-01, fichier surveillé, horloges, premiers tests

> **En bref :** installation de l'agent sur poste-01, réglage des horloges, et premiers tests de bout en bout. Un premier test raté (TEST1) a montré que le fichier surveillé doit exister avant le démarrage de l'agent.

Objectif :
Finir l'environnement du protocole v1 (p. 06) : agent installé, fichier de test surveillé, horloges synchronisées, et vérifier que la chaîne complète ne perd rien hors panne.

Installation de l'agent (commande générée par le dashboard, Deploy new agent) :
```
wget https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.11-1_amd64.deb && sudo WAZUH_MANAGER='10.10.10.10' WAZUH_AGENT_NAME='poste-01' dpkg -i ./wazuh-agent_4.14.11-1_amd64.deb
sudo systemctl daemon-reload
sudo systemctl enable wazuh-agent
sudo systemctl start wazuh-agent
```
- wazuh-control info sur poste-01 : WAZUH_VERSION="v4.14.11", WAZUH_REVISION="rc2", WAZUH_TYPE="agent" (même version que le serveur)
- agent_control -l sur siem-01 : "ID: 001, Name: poste-01, IP: any, Active"

Fichier surveillé, ajouté à la fin de /var/ossec/etc/ossec.conf de l'agent :
```
<localfile>
  <log_format>syslog</log_format>
  <location>/var/log/testgen/app.log</location>
</localfile>
```
Création du dossier, ajout du bloc et redémarrage :
```
sudo mkdir -p /var/log/testgen
sudo chown labo:labo /var/log/testgen
sudo nano /var/ossec/etc/ossec.conf        # bloc ci-dessus ajouté dans la dernière section <ossec_config>
sudo systemctl restart wazuh-agent
```
Les autres réglages de l'agent sont ceux par défaut ; les blocs qui comptent pour les essais sont recopiés en annexe A3.

Pour comprendre :
Pour mesurer un retard à la seconde près, les deux machines doivent avoir la même heure. Si l'horloge du poste avançait de 3 s, on croirait voir 3 s de retard qui n'existent pas. chrony synchronise les horloges : siem-01 sert de référence et poste-01 se cale dessus. L'écart mesuré est de l'ordre du dixième de milliseconde, négligeable devant nos mesures. Dans `chronyc sources`, « ^* » devant 10.10.10.10 veut dire que poste-01 est bien calé sur siem-01.

Horloges (chrony) :
- siem-01 : /etc/chrony/conf.d/labo.conf avec "allow 10.10.10.0/24" et "local stratum 10"
- poste-01 : lignes pool commentées dans /etc/chrony/chrony.conf, /etc/chrony/conf.d/labo.conf avec "server 10.10.10.10 iburst"
```
# siem-01
printf 'allow 10.10.10.0/24\nlocal stratum 10\n' | sudo tee /etc/chrony/conf.d/labo.conf
sudo systemctl restart chrony
# poste-01
sudo sed -i 's/^pool /#pool /' /etc/chrony/chrony.conf
echo 'server 10.10.10.10 iburst' | sudo tee /etc/chrony/conf.d/labo.conf
sudo systemctl restart chrony
chronyc sources
chronyc tracking | tee /mnt/hgfs/Labo-Wazuh/results/install/poste-01-chrony.txt
```
- chronyc sources sur poste-01 : "^* 10.10.10.10", stratum 3
- chronyc tracking : Reference ID 0A0A0A0A (10.10.10.10), System time 0.000000111 s fast, RMS offset 0.000106 s

Tests de la chaîne :
```
python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 5 TEST1
python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 5 TEST2
sudo grep -c "RUN=TEST1" /var/ossec/logs/archives/archives.json
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py TEST2 archives.json app.log
```

Relevés :

<details><summary>chronyc tracking sur poste-01</summary>

```
Reference ID    : 0A0A0A0A (10.10.10.10)
Stratum         : 4
Ref time (UTC)  : Tue Dec 01 15:13:34 2026
System time     : 0.000000111 seconds fast of NTP time
Last offset     : -0.000106005 seconds
RMS offset      : 0.000106005 seconds
Frequency       : 9.861 ppm slow
Residual freq   : -54.630 ppm
Skew            : 1.144 ppm
Root delay      : 0.020936670 seconds
Root dispersion : 0.002405636 seconds
Update interval : 2.0 seconds
Leap status     : Normal
```

</details>

<details><summary>compare.py pour TEST2</summary>

```
RUN=TEST2
écrites            : 81
reçues (distinctes): 81
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.1 s, max 1.9 s
lignes avec un écart > 5 s : 0
```

</details>

Observations :
- TEST1 : 58 lignes écrites, seulement 2 retrouvées dans archives.json (le compteur est passé de 0 à 1 puis 2 en relançant grep).
- Le fichier /var/log/testgen/app.log n'existait pas quand j'ai redémarré l'agent : il a été créé par gen.py au lancement de TEST1.
- TEST2, lancé alors que le fichier existait déjà : 81 écrites, 81 reçues, 0 perdue, 0 doublon. Écart entre timestamp Wazuh et heure d'écriture : min 0,1 s, médiane 1,1 s, max 1,9 s.

Interprétation :
- Pour TEST1, l'explication la plus probable : l'agent ne surveillait pas encore le fichier quand les premières lignes ont été écrites, et avec only-future-events à yes il commence à lire à la fin du fichier quand il le découvre. Je ne l'ai pas vérifié dans le journal de l'agent. C'est un problème de mise en place, pas un résultat.
- Conséquence pour le protocole : le fichier doit exister et être déjà lu par l'agent avant chaque essai. Le snapshot témoin sera pris après un test réussi, avec le fichier déjà en place.
- TEST2 montre que, hors panne, la chaîne ne perd rien et que l'écart normal d'horodatage est d'environ 1 à 2 s. Ce sera la référence pour H4.

Prochaine étape :
Couper l'accès à Internet (carte NAT passée en host-only), vérifier que la chaîne marche toujours, puis prendre le snapshot témoin des deux VM.

Visa encadrant :            Date :

---

## [p. 10] 2026-12-01 - Coupure d'Internet et snapshot témoin

> **En bref :** on coupe l'accès à Internet des VM (le labo doit être isolé), on vérifie que tout marche encore, et on fige l'état de départ des essais dans un snapshot.

Objectif :
Isoler le labo d'Internet comme le demandent les règles, en gardant l'accès SSH depuis le PC, puis figer l'état témoin.

Ce que j'ai fait :
- Sur les deux VM, la carte 1 (ens33) passe de NAT à Host-only dans VMware (Settings > Hardware > Network Adapter).
- Le LAN segment "labo" (ens34) ne change pas.

Pour comprendre :
En mode host-only, la carte réseau ne relie plus la VM qu'au PC : plus d'Internet, mais SSH depuis Windows marche toujours. Le snapshot est une photo de chaque VM ; revenir au snapshot avant un essai remet la VM exactement dans cet état, avec la même configuration et sans reste de l'essai précédent.

Réseau après la modification :

| VM | ens33 (host-only, DHCP) | ens34 (LAN segment "labo") |
|---|---|---|
| siem-01 | 192.168.100.128/24 | 10.10.10.10/24 |
| poste-01 | 192.168.100.129/24 | 10.10.10.20/24 |

Vérification de la chaîne après la coupure :
```
python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 5 TEST3
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py TEST3 archives.json app.log
```

Sortie de compare.py :
```
RUN=TEST3
écrites            : 107
reçues (distinctes): 107
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.0 s, max 1.8 s
lignes avec un écart > 5 s : 0
```

Fichiers bruts des tests : gardés sur le PC dans Labo-Wazuh/results/test/ (app.log et archives.json, qui contiennent TEST1, TEST2 et TEST3). Empreintes :
```
fe74d7bcd0d339c3cc0baa58a7865c6e86eb04b9eb79f7dc86af6a1f1add4b5f  app.log
20af30ce63c9e861224e767fe60fc9c6f47dfa3aab3c4d8f602c03be328e388e  archives.json
```

Observations :
- Juste après le passage en host-only, ens33 n'avait plus d'adresse IPv4. sudo dhclient n'existe pas sur Ubuntu 24.04. Après renouvellement de la configuration réseau, ens33 a obtenu une adresse en 192.168.100.x.
- TEST3 : 107 écrites, 107 reçues, 0 perdue, 0 doublon. Écart timestamp Wazuh - heure d'écriture : min 0,1 s, médiane 1,0 s, max 1,8 s.
- chronyc sources sur poste-01 : "^* 10.10.10.10", stratum 3, reach 377, dernier écart -58 µs.
- Dans cette copie d'archives.json (faite après TEST3), on trouve 6 lignes TEST1 sur 58, et pas 2 comme pendant p. 09. Je ne sais pas d'où viennent les 4 de plus. Ça ne change pas la conclusion de p. 09 : TEST1 a perdu presque toutes ses lignes parce que le fichier n'existait pas au démarrage de l'agent.

Snapshot :
Les deux VM éteintes (sudo poweroff), puis snapshot "temoin-2026-12-01" sur chacune (VM > Snapshot > Take Snapshot). Pour revenir à cet état avant chaque essai : VM > Snapshot > Revert to Snapshot, puis démarrage de siem-01, attente d'environ 2 min que Wazuh soit prêt, puis démarrage de poste-01. Je les ai prises éteintes pour qu'au retour au snapshot l'horloge soit remise à l'heure par chrony au démarrage, et pas restaurée à l'heure de la prise.

Interprétation :
Sans Internet, la chaîne ne perd toujours rien et l'écart d'horodatage reste autour de 1 s, comme dans TEST2. L'environnement témoin est prêt.

Prochaine étape :
Essai E00 (témoin, 3 min sans coupure) en partant du snapshot.

Visa encadrant :            Date :

---

## [p. 11] 2026-12-01 - E00 : témoin sans coupure

> **En bref :** essai de contrôle sans panne : 3 598 lignes écrites, 3 598 reçues. La chaîne ne perd rien en temps normal, donc les pertes vues ensuite viennent bien des pannes.

Objectif :
Vérifier que la chaîne complète ne perd rien et ne double rien en fonctionnement normal, et mesurer l'écart d'horodatage de référence. Si le témoin perd des lignes, les autres essais n'ont pas de sens.

Pour comprendre :
Un témoin est un essai où on ne provoque rien, pour vérifier que le dispositif lui-même ne crée pas d'erreurs. Si le témoin perdait des lignes, on ne saurait pas si les pertes des autres essais viennent de la panne ou du dispositif.

Hypothèse :
Aucune perte, aucun doublon, écart d'horodatage de l'ordre de la seconde (comme TEST2 et TEST3, p. 09 et 10).

Protocole (protocole v1, p. 06) :
Retour au snapshot temoin-2026-12-01, démarrage de siem-01 puis poste-01, agent Active, chrony synchronisé, puis 180 s de génération à 20 lignes/s sans aucune panne.

Vérifications avant l'essai :
- ping 8.8.8.8 sur siem-01 et poste-01 : "ping: connect: Network is unreachable" (pas d'accès à Internet)
- wazuh-manager et wazuh-indexer actifs, poste-01 Active, chronyc sources "^* 10.10.10.10"

Commandes :
```
R=E00-temoin-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 180 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
puis, 2 min après la fin :
```
sudo cp /var/ossec/logs/archives/archives.json /mnt/hgfs/Labo-Wazuh/results/E00-temoin-r1/      (sur siem-01)
cd $D ; cp /var/log/testgen/app.log . ; sudo cp /var/ossec/logs/ossec.log agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log | tee resultat.txt
```

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000000001 seconds slow of NTP time, Stratum 0, RMS offset 0.000000000 seconds. Stratum 0 veut dire que chrony n'avait pas encore choisi sa source au moment du relevé : je l'ai fait trop vite après le démarrage. L'écart d'horodatage mesuré (max 2,3 s) reste du même ordre que TEST2 et TEST3.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E00-temoin-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E00-temoin-r1</summary>

```
a4ed2622dc946347abc04ca340de28863151791893e7f309e9f64d5d47ab4343  agent-ossec.log
02b0d2cc7b8b1f6fb6c7f682f265916433069d9ea17b089f87f00be0ffaafd34  app.log
dd49fb6bbaec893bd68b964e67d54f3c914a91bc82ad28539104b0c79455af29  archives.json
e8b4923edd7b5dd3d95a66ed19d64187275c7e9e4aa9e4e63b3ee537efc7bdf6  chrony.txt
bd277d3d17d19c20d2e39c5fd23cecac9102a057cbebc48aebf19f0f8093e9fb  debut.txt
```

</details>

Tentative interrompue : seuls chrony.txt et debut.txt existent (Labo-Wazuh/results/E00-temoin-r1-interrompu/). Début du générateur : 1796146668.264 (18:37:48), décalage d'horloge 0.000000291 s, stratum 11.

Observations :
- 1re tentative, écart au protocole : j'ai appuyé sur Ctrl+C au bout d'environ 84 s, alors que timeout arrête le générateur tout seul. Dernier SEQ écrit : 1674. Le deuxième Ctrl+C a interrompu le message de fin (traceback Python). Je n'ai pas récupéré archives.json ni app.log avant de revenir au snapshot, donc les lignes de cette tentative sont perdues. Dossier renommé E00-temoin-r1-interrompu.
- gen.py a été modifié après cette tentative pour qu'un second Ctrl+C n'interrompe plus le message de fin. Les lignes écrites ne changent pas.
- Essai E00-temoin-r1, refait depuis le snapshot. Sortie de compare.py (resultat.txt) :
```
RUN=E00-temoin-r1
écrites            : 3598
reçues (distinctes): 3598
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.1 s, max 2.3 s
lignes avec un écart > 5 s : 0
```

| Écrites | Reçues | Perdues | Doublons | Écart min | Écart médian | Écart max | Écart > 5 s |
|---|---|---|---|---|---|---|---|
| 3598 | 3598 | 0 | 0 | 0,1 s | 1,1 s | 2,3 s | 0 |

- 3598 lignes au lieu des 3600 théoriques (180 s × 20) : le générateur a été arrêté un peu avant la 3600e ligne.

Interprétation :
Le témoin passe : en fonctionnement normal, la chaîne ne perd et ne double rien. L'écart d'horodatage normal est d'environ 1 s (maximum 2,3 s). Pour H4, un écart nettement au-dessus de 2-3 s sera donc dû à la coupure. On peut passer aux essais avec panne.

Prochaine étape :
E01 : serveur arrêté pendant 1 min (H1).

Visa encadrant :            Date :

---

## [p. 12] 2026-12-01 - E01 : serveur arrêté 1 min (r1)

> **En bref :** premier essai avec panne : le serveur est arrêté 1 min. Contrairement à H1, on perd 593 lignes. L'agent garde environ 1 000 lignes, puis jette les suivantes jusqu'au retour du serveur.

Objectif :
Tester H1 avec une coupure franche du serveur (arrêt du service wazuh-manager) pendant 1 min.

Hypothèse et prédictions (p. 05 et p. 06) :
1 min à 20 lignes/s, soit environ 1 200 lignes écrites pendant la coupure.
- Si H1 est vraie (l'agent garde jusqu'à 5 000 événements) : 0 perdue.
- Si rien n'est ajouté pendant la coupure (autre version du forum) : presque toutes les lignes de la coupure perdues.

Protocole (protocole v1, p. 06) :
Retour au snapshot, agent Active, chronyc sources "^* 10.10.10.10" (stratum 10 maintenant que siem-01 n'a plus Internet). Générateur 480 s à 20 lignes/s. Panne lancée par un script sur siem-01 : 120 s d'attente, arrêt du manager, 60 s, redémarrage.

Commandes (deux fenêtres SSH : une sur siem-01, une sur poste-01) :

1. Sur siem-01, taper la commande de panne sans appuyer sur Entrée :
```
R=E01-stop-1min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 60; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
```
2. Sur poste-01, lancer le générateur, puis appuyer tout de suite sur Entrée dans la fenêtre de siem-01 :
```
R=E01-stop-1min-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 480 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
3. Le générateur s'arrête seul au bout de 480 s. Attendre encore 2 min, puis sur siem-01 :
```
sudo cp /var/ossec/logs/archives/archives.json $D/
```
4. Sur poste-01 :
```
cd $D
cp /var/log/testgen/app.log .
sudo cp /var/ossec/logs/ossec.log agent-ossec.log && sudo chown labo agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log | tee resultat.txt
cat debut.txt panne-debut.txt panne-fin.txt
grep -E "Lost|lock|Connected|unavailable|queue|buffer" agent-ossec.log | tail -15
```
Les heures en epoch sont converties en heure de Paris avec `date -d @<epoch> +%H:%M:%S.%3N`.

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000000027 seconds slow of NTP time, Stratum 11, RMS offset 0.000020095 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E01-stop-1min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E01-stop-1min-r1</summary>

```
55e89c0ec3fa14bb7918b5c747f0ed1c677bf87610c6ca4688d58e8e189e03ad  agent-ossec.log
6aa30711845a83270f95cb240b121ae3573486663836887b83dbf4b4e7e46cd7  app.log
b12f5bb021f8ba5cccda0eeb7bf5b1e6913221d12dc18e9d4d1e2e3ee618a345  archives.json
967fb18ebc5241f8252de5003efe698eac507e48456cb98cb5861ca9c5bee27f  chrony.txt
fca50d193e432f1ce7f1ff8bd43fcf33f634221a97aaac05eeb9027bde564b08  debut.txt
98530fa870a6fb7e7c483c1c34b9507e5ce45be5370ceac6f1e43ec235834b35  panne-debut.txt
b56e31e315aec2691c2b4efb5abd78540cd17a5baff1af2a8245b141761b3030  panne-fin.txt
```

</details>

Pour comprendre :
Comment lire la sortie de compare.py (code en annexe A2) :
- « perdues » : les numéros SEQ écrits sur le poste et jamais arrivés, avec les plages de numéros et leurs heures d'écriture
- « écart » : le retard entre l'écriture d'une ligne et l'heure que Wazuh lui a donnée
- « lignes avec un écart > 5 s » : celles qui ont été gardées pendant la panne et sont arrivées en retard (en temps normal, l'écart est d'environ 1 s, p. 11)

Sortie de compare.py :
```
RUN=E01-stop-1min-r1
écrites            : 9597
reçues (distinctes): 9004
perdues            : 593
   SEQ 3227 à 3819 (593 lignes), écrites entre 1796149330.4 et 1796149360.0 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.1 s, max 81.9 s
lignes avec un écart > 5 s : 1007
```

Heures (epoch converties en heure de Paris) :

| Événement | Heure |
|---|---|
| début du générateur (debut.txt) | 19:19:28.860 |
| début de panne, arrêt du manager (panne-debut.txt) | 19:21:21.234 |
| fin de panne, redémarrage demandé (panne-fin.txt) | 19:22:23.265 |
| première ligne perdue (SEQ 3227) | 19:22:10.4 |
| dernière ligne perdue (SEQ 3819) | 19:22:40.0 |

Journal de l'agent pendant l'essai (agent-ossec.log) :
```
2026/12/01 19:21:21 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/01 19:21:21 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/01 19:22:11 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/01 19:22:41 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/01 19:22:41 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/01 19:22:41 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- L'agent voit la panne tout de suite : "Lost connection" à 19:21:21, la seconde où le manager est arrêté.
- 50 s plus tard (19:22:11), le logcollector écrit "message queue is full (1024)". À 20 lignes/s, 1 024 lignes prennent 51,2 s.
- Les lignes perdues commencent à 19:22:10.4, c'est-à-dire au moment où cette file est pleine, et s'arrêtent à 19:22:40.0, juste avant la reconnexion (19:22:41).
- Le manager a mis environ 18 s à redémarrer (fin de panne 19:22:23, reconnexion 19:22:41). L'agent est donc resté bloqué 80 s, pas 60.
- Les lignes écrites entre le début de la panne et le remplissage de la file sont arrivées en retard : 1 007 lignes avec un écart > 5 s, jusqu'à 81,9 s.
- Aucun doublon.
- Écart au protocole : la panne a démarré 112 s après le générateur au lieu de 120 s (j'ai validé la commande sur siem-01 quelques secondes avant de lancer le générateur). Sans effet sur la mesure, les heures exactes sont enregistrées.
- Le journal contient aussi des lignes plus anciennes (17:29, 18:06, 19:18), d'avant l'essai.

Pour comprendre :
Le schéma du début du cahier aide ici. L'agent est fait de plusieurs programmes : wazuh-logcollector lit le fichier et passe les lignes à wazuh-agentd, qui les envoie au serveur. Entre les deux, il y a une file d'attente de 1 024 lignes. Le journal montre que dès que la connexion est perdue, le logcollector se met en pause (« Process locked ») : il lit encore, mais ne peut plus rien transmettre. Sa file se remplit en 51 s (1 024 lignes à 20 par seconde), puis tout ce qui arrive ensuite est jeté (« Log lines may be lost »). À ce stade, on ne sait pas encore si le client_buffer de 5 000 joue un rôle : c'est l'objet de E03 (p. 19).

Interprétation :
- H1 telle que formulée est réfutée sur cet essai : avec 1 200 lignes pendant la coupure, bien en dessous de 5 000, on perd déjà 593 lignes.
- L'autre version ("rien n'est ajouté pendant la coupure") est réfutée aussi : environ 1 000 lignes écrites pendant la coupure ont été gardées puis envoyées au retour.
- Le mécanisme de H1 (l'agent continue de lire, garde, puis jette les nouvelles) semble juste, mais la limite observée est d'environ 1 024 lignes, pas 5 000. D'après le message du journal, c'est la file du logcollector ("Target 'agent' message queue is full (1024)") qui sature, pas le client_buffer.
- Vérification du calcul avec cette limite : l'agent est resté bloqué 80 s, soit 1 600 lignes ; 1 600 - 1 024 = 576 perdues prévues, 593 observées.
- Pour H4 : les lignes gardées pendant la coupure arrivent jusqu'à 82 s après leur écriture, et l'écart est calculé avec le timestamp Wazuh. Ça va dans le sens de H4 (heure de réception), à vérifier dans les champs de l'événement.
- Un seul essai : à confirmer par les répétitions.

Prochaine étape :
E01 avec 2 min puis 6 min de coupure. Prédictions écrites avant de lancer les essais (temps de redémarrage d'environ 18 s compris) :

| Coupure | Lignes pendant le blocage | Si limite 5 000 (H1) | Si limite 1 024 (observée) |
|---|---|---|---|
| 2 min | environ 2 760 | 0 | environ 1 740 |
| 6 min | environ 7 560 | environ 2 560 | environ 6 540 |

Ensuite, E03 (client_buffer à 20 000) dira si le client_buffer joue un rôle. Si les résultats confirment la limite de 1 024, je proposerai un protocole v2 avec une variante logcollector.queue_size.

Visa encadrant :            Date :

---

## [p. 13] 2026-12-01 - E01 : serveur arrêté 2 min (r1)

> **En bref :** même essai avec 2 min de panne : 1 734 lignes perdues, ce qui correspond au calcul « tout ce qui dépasse 1 024 lignes est perdu ». La limite de 5 000 de H1 ne joue pas.

Objectif :
Même essai que p. 12 avec une coupure de 2 min, pour départager les deux limites.

Prédictions (écrites p. 12, avant l'essai) :
environ 2 760 lignes pendant le blocage. Limite 5 000 (H1) : 0 perdue. Limite 1 024 (observée en p. 12) : environ 1 740 perdues.

Protocole :
Identique à p. 12 (protocole v1), avec 120 s de panne et un générateur de 540 s.
```
# siem-01
R=E01-stop-2min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 120; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# poste-01
timeout -s INT 540 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Fenêtres, récupération des fichiers, empreintes et comparaison exactement comme en p. 12, avec R=E01-stop-2min-r1.

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000111134 seconds fast of NTP time, Stratum 11, RMS offset 0.000274253 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E01-stop-2min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E01-stop-2min-r1</summary>

```
ba146ba6f0e89ffd09d4cf9ed8a7de8d81c2b45628fe363184d2fad22f94ab2f  agent-ossec.log
5e7a731977eb4502ab5082076c4b9f072ef50bed8685702a0e338e8431d6afe3  app.log
75ac7dcaa52cee1affdda126d495f21863abfd899d6bdaba6d2499ed274b68dd  archives.json
29f79245b1c4f14e66b1bac840c3e61e32a5384bd91ce376ebcf31581593bafa  chrony.txt
9253d90b98e37b75448b1caaf3856dc9ec256303e7abf10fe1c8e612b04e62de  debut.txt
49da02ad960b8a16edce75ac4f3e244514f982ada2f2697459b058d0f06fbc8d  panne-debut.txt
72fc7c9a6547c56281da435714a881fc4a3bdf09d8a7e4e035588799cc65cfad  panne-fin.txt
```

</details>

Sortie de compare.py :
```
RUN=E01-stop-2min-r1
écrites            : 10799
reçues (distinctes): 9065
perdues            : 1734
   SEQ 3238 à 4971 (1734 lignes), écrites entre 1796151034.0 et 1796151120.7 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 0.6 s, max 137.0 s
lignes avec un écart > 5 s : 1043
```

Heures (heure de Paris) :

| Événement | Heure |
|---|---|
| début du générateur | 19:47:52.064 |
| début de panne (arrêt du manager) | 19:49:45.476 |
| fin de panne (redémarrage demandé) | 19:51:47.394 |
| première ligne perdue (SEQ 3238) | 19:50:34.0 |
| dernière ligne perdue (SEQ 4971) | 19:52:00.7 |

Journal de l'agent pendant l'essai :
```
2026/12/01 19:49:45 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/01 19:49:45 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/01 19:50:35 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/01 19:50:40 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/01 19:51:58 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/01 19:51:58 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/01 19:52:00 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/01 19:52:01 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- 1 734 lignes perdues, un seul bloc continu (SEQ 3238 à 4971), aucun doublon.
- Même enchaînement qu'en p. 12 : "Lost connection" à la seconde de l'arrêt, "message queue is full (1024)" 50 s après, pertes du remplissage de la file jusqu'au déblocage du logcollector (19:52:00).
- Le manager a redémarré plus vite qu'en p. 12 : reconnexion 10,6 s après la fin de panne (contre environ 18 s).
- Le logcollector se débloque 2 s après l'agent (19:51:58 puis 19:52:00) ; les pertes s'arrêtent à ce moment-là.
- Le module d'intégrité des fichiers (syscheckd) est lui aussi bloqué pendant la coupure.
- Les lignes gardées arrivent jusqu'à 137 s après leur écriture (1 043 lignes avec un écart > 5 s).
- Comme en p. 12, la panne a démarré environ 113 s après le générateur au lieu de 120 s.

Interprétation :
- La prédiction faite avant l'essai avec la limite de 1 024 (environ 1 740) correspond au résultat (1 734). Celle de H1 (0 perte) est fausse pour la deuxième fois.
- Les deux essais donnent le même schéma : pendant la coupure, l'agent garde environ 1 000 lignes, puis jette toutes les nouvelles jusqu'à la reconnexion. Les pertes valent à peu près débit × durée du blocage - 1 024.
- Le nombre de lignes gardées ne change pas entre 1 min et 2 min (1 007 et 1 043 lignes en retard) : c'est bien une capacité fixe, pas une durée.
- Pour H4 : l'écart maximal (137 s) correspond au temps entre le début de la coupure et la reconnexion, ce qui va encore dans le sens d'un horodatage à la réception.
- Toujours un seul essai par durée : à confirmer par les répétitions.

Prochaine étape :
E01 avec 6 min de coupure. Prédictions (déjà écrites en p. 12) : environ 2 560 perdues si la limite est 5 000, environ 6 540 si elle est 1 024.

Visa encadrant :            Date :

---

## [p. 14] 2026-12-01 - E01 : serveur arrêté 6 min (r1) et bilan de la série E01

> **En bref :** 6 min de panne : 6 379 lignes perdues. Bilan des trois essais : l'agent garde à peu près 1 024 lignes quelle que soit la durée de la panne, et tout le reste est perdu.

Objectif :
Dernière durée de la série E01. Avec 6 min, on dépasse aussi la limite de 5 000 : les deux limites donnent des pertes, mais très différentes.

Prédictions (écrites p. 12, avant l'essai) :
environ 7 560 lignes pendant le blocage. Limite 5 000 (H1) : environ 2 560 perdues. Limite 1 024 : environ 6 540 perdues.

Protocole :
Identique à p. 12, avec 360 s de panne et un générateur de 780 s.
```
# siem-01
R=E01-stop-6min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 360; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# poste-01
timeout -s INT 780 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Fenêtres, récupération et comparaison comme en p. 12, avec R=E01-stop-6min-r1.

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.001383744 seconds fast of NTP time, Stratum 11, RMS offset 0.001672779 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E01-stop-6min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E01-stop-6min-r1</summary>

```
fe08c298ee81d08b264fd2a7ed4a9745342a0692a81b5b0a79a5b2872f2db29e  agent-ossec.log
95c484db318abdb5650b88466248032fe948ff98aaa41c3d24b31358533dc5b5  app.log
b602b40d15235e863dd6a9950e5ee739dad975141d90884b42cccfc1ecc119a2  archives.json
81fcb585578e9ae554d802d651677dfee4093d1fccf9309f943d5c3724b94fe9  chrony.txt
c89080692b04391afc56b14c3df43e1d44f852db9bea1b588f596cd0769b18da  debut.txt
002fc284e792f15806784cd9c13daebd0563e5da3938712b16e2e16de96a8347  panne-debut.txt
71752c690de820cc616e74718dfe9a1fca05ad8c7eedbd7fde7adb2571b020a9  panne-fin.txt
```

</details>

Sortie de compare.py :
```
RUN=E01-stop-6min-r1
écrites            : 15599
reçues (distinctes): 9220
perdues            : 6379
   SEQ 3281 à 9659 (6379 lignes), écrites entre 1796156579.8 et 1796156898.7 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 372.0 s
lignes avec un écart > 5 s : 1034
```

Heures (heure de Paris) :

| Événement | Heure |
|---|---|
| début du générateur | 21:20:15.740 |
| début de panne (arrêt du manager) | 21:22:08.810 |
| fin de panne (redémarrage demandé) | 21:28:10.293 |
| première ligne perdue (SEQ 3281) | 21:22:59.8 |
| dernière ligne perdue (SEQ 9659) | 21:28:18.7 |

Journal de l'agent pendant l'essai :
```
2026/12/01 21:22:09 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/01 21:22:10 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/01 21:23:00 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/01 21:24:12 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/01 21:28:19 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/01 21:28:19 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/01 21:28:20 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/01 21:28:22 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- 6 379 lignes perdues, un seul bloc continu (SEQ 3281 à 9659), aucun doublon.
- Même enchaînement que p. 12 et 13 : perte de connexion à la seconde de l'arrêt, file pleine (1024) 51 s après, pertes jusqu'à la reconnexion.
- Redémarrage du manager en 8,7 s (reconnexion 21:28:19). Blocage total du logcollector : environ 371 s.
- 1 034 lignes arrivées avec plus de 5 s de retard, jusqu'à 372 s.
- Panne démarrée 113 s après le générateur, comme pour les essais précédents.

Interprétation :
- La prédiction avec la limite de 1 024 (environ 6 540, calculée avec 18 s de redémarrage) est proche du résultat (6 379). Recalculée avec le vrai temps de blocage (371 s, soit 7 424 lignes), elle donne 7 424 - 1 024 = 6 400, à 21 lignes près.
- La prédiction de H1 (environ 2 560) est fausse : on perd 2,5 fois plus.

Bilan de la série E01 (serveur arrêté, 20 lignes/s, un essai par durée) :

| Coupure | Blocage réel | Perdues observées | Prévu limite 5 000 (H1) | Prévu limite 1 024 | Lignes en retard (> 5 s) | Écart max |
|---|---|---|---|---|---|---|
| 1 min | 80 s | 593 | 0 | 576 | 1 007 | 81,9 s |
| 2 min | environ 135 s | 1 734 | 0 | environ 1 676 | 1 043 | 137,0 s |
| 6 min | environ 371 s | 6 379 | environ 2 424 | environ 6 400 | 1 034 | 372,0 s |

(colonnes « prévu » recalculées ici avec le blocage réel ; les prédictions faites avant les essais sont dans les pages 12 à 14)

- H1 est réfutée sur les trois durées : l'agent ne garde pas 5 000 événements pendant une coupure.
- La version « rien n'est ajouté pendant la coupure » est réfutée aussi : environ 1 000 à 1 040 lignes sont gardées à chaque fois, quelle que soit la durée.
- Ce qui colle aux trois essais : l'agent continue de lire pendant la coupure, garde environ 1 024 lignes (la file du logcollector citée dans le journal), puis jette les nouvelles jusqu'à la reconnexion. Pertes ≈ débit × durée du blocage - 1 024.
- Pour H4 : à chaque fois, l'écart maximal est à peu près égal à la durée du blocage. Les lignes gardées sont horodatées à leur réception.
- Limite : un seul essai par durée. Les écarts entre prévu et observé (17 à 58 lignes, soit 1 à 3 s de génération) sont petits par rapport aux pertes, mais il faudra les répétitions pour mesurer la dispersion.

Ce que ça veut dire concrètement :
À 20 lignes par seconde, l'agent n'a qu'environ 51 s de marge. Au-delà, chaque seconde de panne coûte 20 lignes. Sur un vrai poste, le débit dépend de l'activité : un poste très actif (un serveur web, par exemple) remplit la file en quelques secondes, un poste calme peut tenir plusieurs minutes. Les lignes gardées, elles, arrivent bien, mais rangées à l'heure de leur arrivée (jusqu'à 6 min de décalage ici).

Prochaine étape :
E02 (réseau coupé avec nft au lieu d'arrêter le serveur), puis E03 (client_buffer à 20 000), qui dira directement si le client_buffer joue un rôle. Les répétitions viendront ensuite.

Visa encadrant :            Date :

---

## [p. 15] 2026-12-01 - E02 : prédictions avant les essais (réseau coupé)

> **En bref :** avant les essais avec coupure réseau, j'écris ce que j'attends. Écrire les prédictions avant empêche de les arranger après avoir vu les résultats.

Objectif :
Écrire ce que j'attends de E02 avant de le lancer. Dans E02, le serveur reste allumé : on jette en silence les paquets du poste vers le port 1514 avec nft. L'agent n'est pas prévenu, contrairement à E01 où le manager fermait la connexion.

Mise en œuvre prévue (sur poste-01, dans une 2e fenêtre SSH) :
```
nft add table inet labo
nft add chain inet labo out '{ type filter hook output priority 0; }'
nft add rule inet labo out tcp dport 1514 drop
# ... durée de la coupure ...
nft delete table inet labo
```

Réglages de l'agent concernés (ossec.conf de poste-01, annexe A3) :
notify_time 20, time-reconnect 60, client_buffer queue_size 5000.

Ce qui change par rapport à E01 :
Dans E01, l'agent a vu la panne dans la seconde ("Lost connection"). Ici, il ne peut s'en rendre compte qu'en ne recevant plus de réponse du serveur. Avec notify_time à 20 s et time-reconnect à 60 s, je m'attends à ce qu'il mette entre 20 et 60 s à réagir. Pendant ce temps, il continue d'envoyer dans une connexion qui ne passe plus.

Pour comprendre :
Quand on arrête le manager (E01), le système du serveur ferme la connexion et l'agent est prévenu immédiatement. Quand on jette les paquets en silence (E02), aucun message n'arrive : l'agent continue d'envoyer comme si de rien n'était, et ne s'aperçoit du problème qu'en ne recevant plus de réponses. notify_time (20 s) est l'intervalle auquel l'agent envoie un signe de vie au serveur. time-reconnect (60 s) est le temps sans réponse au bout duquel il considère la connexion comme morte et en ouvre une nouvelle. TCP, le protocole qui transporte les données, renvoie normalement les paquets qui n'ont pas été confirmés : d'où l'idée qu'une coupure courte pourrait ne rien faire perdre.

Prédictions :
1. Si H1 était vraie (limite de 5 000) : 0 perte pour 1 et 2 min.
2. Avec ce qu'on a observé en E01 (limite d'environ 1 024 une fois l'agent bloqué) :
   - si la coupure est plus courte que le temps de réaction de l'agent, la connexion TCP n'est jamais déclarée morte : TCP renvoie les données au retour du réseau, on ne perd rien, mais les lignes arrivent en retard ;
   - si l'agent réagit avant la fin de la coupure, les lignes envoyées dans la connexion morte avant sa réaction sont perdues (jusqu'à 60 s × 20 = 1 200 lignes), en plus des pertes au-delà de 1 024 pendant le blocage.
3. Dans tous les cas, l'écart maximal d'horodatage devrait être d'environ la durée de la coupure (H4).

Ce que je regarderai :
- le moment où l'agent écrit "Lost connection" ou "Server unavailable" par rapport au début de la coupure
- où se trouvent les lignes perdues : au début de la coupure (connexion morte) ou après le remplissage de la file (1 024)

Essais prévus : E02-reseau-1min-r1, puis 2 min et 6 min.

Visa encadrant :            Date :

---

## [p. 16] 2026-12-02 - E02 : réseau coupé 1 min (r1)

> **En bref :** réseau coupé 1 min : 731 lignes perdues, mais pas au même moment qu'en E01. Ce sont les lignes envoyées au tout début de la coupure, comme si elles étaient parties dans le vide.

Objectif :
Premier essai de coupure réseau silencieuse (prédictions en p. 15).

Protocole :
Retour au snapshot, agent Active, chrony "^* 10.10.10.10". Test de nft avant l'essai (table inet test créée puis supprimée : OK) :
```
sudo nft add table inet test && sudo nft list tables && sudo nft delete table inet test
```
Trois fenêtres SSH : poste-01 (générateur), poste-01 (coupure), siem-01 (récupération d'archives.json à la fin). Le serveur n'est pas touché.

Fenêtre 2 (poste-01), commande de coupure tapée sans appuyer sur Entrée :
```
R=E02-reseau-1min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; nft add table inet labo; nft add chain inet labo out '{ type filter hook output priority 0; }'; nft add rule inet labo out tcp dport 1514 drop; echo COUPURE EN COURS; sleep 60; date +%s.%N > $D/panne-fin.txt; nft delete table inet labo; echo PANNE TERMINEE"
```
Fenêtre 1 (poste-01), générateur lancé, puis Entrée tout de suite dans la fenêtre 2 :
```
R=E02-reseau-1min-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 480 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Si la coupure restait en place par erreur, elle se supprime avec `sudo nft delete table inet labo`. Vérification après l'essai : `sudo nft list tables` ne doit plus afficher la table labo.

Récupération, empreintes et comparaison comme pour E01 (p. 12), en ajoutant "Partial" au grep du journal de l'agent.

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000002131 seconds slow of NTP time, Stratum 11, RMS offset 0.000176026 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E02-reseau-1min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E02-reseau-1min-r1</summary>

```
bda6ec76ae172daf8ccd4aea711228062390660f608246df3bd1ece605d1142d  agent-ossec.log
3105b2a6ece2abb116cc571e36cd08caa5a48955859f3819308c924928b57748  app.log
8179d39f58ca329b9344760258e66f426421f7873f839d48ca14c3a7f717bc44  archives.json
7cf449eeea08a1a00135326d3a1f3cbb296874aa2f0760294e5719dcd0c90e8e  chrony.txt
9df82c3497b1438d0cacea398738882704a14a73ee36f0a943d3b417b89389c2  debut.txt
e5f65da9c6dd3e8d00939c503f0c4f939c2fd052532e05d8c57819189b397d5d  panne-debut.txt
416921781ca125c6c3605c8231feb7e879e3e985107a26afd739aac0af3d3be6  panne-fin.txt
```

</details>

Sortie de compare.py :
```
RUN=E02-reseau-1min-r1
écrites            : 9600
reçues (distinctes): 8869
perdues            : 731
   SEQ 2215 à 2945 (731 lignes), écrites entre 1796198746.6 et 1796198783.1 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.1 s, max 26.4 s
lignes avec un écart > 5 s : 448
```

Heures (heure de Paris) :

| Événement | Heure |
|---|---|
| début du générateur | 09:03:55.868 |
| début de la coupure (règle nft ajoutée) | 09:05:47.847 |
| fin de la coupure (table nft supprimée) | 09:06:47.865 |
| première ligne perdue (SEQ 2215) | 09:05:46.6 |
| dernière ligne perdue (SEQ 2945) | 09:06:23.1 |

Journal de l'agent pendant l'essai (les lignes du 01/12 sont d'avant le snapshot) :
```
2026/12/02 08:59:42 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 09:06:47 wazuh-agentd: WARNING: Partial write to server: message framing may be corrupted, reconnecting.
2026/12/02 09:06:48 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 09:06:48 wazuh-agentd: INFO: Trying to connect to server ([10.10.10.10]:1514/tcp).
2026/12/02 09:06:48 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 09:06:48 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations :
- Pendant toute la minute de coupure, l'agent n'a rien écrit dans son journal : pas de "Lost connection", pas de "Server unavailable", pas de "Process locked", pas de "message queue is full".
- Il ne réagit qu'à 09:06:47, la seconde où le réseau revient : "Partial write to server ... reconnecting", puis perte de connexion et reconnexion dans la même seconde (09:06:48).
- 731 lignes perdues, un seul bloc : écrites entre 1,2 s avant le début de la coupure et 35,3 s après.
- Les lignes écrites pendant la fin de la coupure (de 09:06:23 à 09:06:47, environ 25 s, environ 490 lignes) ne sont pas perdues : elles arrivent en retard (448 lignes avec un écart > 5 s, max 26,4 s).
- Aucun doublon.
- Panne démarrée 112 s après le générateur.

Pour comprendre :
Quand un programme envoie des données sur le réseau, le système ne les envoie pas directement. Il les met dans un tampon d'envoi (le « Send-Q ») et les garde jusqu'à ce que le serveur confirme les avoir reçues. Pour l'agent, une fois les données déposées dans ce tampon, elles sont « envoyées ». Si le serveur ne répond plus, le tampon se remplit. Et si la connexion est abandonnée, son contenu est jeté avec elle. Comparaison : c'est comme déposer des lettres dans une boîte aux lettres que plus personne ne relève ; si on enlève la boîte, les lettres partent avec.

Interprétation :
- Mes prédictions de p. 15 sont fausses toutes les deux : TCP n'a pas tout renvoyé (731 perdues) et l'agent n'a pas réagi entre 20 et 60 s (il n'a réagi qu'au retour du réseau).
- H1 (0 perte prévue) est encore réfutée, mais pour une autre raison qu'en E01 : ici les pertes ne viennent pas d'une file pleine.
- Les lignes perdues sont celles envoyées au début de la coupure, avec environ 1 s de décalage (le temps normal d'acheminement, médiane 1,1 s) : les dernières lignes écrites avant la coupure partaient au moment où elle a commencé.
- Mon explication, à vérifier : l'agent a continué d'écrire dans la connexion TCP. Le système a gardé ces données dans le tampon d'envoi de la connexion tant qu'il y avait de la place (environ 36 s de lignes). Une fois ce tampon plein, l'agent n'a plus pu écrire et a gardé les lignes suivantes chez lui (dans son client_buffer, 5 000 places). Au retour du réseau, il a détecté l'écriture partielle et ouvert une nouvelle connexion : ce qui était dans le tampon de l'ancienne connexion a été perdu, ce qui était chez lui a été envoyé.
- Si c'est juste, le client_buffer joue ici un rôle, contrairement à E01 où l'agent était bloqué.
- Pour H4 : l'écart maximal (26,4 s) correspond aux lignes gardées pendant la fin de la coupure, horodatées à leur réception.

Prochaine étape :
E02 avec 2 min, en ajoutant une mesure pour tester mon explication : relever toutes les 5 s la file d'envoi de la connexion TCP (Send-Q, avec ss) pendant l'essai.
Prédictions si mon explication est juste (environ 2 400 lignes écrites pendant la coupure) :
- pertes à peu près égales à celles de 1 min (environ 730), puisque la taille du tampon TCP ne dépend pas de la durée
- le reste (environ 1 670 lignes) gardé par l'agent et arrivé en retard, jusqu'à environ 2 min
- Send-Q qui monte au début de la coupure puis reste bloqué à une valeur fixe
Si les pertes sont proportionnelles à la durée (environ 1 460 pour 2 min), mon explication est fausse.

Visa encadrant :            Date :

---

## [p. 17] 2026-12-02 - E02 : réseau coupé 2 min (r1), mesure du tampon TCP

> **En bref :** réseau coupé 2 min, avec un relevé du tampon TCP toutes les 5 s. On voit le tampon se remplir puis se bloquer, et les lignes perdues au début correspondent à ce qu'il contenait. Ensuite, une fois que l'agent a abandonné la connexion, on retrouve le mécanisme de E01.

Objectif :
Tester l'explication de p. 16 (tampon d'envoi TCP perdu à la reconnexion) avec une coupure de 2 min, et mesurer ce tampon.

Prédictions (écrites p. 16, avant l'essai) :
pertes à peu près égales à celles de 1 min (environ 730) ; Send-Q qui monte au début de la coupure puis reste bloqué. Si les pertes doublent (environ 1 460), l'explication est fausse.

Protocole :
Comme p. 16, avec R=E02-reseau-2min-r1, 120 s de coupure (sleep 120 dans la commande de la fenêtre 2), un générateur de 540 s (timeout -s INT 540), et une mesure ajoutée dans une 4e fenêtre SSH sur poste-01, lancée juste avant le générateur :
```
R=E02-reseau-2min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R
for i in $(seq 1 110); do echo "--- $(date +%H:%M:%S)"; ss -tn dst 10.10.10.10:1514; sleep 5; done | tee $D/ss.txt
```
Pour comprendre :
ss est la commande qui affiche les connexions réseau d'une machine. La colonne Send-Q donne le nombre d'octets en attente dans le tampon d'envoi (dans nos mesures, environ 190 octets par ligne de log envoyée). L'état ESTAB veut dire que la connexion est établie, SYN-SENT que l'agent essaie d'en ouvrir une nouvelle sans obtenir de réponse, FIN-WAIT-1 qu'une connexion est en train d'être fermée.

Écart au protocole v1 : cette mesure n'était pas prévue, je l'ajoute pour tester l'explication de p. 16. Elle ne change rien à l'agent.
Ma première commande de résumé de ss.txt lisait la mauvaise colonne (Recv-Q au lieu de Send-Q). Les données brutes sont bonnes ; le tableau ci-dessous est relu avec :
```
awk '/^---/{t=$2} /1514/{print t, $1, "Send-Q=" $3}' ss.txt
```

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000007824 seconds fast of NTP time, Stratum 11, RMS offset 0.000010765 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E02-reseau-2min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt, ss.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E02-reseau-2min-r1</summary>

```
21e4c94aa1d36ecfe1338794e6c1e743087f654f25f10441f2176a1da8ecae17  agent-ossec.log
e486df0a55669d2abc2f9252d813210fc8639f8ffc793eeee813a83a40d33a72  app.log
c6b92c6a4f1ef61f262acb1ea9cf3972411bfb997411233e1f4050bf39863c7d  archives.json
332b9a5aea8a7ebcdf23e639c293ec4e228d1f37a2e420446e1d7b0a4d0dc9a8  chrony.txt
8643d60fec218ee899dcf5737529d9890171b6691fd5ae7d6d92e39f07a565f6  debut.txt
6d86c29f454294b42e13dfe93c7bfbcbc241d38f0b93de4d9ee17b38e4be8626  panne-debut.txt
9d44a16e9e6e5152a1372eb46a09a430a9ffed2fa225e5424733432fca932735  panne-fin.txt
8ca4cfdc81e9779e1397eb260136b21df3d5d096e4516badddd24e35fa5623ad  ss.txt
```

</details>

<details><summary>Relevé complet de ss.txt (E02-reseau-2min-r1) : heure, état de la connexion, Send-Q en octets</summary>

```
09:33:28 ESTAB Send-Q=0
09:33:33 ESTAB Send-Q=0
09:33:38 ESTAB Send-Q=0
09:33:43 ESTAB Send-Q=0
09:33:48 ESTAB Send-Q=0
09:33:53 ESTAB Send-Q=0
09:33:58 ESTAB Send-Q=0
09:34:03 ESTAB Send-Q=0
09:34:08 ESTAB Send-Q=0
09:34:13 ESTAB Send-Q=0
09:34:18 ESTAB Send-Q=0
09:34:23 ESTAB Send-Q=0
09:34:28 ESTAB Send-Q=0
09:34:33 ESTAB Send-Q=0
09:34:38 ESTAB Send-Q=0
09:34:43 ESTAB Send-Q=0
09:34:48 ESTAB Send-Q=0
09:34:53 ESTAB Send-Q=0
09:34:58 ESTAB Send-Q=0
09:35:04 ESTAB Send-Q=0
09:35:09 ESTAB Send-Q=0
09:35:14 ESTAB Send-Q=0
09:35:19 ESTAB Send-Q=0
09:35:24 ESTAB Send-Q=0
09:35:29 ESTAB Send-Q=8076
09:35:34 ESTAB Send-Q=30380
09:35:39 ESTAB Send-Q=45562
09:35:44 ESTAB Send-Q=68122
09:35:49 ESTAB Send-Q=83066
09:35:54 ESTAB Send-Q=105594
09:35:59 ESTAB Send-Q=120968
09:36:04 ESTAB Send-Q=137560
09:36:09 ESTAB Send-Q=137560
09:36:14 ESTAB Send-Q=137560
09:36:19 ESTAB Send-Q=137560
09:36:24 ESTAB Send-Q=137560
09:36:29 SYN-SENT Send-Q=1
09:36:34 SYN-SENT Send-Q=1
09:36:39 SYN-SENT Send-Q=1
09:36:44 SYN-SENT Send-Q=1
09:36:49 SYN-SENT Send-Q=1
09:36:54 SYN-SENT Send-Q=1
09:36:59 SYN-SENT Send-Q=1
09:37:04 SYN-SENT Send-Q=1
09:37:09 SYN-SENT Send-Q=1
09:37:14 SYN-SENT Send-Q=1
09:37:19 SYN-SENT Send-Q=1
09:37:24 SYN-SENT Send-Q=1
09:37:29 SYN-SENT Send-Q=1
09:37:34 SYN-SENT Send-Q=1
09:37:39 ESTAB Send-Q=1006
09:37:44 ESTAB Send-Q=0
09:37:49 ESTAB Send-Q=0
09:37:54 ESTAB Send-Q=0
09:37:59 ESTAB Send-Q=0
09:38:04 ESTAB Send-Q=0
09:38:09 ESTAB Send-Q=0
09:38:14 ESTAB Send-Q=0
09:38:19 ESTAB Send-Q=0
09:38:24 ESTAB Send-Q=0
09:38:29 ESTAB Send-Q=0
09:38:34 ESTAB Send-Q=0
09:38:39 ESTAB Send-Q=0
09:38:44 ESTAB Send-Q=0
09:38:49 ESTAB Send-Q=0
09:38:54 ESTAB Send-Q=0
09:38:59 ESTAB Send-Q=0
09:39:04 ESTAB Send-Q=0
09:39:09 ESTAB Send-Q=0
09:39:14 ESTAB Send-Q=0
09:39:19 ESTAB Send-Q=0
09:39:24 ESTAB Send-Q=0
09:39:29 ESTAB Send-Q=0
09:39:34 ESTAB Send-Q=0
09:39:39 ESTAB Send-Q=0
09:39:44 ESTAB Send-Q=0
09:39:49 ESTAB Send-Q=0
09:39:54 ESTAB Send-Q=0
09:39:59 ESTAB Send-Q=0
09:40:04 ESTAB Send-Q=0
09:40:09 ESTAB Send-Q=0
09:40:14 ESTAB Send-Q=0
09:40:19 ESTAB Send-Q=0
09:40:24 ESTAB Send-Q=0
09:40:29 ESTAB Send-Q=0
09:40:34 ESTAB Send-Q=0
09:40:39 ESTAB Send-Q=0
09:40:44 ESTAB Send-Q=0
09:40:49 ESTAB Send-Q=0
09:40:54 ESTAB Send-Q=0
09:40:59 ESTAB Send-Q=190
09:41:04 ESTAB Send-Q=0
09:41:09 ESTAB Send-Q=0
09:41:14 ESTAB Send-Q=0
09:41:19 ESTAB Send-Q=0
09:41:24 ESTAB Send-Q=0
09:41:30 ESTAB Send-Q=0
09:41:35 ESTAB Send-Q=0
09:41:40 ESTAB Send-Q=0
09:41:45 ESTAB Send-Q=0
09:41:50 ESTAB Send-Q=0
09:41:55 ESTAB Send-Q=0
09:42:00 ESTAB Send-Q=0
09:42:05 ESTAB Send-Q=0
09:42:10 ESTAB Send-Q=0
09:42:15 ESTAB Send-Q=0
09:42:20 ESTAB Send-Q=0
09:42:25 ESTAB Send-Q=0
09:42:30 ESTAB Send-Q=0
09:42:35 ESTAB Send-Q=0
```

</details>

Sortie de compare.py :
```
RUN=E02-reseau-2min-r1
écrites            : 10800
reçues (distinctes): 9731
perdues            : 1069
   SEQ 2274 à 3003 (730 lignes), écrites entre 1796200525.8 et 1796200562.3 (epoch)
   SEQ 4536 à 4874 (339 lignes), écrites entre 1796200638.9 et 1796200655.8 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 96.7 s
lignes avec un écart > 5 s : 1564
```

Chronologie (heure de Paris) :

| Heure | Source | Événement |
|---|---|---|
| 09:33:32.143 | debut.txt | début du générateur |
| 09:35:24 | ss.txt | connexion établie, Send-Q = 0 |
| 09:35:25.8 | compare.py | première ligne perdue du bloc 1 (SEQ 2274) |
| 09:35:26.178 | panne-debut.txt | début de la coupure (règle nft) |
| 09:35:29 à 09:36:04 | ss.txt | Send-Q monte : 8 076, 30 380, 45 562, 68 122, 83 066, 105 594, 120 968, 137 560 octets |
| 09:36:02.3 | compare.py | dernière ligne perdue du bloc 1 (SEQ 3003) |
| 09:36:04 à 09:36:24 | ss.txt | Send-Q bloqué à 137 560 octets |
| 09:36:27 | journal agent | "Partial write to server: message framing may be corrupted, reconnecting." |
| 09:36:28 | journal agent | "Lost connection with manager. Setting lock." puis "Trying to connect" |
| 09:36:29 à 09:37:34 | ss.txt | nouvelle connexion en SYN-SENT (pas de réponse du serveur) |
| 09:37:18.9 | compare.py | première ligne perdue du bloc 2 (SEQ 4536) |
| 09:37:19 | journal agent | "Target 'agent' message queue is full (1024)" |
| 09:37:26.201 | panne-fin.txt | fin de la coupure (table nft supprimée) |
| 09:37:35.8 | compare.py | dernière ligne perdue du bloc 2 (SEQ 4874) |
| 09:37:36 | journal agent | "Connected to the server", "Releasing lock" |
| 09:37:39 | ss.txt | connexion établie, Send-Q = 1 006 puis 0 |

Observations :
- Bloc 1 : 730 lignes perdues, écrites de 0,4 s avant la coupure à 36,1 s après. C'est presque exactement le bloc perdu à 1 min (731 lignes, p. 16).
- Pendant ces 36 s, le Send-Q monte de 0 à 137 560 octets, puis reste bloqué. Le moment où il se bloque (09:36:04) correspond à la fin du bloc 1 (dernière ligne perdue écrite à 09:36:02, environ 1 s d'acheminement).
- 137 560 octets pour 730 lignes, soit environ 188 octets par ligne envoyée.
- L'agent réagit à 09:36:27, environ 61 s après le début de la coupure, alors que le réseau est encore coupé.
- Ensuite il est bloqué comme en E01 : file du logcollector pleine 51 s après le blocage, puis bloc 2 de 339 lignes perdues jusqu'à la reconnexion (10 s après la fin de la coupure).
- Les lignes écrites entre 36 s et 61 s de coupure (environ 500) ne sont pas perdues : elles arrivent en retard, comme celles gardées pendant le blocage (1 564 lignes avec un écart > 5 s, max 96,7 s).
- Aucun doublon.

Interprétation :
- L'explication de p. 16 est confirmée pour le début de la coupure : l'agent écrit dans la connexion TCP, le système garde ces données dans le tampon d'envoi (Send-Q) jusqu'à environ 137 Ko, et ce contenu est perdu quand l'agent abandonne la connexion. La perte du début ne dépend pas de la durée (730 et 731 lignes).
- Correction de p. 16 : j'avais écrit que l'agent ne réagissait qu'au retour du réseau. En fait il réagit au bout d'environ 60 s, ce qui correspond à time-reconnect = 60 dans sa configuration. Dans l'essai de 1 min, ces 60 s tombaient au moment du retour du réseau.
- Entre le blocage du Send-Q et la réaction de l'agent, les lignes ne sont pas perdues : l'agent n'arrive plus à écrire dans la connexion et les garde de son côté.
- Après la réaction, c'est le même mécanisme que E01 : blocage, file de 1 024 lignes, puis pertes jusqu'à la reconnexion. Calcul : la file est pleine à 09:37:18.9, les pertes durent jusqu'à 09:37:35.8, soit 16,9 s × 20 = 338 lignes (339 observées).
- Ma prédiction (environ 730) était juste pour le bloc 1, mais je n'avais pas prévu le bloc 2.
- Pour une coupure réseau silencieuse, les pertes viennent donc de deux endroits : le tampon TCP au début (taille fixe), puis la file de 1 024 lignes si l'agent reste bloqué assez longtemps.
- H1 (0 perte prévue pour 2 min) est encore réfutée.

Prochaine étape :
E02 avec 6 min. Prédiction avec ce mécanisme : bloc 1 d'environ 730 lignes ; réaction de l'agent vers 61 s ; blocage jusqu'à environ 10 s après la fin de la coupure (environ 309 s, soit 6 180 lignes), donc environ 5 160 perdues au-delà de 1 024 ; total environ 5 900. Si le client_buffer de 5 000 était la limite (H1), on aurait environ 2 200 pertes.

Visa encadrant :            Date :

---

## [p. 18] 2026-12-02 - E02 : réseau coupé 6 min (r1) et bilan de la série E02

> **En bref :** réseau coupé 6 min : 5 711 lignes perdues en deux blocs. Bilan de E02 et comparaison avec E01 : une coupure réseau silencieuse fait perdre, en plus, ce qui était dans le tampon TCP au début.

Objectif :
Dernière durée de la série E02.

Prédictions (écrites p. 17, avant l'essai) :
environ 5 900 pertes avec le mécanisme de p. 17 (bloc 1 d'environ 730 + environ 5 160 après blocage). Environ 2 200 si le client_buffer de 5 000 était la limite (H1).

Protocole :
Comme p. 17 (4 fenêtres SSH, mesure ss toutes les 5 s), avec R=E02-reseau-6min-r1, 360 s de coupure (sleep 360), un générateur de 780 s (timeout -s INT 780) et 160 mesures ss (seq 1 160).

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000000001 seconds slow of NTP time, Stratum 11, RMS offset 0.800656438 seconds. Le RMS offset de 0,8 s est une moyenne qui inclut la correction de l'horloge faite au démarrage après le retour au snapshot ; au moment de l'essai, le décalage était de 1 ns.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E02-reseau-6min-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt, ss.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E02-reseau-6min-r1</summary>

```
376a25fc358164f87938f4cc8f7a986570585cdb903c89b0bdd0f6a71c7c77e7  agent-ossec.log
4062fe8cfef681d804c45c98d76235ebba82767a8cd6142e58d99e7904771c11  app.log
519bc0438a466840a470627a371d5b8aab937f8dfe3c72e05e555af7b79f21d8  archives.json
344fce84eb82bd9763c6d039ebb350bc009bbe5a6c7a5d84876732249ec89b03  chrony.txt
f6123d62c574d500b91f0446031f22f184bbf06fe83ab67500f34ab262756d6c  debut.txt
a9ae8195d48b18ff37999ca64248fdc1b0715dc308cee015879735dc66dd1f3e  panne-debut.txt
d85da4a9fc85cf96638f106be9dee6f2114be78511536dce19cda32330d184bf  panne-fin.txt
ee27e0b6d72acc0bb9f3c1095cb2a9faa097d2a85b19c34b12c1acb2e8922bd8  ss.txt
```

</details>

<details><summary>Relevé complet de ss.txt (E02-reseau-6min-r1) : heure, état de la connexion, Send-Q en octets</summary>

```
10:00:20 ESTAB Send-Q=0
10:00:25 ESTAB Send-Q=0
10:00:30 ESTAB Send-Q=0
10:00:35 ESTAB Send-Q=0
10:00:40 ESTAB Send-Q=0
10:00:45 ESTAB Send-Q=0
10:00:50 ESTAB Send-Q=0
10:00:55 ESTAB Send-Q=0
10:01:00 ESTAB Send-Q=0
10:01:05 ESTAB Send-Q=0
10:01:10 ESTAB Send-Q=0
10:01:15 ESTAB Send-Q=0
10:01:20 ESTAB Send-Q=0
10:01:25 ESTAB Send-Q=0
10:01:30 ESTAB Send-Q=0
10:01:35 ESTAB Send-Q=0
10:01:40 ESTAB Send-Q=0
10:01:45 ESTAB Send-Q=0
10:01:50 ESTAB Send-Q=0
10:01:55 ESTAB Send-Q=0
10:02:00 ESTAB Send-Q=0
10:02:05 ESTAB Send-Q=0
10:02:10 ESTAB Send-Q=0
10:02:15 ESTAB Send-Q=0
10:02:20 ESTAB Send-Q=7758
10:02:25 ESTAB Send-Q=29790
10:02:30 ESTAB Send-Q=44414
10:02:35 ESTAB Send-Q=67144
10:02:40 ESTAB Send-Q=82326
10:02:45 ESTAB Send-Q=91224
10:02:50 ESTAB Send-Q=91224
10:02:55 ESTAB Send-Q=91224
10:03:00 ESTAB Send-Q=91224
10:03:05 ESTAB Send-Q=91224
10:03:10 ESTAB Send-Q=91224
10:03:15 FIN-WAIT-1 Send-Q=91225
10:03:15 SYN-SENT Send-Q=1
10:03:20 SYN-SENT Send-Q=1
10:03:25 SYN-SENT Send-Q=1
10:03:30 SYN-SENT Send-Q=1
10:03:35 SYN-SENT Send-Q=1
10:03:40 SYN-SENT Send-Q=1
10:03:45 SYN-SENT Send-Q=1
10:03:50 SYN-SENT Send-Q=1
10:03:55 SYN-SENT Send-Q=1
10:04:00 SYN-SENT Send-Q=1
10:04:05 SYN-SENT Send-Q=1
10:04:10 SYN-SENT Send-Q=1
10:04:15 SYN-SENT Send-Q=1
10:04:20 SYN-SENT Send-Q=1
10:04:25 SYN-SENT Send-Q=1
10:04:30 SYN-SENT Send-Q=1
10:04:35 SYN-SENT Send-Q=1
10:04:40 SYN-SENT Send-Q=1
10:04:45 SYN-SENT Send-Q=1
10:04:50 SYN-SENT Send-Q=1
10:04:55 SYN-SENT Send-Q=1
10:05:00 SYN-SENT Send-Q=1
10:05:05 SYN-SENT Send-Q=1
10:05:10 SYN-SENT Send-Q=1
10:05:15 SYN-SENT Send-Q=1
10:05:20 SYN-SENT Send-Q=1
10:05:25 SYN-SENT Send-Q=1
10:05:40 SYN-SENT Send-Q=1
10:05:45 SYN-SENT Send-Q=1
10:05:50 SYN-SENT Send-Q=1
10:05:55 SYN-SENT Send-Q=1
10:06:00 SYN-SENT Send-Q=1
10:06:05 SYN-SENT Send-Q=1
10:06:10 SYN-SENT Send-Q=1
10:06:15 SYN-SENT Send-Q=1
10:06:20 SYN-SENT Send-Q=1
10:06:25 SYN-SENT Send-Q=1
10:06:31 SYN-SENT Send-Q=1
10:06:36 SYN-SENT Send-Q=1
10:06:41 SYN-SENT Send-Q=1
10:06:46 SYN-SENT Send-Q=1
10:06:51 SYN-SENT Send-Q=1
10:06:56 SYN-SENT Send-Q=1
10:07:01 SYN-SENT Send-Q=1
10:07:06 SYN-SENT Send-Q=1
10:07:11 SYN-SENT Send-Q=1
10:07:16 SYN-SENT Send-Q=1
10:07:21 SYN-SENT Send-Q=1
10:07:26 SYN-SENT Send-Q=1
10:07:31 SYN-SENT Send-Q=1
10:07:36 SYN-SENT Send-Q=1
10:07:41 SYN-SENT Send-Q=1
10:07:46 SYN-SENT Send-Q=1
10:07:51 SYN-SENT Send-Q=1
10:08:06 SYN-SENT Send-Q=1
10:08:11 SYN-SENT Send-Q=1
10:08:16 SYN-SENT Send-Q=1
10:08:21 SYN-SENT Send-Q=1
10:08:26 ESTAB Send-Q=594
10:08:31 ESTAB Send-Q=0
10:08:36 ESTAB Send-Q=0
10:08:41 ESTAB Send-Q=0
10:08:46 ESTAB Send-Q=0
10:08:51 ESTAB Send-Q=0
10:08:56 ESTAB Send-Q=0
10:09:01 ESTAB Send-Q=0
10:09:06 ESTAB Send-Q=0
10:09:11 ESTAB Send-Q=0
10:09:16 ESTAB Send-Q=0
10:09:21 ESTAB Send-Q=0
10:09:26 ESTAB Send-Q=0
10:09:31 ESTAB Send-Q=0
10:09:36 ESTAB Send-Q=0
10:09:41 ESTAB Send-Q=0
10:09:46 ESTAB Send-Q=0
10:09:51 ESTAB Send-Q=0
10:09:56 ESTAB Send-Q=0
10:10:01 ESTAB Send-Q=0
10:10:06 ESTAB Send-Q=0
10:10:11 ESTAB Send-Q=0
10:10:16 ESTAB Send-Q=0
10:10:21 ESTAB Send-Q=0
10:10:26 ESTAB Send-Q=0
10:10:31 ESTAB Send-Q=0
10:10:36 ESTAB Send-Q=0
10:10:41 ESTAB Send-Q=0
10:10:46 ESTAB Send-Q=0
10:10:51 ESTAB Send-Q=0
10:10:56 ESTAB Send-Q=0
10:11:01 ESTAB Send-Q=0
10:11:06 ESTAB Send-Q=0
10:11:11 ESTAB Send-Q=0
10:11:16 ESTAB Send-Q=0
10:11:21 ESTAB Send-Q=0
10:11:26 ESTAB Send-Q=0
10:11:31 ESTAB Send-Q=0
10:11:36 ESTAB Send-Q=0
10:11:41 ESTAB Send-Q=0
10:11:46 ESTAB Send-Q=0
10:11:51 ESTAB Send-Q=0
10:11:56 ESTAB Send-Q=0
10:12:01 ESTAB Send-Q=0
10:12:06 ESTAB Send-Q=0
10:12:11 ESTAB Send-Q=0
10:12:16 ESTAB Send-Q=0
10:12:21 ESTAB Send-Q=0
10:12:26 ESTAB Send-Q=0
10:12:31 ESTAB Send-Q=0
10:12:36 ESTAB Send-Q=0
10:12:41 ESTAB Send-Q=0
10:12:46 ESTAB Send-Q=0
10:12:51 ESTAB Send-Q=0
10:12:56 ESTAB Send-Q=0
10:13:01 ESTAB Send-Q=0
10:13:06 ESTAB Send-Q=0
10:13:11 ESTAB Send-Q=0
10:13:17 ESTAB Send-Q=0
10:13:22 ESTAB Send-Q=0
10:13:27 ESTAB Send-Q=0
10:13:32 ESTAB Send-Q=0
10:13:37 ESTAB Send-Q=0
```

</details>

Sortie de compare.py :
```
RUN=E02-reseau-6min-r1
écrites            : 15600
reçues (distinctes): 9889
perdues            : 5711
   SEQ 2276 à 2764 (489 lignes), écrites entre 1796202137.2 et 1796202161.6 (epoch)
   SEQ 4376 à 9597 (5222 lignes), écrites entre 1796202242.2 et 1796202503.3 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.2 s, max 343.6 s
lignes avec un écart > 5 s : 1620
```

Chronologie (heure de Paris, temps relatif au début de la coupure) :

| Heure | Relatif | Source | Événement |
|---|---|---|---|
| 10:00:23.428 | -113,9 s | debut.txt | début du générateur |
| 10:02:17.2 | -0,1 s | compare.py | première ligne perdue du bloc 1 (SEQ 2276) |
| 10:02:17.334 | 0 | panne-debut.txt | début de la coupure |
| 10:02:20 à 10:02:45 | | ss.txt | Send-Q monte : 7 758, 29 790, 44 414, 67 144, 82 326, 91 224 octets |
| 10:02:41.6 | +24,3 s | compare.py | dernière ligne perdue du bloc 1 (SEQ 2764) |
| 10:02:45 à 10:03:10 | | ss.txt | Send-Q bloqué à 91 224 octets |
| 10:03:13 | +55,7 s | journal agent | "Partial write to server ... reconnecting" |
| 10:03:14 | +56,7 s | journal agent | "Lost connection with manager. Setting lock." |
| 10:03:15 | | ss.txt | ancienne connexion en FIN-WAIT-1 (Send-Q 91 225), nouvelle en SYN-SENT |
| 10:04:02.2 | +104,9 s | compare.py | première ligne perdue du bloc 2 (SEQ 4376) |
| 10:04:03 | | journal agent | "Target 'agent' message queue is full (1024)" |
| 10:08:17.368 | +360,0 s | panne-fin.txt | fin de la coupure |
| 10:08:23 | +365,7 s | journal agent | "Connected to the server", "Releasing lock" |
| 10:08:23.3 | +366,0 s | compare.py | dernière ligne perdue du bloc 2 (SEQ 9597) |
| 10:08:26 | | ss.txt | connexion établie, Send-Q 594 puis 0 |

Observations :
- Bloc 1 : 489 lignes (24,3 s de lignes), contre 730 et 731 dans les deux essais précédents.
- Le Send-Q plafonne cette fois à 91 224 octets, contre 137 560 en p. 17. 91 224 / 489 = 187 octets par ligne, comme en p. 17 (188).
- L'agent abandonne la connexion à 55,7 s, contre environ 61 s en p. 17 et 60 s en p. 16.
- Bloc 2 : 5 222 lignes. Blocage de 10:03:14 à 10:08:25 (déblocage du logcollector), soit 311 s, 6 220 lignes ; 6 220 - 1 024 = 5 196 prévues.
- Les tentatives de reconnexion sont espacées pendant la coupure (10:03:14, 10:05:40, 10:08:03), reconnexion 6 s après la fin.
- 1 620 lignes arrivées avec plus de 5 s de retard, jusqu'à 343,6 s. Aucun doublon.

Interprétation :
- Total 5 711, proche de la prédiction (environ 5 900) et loin de H1 (environ 2 200). La différence vient surtout du bloc 1, plus petit que prévu.
- J'avais écrit en p. 17 que la perte du début ne dépendait pas de la durée. C'est vrai, mais elle n'est pas fixe pour autant : elle dépend de la taille atteinte par le tampon d'envoi TCP, qui a varié entre les essais (137 560 puis 91 224 octets). Le nombre de lignes perdues au début suit exactement cette taille (environ 187 octets par ligne). Je pense que c'est le système qui ajuste ce tampon tout seul, je ne l'ai pas vérifié.
- Le moment où l'agent abandonne varie aussi un peu (56 à 61 s), toujours autour de time-reconnect = 60 s.
- Le bloc 2 suit le même calcul qu'en E01 : débit × durée du blocage - 1 024.

Bilan de la série E02 (réseau coupé en silence, 20 lignes/s, un essai par durée) :

| Coupure | Réaction de l'agent | Send-Q max | Bloc 1 (tampon TCP) | Bloc 2 (après blocage) | Total | Prévu H1 (5 000) | Écart max |
|---|---|---|---|---|---|---|---|
| 1 min | 60 s (fin de coupure) | non mesuré | 731 | 0 | 731 | 0 | 26,4 s |
| 2 min | environ 61 s | 137 560 o | 730 | 339 | 1 069 | 0 | 96,7 s |
| 6 min | 55,7 s | 91 224 o | 489 | 5 222 | 5 711 | environ 2 200 | 343,6 s |

Comparaison avec E01 (serveur arrêté) :
- Quand le serveur est arrêté, l'agent le voit tout de suite et ne perd que ce qui dépasse la file de 1 024 lignes.
- Quand le réseau est coupé en silence, l'agent ne voit rien pendant environ 60 s : il perd en plus tout ce qui était parti dans le tampon TCP (de 489 à 731 lignes ici). Ce n'est pas toujours pire pour une même durée : à 1 min on perd plus (731 contre 593), mais à 6 min on perd moins (5 711 contre 6 379), parce que le blocage commence environ 56 s plus tard et que les lignes de cette période sont en partie gardées.
- Dans les deux cas, H1 est réfutée et l'écart maximal d'horodatage suit la durée de la coupure (H4).
- Limite : un essai par durée, et le bloc 1 varie d'un essai à l'autre. Les répétitions sont nécessaires pour en donner la dispersion.

Prochaine étape :
E03 : serveur arrêté 6 min, comme E01-stop-6min, mais avec client_buffer queue_size passé de 5 000 à 20 000 sur l'agent. Prédictions écrites avant l'essai :
- si le client_buffer est la limite (mécanisme de H1) : 0 perte, puisque environ 7 400 lignes < 20 000
- si c'est la file du logcollector (1 024) qui limite, comme le journal l'indique : même résultat qu'en E01-stop-6min, environ 6 400 pertes (débit × blocage - 1 024)

Visa encadrant :            Date :

---

## [p. 19] 2026-12-02 - E03 : serveur arrêté 6 min avec client_buffer à 20 000 (r1)

> **En bref :** on agrandit le client_buffer (la file de 5 000 dont parle la documentation) à 20 000, et on refait la panne de 6 min. On perd exactement autant : ce n'est donc pas cette file qui limite, mais celle de 1 024 lignes du logcollector.

Objectif :
Savoir d'où vient la limite d'environ 1 024 lignes observée en E01 et E02 : du client_buffer de l'agent (5 000 places, H1) ou de la file du logcollector (1 024, citée dans le journal). On refait E01-stop-6min (p. 14) en changeant une seule chose : le client_buffer passe de 5 000 à 20 000.

Prédictions (écrites p. 18, avant l'essai) :
- si le client_buffer est la limite (mécanisme de H1) : 0 perte, puisque environ 7 400 lignes < 20 000
- si c'est la file du logcollector (1 024) qui limite : même résultat qu'en E01-stop-6min, environ 6 400 pertes (débit × blocage - 1 024)

Protocole :
Retour au snapshot temoin-2026-12-01, démarrage de siem-01 puis poste-01, agent Active, chronyc sources "^* 10.10.10.10". Ensuite, sur poste-01, modification du client_buffer (à refaire après chaque retour au snapshot, le snapshot a toujours 5 000) :
```
R=E03-buffer20000-6min-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo sed -i 's#<queue_size>5000</queue_size>#<queue_size>20000</queue_size>#' /var/ossec/etc/ossec.conf
sudo grep -n "queue_size" /var/ossec/etc/ossec.conf
sudo systemctl restart wazuh-agent
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
chronyc sources
```
Le grep affiche une seule ligne : `29:    <queue_size>20000</queue_size>`. chronyc sources affiche `^* 10.10.10.10` (stratum 10, dernier écart +100 ns).

Puis exactement le même déroulé qu'en E01-stop-6min (p. 12 et 14) :
```
# siem-01, tapé sans Entrée
R=E03-buffer20000-6min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 360; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# poste-01, puis Entrée tout de suite sur siem-01
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 780 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
# 2 min après la fin, siem-01
sudo cp /var/ossec/logs/archives/archives.json $D/
# poste-01
cd $D
cp /var/log/testgen/app.log .
sudo cp /var/ossec/logs/ossec.log agent-ossec.log && sudo chown labo agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log | tee resultat.txt
cat debut.txt panne-debut.txt panne-fin.txt
grep -E "Lost|lock|Connected|unavailable|queue|buffer|Partial" agent-ossec.log | tail -15
```
Message de fin du générateur : "RUN=E03-buffer20000-6min-r1 : dernier SEQ écrit = 15600".

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000002735 seconds fast of NTP time, Stratum 11, RMS offset 0.000074365 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E03-buffer20000-6min-r1/ (app.log, archives.json, agent-ossec.log, poste-01-ossec.conf, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E03-buffer20000-6min-r1</summary>

```
629f80822f8727e4597141112181340eed083bc6167f302bd5122471149ce1fa  agent-ossec.log
e251aa9aaba87d941308fcc21e173d5990df15bff58ae739baab2491277c73f5  app.log
9bf552afca657e7853189a023d89c1ef84c265f6596d950a5a2bdc73d0adc850  archives.json
1496eb91b772f227d37ef84c7fdcfb62b46ab15e219463d9758b27c37aa166a1  chrony.txt
737ba46a9c12283616ca31d7565e6cf4c9021a83a233ddd07d70a21350aa3d72  debut.txt
21b74c0d04f2f3f61af4699c75e63575f09dfe91414d7d02711cc6b40eea8df2  panne-debut.txt
7de1ab3663d26cfb5da13f90c2c8b783b0e7671329bbc3c3e1c7c752fae3c381  panne-fin.txt
8c164e4b99f90011812c08ca5f81460191eca6a2c3541ebea6c0e7cd5a03ad24  poste-01-ossec.conf
```

</details>

Sortie de compare.py :
```
RUN=E03-buffer20000-6min-r1
écrites            : 15600
reçues (distinctes): 9023
perdues            : 6577
   SEQ 3268 à 9844 (6577 lignes), écrites entre 1796204579.4 et 1796204908.2 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.2 s, max 382.0 s
lignes avec un écart > 5 s : 1032
```

Heures (heure de Paris) :

| Événement | Epoch | Heure |
|---|---|---|
| début du générateur (debut.txt) | 1796204416.067 | 10:40:16.067 |
| début de panne, arrêt du manager (panne-debut.txt) | 1796204528.924 | 10:42:08.924 |
| première ligne perdue (SEQ 3268) | 1796204579.4 | 10:42:59.4 |
| fin de panne, redémarrage demandé (panne-fin.txt) | 1796204891.388 | 10:48:11.388 |
| dernière ligne perdue (SEQ 9844) | 1796204908.2 | 10:48:28.2 |

Journal de l'agent (les lignes du 01/12 sont d'avant le snapshot ; 10:30:44 est le démarrage de la VM, 10:31:28 le redémarrage de l'agent après le changement de client_buffer) :
```
2026/12/02 10:30:44 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 10:30:46 wazuh-modulesd: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 10:30:48 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 10:31:28 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 10:42:09 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 10:42:10 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 10:43:00 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 10:46:30 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 10:48:29 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 10:48:29 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/02 10:48:30 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 10:48:30 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- 6 577 lignes perdues, un seul bloc continu (SEQ 3268 à 9844), aucun doublon.
- Même enchaînement qu'en E01 : "Lost connection" à la seconde de l'arrêt du manager (10:42:09), logcollector mis en pause une seconde après ("Process locked due to agent is offline"), file pleine (1024) 51 s plus tard (10:43:00).
- Les pertes commencent 50,5 s après le début de la panne (10:42:59.4), au remplissage de la file, et s'arrêtent à 10:48:28.2, juste avant la reconnexion (10:48:29).
- Le manager a mis environ 18 s à redémarrer (fin de panne 10:48:11, reconnexion 10:48:29). Blocage de l'agent : 10:42:09 à 10:48:29, soit 380 s.
- Aucun message sur le client_buffer dans le journal (ni "buffer full", ni alerte à 90 %).
- 1 032 lignes arrivées avec plus de 5 s de retard, jusqu'à 382 s. C'est le même nombre qu'en E01-stop-6min (1 034).
- La panne a démarré 113 s après le générateur, comme pour les essais précédents.

Interprétation :
- La prédiction "file du logcollector" est juste : 380 s × 20 = 7 600 lignes pendant le blocage, 7 600 - 1 024 = 6 576 prévues, 6 577 observées.
- La prédiction "client_buffer" (0 perte) est fausse. Avec 4 fois plus de place dans le client_buffer, on perd autant qu'en E01-stop-6min (6 379 pour 371 s de blocage, même formule). La différence entre les deux essais vient seulement de la durée du blocage (9 s de plus ici, soit environ 180 lignes).
- Le journal explique pourquoi : pendant la déconnexion, le logcollector est mis en pause ("Process locked"). Les lignes qu'il a déjà lues attendent dans sa propre file de 1 024 et n'arrivent jamais jusqu'au client_buffer. Le client_buffer ne sert donc pas de réserve quand le serveur est injoignable.
- H1 est réfutée une fois de plus, et cette fois on sait d'où vient la limite.
- Pour H4 : l'écart maximal (382 s) correspond encore à la durée du blocage.
- Un seul essai : à confirmer par les répétitions.

Recherche faite après l'essai :
Cette file de 1 024 se règle avec l'option interne `logcollector.queue_size`, à mettre dans /var/ossec/etc/local_internal_options.conf de l'agent (ce fichier n'est pas écrasé lors des mises à jour). D'après une réponse sur la liste Wazuh, les valeurs vont de 128 à 220 000 (https://groups.google.com/g/wazuh/c/gDpb8ias6FM, mai 2026). Une réponse plus ancienne de 2021 (https://groups.google.com/g/wazuh/c/Ws24UJcRvG4) montre le même message "queue is full (1024)" malgré un client_buffer à 100 000, ce qui va dans le même sens que notre résultat. Ce n'est pas la documentation officielle et je ne l'ai pas encore vérifié sur notre version.

Pour comprendre :
Les « options internes » sont des réglages avancés de l'agent qui ne sont pas dans ossec.conf. La documentation officielle en parle peu. local_internal_options.conf est le fichier prévu pour les modifier sans qu'une mise à jour de Wazuh les écrase. sed est une commande qui remplace un texte par un autre dans un fichier ; ici, elle change 5000 en 20000 sur la ligne queue_size.

Prochaine étape (ajout au protocole v1) :
E03b : même essai que E03 (client_buffer à 20 000, serveur arrêté 6 min), avec en plus `logcollector.queue_size=10000` sur l'agent. Prédictions écrites avant l'essai :
- si l'option est prise en compte et que c'est la seule limite : 0 perte, puisque environ 7 600 lignes pendant le blocage < 10 000 ; écart maximal autour de 380 s
- si on perd encore environ 6 500 lignes : l'option n'est pas prise en compte, ou il y a une autre limite
- au retour du serveur, environ 7 600 lignes repartent d'un coup alors que le client_buffer se vide à 500 par seconde : je regarderai dans le journal s'il y a un message de client_buffer plein ("full" ou "flood")

Visa encadrant :            Date :

---

## [p. 20] 2026-12-02 - E03b : serveur arrêté 6 min, file du logcollector à 10 000 (r1)

> **En bref :** on refait E03 en agrandissant la file du logcollector de 1 024 à 10 000 lignes. Résultat : 15 600 lignes écrites, 15 600 reçues, aucune perte et aucun doublon pour 6 min de panne. C'était bien cette file qui limitait. Les lignes gardées arrivent toutes, mais en retard, rangées à l'heure de leur réception.

Objectif :
Vérifier l'explication de p. 19 : si la limite vient de la file de 1 024 lignes du logcollector, l'agrandir doit supprimer les pertes. Ajout au protocole v1 : cet essai n'était pas prévu, il découle de E03.

Prédictions (écrites p. 19, avant l'essai) :
- si l'option est prise en compte et que c'est la seule limite : 0 perte, puisque environ 7 600 lignes pendant le blocage < 10 000 ; écart maximal autour de 380 s
- si on perd encore environ 6 500 lignes : l'option n'est pas prise en compte, ou il y a une autre limite
- au retour du serveur, je regarde s'il y a un message de client_buffer plein ("full" ou "flood"), puisque toutes les lignes gardées repartent d'un coup

Pour comprendre :
`logcollector.queue_size` est une « option interne » de l'agent : elle ne se règle pas dans ossec.conf mais dans /var/ossec/etc/local_internal_options.conf (p. 19). Elle fixe le nombre de lignes que le logcollector peut garder quand il ne peut plus les passer à agentd. On garde aussi le client_buffer à 20 000 comme en E03, pour que la seule différence avec E03 soit cette option.

Protocole :
Retour au snapshot temoin-2026-12-01, démarrage de siem-01 puis poste-01. Ensuite, sur poste-01 (à refaire après chaque retour au snapshot, le snapshot n'a aucun de ces réglages) :
```
R=E03b-lcq10000-buffer20000-6min-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo sed -i 's#<queue_size>5000</queue_size>#<queue_size>20000</queue_size>#' /var/ossec/etc/ossec.conf
echo "logcollector.queue_size=10000" | sudo tee -a /var/ossec/etc/local_internal_options.conf
sudo grep -n "queue_size" /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf
sudo systemctl restart wazuh-agent
sleep 10; sudo tail -5 /var/ossec/logs/ossec.log
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
sudo cp /var/ossec/etc/local_internal_options.conf $D/
```
Vérifications :
```
/var/ossec/etc/ossec.conf:29:    <queue_size>20000</queue_size>
/var/ossec/etc/local_internal_options.conf:10:logcollector.queue_size=10000
```
Les 5 dernières lignes du journal de l'agent après le redémarrage ne contiennent aucune erreur (fin des scans syscollector, SCA et rootcheck, "Monitoring journal entries").

Puis le même déroulé qu'en E03 (p. 19) : commande de panne de 360 s tapée sur siem-01, générateur de 780 s lancé sur poste-01, Entrée sur siem-01, attente, puis récupération :
```
# siem-01, tapé sans Entrée
R=E03b-lcq10000-buffer20000-6min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 360; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# poste-01, puis Entrée tout de suite sur siem-01
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 780 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
# 2 min après la fin, siem-01
sudo cp /var/ossec/logs/archives/archives.json $D/
# poste-01
cd $D
cp /var/log/testgen/app.log .
sudo cp /var/ossec/logs/ossec.log agent-ossec.log && sudo chown labo agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log | tee resultat.txt
cat debut.txt panne-debut.txt panne-fin.txt
grep -E "Lost|lock|Connected|queue|buffer|full|flood|Partial" agent-ossec.log | tail -20
cat SHA256SUMS; grep -E "Stratum|System time|RMS" chrony.txt
```
Message de fin du générateur : "RUN=E03b-lcq10000-buffer20000-6min-r1 : dernier SEQ écrit = 15600".

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000000184 seconds slow of NTP time, Stratum 11, RMS offset 0.000180857 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E03b-lcq10000-buffer20000-6min-r1/ (app.log, archives.json, agent-ossec.log, poste-01-ossec.conf, local_internal_options.conf, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E03b-lcq10000-buffer20000-6min-r1</summary>

```
629cca1493cdd49acc28aa48a2ba47de068802a346784ecb718f583551eaa7e0  agent-ossec.log
1c34ff871ded748d960d350d44e97f9210b60acb24ed8a7f25ac52c5c4cffbe8  app.log
b954d0c103e76324c04e9dd4540ffea6550ec007d8e498fca7e3ca8da3153a55  archives.json
41e99b337e0461590bad3cf23d400ff43ca63994d6c7c8a1ebe4d5eb7cd8e666  chrony.txt
cf6db4ce36c3f2217ed50d233cdffc6c4a38719161bc25221c9e184d5d65a7fe  debut.txt
780f7b0d084d512819378b14a41e06c2b39585e78eee49933fffaac5a4baa8f0  local_internal_options.conf
694abd2c9cd371a9ea3934c70f361b3c0d753faeb04295b61e427041e7dd5e97  panne-debut.txt
8174d4a42f3c5340267cec0ae9c88585da3ae9c1e5250b9898dcca23d542058d  panne-fin.txt
8c164e4b99f90011812c08ca5f81460191eca6a2c3541ebea6c0e7cd5a03ad24  poste-01-ossec.conf
```

</details>

L'empreinte de poste-01-ossec.conf est la même qu'en E03 (8c164e4b...) : la configuration de l'agent est identique, seule l'option interne change.

Sortie de compare.py :
```
RUN=E03b-lcq10000-buffer20000-6min-r1
écrites            : 15600
reçues (distinctes): 15600
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 2.0 s, max 372.0 s
lignes avec un écart > 5 s : 7669
```

Heures (heure de Paris) :

| Événement | Epoch | Heure |
|---|---|---|
| début du générateur (debut.txt) | 1796207121.506 | 11:25:21.506 |
| début de panne, arrêt du manager (panne-debut.txt) | 1796207235.290 | 11:27:15.290 |
| fin de panne, redémarrage demandé (panne-fin.txt) | 1796207596.587 | 11:33:16.587 |

Journal de l'agent (les lignes du 01/12 sont d'avant le snapshot ; 11:23:16 est le démarrage de la VM, 11:24:12 le redémarrage de l'agent après les changements) :
```
2026/12/02 11:23:16 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:24:12 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:27:15 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 11:27:16 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 11:29:14 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 11:33:25 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:33:25 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/02 11:33:26 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 11:33:29 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```
(le grep a aussi remonté des lignes « Monitoring full output of command », qui sortent seulement parce qu'elles contiennent le mot « full » : ce sont des commandes que l'agent surveille par défaut, sans rapport avec l'essai, je ne les recopie pas.)

Observations :
- 15 600 lignes écrites, 15 600 reçues : aucune perte, aucun doublon.
- Le logcollector est mis en pause comme en E01 et E03 ("Process locked" à 11:27:16), mais cette fois il n'y a **aucun** message "message queue is full". En E03, ce message arrivait 51 s après la perte de connexion.
- Aucun message de client_buffer plein ("full", "flood") au retour du serveur.
- Le manager a mis environ 8 s à redémarrer (fin de panne 11:33:16.6, reconnexion 11:33:25). Blocage de l'agent : 11:27:15 à 11:33:25, soit 370 s, environ 7 400 lignes écrites pendant ce temps.
- 7 669 lignes arrivées avec plus de 5 s de retard (contre environ 1 030 en E01-6min et E03), jusqu'à 372 s. La médiane passe de 1,2 s à 2,0 s parce qu'une bien plus grande part des lignes est arrivée en retard.
- La panne a démarré 114 s après le générateur, comme pour les essais précédents.

Interprétation :
- La prédiction est juste : 0 perte. Avec une file de 10 000 lignes, les 7 400 lignes du blocage ont toutes été gardées puis envoyées.
- Ça confirme l'explication de p. 19 : en E01 et E03, les pertes venaient de la file du logcollector, fixée à 1 024 par défaut. Elle se règle avec `logcollector.queue_size`, et l'option est bien prise en compte par l'agent 4.14.11 (absence du message "queue is full" et absence de pertes).
- Le mécanisme imaginé dans H1 (l'agent garde, puis jette au-delà d'une capacité) est donc juste. Ce qui était faux, c'est la file concernée : celle du logcollector (1 024) et pas le client_buffer (5 000). Avec cette correction, la formule devient : pertes ≈ max(0, débit × blocage - taille de la file du logcollector).
- Lignes en retard : environ 7 400 lignes gardées pendant le blocage, plus environ 270 écrites juste après la reconnexion. Explication probable, non vérifiée : au retour, l'agent envoie au plus 500 événements par seconde (events_per_second du client_buffer). Vider 7 400 lignes en attente, pendant que 20 nouvelles arrivent chaque seconde, prend environ 15 s ; les lignes écrites pendant ces 15 s attendent leur tour et arrivent elles aussi avec plus de 5 s de retard.
- Pour H4 : l'écart maximal (372 s) correspond encore à la durée du blocage. Aucune ligne n'est perdue, mais 7 669 lignes sont rangées dans le SIEM jusqu'à 6 min après le moment où elles ont été écrites.
- Un seul essai : à confirmer par les répétitions.

Limites :
- Avec un client_buffer de 20 000, rien n'a débordé au retour. Je ne sais pas ce qui se passe avec le client_buffer par défaut (5 000) quand 7 400 lignes repartent d'un coup : il pourrait déborder à son tour.
- Garder 10 000 lignes en mémoire a un coût en RAM que je n'ai pas mesuré (estimation : quelques Mo au plus, si une ligne en attente prend de l'ordre de 200 octets).

Prochaine étape (ajout au protocole v1) :
E03c : même essai que E03b, mais avec le client_buffer laissé à sa valeur par défaut (5 000), pour savoir si le simple réglage de `logcollector.queue_size` suffit sur une configuration normale. Prédictions écrites avant l'essai :
- si le client_buffer se vide assez vite au retour (500 par seconde) : 0 perte, comme E03b
- s'il déborde parce que 7 400 lignes arrivent d'un coup dans 5 000 places : pertes juste après la reconnexion, et un message de client_buffer plein dans le journal de l'agent

Ensuite, reprise du protocole v1 : E04 (redémarrage de l'agent pendant la coupure, H2).

Visa encadrant :            Date :

---

## [p. 21] 2026-12-02 - E03c : serveur arrêté 6 min, file du logcollector à 10 000, client_buffer par défaut (r1)

> **En bref :** même essai que E03b, mais avec le client_buffer laissé à sa valeur normale (5 000). On perd 2 424 lignes. Au retour du serveur, le logcollector relâche d'un coup les 7 400 lignes qu'il avait gardées, et le client_buffer, trop petit, déborde. Pour ne rien perdre, il faut que les deux files soient assez grandes.

Objectif :
Savoir si agrandir la file du logcollector suffit sur une configuration normale. En E03b, on avait changé deux réglages (file du logcollector à 10 000 et client_buffer à 20 000) ; ici on ne garde que le premier. Ajout au protocole v1, comme E03b.

Prédictions (écrites p. 20, avant l'essai) :
- si le client_buffer se vide assez vite au retour (500 par seconde) : 0 perte, comme E03b
- s'il déborde parce que 7 400 lignes arrivent d'un coup dans 5 000 places : pertes juste après la reconnexion, et un message de client_buffer plein dans le journal de l'agent

Protocole :
Retour au snapshot, démarrage de siem-01 puis poste-01. Sur poste-01, un seul changement (pas de sed : le client_buffer reste à 5 000) :
```
R=E03c-lcq10000-6min-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
echo "logcollector.queue_size=10000" | sudo tee -a /var/ossec/etc/local_internal_options.conf
sudo grep -n "queue_size" /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf
sudo systemctl restart wazuh-agent
sleep 10; sudo tail -5 /var/ossec/logs/ossec.log
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
sudo cp /var/ossec/etc/local_internal_options.conf $D/
```
Puis le même déroulé qu'en E03 et E03b (p. 19 et 20) : panne de 360 s sur siem-01, générateur de 780 s, récupération. Seul le grep final change (le mot "full" retiré, il faisait remonter des lignes sans rapport, voir p. 20) :
```
grep -E "Lost|lock|Connected to|queue|buffer|flood" agent-ossec.log | tail -20
```
Message de fin du générateur : "RUN=E03c-lcq10000-6min-r1 : dernier SEQ écrit = 15600".

Vérification de la configuration : l'empreinte de poste-01-ossec.conf (79febf22...) est exactement celle du fichier relevé à l'installation (p. 09). La configuration de l'agent est donc celle du snapshot, client_buffer à 5 000. L'empreinte de local_internal_options.conf (780f7b0d...) est la même qu'en E03b : même option, même valeur.

Décalage d'horloge relevé juste avant l'essai (chronyc tracking, chrony.txt) : System time 0.000071558 seconds fast of NTP time, Stratum 11, RMS offset 0.000082847 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E03c-lcq10000-6min-r1/ (app.log, archives.json, agent-ossec.log, poste-01-ossec.conf, local_internal_options.conf, chrony.txt, debut.txt, panne-debut.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E03c-lcq10000-6min-r1</summary>

```
dbe02369fb7d67946c6bff9d8ddba47482e70b267680dbf91ce3d57a68a9ae42  agent-ossec.log
32a0a1adc60bbbea644ba75644608e8bc9b49c77c9690455580e05fb99225dde  app.log
29c6a1a60b0c0429fdbe09caa9f0c710cb9a29326b91ce40efea12bcd8a3cc53  archives.json
8240c37a794bc78623376e74fcd60e643c656f55e4bfd119d9450695787b5d5f  chrony.txt
00b403c3f657d22aa08f4b7f8ed853464b5aac8c36f4680a3d67ffccf4ae46c0  debut.txt
780f7b0d084d512819378b14a41e06c2b39585e78eee49933fffaac5a4baa8f0  local_internal_options.conf
3e78dba5b46a6de76642b184f9b2fb39e69932ed50a5d869bfe98089987e1d69  panne-debut.txt
a09018f9653d536a5594fc4bd492866fe8c7bd20d8fe166ddc3da7ab459d7e4e  panne-fin.txt
79febf22266d686d884b5c361384f3ec5d3c457a0a41b1adc22e5b5d4df2b92f  poste-01-ossec.conf
```

</details>

Sortie de compare.py :
```
RUN=E03c-lcq10000-6min-r1
écrites            : 15600
reçues (distinctes): 13176
perdues            : 2424
   SEQ 7242 à 7421 (180 lignes), écrites entre 1796208698.9 et 1796208707.9 (epoch)
   SEQ 7423 à 7885 (463 lignes), écrites entre 1796208708.0 et 1796208731.1 (epoch)
   SEQ 7887 à 8354 (468 lignes), écrites entre 1796208731.2 et 1796208754.5 (epoch)
   SEQ 8356 à 8817 (462 lignes), écrites entre 1796208754.6 et 1796208777.7 (epoch)
   SEQ 8819 à 9277 (459 lignes), écrites entre 1796208777.8 et 1796208800.7 (epoch)
   SEQ 9279 à 9657 (379 lignes), écrites entre 1796208800.8 et 1796208819.7 (epoch)
   SEQ 9685 à 9697 (13 lignes), écrites entre 1796208821.1 et 1796208821.7 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.7 s, max 372.0 s
lignes avec un écart > 5 s : 5138
```

Heures (heure de Paris) :

| Événement | Epoch | Heure |
|---|---|---|
| début du générateur (debut.txt) | 1796208336.860 | 11:45:36.860 |
| début de panne, arrêt du manager (panne-debut.txt) | 1796208450.374 | 11:47:30.374 |
| première ligne perdue (SEQ 7242) | 1796208698.9 | 11:51:38.9 |
| fin de panne, redémarrage demandé (panne-fin.txt) | 1796208812.642 | 11:53:32.642 |
| dernière ligne perdue du gros bloc (SEQ 9657) | 1796208819.7 | 11:53:39.7 |
| reconnexion de l'agent (journal) | - | 11:53:40 |
| dernière ligne perdue (SEQ 9697) | 1796208821.7 | 11:53:41.7 |

Journal de l'agent (les lignes du 01/12 sont d'avant le snapshot ; 11:44:10 est le démarrage de la VM, 11:44:53 le redémarrage de l'agent après le changement) :
```
2026/12/02 11:44:10 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:44:53 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:47:30 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 11:47:31 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 11:49:55 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 11:53:40 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 11:53:40 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/02 11:53:41 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 11:53:41 wazuh-agentd: WARNING: Agent buffer at 90 %.
2026/12/02 11:53:41 wazuh-agentd: WARNING: Agent buffer is full: Events may be lost.
2026/12/02 11:53:45 wazuh-agentd: INFO: Agent buffer is under 70 %. Working properly again.
2026/12/02 11:53:45 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- 2 424 lignes perdues, aucun doublon.
- Pendant la panne, comme en E03b : logcollector en pause, mais pas de message "message queue is full". La file de 10 000 a donc gardé toutes les lignes du blocage.
- Au retour, une seconde après la reconnexion (11:53:41), l'agent écrit "Agent buffer at 90 %" puis "Agent buffer is full: Events may be lost". Il repasse sous 70 % 4 s plus tard (11:53:45). C'est le client_buffer qui déborde, pour la première fois dans nos essais.
- Les lignes perdues ne sont pas celles écrites après la reconnexion : ce sont les plus récentes du blocage, écrites de 248 s après le début de la panne jusqu'à la reconnexion (11:51:38.9 à 11:53:39.7), plus 13 lignes écrites juste après (11:53:41). Les lignes les plus anciennes du blocage (environ 5 000, de 11:47:30 à 11:51:38) sont toutes arrivées.
- Les pertes ne forment pas un seul bloc : une ligne isolée arrive environ toutes les 460 (SEQ 7422, 7886, 8355, 8818, 9278), et 26 lignes (SEQ 9658 à 9684) arrivent juste avant les 13 dernières pertes. Je pense qu'une place se libère par moments dans le client_buffer pendant qu'il se vide ; je ne l'ai pas vérifié.
- Blocage : 11:47:30 à 11:53:40, soit 370 s, 7 400 lignes. Redémarrage du manager en environ 7 s.
- 5 138 lignes arrivées avec plus de 5 s de retard, jusqu'à 372 s.

Pour comprendre :
On peut voir l'agent comme deux salles d'attente l'une derrière l'autre (voir le schéma du début du cahier). La première, celle du logcollector, se remplit pendant la panne ; on l'a agrandie à 10 000 places, donc elle garde les 7 400 lignes. Au retour du serveur, elle se vide d'un coup dans la seconde, le client_buffer, qui n'a que 5 000 places et ne laisse sortir que 500 lignes par seconde vers le serveur. Il se remplit donc en une fraction de seconde : les 5 000 premières lignes (les plus anciennes) entrent, les suivantes sont refusées. C'est ce que dit le journal : "Agent buffer is full: Events may be lost".

Interprétation :
- La deuxième prédiction est la bonne : le client_buffer déborde au retour, avec le message prévu dans le journal.
- Calcul : 7 400 lignes gardées par le logcollector, 5 000 places dans le client_buffer, 7 400 - 5 000 = 2 400 pertes prévues, 2 424 observées.
- C'est exactement la formule de H1 (pertes ≈ débit × blocage - 5 000). H1 décrivait donc bien le rôle du client_buffer, mais ce rôle ne se voit que si la file du logcollector, plus petite par défaut, ne déborde pas avant lui. Et contrairement à ce que disait H1, les pertes ne se produisent pas pendant la coupure mais au moment du retour, quand tout repart d'un coup.
- Formule qui colle aux quatre essais avec le serveur arrêté 6 min (E01, E03, E03b, E03c) : pertes ≈ max(0, débit × blocage - la plus petite des deux files).

| Essai | File logcollector | client_buffer | Plus petite | Prévu | Observé |
|---|---|---|---|---|---|
| E01-6min (p. 14) | 1 024 | 5 000 | 1 024 | 6 400 | 6 379 |
| E03 (p. 19) | 1 024 | 20 000 | 1 024 | 6 576 | 6 577 |
| E03b (p. 20) | 10 000 | 20 000 | 10 000 | 0 | 0 |
| E03c (p. 21) | 10 000 | 5 000 | 5 000 | 2 400 | 2 424 |

(« prévu » calculé avec le blocage réel de chaque essai)

- Conséquence pratique : pour qu'un agent tienne une panne sans perte, il faut agrandir les deux files, et la plus petite des deux fixe la durée de panne supportée (taille / débit). Avec les réglages par défaut, c'est 1 024 lignes, soit 51 s à 20 lignes par seconde.
- Pour H4 : écart maximal de 372 s, comme dans tous les essais avec le serveur arrêté 6 min.
- Un seul essai : à confirmer par les répétitions.

Prochaine étape :
Le protocole v1 prévoyait 5 répétitions de chaque cas. Avec les essais ajoutés (E03b, E03c), ça ferait environ 85 essais de 20 à 25 min, beaucoup plus que le temps du projet. Avant de continuer, je réduis le protocole (protocole v2, p. 22), puis je reprends avec E04 (H2).

Visa encadrant :            Date :

---

## [p. 22] 2026-12-02 - Protocole v2 et prédictions pour E04

> **En bref :** le protocole v1 prévoyait 5 répétitions par cas, soit environ 85 essais : impossible dans le temps du projet. Décision : pas de répétition des essais déjà faits, un essai par variante pour la suite (E04, E05, E06). Cette page fixe aussi les prédictions de E04, écrites avant de le lancer.

Pourquoi changer le protocole :
Avec les essais ajoutés en cours de route (E03b, E03c), le protocole v1 donnerait environ 17 cas × 5 répétitions = 85 essais, dont environ 70 restent à faire. À 20 ou 25 min par essai (retour au snapshot, essai, récupération), ça ferait plus de 25 h, alors que le projet entier en compte 16.

Ce qui change (protocole v2) :
- les essais déjà faits (E00 à E03c) ne sont pas répétés ; chaque résultat repose sur un seul essai, et ce sera écrit comme une limite dans le rapport
- pour la suite, un essai par variante : E04 (2 essais), E05 (2 essais), E06 (2 essais), et c'est tout
- tout le reste du protocole v1 ne change pas : retour au snapshot avant chaque essai, configuration par défaut sauf la variable testée, 20 lignes/s, empreintes avant traitement, prédictions écrites avant l'essai
- E04 à E06 se font avec la configuration par défaut de l'agent (file du logcollector 1 024, client_buffer 5 000), celle d'un poste normal

| ID | Hypothèse | Ce qu'on fait | Essais |
|---|---|---|---|
| E04 | H2 | serveur arrêté 3 min ; agent arrêté de 1 min à 1 min 30 après le début de la panne ; only-future-events à yes, puis à no | 2 |
| E05 | H3 | coupure 2 min, rotation du fichier à 1 min, en mode create puis copytruncate | 2 |
| E06 | H3 (témoin) | mêmes rotations sans coupure | 2 |

Les prédictions de E05 et E06 seront écrites avant ces essais, avec ce qu'on aura appris de E04.

Limite à garder en tête : avec un seul essai par cas, on ne connaît pas la dispersion des résultats. Les essais déjà faits montrent tout de même que les calculs tombent juste à quelques dizaines de lignes près, et que les mêmes messages apparaissent toujours dans le journal dans le même ordre, ce qui laisse penser que le comportement est stable.

Visa encadrant :            Date :

### E04 : ce qu'on teste

H2 (p. 05) : un redémarrage de l'agent pendant la coupure fait perdre ce qui attendait en mémoire ; ensuite, les lignes écrites pendant que l'agent était arrêté sont perdues avec only-future-events à yes et récupérées avec no.

Pour comprendre :
only-future-events est un réglage de chaque fichier surveillé. D'après la documentation, par défaut (yes), quand wazuh-logcollector démarre, il lit les logs écrits à partir de ce moment ; avec no, il lit ceux écrits depuis qu'il a été arrêté (https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html). Un membre de l'équipe Wazuh l'explique sur le forum : avec no, l'agent reprend au dernier « marque-page » enregistré quand il a été arrêté (https://groups.google.com/g/wazuh/c/ID1pk4hUYr8/m/s1Ow818OBQAJ). Le marque-page est la position dans le fichier jusqu'où il a lu.

Déroulé prévu (temps comptés depuis le début de la panne) :
- 0 s : arrêt du manager, l'agent perd la connexion
- 60 s : arrêt de l'agent sur poste-01 (systemctl stop wazuh-agent)
- 90 s : redémarrage de l'agent ; le manager est toujours arrêté
- 180 s : redémarrage du manager, reconnexion quelques secondes après
- générateur : 120 s avant la panne, 300 s après le retour, soit 600 s en tout

Prédictions pour E04-yes (only-future-events = yes, le défaut), avec ce qu'on sait depuis E01 :
- de 0 à 51 s : le logcollector garde 1 024 lignes dans sa file ; de 51 à 60 s, la file est pleine, environ 180 lignes jetées
- à 60 s, l'agent s'arrête : les 1 024 lignes de la file sont en mémoire, elles sont perdues (c'est le cœur de H2). Bilan : environ 1 200 lignes perdues, toutes celles des 60 premières secondes de la panne
- de 60 à 90 s, l'agent est arrêté : environ 600 lignes écrites ; avec yes, il ne les lira jamais : perdues
- de 90 s jusqu'à la reconnexion (environ 190 s) : l'agent redémarré n'a pas de serveur, même mécanisme qu'en E01 ; environ 100 s × 20 = 2 000 lignes, 1 024 gardées, environ 980 perdues
- total prévu : environ 1 200 + 600 + 980, soit environ 2 800 perdues, en trois blocs

Prédictions pour E04-no (only-future-events = no) :
- les 1 200 lignes des 60 premières secondes sont perdues pareil : elles avaient déjà été lues, donc le marque-page est après elles
- au redémarrage, l'agent reprend au marque-page et lit les 600 lignes écrites pendant son arrêt ; mais le serveur est toujours absent, donc elles entrent dans la file de 1 024 avec les nouvelles lignes, et la file déborde plus tôt
- total prévu : environ 2 800 aussi, mais pas les mêmes lignes : les 600 lignes de l'arrêt arrivent, et ce sont des lignes plus tardives (environ 600 de plus à la fin du blocage) qui sont perdues à leur place
- si au contraire les 600 lignes de l'arrêt manquent aussi avec no, le réglage ne fait pas ce que dit la documentation dans ce cas

Ce qui réfuterait H2 : aucune perte autour de l'arrêt de l'agent (la file survivrait au redémarrage), ou des pertes identiques avec yes et no.

---

## [p. 23] 2026-12-02 - E04-yes : agent redémarré pendant la panne, only-future-events = yes (r1)

> **En bref :** le serveur est arrêté 3 min et, au milieu, on arrête l'agent 30 s. Avec le réglage par défaut, on perd 2 916 lignes : toutes celles écrites entre le début de la panne et le redémarrage de l'agent (celles qui attendaient en mémoire et celles écrites pendant l'arrêt), puis celles qui dépassent la file de 1 024 jusqu'au retour du serveur. H2 se vérifie.

Objectif :
Tester H2 (p. 05) avec le réglage par défaut. Prédictions et déroulé écrits en p. 22, avant l'essai.

Prédictions (p. 22) :
environ 2 800 lignes perdues en trois blocs : environ 1 200 pour les 60 premières secondes de la panne (la file en mémoire est perdue à l'arrêt de l'agent), environ 600 pendant les 30 s d'arrêt de l'agent (jamais lues avec yes), environ 980 après le redémarrage (même mécanisme qu'en E01). Les deux premiers blocs se suivent, donc ils devraient apparaître comme un seul bloc dans compare.py.

Protocole :
Retour au snapshot, configuration par défaut (aucun changement). Trois fenêtres SSH ; dans chacune, `sudo -v` d'abord pour que la demande de mot de passe ne décale pas les heures.
```
# fenêtre poste-01 n°2 (arrêt de l'agent), tapée sans Entrée
R=E04-redemarrage-yes-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; mkdir -p $D; sudo bash -c "sleep 180; date +%s.%N > $D/agent-arret.txt; systemctl stop wazuh-agent; sleep 30; date +%s.%N > $D/agent-relance.txt; systemctl start wazuh-agent; echo AGENT RELANCE"
# fenêtre siem-01 (panne de 3 min), tapée sans Entrée
R=E04-redemarrage-yes-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 180; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# fenêtre poste-01 n°1
R=E04-redemarrage-yes-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo grep -c "only-future-events" /var/ossec/etc/ossec.conf        # affiche 0 : réglage par défaut (yes)
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 600 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Dès que le générateur tourne : Entrée dans la fenêtre siem-01, puis dans la fenêtre poste-01 n°2. Récupération comme en E03 (p. 19), avec ce grep et cet affichage des heures :
```
cat debut.txt panne-debut.txt agent-arret.txt agent-relance.txt panne-fin.txt
grep -E "Lost|lock|Connected to|queue|buffer|flood|SIGNAL|Started" agent-ossec.log | tail -30
```
Message de fin du générateur : "RUN=E04-redemarrage-yes-r1 : dernier SEQ écrit = 12022".

Vérification de la configuration : le grep affiche 0, et l'empreinte de poste-01-ossec.conf (79febf22...) est celle de l'installation (p. 09) : configuration par défaut.

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000000001 seconds slow of NTP time, **Stratum 0**, RMS offset 0.000000000 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E04-redemarrage-yes-r1/ (app.log, archives.json, agent-ossec.log, poste-01-ossec.conf, chrony.txt, debut.txt, panne-debut.txt, agent-arret.txt, agent-relance.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E04-redemarrage-yes-r1</summary>

```
4bfdbd1a5a113f878ee27a90cd23dc11a39fa75675a72dc0ac84703c5c97611c  agent-arret.txt
162b6b184752f186755455819884677a72b7f45e095d88c9776c0a7b195bbf1d  agent-ossec.log
23c81bfa42ba17c9a36e4a960597e15c85376837a3d5f8bb4fc7015f0ee359ec  agent-relance.txt
7dccea01c5c186805aa48b56de9882b8dc90b78e1c430e13c4be19be7586ba5e  app.log
1d4afa38b8313258b7099e7f5a666c9ad33377702783ec11bf613f2ea41625d8  archives.json
e8b4923edd7b5dd3d95a66ed19d64187275c7e9e4aa9e4e63b3ee537efc7bdf6  chrony.txt
7bd90e793a7debfc4bbac1a00cf171da4bb346db539eba142f051063462dc1a1  debut.txt
9400cb9f105a30ef9e12a4463f9f7f2cfd70abb70e6cb8432c7aa1d03524544c  panne-debut.txt
6dd33c4f5d81b9bd2aba46b6c09d00561c21a2979dbef21f6c542be82ecb853d  panne-fin.txt
79febf22266d686d884b5c361384f3ec5d3c457a0a41b1adc22e5b5d4df2b92f  poste-01-ossec.conf
```

</details>

Sortie de compare.py :
```
RUN=E04-redemarrage-yes-r1
écrites            : 12022
reçues (distinctes): 9106
perdues            : 2916
   SEQ 2507 à 4433 (1927 lignes), écrites entre 1796209780.8 et 1796209877.1 (epoch)
   SEQ 5445 à 6433 (989 lignes), écrites entre 1796209927.7 et 1796209977.1 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.3 s, max 102.0 s
lignes avec un écart > 5 s : 1011
```

Heures (heure de Paris, temps relatif au début de la panne) :

| Événement | Epoch | Heure | Relatif |
|---|---|---|---|
| début du générateur (debut.txt) | 1796209655.522 | 12:07:35.522 | -126,9 s |
| première ligne perdue du bloc 1 (SEQ 2507) | 1796209780.8 | 12:09:40.8 | -1,6 s |
| début de panne, arrêt du manager (panne-debut.txt) | 1796209782.412 | 12:09:42.412 | 0 |
| "message queue is full (1024)" (journal) | - | 12:10:32 | +50 s |
| arrêt de l'agent (agent-arret.txt) | 1796209844.837 | 12:10:44.837 | +62,4 s |
| redémarrage de l'agent (agent-relance.txt) | 1796209876.021 | 12:11:16.021 | +93,6 s |
| dernière ligne perdue du bloc 1 (SEQ 4433) | 1796209877.1 | 12:11:17.1 | +94,7 s |
| première ligne perdue du bloc 2 (SEQ 5445) | 1796209927.7 | 12:12:07.7 | +145,3 s |
| "message queue is full (1024)" (journal) | - | 12:12:09 | +147 s |
| fin de panne, redémarrage du manager (panne-fin.txt) | 1796209963.643 | 12:12:43.643 | +181,2 s |
| reconnexion de l'agent (journal) | - | 12:12:57 | +195 s |
| dernière ligne perdue du bloc 2 (SEQ 6433) | 1796209977.1 | 12:12:57.1 | +194,7 s |

Journal de l'agent pendant l'essai (les lignes du 01/12 sont d'avant le snapshot ; 12:05:52 est le démarrage de la VM) :
```
2026/12/02 12:09:42 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 12:09:42 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 12:10:32 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 12:10:44 wazuh-logcollector: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:10:44 wazuh-syscheckd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:10:44 wazuh-agentd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:10:44 wazuh-execd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:11:16 wazuh-execd: INFO: Started (pid: 2499).
2026/12/02 12:11:16 wazuh-agentd: INFO: Started (pid: 2508).
2026/12/02 12:11:17 wazuh-syscheckd: INFO: Started (pid: 2521).
2026/12/02 12:11:17 wazuh-logcollector: INFO: Started (pid: 2533).
2026/12/02 12:11:18 wazuh-modulesd: INFO: Started (pid: 2550).
2026/12/02 12:12:09 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 12:12:57 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 12:12:57 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 12:12:58 wazuh-modulesd: INFO: Agent is now online. Process unlocked, continuing...
```
"SIGNAL [(15)-(Terminated)]" est le signal d'arrêt envoyé par systemctl stop ; "Started" marque le redémarrage de chaque programme de l'agent.

Observations :
- Bloc 1 : 1 927 lignes perdues d'un seul tenant, de 1,6 s avant le début de la panne jusqu'à 1,1 s après le redémarrage de l'agent. Toutes les lignes écrites pendant ces 96 s manquent : celles qui attendaient dans la file avant l'arrêt de l'agent, et celles écrites pendant ses 31 s d'arrêt.
- Avant l'arrêt de l'agent, le mécanisme est celui de E01 : logcollector en pause, file pleine 50 s après la perte de connexion.
- Bloc 2 : 989 lignes. Après son redémarrage, l'agent n'a toujours pas de serveur : le logcollector redémarré (12:11:17) remplit de nouveau sa file de 1 024 en 52 s ("queue is full" à 12:12:09), puis jette tout jusqu'à la reconnexion (12:12:57). 49,4 s × 20 = 988 lignes.
- Les lignes gardées après le redémarrage de l'agent (environ 1 000, écrites entre 12:11:17 et 12:12:07) arrivent à la reconnexion : 1 011 lignes en retard, jusqu'à 102 s.
- Aucun doublon.
- Manager redémarré en 13 s (12:12:43.6 à 12:12:57).

Écarts au protocole :
- La panne a démarré 127 s après le générateur au lieu d'environ 113 s comme d'habitude : j'ai appuyé sur Entrée un peu plus tard. Sans effet, toutes les heures sont enregistrées.
- chrony n'était pas encore synchronisé quand j'ai relevé chronyc tracking (Stratum 0, même contenu exact qu'en E00, p. 11 : même empreinte e8b4923e...). J'ai lancé l'essai trop vite après le démarrage de poste-01.
- Le générateur a écrit 12 022 lignes au lieu de 12 000 pour 600 s. gen.py règle son rythme sur l'horloge du système : si chrony a avancé l'horloge d'environ 1,1 s pendant l'essai, gen.py a écrit d'un coup 22 lignes pour « rattraper ». Vérification dans app.log, en cherchant deux lignes consécutives de l'essai séparées de plus de 0,2 s (normalement 0,05 s) ou dans le désordre :
```
grep "RUN=E04-redemarrage-yes-r1 " app.log | awk -F'WRITTEN=' '{w=$2+0; if (NR>1 && (w-p>0.2 || w-p<0)) printf "SEQ %d : %.3f -> %.3f (%.3f s)
", NR, p, w, w-p; p=w}' | head
```
```
SEQ 786 : 1796209694.745 -> 1796209695.884 (1.139 s)
```
Un seul saut, de 1,139 s au lieu de 0,05 s, entre les lignes 785 et 786, à 12:08:14.7, soit 39 s après le début du générateur et 88 s avant la panne. L'horloge a donc été avancée d'environ 1,09 s à ce moment-là, et 1,09 s × 20 = 22 lignes, exactement le nombre de lignes en trop. Aucun recul de l'horloge. L'explication est confirmée. (Un premier essai de cette commande sans le grep lisait tout app.log, qui contient aussi les tests de p. 09 et 10 à 5 lignes par seconde : chaque ligne de ces tests sortait. Le grep ne garde que les lignes de cet essai.)
- Conséquence : seul debut.txt a été relevé avant la correction ; le temps entre le début du générateur et la panne est donc surestimé d’environ 1 s (126,9 s mesurés, environ 125,8 s en réalité). Tous les événements de la panne (lignes perdues, arrêt et redémarrage de l'agent, journal) ont eu lieu après la correction, sur une horloge juste. Le comptage des lignes perdues, fait par numéro SEQ, n'est pas touché.
- Pour la suite : attendre que `chronyc tracking` affiche un stratum différent de 0 (11 en temps normal) avant de lancer un essai.

Pour comprendre :
Quand on arrête l'agent, ses programmes s'arrêtent proprement ("Exit Cleaning"), mais ce qu'ils avaient en mémoire vive disparaît : la file de 1 024 lignes du logcollector, et ce qui attendait dans agentd. Au redémarrage, avec only-future-events à yes, le logcollector se place à la fin du fichier et ne lit que ce qui est écrit à partir de ce moment. Les lignes écrites pendant l'arrêt sont toujours dans app.log sur le poste, mais l'agent ne revient jamais en arrière pour les lire.

Interprétation :
- H2 est vérifiée pour le réglage par défaut : le redémarrage de l'agent fait perdre tout ce qui attendait en mémoire, et les lignes écrites pendant l'arrêt ne sont jamais lues.
- Calcul : du début de la panne au redémarrage de l'agent, 93,6 s × 20 = 1 872 lignes, plus environ 32 lignes écrites juste avant la panne et environ 22 juste après le redémarrage : 1 926 prévues pour le bloc 1, 1 927 observées.
- Les 32 lignes d'avant la panne : en E01, elles n'étaient pas perdues, elles attendaient dans agentd et partaient au retour du serveur. Ici, l'arrêt de l'agent les a effacées avec le reste. Les 22 lignes d'après le redémarrage : écrites pendant la seconde où le logcollector démarrait, avant qu'il se place à la fin du fichier. Ces deux explications sont probables, je ne les ai pas vérifiées.
- Prédiction de p. 22 (environ 2 800) : juste à 4 % près ; l'écart vient des durées réelles (panne-arrêt 62 s au lieu de 60, arrêt 31 s au lieu de 30) et des lignes autour des deux bords du bloc 1.
- Pour H4 : l'écart maximal est de 102 s seulement, alors que la panne dure 3 min, parce que les lignes les plus anciennes de la panne ont été perdues : il ne reste que celles gardées après le redémarrage de l'agent.

Prochaine étape :
E04-no : même essai avec only-future-events à no pour le fichier app.log. Prédictions (p. 22, détaillées ici avec les durées de cet essai) :
- bloc perdu du début de la panne à l'arrêt de l'agent : environ 1 250 lignes (62 s) + environ 32 avant la panne, car ces lignes avaient déjà été lues et le marque-page est après elles
- les environ 620 lignes écrites pendant l'arrêt de l'agent sont lues au redémarrage et ne manquent pas
- après le redémarrage, ces 620 lignes prennent de la place dans la file de 1 024 : elle déborde environ 20 s après le redémarrage au lieu de 52 s, et on perd jusqu'à la reconnexion environ 620 lignes de plus qu'ici dans le bloc 2
- total à peu près le même qu'ici (environ 2 900), mais pas les mêmes lignes

Visa encadrant :            Date :

---

## [p. 24] 2026-12-02 - E04-no : agent redémarré pendant la panne, only-future-events = no (r1), et bilan de E04

> **En bref :** même essai que E04-yes, avec only-future-events à no. Les lignes écrites pendant l'arrêt de l'agent sont bien relues au redémarrage, mais comme le serveur est toujours absent, elles prennent la place d'autres lignes dans la file de 1 024. Au total on perd autant (2 912 contre 2 916), mais pas les mêmes lignes. C'est ce que prévoyait la p. 23.

Objectif :
Deuxième moitié du test de H2 : est-ce que only-future-events à no récupère les lignes écrites pendant l'arrêt de l'agent ?

Prédictions (écrites p. 23, avant l'essai) :
- bloc perdu du début de la panne à l'arrêt de l'agent : environ 1 250 lignes + environ 32 avant la panne
- les environ 620 lignes écrites pendant l'arrêt de l'agent sont lues au redémarrage et ne manquent pas
- la file de 1 024 déborde environ 20 s après le redémarrage au lieu de 52 s, et le bloc 2 compte environ 620 lignes de plus qu'en E04-yes
- total à peu près le même qu'en E04-yes (environ 2 900), mais pas les mêmes lignes

Protocole :
Comme E04-yes (p. 23), avec R=E04-redemarrage-no-r1, après avoir attendu que chrony soit synchronisé (`chronyc tracking` : Stratum 11). Un seul changement de configuration, sur poste-01, après le retour au snapshot :
```
sudo sed -i 's#<location>/var/log/testgen/app.log</location>#&\n    <only-future-events>no</only-future-events>#' /var/ossec/etc/ossec.conf
sudo grep -n -B2 -A2 "testgen" /var/ossec/etc/ossec.conf
sudo systemctl restart wazuh-agent
sleep 10; sudo tail -5 /var/ossec/logs/ossec.log
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
```
Le `&` dans la commande sed remet le texte trouvé, et `\n` ajoute un retour à la ligne : la nouvelle option se place juste sous la ligne location. Résultat du grep :
```
204-  <localfile>
205-    <log_format>syslog</log_format>
206:    <location>/var/log/testgen/app.log</location>
207-    <only-future-events>no</only-future-events>
208-  </localfile>
```
Aucune erreur dans le journal après le redémarrage. Message de fin du générateur : "RUN=E04-redemarrage-no-r1 : dernier SEQ écrit = 12000" (12 000 lignes pour 600 s, cette fois sans recalage d'horloge).

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000024888 seconds fast of NTP time, Stratum 11, RMS offset 0.000081531 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E04-redemarrage-no-r1/ (app.log, archives.json, agent-ossec.log, poste-01-ossec.conf, chrony.txt, debut.txt, panne-debut.txt, agent-arret.txt, agent-relance.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E04-redemarrage-no-r1</summary>

```
5fcb32b122b309e19f93e1e6c0566e4909c669f0a6535417c9f061c77ed2f395  agent-arret.txt
b11f6287b3c3e5c3ea4f9de1b19237db61e34db1e81fd986a509776980b43949  agent-ossec.log
7be40d5bb897606557f827073b49a0389b63f1a20c2d03946262968b964e4001  agent-relance.txt
1bf5c53063f6bc196ce14319cba2127cea5bb67acb118c5e013c2eff96746bf7  app.log
f3c8782c0e0f0e15a65452bcabf3ea756ef0b5e47920d52321911f435ec7ae6f  archives.json
07f85bf3c07d06f0a2b5145efc1a0c6b82f19c7f8412d5cbb674ea1b112bef55  chrony.txt
10d5a24116a7a7afe8f24bc6f490775648745092f2b306da9f523d6486d7d416  debut.txt
e1c6722260800920d1abc6cd3e62d1829857e2d503c8f535bd1b0734a73974eb  panne-debut.txt
a353090bf48ed27552a1936e93e92b6ebd2b344b77e8d6d280056775f389e749  panne-fin.txt
d9ece2347dd60b956262edf789f8715ee7e6a89064c8b53978f2f8cbb8860bc2  poste-01-ossec.conf
```

</details>

L'empreinte de poste-01-ossec.conf (d9ece234...) est différente de celle de la configuration par défaut (79febf22...) : c'est bien le fichier modifié.

Sortie de compare.py :
```
RUN=E04-redemarrage-no-r1
écrites            : 12000
reçues (distinctes): 9088
perdues            : 2912
   SEQ 2211 à 3451 (1241 lignes), écrites entre 1796211052.9 et 1796211114.9 (epoch)
   SEQ 4470 à 6140 (1671 lignes), écrites entre 1796211165.8 et 1796211249.3 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 136.4 s
lignes avec un écart > 5 s : 1018
```

Heures (heure de Paris, temps relatif au début de la panne) :

| Événement | Epoch | Heure | Relatif |
|---|---|---|---|
| début du générateur (debut.txt) | 1796210942.356 | 12:29:02.356 | -112,0 s |
| première ligne perdue du bloc 1 (SEQ 2211) | 1796211052.9 | 12:30:52.9 | -1,4 s |
| début de panne, arrêt du manager (panne-debut.txt) | 1796211054.322 | 12:30:54.322 | 0 |
| "message queue is full (1024)" (journal) | - | 12:31:44 | +50 s |
| dernière ligne perdue du bloc 1 (SEQ 3451) | 1796211114.9 | 12:31:54.9 | +60,6 s |
| arrêt de l'agent (agent-arret.txt) | 1796211116.002 | 12:31:56.002 | +61,7 s |
| redémarrage de l'agent (agent-relance.txt) | 1796211147.170 | 12:32:27.170 | +92,8 s |
| première ligne perdue du bloc 2 (SEQ 4470) | 1796211165.8 | 12:32:45.8 | +111,5 s |
| "message queue is full (1024)" (journal) | - | 12:32:47 | +113 s |
| fin de panne, redémarrage du manager (panne-fin.txt) | 1796211235.641 | 12:33:55.641 | +181,3 s |
| reconnexion de l'agent (journal) | - | 12:34:07 | +193 s |
| dernière ligne perdue du bloc 2 (SEQ 6140) | 1796211249.3 | 12:34:09.3 | +195,0 s |

Journal de l'agent pendant l'essai (12:23:40 : démarrage de la VM ; 12:27:47 et 12:27:48 : redémarrage de l'agent après le changement de configuration) :
```
2026/12/02 12:30:54 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 12:30:54 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 12:31:44 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 12:31:56 wazuh-logcollector: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:31:56 wazuh-syscheckd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:31:56 wazuh-agentd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:31:56 wazuh-execd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
2026/12/02 12:32:27 wazuh-execd: INFO: Started (pid: 3540).
2026/12/02 12:32:27 wazuh-agentd: INFO: Started (pid: 3548).
2026/12/02 12:32:28 wazuh-syscheckd: INFO: Started (pid: 3563).
2026/12/02 12:32:29 wazuh-logcollector: INFO: Started (pid: 3576).
2026/12/02 12:32:29 wazuh-modulesd: INFO: Started (pid: 3592).
2026/12/02 12:32:47 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 12:34:07 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 12:34:08 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 12:34:09 wazuh-modulesd: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- Bloc 1 : 1 241 lignes, de 1,4 s avant la panne jusqu'à 1,1 s avant l'arrêt de l'agent. Contrairement à E04-yes, il s'arrête **avant** l'arrêt de l'agent.
- Les 1 018 lignes suivantes (SEQ 3452 à 4469) sont arrivées. Elles ont été écrites pendant la dernière seconde avant l'arrêt de l'agent, pendant ses 31 s d'arrêt, et pendant les 18,6 s qui suivent son redémarrage. Ce sont exactement les 1 018 lignes arrivées en retard.
- Après le redémarrage, la file de 1 024 est pleine au bout de 18 s ("queue is full" à 12:32:47, logcollector démarré à 12:32:29), contre 52 s en E04-yes.
- Bloc 2 : 1 671 lignes, de 12:32:45.8 jusqu'à la reconnexion (12:34:07 à 12:34:09). 83,5 s × 20 = 1 670.
- Aucun doublon : les lignes relues au redémarrage n'avaient pas été envoyées avant, il n'y a pas de double envoi.
- L'écart maximal monte à 136 s (contre 102 s en E04-yes) : les lignes les plus anciennes qui arrivent sont celles écrites juste avant l'arrêt de l'agent.
- Manager redémarré en 11 s. Panne démarrée 112 s après le générateur.

Interprétation :
- Toutes les prédictions de p. 23 se vérifient : bloc 1 de 1 241 lignes (environ 1 280 prévues), lignes de l'arrêt relues, file pleine 18 s après le redémarrage (environ 20 s prévues), bloc 2 plus gros de 682 lignes (environ 620 prévues), total 2 912 (environ 2 900 prévues).
- Avec no, l'agent reprend bien au marque-page : les lignes écrites pendant son arrêt sont relues. Le marque-page est juste après la dernière ligne lue avant l'arrêt : les lignes déjà lues et en attente dans la file (bloc 1) sont perdues, celles de la toute dernière seconde, pas encore lues, sont relues.
- Mais tant que le serveur ne répond pas, relire ces lignes ne fait que déplacer la perte : elles remplissent la file de 1 024 à la place de lignes plus récentes, qui sont jetées.

Bilan de E04 (H2) :

| | E04-yes (p. 23) | E04-no (p. 24) |
|---|---|---|
| lignes de la file perdues à l'arrêt de l'agent | oui (bloc 1) | oui (bloc 1) |
| lignes écrites pendant l'arrêt de l'agent | perdues | relues et envoyées |
| file pleine après le redémarrage | au bout de 52 s | au bout de 18 s |
| bloc 2 | 989 | 1 671 |
| total perdu | 2 916 | 2 912 |
| écart maximal | 102 s | 136 s |

- H2 est vérifiée sur ses deux points : un redémarrage de l'agent pendant la coupure efface ce qui attendait en mémoire, et les lignes écrites pendant l'arrêt sont perdues avec yes et relues avec no.
- Nuance que H2 ne prévoyait pas : quand le serveur est toujours injoignable au redémarrage, no ne réduit pas le total des pertes, il change seulement quelles lignes sont perdues (les plus récentes au lieu de celles de l'arrêt).
- Ce que je n'ai pas testé : un redémarrage de l'agent alors que le serveur répond (cas d'un poste qu'on redémarre pendant une journée normale). Là, avec no, les lignes de l'arrêt devraient partir tout de suite sans rien chasser ; avec yes, elles seraient perdues. C'est probablement le cas où le réglage no est vraiment utile.
- Un seul essai par variante (protocole v2).

Prochaine étape :
E05 et E06 (H3, rotation du fichier). Prédictions en p. 25.

Visa encadrant :            Date :

---

## [p. 25] 2026-12-02 - E05 et E06 : rotation du fichier, mise en place et prédictions

> **En bref :** avant de tester la rotation (H3), j'écris comment on la provoque et ce que j'attends, pour E05 (rotation pendant la panne) puis E06 (sans panne). Point important trouvé en préparant : d'après le forum Wazuh, le logcollector ne vérifie qu'une fois toutes les 64 s si un fichier a été tourné ou vidé. Les prédictions tournent autour de ce délai.

Pour comprendre :
Sur un vrai système, logrotate remplace régulièrement les fichiers de log pour qu'ils ne grossissent pas sans fin. Deux façons de faire, qu'on teste toutes les deux :
- **create** : app.log est renommé en app.log.1, puis un nouvel app.log vide est créé. Le programme qui écrit doit être prévenu pour écrire dans le nouveau fichier ; ici, logrotate envoie le signal SIGHUP à gen.py, qui rouvre app.log (annexe A1).
- **copytruncate** : app.log est copié dans app.log.1, puis vidé sur place. Le programme qui écrit n'a rien à faire, il continue d'écrire dans le même fichier. Défaut connu : les lignes écrites entre la copie et le vidage sont perdues. La documentation de Filebeat (un autre agent de logs) le dit : copier puis vider peut faire perdre des événements écrits après la copie et avant le vidage (https://www.elastic.co/guide/en/beats/filebeat/7.14/file-log-rotation.html).

Ce qu'on sait du logcollector (forum Wazuh, réponse de 2021, https://groups.google.com/g/wazuh/c/fp5VssdY-UU) : il garde les fichiers ouverts, et ne vérifie que toutes les 64 s (option interne logcollector.vcheck_files) s'ils ont été vidés ou tournés. Si la taille du fichier est plus petite que la position où il en est, il considère que le fichier a été vidé ; si le numéro d'identité du fichier (inode) a changé, il considère qu'il a été remplacé.

Ordre des essais : comme dans le protocole v2, E05 (rotation pendant la panne) d'abord, puis E06 (mêmes rotations sans panne). E06 sert de témoin : il montre l'effet de la rotation seule, pour savoir ensuite si ce qu'on voit en E05 vient de la rotation ou de la panne.

Mise en place (sur poste-01, après chaque retour au snapshot, car le snapshot ne contient pas ces fichiers) :
```
sudo tee /etc/labo-rotation-create.conf > /dev/null <<'EOF'
/var/log/testgen/app.log {
    su labo labo
    rotate 1
    nocompress
    create 0644 labo labo
    postrotate
        pkill -HUP -f "^python3 .*gen.py"
    endscript
}
EOF
sudo tee /etc/labo-rotation-copytruncate.conf > /dev/null <<'EOF'
/var/log/testgen/app.log {
    su labo labo
    rotate 1
    nocompress
    copytruncate
}
EOF
```
- `su labo labo` : app.log et son dossier appartiennent à l'utilisateur labo ; sans cette ligne, logrotate refuse de travailler dans un dossier qui n'appartient pas à root.
- `rotate 1` : on garde un seul ancien fichier (app.log.1) ; `nocompress` : pas de compression, pour que compare.py puisse le lire.
- `pkill -HUP -f "^python3 .*gen.py"` : envoie SIGHUP au seul processus python de gen.py. Le `^python3` est important : la commande timeout qui lance gen.py contient aussi "gen.py" dans sa ligne de commande, et si elle recevait SIGHUP, elle arrêterait le générateur.

La rotation est lancée à la main au bon moment par une commande programmée, avec un fichier d'état à part pour ne pas toucher à la rotation normale du système, et sa sortie détaillée (-v) est gardée :
```
sudo logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-create.conf > $D/logrotate.txt 2>&1
```
Comparaison : compare.py lit les deux fichiers, l'ancien et le nouveau : `compare.py $R archives.json app.log.1 app.log`.

Déroulé :
- E06 (sans panne) : générateur 300 s, rotation 120 s après son début
- E05 (avec panne) : générateur 540 s ; panne du manager de 120 s, commencée 120 s après le début du générateur ; rotation 60 s après le début de la panne
- configuration par défaut de l'agent (file du logcollector 1 024, client_buffer 5 000)

Prédictions pour E06-create (et effet de la rotation en mode create dans E05) :
- après la rotation, gen.py écrit dans le nouvel app.log, mais le logcollector lit encore l'ancien fichier (qu'il a gardé ouvert) jusqu'à sa prochaine vérification, au plus 64 s plus tard
- s'il lit ensuite le nouveau fichier depuis le début : **0 perte**, mais les lignes écrites entre la rotation et la vérification arrivent en retard (jusqu'à 64 s)
- s'il se place à la fin du nouveau fichier : ces lignes sont perdues, jusqu'à 64 s × 20 = 1 280

Prédictions pour E06-copytruncate (et effet de la rotation en mode copytruncate dans E05) :
- quelques lignes perdues au moment de la rotation (écrites entre la copie et le vidage, sans doute moins d'une seconde, donc moins de 20)
- ensuite, même délai de détection (au plus 64 s) ; s'il relit le fichier vidé depuis le début, 0 autre perte et des lignes en retard
- si le logcollector ne voit pas le vidage, il attend que le fichier dépasse son ancienne position, ce qui prendrait plusieurs minutes : on perdrait toutes les lignes jusqu'à la fin de l'essai

Prédictions pour E05 (create et copytruncate) :
- H3 (p. 05) dit qu'une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné. Mais E01 a montré que pendant la panne, le logcollector continue de lire et jette ce qui dépasse 1 024 lignes : au moment de la rotation (60 s après le début de la panne, file pleine depuis environ 51 s), il n'y a presque plus de lignes non lues dans l'ancien fichier
- je m'attends donc aux mêmes pertes qu'en E01 pour la même durée de blocage (débit × blocage - 1 024, environ 1 700 pour 2 min), plus l'effet propre à chaque mode, décrit dans les prédictions de E06 (délai de détection d'au plus 64 s, lignes perdues entre la copie et le vidage)
- si la rotation ajoute nettement plus de pertes que ça, H3 est vérifiée dans sa forme de départ

Visa encadrant :            Date :

---

## [p. 26] 2026-12-02 - E05-create : rotation en mode create pendant une panne de 2 min (r1)

> **En bref :** le fichier est tourné (renommé puis recréé) au milieu d'une panne de 2 min. On perd 1 777 lignes, exactement ce que donne le calcul de E01 pour cette durée de blocage (1 776). La rotation n'ajoute aucune perte visible. Mais elle tombe en plein milieu des pertes dues à la panne, donc cet essai ne permet pas de voir son effet propre : c'est le rôle de E06.

Objectif :
Tester H3 (p. 05) en mode create : une rotation pendant la coupure fait-elle perdre des lignes en plus ? Prédictions et mise en place en p. 25.

Prédictions (p. 25) :
- mêmes pertes qu'en E01 pour la même durée de blocage (débit × blocage - 1 024, environ 1 700 pour 2 min), plus l'effet propre au mode create
- si la rotation ajoute nettement plus de pertes, H3 est vérifiée dans sa forme de départ

Protocole :
Retour au snapshot, configuration par défaut de l'agent, chrony synchronisé (Stratum 11). Création des deux fichiers de configuration de logrotate (p. 25), puis trois fenêtres SSH, `sudo -v` dans chacune :
```
# fenêtre poste-01 n°1
R=E05-rotation-create-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo cp /etc/labo-rotation-create.conf $D/
ls -l /var/log/testgen/                    # seulement app.log, appartenant à labo
# fenêtre siem-01 (panne de 2 min), tapée sans Entrée
R=E05-rotation-create-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 120; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# fenêtre poste-01 n°2 (rotation 3 min après le début), tapée sans Entrée
R=E05-rotation-create-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo bash -c "sleep 180; date +%s.%N > $D/rotation.txt; logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-create.conf > $D/logrotate.txt 2>&1; echo ROTATION FAITE"
# fenêtre poste-01 n°1, puis Entrée dans les deux autres fenêtres
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 540 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Récupération :
```
# siem-01
sudo cp /var/ossec/logs/archives/archives.json $D/
# poste-01
ls -l /var/log/testgen/
cd $D
cp /var/log/testgen/app.log /var/log/testgen/app.log.1 .
sudo cp /var/ossec/logs/ossec.log agent-ossec.log && sudo chown labo agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log.1 app.log | tee resultat.txt
cat debut.txt panne-debut.txt rotation.txt panne-fin.txt
cat logrotate.txt
grep -iE "testgen|rotat|truncat|inode|Lost|lock|queue|buffer|Connected to" agent-ossec.log | tail -25
```
Le générateur a écrit 10 800 lignes (540 s × 20), sans recalage d'horloge.

Fichiers après l'essai :
```
-rw-r--r-- 1 labo labo 716967 Dec  2 16:15 app.log
-rw-rw-r-- 1 labo labo 371588 Dec  2 16:09 app.log.1
```
app.log.1 est l'ancien fichier, renommé à 16:09 ; app.log est le nouveau, créé par logrotate avec les droits demandés (0644, labo), et rempli par gen.py jusqu'à la fin de l'essai.

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000011131 seconds fast of NTP time, Stratum 11, RMS offset 0.000076273 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E05-rotation-create-r1/ (app.log, app.log.1, archives.json, agent-ossec.log, labo-rotation-create.conf, logrotate.txt, chrony.txt, debut.txt, panne-debut.txt, rotation.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E05-rotation-create-r1</summary>

```
d43fab5ff9ebc58c9b0372231672d6cc0fac8c03b296257a5d587eaceb607d19  agent-ossec.log
3325e2fea7276d3198a06080d8b4150274fbc29acfe5c4ce1fa02da7c178aaf4  app.log
e3f031232cbba1b0bb1ab0b100522d6cdcab8ca9c0f15314c8a592293c54c9ae  app.log.1
3fa5e9351fc0a1c64f9dca0970ac2be10b35facb8bc596720c477ba039ca6d24  archives.json
19067a665791d36ceb763083344c63e6f7f6ce69c7d2599848ac22f7cabdecf1  chrony.txt
d7110df4c11e9bd4e09f60ef8fe39b605cb6e9078a1a0f29a7e5a875cec46ca5  debut.txt
fea4a7f3afed2b3e7b79519228b232da811dd6975eb29272e157a91d3d14ff24  labo-rotation-create.conf
4e3aff44109a91ed759280232792522712d19d8d188a976e99911cb281ffc661  logrotate.txt
5f057c4845f6ecd725ad3fae489ac859e59d182b1a0278fc0e64c31253fad3ff  panne-debut.txt
7ca17cac6f6822aa819e0232c480743ff33452ed337e858b56136f033542f104  panne-fin.txt
fbbed7aee3d2cb1cc9e5f7359a3ae670a55cbc50dd3b6e17613a9ab91e1e7fb0  rotation.txt
```

</details>

Sortie de logrotate (logrotate.txt, lignes utiles) :
```
rotating pattern: /var/log/testgen/app.log  forced from command line (1 rotations)
switching euid from 0 to 1000 and egid from 0 to 1000 (pid 2474)
considering log /var/log/testgen/app.log
  log needs rotating
rotating log /var/log/testgen/app.log, log->rotateCount is 1
old log /var/log/testgen/app.log.1 does not exist
renaming /var/log/testgen/app.log to /var/log/testgen/app.log.1
creating new /var/log/testgen/app.log mode = 0644 uid = 1000 gid = 1000
running postrotate script
```
"switching euid from 0 to 1000" : logrotate travaille avec les droits de labo (uid 1000), grâce à la ligne `su labo labo`. Le renommage, la création du nouveau fichier et le script qui prévient gen.py ont bien eu lieu.

Sortie de compare.py :
```
RUN=E05-rotation-create-r1
écrites            : 10800
reçues (distinctes): 9023
perdues            : 1777
   SEQ 3306 à 5082 (1777 lignes), écrites entre 1796224140.9 et 1796224229.7 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 0.9 s, max 141.7 s
lignes avec un écart > 5 s : 1024
```

Heures (heure de Paris, temps relatif au début de la panne) :

| Événement | Epoch | Heure | Relatif |
|---|---|---|---|
| début du générateur (debut.txt) | 1796223975.676 | 16:06:15.676 | -114,8 s |
| début de panne, arrêt du manager (panne-debut.txt) | 1796224090.489 | 16:08:10.489 | 0 |
| première ligne perdue (SEQ 3306) | 1796224140.9 | 16:09:00.9 | +50,4 s |
| "message queue is full (1024)" (journal) | - | 16:09:01 | +50,5 s |
| rotation (rotation.txt) | 1796224153.977 | 16:09:13.977 | +63,5 s |
| fin de panne, redémarrage du manager (panne-fin.txt) | 1796224211.875 | 16:10:11.875 | +121,4 s |
| dernière ligne perdue (SEQ 5082) | 1796224229.7 | 16:10:29.7 | +139,2 s |
| reconnexion de l'agent (journal) | - | 16:10:30 | +139,5 s |

Journal de l'agent pendant l'essai (15:59:33 : démarrage de la VM) :
```
2026/12/02 16:08:10 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 16:08:11 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 16:09:01 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 16:09:37 wazuh-syscheckd: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 16:10:30 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 16:10:30 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/02 16:10:31 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
2026/12/02 16:10:32 wazuh-syscheckd: INFO: Agent is now online. Process unlocked, continuing...
```
Le grep a aussi remonté des lignes de démarrage sans rapport avec l'essai (syscheckd qui liste les dossiers surveillés, contenant le mot "inode" ; un message sur le journal système "Journald", à 16:01:03, avant l'essai). Le logcollector n'écrit **aucun** message au moment où il voit la rotation de app.log : au niveau de journal normal, ce changement n'est pas noté.

Observations :
- 1 777 lignes perdues, un seul bloc, aucun doublon.
- Le bloc commence quand la file de 1 024 est pleine (+50 s) et finit à la reconnexion (+139,5 s), exactement comme en E01. La rotation, à +63,5 s, tombe au milieu de ce bloc.
- Il n'y a pas de deuxième bloc après la reconnexion : les lignes écrites dans le nouveau fichier après le retour du serveur sont toutes arrivées.
- 1 024 lignes en retard, jusqu'à 142 s : celles gardées dans la file pendant la panne.
- Manager redémarré en 18 s. Panne démarrée 115 s après le générateur.

Interprétation :
- Calcul de E01 : blocage de 140 s d'après le journal (perte de connexion à 16:08:10, reconnexion à 16:10:30), 140 × 20 = 2 800 lignes, moins 1 024 gardées = 1 776 prévues ; 1 777 observées. La rotation n'ajoute pas de perte qu'on puisse voir.
- H3 dans sa forme de départ (des lignes non lues de l'ancien fichier perdues en plus) n'est pas vérifiée ici. Comme prévu en p. 25, quand la rotation arrive, la file est déjà pleine depuis 13 s et le logcollector lit et jette les lignes au fur et à mesure : il ne reste pas de lignes non lues dans l'ancien fichier.
- Les lignes écrites dans le nouveau fichier entre la rotation et la reconnexion sont perdues, alors que celles écrites après la reconnexion arrivent. L'explication la plus probable : le logcollector a vu la rotation pendant la panne (au plus 64 s après, donc avant +127,5 s, avant la reconnexion), il a ouvert le nouveau fichier, l'a lu et a jeté ces lignes faute de place, comme les autres. S'il ne l'avait vu qu'après la reconnexion, ces lignes auraient été lues avec de la place dans la file et seraient arrivées. Je ne peux pas le vérifier directement, puisque le journal ne note pas la rotation.
- Limite : comme la rotation tombe au milieu des pertes, cet essai ne dit pas si la rotation fait perdre des lignes quand il n'y a pas de panne (par exemple les lignes du début du nouveau fichier). C'est ce que mesurera E06-create.
- Pour H4 : écart maximal de 142 s, comme la durée du blocage.

Prochaine étape :
E05-copytruncate : même essai avec la configuration copytruncate. Prédictions (p. 25) : mêmes pertes que E01 pour le blocage réel (environ 1 776 si le blocage est le même), plus éventuellement quelques lignes écrites entre la copie et le vidage. Comme ici, si la rotation tombe dans le bloc de pertes, ces quelques lignes ne seront pas visibles séparément.

Visa encadrant :            Date :

---

## [p. 27] 2026-12-02 - E05-copytruncate : rotation en mode copytruncate pendant une panne de 2 min (r1)

> **En bref :** même essai que E05-create, mais le fichier est copié puis vidé sur place. On perd 1 577 lignes, ce que donne encore le calcul de E01 (environ 1 580). Pas de perte en plus visible, pas de doublon, et après le retour du serveur toutes les lignes arrivent : le logcollector a bien repris la lecture du fichier vidé. Comme en E05-create, la rotation tombe au milieu des pertes de la panne.

Objectif :
Tester H3 (p. 05) en mode copytruncate. Prédictions et mise en place en p. 25 ; précisions en p. 26.

Prédictions (p. 25 et 26) :
- mêmes pertes que E01 pour le blocage réel, plus éventuellement quelques lignes écrites entre la copie et le vidage, invisibles séparément si la rotation tombe dans le bloc de pertes
- si le logcollector ne voyait pas le vidage, il attendrait que le fichier redépasse son ancienne position : toutes les lignes jusqu'à la fin de l'essai seraient perdues

Protocole :
Comme E05-create (p. 26), avec R=E05-rotation-copytruncate-r1 et le fichier de configuration copytruncate, recréé après le retour au snapshot :
```
sudo tee /etc/labo-rotation-copytruncate.conf > /dev/null <<'EOF'
/var/log/testgen/app.log {
    su labo labo
    rotate 1
    nocompress
    copytruncate
}
EOF
```
Commande de rotation (fenêtre poste-01 n°2) :
```
R=E05-rotation-copytruncate-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo bash -c "sleep 180; date +%s.%N > $D/rotation.txt; logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-copytruncate.conf > $D/logrotate.txt 2>&1; echo ROTATION FAITE"
```
Le grep du journal de l'agent est filtré sur le jour de l'essai, et sans les mots "rotat" et "inode" qui faisaient remonter des lignes sans rapport en p. 26 :
```
grep -iE "testgen|truncat|Lost|lock|queue|buffer|Connected to" agent-ossec.log | grep "2026/12/02" | tail -20
```
Le générateur a écrit 10 800 lignes (540 s × 20).

Fichiers après l'essai :
```
-rw-rw-r-- 1 labo labo 750921 Dec  2 16:36 app.log
-rw-rw-r-- 1 labo labo 402434 Dec  2 16:30 app.log.1
```
app.log.1 est la copie faite à 16:30 ; app.log est le même fichier qu'avant (mêmes droits, pas recréé), vidé à 16:30 puis rempli par gen.py jusqu'à la fin.

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000019779 seconds slow of NTP time, Stratum 11, RMS offset 0.000061311 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E05-rotation-copytruncate-r1/ (app.log, app.log.1, archives.json, agent-ossec.log, labo-rotation-copytruncate.conf, logrotate.txt, chrony.txt, debut.txt, panne-debut.txt, rotation.txt, panne-fin.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E05-rotation-copytruncate-r1</summary>

```
25f818a62c64e0d16b0a11a78b97cead81ca0077a1ca7f223c17dc42deebf3af  agent-ossec.log
b17cbe7e65a2883c6fe8c05e8975aa2bdb0870b8630082247d5a1e05b3d6a07d  app.log
a8bd77bcc346ee620eaff21f16dd5c4e5bcd6c0973397522565540d64f729fbf  app.log.1
d71366935009eacb6fd2c0669fdc8f532aed6df5064f9ef680add31f291ebc32  archives.json
12454b1d326a35d983c3863e8b1b0eb09a72b07e3a49e6f296c6e7676b1a00ce  chrony.txt
f1c5baa6f660edcf6a1ef8ebbd290aadc923b68e76a5fb6e8e963382a2c69fd2  debut.txt
b460ffcae12c68c3084d3712907a7d9298ab091c3797cfde32250a6763ec4e81  labo-rotation-copytruncate.conf
8c07b52166a0bc380853400b4ae72b0d1424d2994382c94ef53d5f61deacfd45  logrotate.txt
91678c9e912319d460c510d483b8d9a2340b538c86bf9a5a2e8144d3ca208e5b  panne-debut.txt
5d06d1e1ed423cbfcc17cccdecabd5158d667e244e46bd3985beceff2233ff5a  panne-fin.txt
801b391aeb4862d3d19fe51c6d9773a139647626aaa3730f41b5549b21408912  rotation.txt
```

</details>

Sortie de logrotate (logrotate.txt, lignes utiles) :
```
rotating log /var/log/testgen/app.log, log->rotateCount is 1
old log /var/log/testgen/app.log.1 does not exist
copying /var/log/testgen/app.log to /var/log/testgen/app.log.1
truncating /var/log/testgen/app.log
```

Sortie de compare.py :
```
RUN=E05-rotation-copytruncate-r1
écrites            : 10800
reçues (distinctes): 9223
perdues            : 1577
   SEQ 3286 à 4862 (1577 lignes), écrites entre 1796225395.7 et 1796225474.5 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.2 s, max 132.0 s
lignes avec un écart > 5 s : 1024
```

Heures (heure de Paris, temps relatif au début de la panne) :

| Événement | Epoch | Heure | Relatif |
|---|---|---|---|
| début du générateur (debut.txt) | 1796225231.374 | 16:27:11.374 | -114,4 s |
| début de panne, arrêt du manager (panne-debut.txt) | 1796225345.751 | 16:29:05.751 | 0 |
| première ligne perdue (SEQ 3286) | 1796225395.7 | 16:29:55.7 | +49,9 s |
| "message queue is full (1024)" (journal) | - | 16:29:56 | +50 s |
| rotation : copie puis vidage (rotation.txt) | 1796225414.142 | 16:30:14.142 | +68,4 s |
| fin de panne, redémarrage du manager (panne-fin.txt) | 1796225467.042 | 16:31:07.042 | +121,3 s |
| dernière ligne perdue (SEQ 4862) | 1796225474.5 | 16:31:14.5 | +128,7 s |
| reconnexion de l'agent (journal) | - | 16:31:16 | +130 s |

Journal de l'agent pendant l'essai (16:21:24 : démarrage de la VM) :
```
2026/12/02 16:21:24 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 16:21:26 wazuh-logcollector: INFO: (1950): Analyzing file: '/var/log/testgen/app.log'.
2026/12/02 16:29:05 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
2026/12/02 16:29:06 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
2026/12/02 16:29:56 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
2026/12/02 16:31:16 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 16:31:16 wazuh-agentd: INFO: Server responded. Releasing lock.
2026/12/02 16:31:16 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
```
Aucun message du logcollector sur le vidage du fichier (le mot "truncat" n'apparaît pas).

Observations :
- 1 577 lignes perdues, un seul bloc, aucun doublon.
- Comme en E05-create, le bloc commence quand la file est pleine (+50 s) et la rotation (+68,4 s) tombe dedans. Il se termine 1,5 s avant la reconnexion notée dans le journal (au lieu de juste avant en p. 26) : environ 30 lignes de différence, de l'ordre de la précision des heures du journal (à la seconde).
- Après la reconnexion, toutes les lignes arrivent, alors qu'elles sont écrites dans le fichier vidé à des positions bien plus petites que celle où le logcollector en était avant le vidage (environ 400 Ko). Le logcollector a donc vu le vidage et repris au début du fichier. Sinon, il aurait attendu que le fichier redépasse 400 Ko, soit environ 3 min à ce débit (environ 2,1 Ko écrits par seconde : 750 921 octets en 357 s dans le nouveau fichier).
- Aucun doublon : il n'a pas relu la copie (app.log.1), qu'il ne surveille pas.
- Manager redémarré en 9 s. Panne démarrée 114 s après le générateur.

Interprétation :
- Calcul de E01 : blocage de 130 à 131 s (selon qu'on prend l'heure de panne-debut.txt ou celle du journal), soit 2 600 à 2 620 lignes moins 1 024 = 1 580 à 1 600 prévues ; 1 577 observées. La rotation n'ajoute pas de perte visible.
- La prédiction pessimiste (vidage non détecté, pertes jusqu'à la fin) est fausse : le vidage est bien détecté.
- Les lignes écrites entre la copie et le vidage, si elles existent, sont dans le bloc de pertes : on ne peut pas les voir séparément ici.
- Comme pour create : H3 dans sa forme de départ n'est pas vérifiée pendant une panne, parce que les pertes de la file pleine recouvrent tout. L'effet propre de chaque mode reste à mesurer sans panne (E06).
- Pour H4 : écart maximal de 132 s, comme la durée du blocage.

Prochaine étape :
E06-create puis E06-copytruncate : les mêmes rotations sans panne, générateur de 300 s, rotation 120 s après le début. Prédictions en p. 25.

Visa encadrant :            Date :

---

## [p. 28] 2026-12-02 - E06-create : rotation en mode create sans panne (r1)

> **En bref :** rotation du fichier (renommé puis recréé) sans aucune panne. Aucune ligne perdue, aucun doublon. Mais pendant presque une minute après la rotation, les lignes arrivent en retard (jusqu'à 56 s) : le logcollector continue de lire l'ancien fichier jusqu'à sa vérification suivante, puis lit le nouveau depuis le début. C'est la première prédiction de p. 25.

Objectif :
Témoin de E05-create (p. 26) : mesurer l'effet de la rotation en mode create seule, sans panne.

Prédictions (p. 25) :
- après la rotation, le logcollector lit encore l'ancien fichier jusqu'à sa prochaine vérification, au plus 64 s plus tard
- s'il lit ensuite le nouveau fichier depuis le début : 0 perte, mais les lignes écrites entre la rotation et la vérification arrivent en retard (jusqu'à 64 s)
- s'il se place à la fin du nouveau fichier : ces lignes sont perdues, jusqu'à 1 280

Protocole :
Retour au snapshot, configuration par défaut, chrony synchronisé (Stratum 11), fichier /etc/labo-rotation-create.conf recréé (p. 25). Pas de panne : deux fenêtres SSH sur poste-01, `sudo -v` dans chacune.
```
# fenêtre poste-01 n°1
R=E06-rotation-create-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo cp /etc/labo-rotation-create.conf $D/
ls -l /var/log/testgen/
# fenêtre poste-01 n°2 (rotation 120 s après), tapée sans Entrée
R=E06-rotation-create-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo bash -c "sleep 120; date +%s.%N > $D/rotation.txt; logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-create.conf > $D/logrotate.txt 2>&1; echo ROTATION FAITE"
# fenêtre poste-01 n°1
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 300 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Récupération comme en p. 26 (archives.json copié depuis siem-01, puis app.log, app.log.1 et le journal de l'agent sur poste-01), avec le grep filtré de p. 27.

Fichiers après l'essai :
```
-rw-r--r-- 1 labo labo 369072 Dec  2 16:51 app.log
-rw-rw-r-- 1 labo labo 243185 Dec  2 16:47 app.log.1
```

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000105182 seconds fast of NTP time, Stratum 11, RMS offset 0.000115240 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E06-rotation-create-r1/ (app.log, app.log.1, archives.json, agent-ossec.log, labo-rotation-create.conf, logrotate.txt, chrony.txt, debut.txt, rotation.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E06-rotation-create-r1</summary>

```
5feeac414e691e8d6b2e9a8a9e79b05eaf0def106f31c852e536a193b14be3fc  agent-ossec.log
a7189c8a73ffb73867a98195ff59f5effbe5b2e59db73c9392de369b9705d3aa  app.log
549aeea9c75703c072d8f68bb1b2e84785a2984ba5a9c486926e77b93c8fe43b  app.log.1
d101e750a67a1126c8a4f075426794488425e6ccdac8fa8374b578b42c81a958  archives.json
881082d3c236bf18568a8f604ab0a806885d0f390897c5421642e1030afa5d62  chrony.txt
0515188ed791b98d8078f1d1be93562d6964a95cf306fb299ad5db7e6e3a022d  debut.txt
fea4a7f3afed2b3e7b79519228b232da811dd6975eb29272e157a91d3d14ff24  labo-rotation-create.conf
9edf4856ebc71bd648318958f75ce3671a99c74e9c5edc14f73f54c1be0d21e4  logrotate.txt
c83002e442d97e9b9f84c03e7d0ad1eecb04246dfb29f529c8d3c2c9fa712a46  rotation.txt
```

</details>

L'empreinte de labo-rotation-create.conf (fea4a7f3...) est la même qu'en E05-create : même configuration de rotation.

Sortie de logrotate : identique à E05-create (p. 26) : renommage de app.log en app.log.1, création du nouvel app.log (0644, labo), script postrotate exécuté.

Sortie de compare.py :
```
RUN=E06-rotation-create-r1
écrites            : 5997
reçues (distinctes): 5997
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 56.4 s
lignes avec un écart > 5 s : 1078
```

Heures (heure de Paris) :

| Événement | Epoch | Heure |
|---|---|---|
| début du générateur (debut.txt) | 1796226363.254 | 16:46:03.254 |
| rotation (rotation.txt) | 1796226477.585 | 16:47:57.585 |

Journal de l'agent pendant l'essai :
```
2026/12/02 16:44:36 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 16:44:37 wazuh-logcollector: INFO: (1950): Analyzing file: '/var/log/testgen/app.log'.
```
Rien d'autre : ni perte de connexion, ni file pleine, ni message sur la rotation.

Observations :
- 5 997 lignes écrites, 5 997 reçues : aucune perte, aucun doublon.
- 1 078 lignes arrivées avec plus de 5 s de retard, jusqu'à 56,4 s, alors qu'il n'y a aucune panne. 1 078 lignes à 20 par seconde, c'est 54 s d'écriture.
- Le seul événement de l'essai est la rotation : ces lignes en retard sont celles écrites juste après elle (le retard maximal, 56 s, correspond à une ligne écrite juste après la rotation et lue vers 16:48:54).
- Le générateur a écrit 5 997 lignes au lieu de 6 000 (3 lignes, soit 0,15 s). Je n'ai pas d'explication sûre : dans les autres essais, le compte tombait juste. Ça ne change rien à la mesure, puisque compare.py part des lignes réellement présentes dans app.log.1 et app.log.
- La rotation a eu lieu 114 s après debut.txt, pas 120 s : j'ai appuyé sur Entrée dans la fenêtre n°2 quelques secondes avant de lancer le générateur. Sans effet, l'heure de la rotation est enregistrée.

Interprétation :
- La première prédiction de p. 25 est la bonne : après la rotation, gen.py écrit dans le nouveau fichier, mais le logcollector garde l'ancien ouvert et ne voit le changement qu'à sa vérification suivante (ici environ 56 s après, ce qui reste sous les 64 s annoncés par le forum). Il lit alors le nouveau fichier depuis le début : rien n'est perdu, mais tout ce qui a été écrit entre-temps arrive d'un coup, en retard.
- H3 n'est pas vérifiée en mode create : la rotation ne fait pas perdre de lignes, que ce soit sans panne (ici) ou pendant une panne (E05-create, p. 26, où les pertes s'expliquent par la panne seule).
- Pour H4 : la rotation crée à elle seule un retard qui peut aller jusqu'à environ une minute, même quand tout marche. Dans le SIEM, les lignes écrites juste après une rotation sont donc rangées jusqu'à une minute trop tard. Le délai dépend du moment de la rotation par rapport à la vérification du logcollector (toutes les 64 s), il change donc d'une fois à l'autre.

Prochaine étape :
E06-copytruncate : même essai avec la configuration copytruncate. Prédictions (p. 25) : quelques lignes perdues au moment de la rotation (moins de 20), puis le même délai de détection avec des lignes en retard ; perte jusqu'à la fin de l'essai si le vidage n'était pas vu (mais E05-copytruncate, p. 27, montre qu'il l'est).

Visa encadrant :            Date :

---

## [p. 29] 2026-12-02 - E06-copytruncate : rotation en mode copytruncate sans panne (r1), et bilan de E05 et E06

> **En bref :** rotation par copie puis vidage, sans panne. On perd 28 lignes : celles écrites dans la seconde et demie avant la rotation, que le logcollector n'avait pas encore lues quand le fichier a été vidé. Puis, comme en mode create, environ 40 s de lignes arrivent en retard. C'est le seul cas où la rotation fait perdre des lignes.

Objectif :
Témoin de E05-copytruncate (p. 27) : mesurer l'effet de la rotation en mode copytruncate seule.

Prédictions (p. 25 et 28) :
- quelques lignes perdues au moment de la rotation (écrites entre la copie et le vidage, moins de 20)
- puis le même délai de détection qu'en create, avec des lignes en retard
- pas de perte jusqu'à la fin de l'essai, puisque E05-copytruncate montre que le vidage est vu

Protocole :
Comme E06-create (p. 28), avec R=E06-rotation-copytruncate-r1 et le fichier /etc/labo-rotation-copytruncate.conf recréé (p. 25, p. 27) :
```
R=E06-rotation-copytruncate-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo bash -c "sleep 120; date +%s.%N > $D/rotation.txt; logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-copytruncate.conf > $D/logrotate.txt 2>&1; echo ROTATION FAITE"
```
Le générateur a écrit 6 000 lignes (300 s × 20).

Fichiers après l'essai :
```
-rw-rw-r-- 1 labo labo 396585 Dec  2 17:07 app.log
-rw-rw-r-- 1 labo labo 251969 Dec  2 17:03 app.log.1
```

Décalage d'horloge relevé juste avant l'essai (chrony.txt) : System time 0.000082451 seconds slow of NTP time, Stratum 11, RMS offset 0.000246728 seconds.

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E06-rotation-copytruncate-r1/ (app.log, app.log.1, archives.json, agent-ossec.log, labo-rotation-copytruncate.conf, logrotate.txt, chrony.txt, debut.txt, rotation.txt, resultat.txt). Empreintes SHA-256 calculées avant tout traitement :

<details><summary>SHA256SUMS de E06-rotation-copytruncate-r1</summary>

```
43c95cc5d13529dd487ecb55a4e4f1b3ad0e6dd55319da57e7236eeada2e8092  agent-ossec.log
c24b0ab376046bedcc05165bd9f5d19ddbce5683f5f3f98683794312a22bdb9a  app.log
bafd7a39c63683a57f7a2ddb4f7c291712aa05c60beecf007cce5d7959509722  app.log.1
ece061e670d3a5bba8c5fb8edf4974d720defc0090386c9f4c15b952ac9196b2  archives.json
eff19c4d64b0770f2e1871189a4a87535ad4af964c31d885d8d054757a5d9526  chrony.txt
f309a1f20e5443838128dbc0fee3c14f8ba6f9e6ed9db6db1ee07142f2f47b15  debut.txt
b460ffcae12c68c3084d3712907a7d9298ab091c3797cfde32250a6763ec4e81  labo-rotation-copytruncate.conf
d74a2efad52209c55818d6b9a6ec95931207141e00aa1ff6d771efc68784bc5e  logrotate.txt
c858b9d828438029709fc1a4256f0f3021d58dc31bb76d1d0f3c34ea0c652fee  rotation.txt
```

</details>

Sortie de logrotate : identique à E05-copytruncate (p. 27) : copie de app.log dans app.log.1, puis vidage de app.log.

Sortie de compare.py :
```
RUN=E06-rotation-copytruncate-r1
écrites            : 6000
reçues (distinctes): 5972
perdues            : 28
   SEQ 2196 à 2223 (28 lignes), écrites entre 1796227432.3 et 1796227433.7 (epoch)
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 44.6 s
lignes avec un écart > 5 s : 831
```

Heures (heure de Paris) :

| Événement | Epoch | Heure |
|---|---|---|
| début du générateur (debut.txt) | 1796227322.559 | 17:02:02.559 |
| première ligne perdue (SEQ 2196) | 1796227432.3 | 17:03:52.3 |
| dernière ligne perdue (SEQ 2223) | 1796227433.7 | 17:03:53.7 |
| lancement de logrotate (rotation.txt) | 1796227433.714 | 17:03:53.714 |

Journal de l'agent pendant l'essai :
```
2026/12/02 17:00:23 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
2026/12/02 17:00:24 wazuh-logcollector: INFO: (1950): Analyzing file: '/var/log/testgen/app.log'.
```
Rien d'autre, aucun message sur le vidage.

Observations :
- 28 lignes perdues, d'un seul bloc, toutes écrites dans les 1,4 s qui précèdent le lancement de logrotate. Aucune ligne perdue après.
- Aucun doublon.
- 831 lignes en retard, jusqu'à 44,6 s : celles écrites après le vidage, jusqu'à ce que le logcollector le voie (831 lignes = 41,5 s d'écriture).
- La rotation a eu lieu 111 s après debut.txt au lieu de 120 s : la commande de rotation a été lancée quelques secondes avant le générateur. Sans effet, l'heure est enregistrée.

Pour comprendre :
Le logcollector ne lit pas le fichier en continu : il passe le lire régulièrement. C'est ce qui explique l'écart normal d'environ 1 s mesuré dans tous les essais (E00, p. 11). À chaque instant, il y a donc à peu près la dernière seconde de lignes écrites mais pas encore lues. En mode create, ce n'est pas grave : l'ancien fichier reste ouvert et le logcollector finit de le lire. En mode copytruncate, ces lignes sont copiées dans app.log.1 (que l'agent ne surveille pas), puis effacées de app.log par le vidage : le logcollector ne les verra jamais.

Interprétation :
- La prédiction est juste sur le fond (quelques lignes perdues au moment de la rotation, puis des lignes en retard, rien perdu ensuite), mais pas sur le détail : 28 lignes au lieu de moins de 20, et ce ne sont pas des lignes écrites entre la copie et le vidage (elles sont toutes écrites avant le lancement de logrotate), mais des lignes écrites avant la copie et pas encore lues. Les lignes écrites entre la copie et le vidage, s'il y en a, en font sans doute partie : la copie de 250 Ko est très rapide.
- C'est exactement le mécanisme de H3 (les lignes pas encore lues du fichier tourné sont perdues), mais à petite échelle : environ une seconde de lignes, et seulement en mode copytruncate.
- Le vidage est vu environ 42 à 45 s après (sous les 64 s), puis le fichier est relu depuis le début : pas d'autre perte.

Bilan de E05 et E06 (H3) :

| | create | copytruncate |
|---|---|---|
| sans panne (E06) | 0 perte ; lignes en retard jusqu'à 56 s | 28 pertes (lignes pas encore lues) ; lignes en retard jusqu'à 45 s |
| pendant une panne de 2 min (E05) | 1 777 pertes = calcul de E01 (1 776) | 1 577 pertes = calcul de E01 (environ 1 580) |

- H3 n'est vérifiée qu'en partie. Une rotation pendant la panne n'ajoute pas de perte visible : quand elle arrive, la file est déjà pleine et le logcollector jette déjà presque tout ce qu'il lit. Les 28 lignes du mode copytruncate, si elles existent aussi en E05, sont noyées dans le bloc de pertes de la panne.
- Sans panne, le mode create ne perd rien, le mode copytruncate perd environ une seconde de lignes.
- Les deux modes retardent les lignes écrites juste après la rotation, jusqu'à environ une minute (délai de vérification du logcollector), ce qui touche aussi H4.
- Un seul essai par variante.

Prochaine étape :
Tous les essais du protocole v2 sont faits. Bilan final en p. 30.

Visa encadrant :            Date :

---

## [p. 30] 2026-12-02 - Bilan final

> **En bref :** quand le serveur Wazuh est injoignable, l'agent ne garde qu'environ 1 024 lignes avec les réglages par défaut, soit moins d'une minute à 20 lignes par seconde ; tout le reste est perdu. Les lignes gardées arrivent sans doublon, mais rangées à l'heure de leur réception, jusqu'à 6 min trop tard dans nos essais. Les pertes se règlent en agrandissant deux files de l'agent.

Rappel de la question (p. 05) :
Quand le serveur Wazuh est injoignable, est-ce que les logs du poste remontent tous au retour, sans perte, sans doublon, avec la bonne heure ? Selon la panne, sa durée et la configuration de l'agent ?

Cadre des résultats : Wazuh 4.14.11, deux VM Ubuntu 24.04 sur un réseau isolé, un fichier texte au format syslog, 20 lignes par seconde, pannes de 1 à 6 min, un seul essai par cas.

### Tous les essais

| Essai | Page | Situation | Lignes perdues | Prédiction écrite avant | Doublons | Écart max |
|---|---|---|---|---|---|---|
| E00 | 11 | sans panne | 0 sur 3 598 | 0 | 0 | 2,3 s |
| E01-1min | 12 | serveur arrêté 1 min | 593 | 0 (H1) : fausse | 0 | 82 s |
| E01-2min | 13 | serveur arrêté 2 min | 1 734 | environ 1 740 (file de 1 024) | 0 | 137 s |
| E01-6min | 14 | serveur arrêté 6 min | 6 379 | environ 6 540 (file de 1 024) | 0 | 372 s |
| E02-1min | 16 | réseau coupé 1 min | 731 | 0 : fausse | 0 | 26 s |
| E02-2min | 17 | réseau coupé 2 min | 1 069 | environ 730 : en partie | 0 | 97 s |
| E02-6min | 18 | réseau coupé 6 min | 5 711 | environ 5 900 | 0 | 344 s |
| E03 | 19 | 6 min, client_buffer 20 000 | 6 577 | environ 6 400 (file de 1 024) | 0 | 382 s |
| E03b | 20 | 6 min, file logcollector 10 000 + client_buffer 20 000 | 0 | 0 | 0 | 372 s |
| E03c | 21 | 6 min, file logcollector 10 000 seule | 2 424 | débordement du client_buffer | 0 | 372 s |
| E04-yes | 23 | 3 min, agent redémarré, only-future-events yes | 2 916 | environ 2 800 | 0 | 102 s |
| E04-no | 24 | 3 min, agent redémarré, only-future-events no | 2 912 | environ 2 900 | 0 | 136 s |
| E05-create | 26 | 2 min, rotation create | 1 777 | calcul de E01 (1 776) | 0 | 142 s |
| E05-copytruncate | 27 | 2 min, rotation copytruncate | 1 577 | calcul de E01 (environ 1 580) | 0 | 132 s |
| E06-create | 28 | rotation create, sans panne | 0 | 0, lignes en retard | 0 | 56 s |
| E06-copytruncate | 29 | rotation copytruncate, sans panne | 28 | moins de 20 | 0 | 45 s |

### Réponse à la question

- **Toutes les lignes ne remontent pas.** Pendant une panne, le logcollector met de côté les lignes dans une file de 1 024 places, puis jette les suivantes jusqu'au retour du serveur. Avec les réglages par défaut : pertes ≈ débit × durée du blocage - 1 024. À 20 lignes par seconde, la marge n'est que de 51 s.
- **Le type de panne compte.** Quand le serveur est arrêté, l'agent le voit tout de suite. Quand le réseau est coupé sans prévenir, l'agent ne s'en aperçoit qu'au bout d'environ 60 s, et perd en plus ce qui était parti dans la connexion morte (le tampon TCP, 490 à 730 lignes dans nos essais).
- **La configuration compte.** Il y a deux files à la suite : celle du logcollector (1 024 par défaut, réglable avec l'option interne logcollector.queue_size) et le client_buffer (5 000 par défaut). Pour une panne franche, les pertes suivent : max(0, débit × blocage - la plus petite des deux files). Avec les deux files agrandies (10 000 et 20 000), une panne de 6 min n'a fait perdre aucune ligne.
- **Il n'y a jamais de doublon**, dans aucun des 16 essais.
- **L'heure n'est pas la bonne** pour les lignes gardées pendant une panne. Wazuh leur donne l'heure de leur réception : l'écart maximal suit la durée du blocage (jusqu'à 382 s). L'heure réelle reste lisible dans le texte de la ligne (full_log).
- **Redémarrer l'agent pendant la panne** efface ce qu'il avait en mémoire. Avec only-future-events à no, il relit ce qui a été écrit pendant son arrêt, mais si le serveur est toujours absent, ça ne réduit pas le total des pertes.
- **La rotation du fichier** ne fait presque rien perdre : rien en mode create, environ une seconde de lignes en mode copytruncate. Elle retarde par contre jusqu'à environ une minute les lignes écrites juste après, même sans panne.

### Ce que deviennent les hypothèses

| Hypothèse | Verdict | En une phrase |
|---|---|---|
| H1 (capacité 5 000) | réfutée telle quelle, mécanisme juste | l'agent garde puis jette au-delà d'une capacité, mais la limite par défaut est la file de 1 024 du logcollector, pas le client_buffer ; le client_buffer ne limite que si l'autre file est plus grande |
| H2 (redémarrage) | vérifiée | la mémoire de l'agent est perdue ; only-future-events à no relit les lignes de l'arrêt, sans réduire les pertes si le serveur est toujours absent |
| H3 (rotation) | vérifiée en partie | seules les lignes pas encore lues sont perdues en mode copytruncate (environ 1 s) ; rien en mode create ; pendant une panne, l'effet est noyé dans les pertes de la panne |
| H4 (horodatage) | vérifiée | le timestamp est l'heure de réception ; l'écart suit la durée du blocage, et la rotation ajoute jusqu'à environ 1 min |

### Ce qu'on peut en tirer pour un vrai poste

Ces pistes viennent de nos essais en laboratoire ; elles ne sont pas testées sur un vrai réseau.
- Ne pas compter sur la configuration par défaut pour tenir une panne : elle couvre moins d'une minute à 20 lignes par seconde, et encore moins sur un poste très actif.
- Agrandir les deux files ensemble (logcollector.queue_size dans local_internal_options.conf, et queue_size du client_buffer dans ossec.conf), à au moins débit × durée de panne à couvrir. Agrandir une seule des deux ne suffit pas (E03, E03c). Le coût en mémoire n'a pas été mesuré.
- Surveiller dans le journal des agents les messages "message queue is full" et "Agent buffer is full" : ce sont les seuls signes que des lignes ont été perdues. Le serveur, lui, ne voit rien.
- Pour reconstituer une chronologie après une panne, se fier à l'heure écrite dans la ligne (full_log), pas au timestamp de Wazuh.
- Préférer la rotation en mode create, avec un signal au programme qui écrit, au mode copytruncate.

### Limites

- Un seul essai par cas (protocole v2, p. 22) : on ne connaît pas la dispersion des résultats. Les calculs tombent juste à quelques dizaines de lignes près et les messages du journal se répètent dans le même ordre, ce qui laisse penser que le comportement est stable, sans le prouver.
- Une seule version de Wazuh (4.14.11), un seul débit (20 lignes par seconde, régulier), un seul type de source (un fichier texte), pannes de 6 min au plus.
- Coupure réseau (E02) testée seulement avec la configuration par défaut.
- Pas testé : redémarrage de l'agent alors que le serveur répond, coût en mémoire des grandes files, débit irrégulier, plusieurs fichiers surveillés, Wazuh 5.0 (envoi par lots en HTTPS, p. 01).
- Trois petits écarts au protocole, sans effet sur les comptages : relevé chrony fait trop tôt en E00 et E04-yes, recalage de l'horloge de 1,1 s pendant E04-yes (vérifié, p. 23), 5 997 lignes au lieu de 6 000 en E06-create (non expliqué, p. 28).

### Pour aller plus loin

- Répéter les cas principaux (E01-6min, E02-2min, E03b, E03c) pour mesurer la dispersion.
- Trouver la taille des deux files qui tient une panne donnée sans perte, et mesurer la mémoire utilisée par l'agent.
- Refaire E02 (coupure silencieuse) avec les files agrandies : la perte du tampon TCP au début reste-t-elle ?
- Tester un redémarrage de l'agent avec le serveur disponible, avec only-future-events yes et no.
- Refaire les essais principaux avec Wazuh 5.0 quand il sera sorti.

Visa encadrant :            Date :

---

## [Bilan] 2026-12-02 - Pistes et explications écartées

Récapitulatif des idées abandonnées au fil des essais, avec la page où chacune est discutée.

| Piste | D'où elle venait | Pourquoi on l'a écartée | Page |
|---|---|---|---|
| L'agent garde jusqu'à 5 000 lignes pendant une panne (H1) | documentation Wazuh | on perd des lignes dès 1 min de panne (593), bien avant 5 000 lignes | p. 12 à 14 |
| Pendant une panne, l'agent ne garde rien | forum Wazuh, 2021 | environ 1 000 lignes sont gardées puis envoyées à chaque essai | p. 12 |
| Si le réseau revient vite, TCP renvoie tout et rien n'est perdu | ma prédiction pour E02 | 731 lignes perdues pour 1 min de coupure | p. 16 |
| L'agent ne réagit qu'au retour du réseau | mon explication après E02 1 min | à 2 et 6 min, il réagit au bout d'environ 60 s, réseau encore coupé | p. 17 |
| La perte du début de E02 a une taille fixe | mon interprétation après E02 2 min | 730 lignes puis 489 : elle suit la taille du tampon TCP, qui varie | p. 18 |
| C'est le client_buffer qui limite (avec les réglages par défaut) | documentation Wazuh, H1 | avec 20 000 places au lieu de 5 000, on perd exactement autant ; en agrandissant la file du logcollector à la place, on ne perd plus rien | p. 19 et 20 |
| Agrandir seulement la file du logcollector suffit | mon hypothèse après E03b | avec le client_buffer par défaut, il déborde au retour du serveur : 2 424 pertes | p. 21 |
| only-future-events à no évite les pertes d'un redémarrage de l'agent | H2, documentation Wazuh | les lignes de l'arrêt sont relues, mais si le serveur est toujours absent elles prennent la place d'autres lignes : 2 912 pertes contre 2 916 | p. 24 |
| Une rotation pendant la coupure fait perdre beaucoup de lignes non lues | H3 | la rotation n'ajoute pas de perte visible pendant une panne ; sans panne, rien en mode create, 28 lignes en mode copytruncate | p. 26 à 29 |
| Les pertes ont lieu pendant la coupure | H1 | quand le client_buffer est la limite, elles ont lieu au retour du serveur, quand tout repart d'un coup | p. 21 |

Les sources lues mais écartées sont expliquées en p. 04.

---


## [Annexes]

### A1. gen.py (générateur de lignes)

À copier dans Labo-Wazuh/outils/gen.py sur le PC (visible dans les VM sous /mnt/hgfs/Labo-Wazuh/outils/gen.py). Il écrit à débit fixe des lignes au format syslog, chacune avec l'identifiant de l'essai (RUN), un numéro qui se suit (SEQ) et l'heure d'écriture en epoch (WRITTEN). C'est ce numéro qui permet de savoir exactement quelles lignes manquent.

Utilisation : `python3 gen.py FICHIER DEBIT RUN_ID`, arrêt par timeout -s INT (ou Ctrl+C). Il affiche à la fin le dernier numéro écrit.

Comment il fonctionne, en clair :
- il ouvre le fichier en mode ajout (il écrit à la suite, sans effacer)
- à chaque tour, il augmente le numéro SEQ, note l'heure exacte et écrit une ligne au format syslog
- il calcule combien de temps attendre pour tenir le débit demandé (20 lignes par seconde = une ligne toutes les 50 ms), même si l'écriture a pris un peu de temps
- quand il reçoit l'ordre d'arrêt (timeout ou Ctrl+C), il vide son tampon d'écriture et affiche le dernier numéro écrit
- s'il reçoit le signal SIGHUP, il ferme et rouvre le fichier : ça servira pour les essais de rotation en mode create (E05), où il faudra écrire dans le nouveau fichier

Version utilisée depuis E00-temoin-r1 (p. 11). Avant, les deux lignes `signal.signal(signal.SIGINT, signal.SIG_IGN)` et `f.flush()` n'existaient pas : un 2e Ctrl+C coupait le message de fin. Les lignes écrites sont les mêmes dans les deux versions.

```python
#!/usr/bin/env python3
"""Écrit des lignes de log numérotées, au format syslog, à débit fixe.

Usage : python3 gen.py FICHIER DEBIT RUN_ID
Exemple : python3 gen.py /var/log/testgen/app.log 20 E01-h1-60s-r1

Ctrl+C pour arrêter. SIGHUP rouvre le fichier (rotation en mode create).
"""
import os, signal, socket, sys, time

path, rate, run = sys.argv[1], float(sys.argv[2]), sys.argv[3]
host, pid = socket.gethostname(), os.getpid()
f = open(path, "a", buffering=1)          # mode ajout : indispensable pour copytruncate

def reopen(*_):
    global f
    f.close()
    f = open(path, "a", buffering=1)

signal.signal(signal.SIGHUP, reopen)
signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt))

seq, t0 = 0, time.time()
try:
    while True:
        seq += 1
        now = time.time()
        stamp = time.strftime("%b %d %H:%M:%S", time.localtime(now))
        f.write(f"{stamp} {host} testgen[{pid}]: RUN={run} SEQ={seq} WRITTEN={now:.3f}\n")
        wait = t0 + seq / rate - time.time()
        if wait > 0:
            time.sleep(wait)
except KeyboardInterrupt:
    signal.signal(signal.SIGINT, signal.SIG_IGN)   # un 2e Ctrl+C ne coupe plus l'affichage
    f.flush()
    print(f"\nRUN={run} : dernier SEQ écrit = {seq}")
```

### A2. compare.py (comparaison écrit / reçu)

À copier dans Labo-Wazuh/outils/compare.py. Il lit les lignes de l'essai dans app.log (ce qui a été écrit) et dans archives.json (ce que Wazuh a reçu, champ full_log), puis affiche : lignes écrites, reçues, perdues avec les plages de numéros, doublons, et l'écart entre le champ timestamp de Wazuh et l'heure d'écriture (min, médiane, max, nombre au-dessus de 5 s).

Utilisation : `python3 compare.py RUN_ID archives.json app.log [app.log.1]`

Comment il fonctionne, en clair :
1. il relit app.log et note, pour chaque numéro SEQ de l'essai, l'heure d'écriture (c'est la liste de référence : ce qui a vraiment été écrit)
2. il relit archives.json, ne garde que les événements de cet essai, retrouve leur numéro dans le texte d'origine (full_log) et compte combien de fois chaque numéro est arrivé
3. il en déduit les numéros manquants (perdus), les numéros arrivés plusieurs fois (doublons), et pour chaque ligne reçue l'écart entre le timestamp de Wazuh et l'heure d'écriture
4. il regroupe les numéros manquants qui se suivent en plages (« SEQ 3227 à 3819 ») pour que ce soit lisible

```python
#!/usr/bin/env python3
"""Compare les lignes écrites sur le poste et celles reçues par Wazuh (archives.json).

Usage : python3 compare.py RUN_ID archives.json app.log [app.log.1 ...]
Le fichier source (et le fichier tourné s'il y a eu rotation) est la vérité terrain.
"""
import collections, json, re, statistics, sys
from datetime import datetime

run, archives, sources = sys.argv[1], sys.argv[2], sys.argv[3:]
pat = re.compile(r"RUN=(\S+) SEQ=(\d+) WRITTEN=([\d.]+)")

# 1. Ce qui a été écrit sur le poste
written = {}
for path in sources:
    for line in open(path, errors="replace"):
        m = pat.search(line)
        if m and m.group(1) == run:
            written[int(m.group(2))] = float(m.group(3))

# 2. Ce que Wazuh a reçu
received = collections.Counter()
ecart = {}
for line in open(archives, errors="replace"):
    if f"RUN={run} " not in line:
        continue
    ev = json.loads(line)
    m = pat.search(ev.get("full_log", ""))
    if not m or m.group(1) != run:
        continue
    seq = int(m.group(2))
    received[seq] += 1
    ts = datetime.strptime(ev["timestamp"], "%Y-%m-%dT%H:%M:%S.%f%z").timestamp()
    ecart.setdefault(seq, ts - float(m.group(3)))

def plages(nums):
    out = []
    for n in sorted(nums):
        if out and n == out[-1][1] + 1:
            out[-1][1] = n
        else:
            out.append([n, n])
    return out

missing = [s for s in written if received[s] == 0]
dups = sum(c - 1 for c in received.values() if c > 1)
extra = [s for s in received if s not in written]

print(f"RUN={run}")
print(f"écrites            : {len(written)}")
print(f"reçues (distinctes): {len(written) - len(missing)}")
print(f"perdues            : {len(missing)}")
for a, b in plages(missing)[:20]:
    print(f"   SEQ {a} à {b} ({b - a + 1} lignes), écrites entre {written[a]:.1f} et {written[b]:.1f} (epoch)")
print(f"doublons           : {dups}")
if extra:
    print(f"reçues mais absentes du fichier source : {len(extra)}")
if ecart:
    v = sorted(ecart.values())
    print(f"écart timestamp Wazuh - heure d'écriture : min {v[0]:.1f} s, "
          f"médiane {statistics.median(v):.1f} s, max {v[-1]:.1f} s")
    print(f"lignes avec un écart > 5 s : {sum(1 for x in v if x > 5)}")
```

### A3. Configuration de l'agent (poste-01)

/var/ossec/etc/ossec.conf est celui installé par le paquet wazuh-agent 4.14.11 pour Ubuntu 24.04, avec le serveur 10.10.10.10 (donné à l'installation) et un seul ajout : le bloc localfile de app.log (p. 09). Blocs utiles pour les essais, tels qu'ils sont dans le snapshot :

```xml
  <client>
    <server>
      <address>10.10.10.10</address>
      <port>1514</port>
      <protocol>tcp</protocol>
    </server>
    <config-profile>ubuntu, ubuntu24, ubuntu24.04</config-profile>
    <notify_time>20</notify_time>
    <time-reconnect>60</time-reconnect>
    <auto_restart>yes</auto_restart>
    <crypto_method>aes</crypto_method>
    <enrollment>
      <enabled>yes</enabled>
      <agent_name>poste-01</agent_name>
      <authorization_pass_path>etc/authd.pass</authorization_pass_path>
    </enrollment>
  </client>

  <client_buffer>
    <!-- Agent buffer options -->
    <disabled>no</disabled>
    <queue_size>5000</queue_size>
    <events_per_second>500</events_per_second>
  </client_buffer>

  <localfile>
    <log_format>syslog</log_format>
    <location>/var/log/testgen/app.log</location>
  </localfile>
```

Valeurs par défaut qui comptent et qui ne sont pas écrites dans le fichier : only-future-events = yes (p. 01), file du logcollector = 1 024 (message du journal, p. 12 ; réglable avec l'option interne logcollector.queue_size, p. 19 et 20).

Changements par essai (faits après le retour au snapshot, jamais enregistrés dans le snapshot) :

| Essai | Changement |
|---|---|
| E03 | queue_size du client_buffer 5000 → 20000 (sed, p. 19) |
| E03b | comme E03, plus `logcollector.queue_size=10000` ajouté à /var/ossec/etc/local_internal_options.conf (p. 20) |
| E03c | seulement `logcollector.queue_size=10000` dans local_internal_options.conf, client_buffer laissé à 5000 (p. 21) |
| E04-no | `<only-future-events>no</only-future-events>` ajouté dans le bloc localfile de app.log (p. 24) |
| E05, E06 | aucun changement de l'agent ; fichiers de configuration de logrotate créés dans /etc (p. 25) |

### A4. Configuration du serveur (siem-01)

Configuration par défaut de l'installation tout-en-un de Wazuh 4.14.11, avec une seule modification : `<logall_json>yes</logall_json>` dans la section global (p. 08). Elle fait écrire tous les événements reçus dans /var/ossec/logs/archives/archives.json, pas seulement ceux qui déclenchent une alerte.

### A5. Configuration de chrony

```
# siem-01 : /etc/chrony/conf.d/labo.conf
allow 10.10.10.0/24
local stratum 10

# poste-01 : /etc/chrony/conf.d/labo.conf (lignes pool de /etc/chrony/chrony.conf commentées)
server 10.10.10.10 iburst
```
