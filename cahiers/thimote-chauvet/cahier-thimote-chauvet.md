# Cahier de labo - Thimoté Chauvet

Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

Ce cahier est le seul document du projet pour ma partie : tout ce qu'il faut pour comprendre et refaire les essais est dedans (commandes, configurations, code des outils en annexe, sorties). Les fichiers bruts (app.log, archives.json, journaux de l'agent) sont trop gros pour être recopiés : ils restent sur mon PC, dans le dossier partagé Labo-Wazuh, et leurs empreintes SHA-256 sont notées en annexe A6.

## Sommaire

| Page | Date | Titre |
|---|---|---|
| - | - | Le projet en bref, le trajet d'une ligne de log, le glossaire (juste après ce sommaire) |
| 01 | 2026-12-01 | Fiche de lecture : documentation Wazuh (file de l'agent) |
| 02 | 2026-12-01 | Fiche de lecture : réponses du forum Wazuh sur l'agent déconnecté |
| 03 | 2026-12-01 | Fiche de lecture : Arnus (2017) |
| 04 | 2026-12-01 | Sources écartées |
| 05 | 2026-12-01 | Fiche projet |
| 06 | 2026-12-01 | Protocole v1 |
| 07 | 2026-12-01 | Installation des deux VM |
| 08 | 2026-12-01 | Installation de Wazuh 4.14.11 sur siem-01 |
| 09 | 2026-12-01 | Agent sur poste-01, fichier surveillé, horloges, premiers tests |
| 10 | 2026-12-01 | Coupure d'Internet et snapshot témoin |
| 11 | 2026-12-01 | E00 : témoin sans coupure |
| 12 | 2026-12-01 | E01 : serveur arrêté 1, 2 et 6 min, et bilan |
| 13 | 2026-12-01/02 | E02 : réseau coupé 1, 2 et 6 min, et bilan |
| 14 | 2026-12-02 | E03, E03b, E03c : d'où vient la limite de 1 024 lignes ? |
| 15 | 2026-12-02 | Protocole v2 |
| 16 | 2026-12-02 | E04 : agent redémarré pendant la panne, et bilan |
| 17 | 2026-12-02 | E05 et E06 : rotation du fichier, et bilan |
| 18 | 2026-12-02 | Bilan final |
| B | 2026-12-02 | Pistes et explications écartées |
| A | - | Annexes : code des outils, configurations, empreintes des fichiers bruts |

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

Relevés (extraits ; sorties complètes dans Labo-Wazuh/results/install/ sur le PC) :
```
siem-01   ens33 192.168.142.144/24   ens34 10.10.10.10/24
poste-01  ens33 192.168.142.146/24   ens34 10.10.10.20/24
Operating System: Ubuntu 24.04.5 LTS     Kernel: Linux 6.8.0-151-generic     Virtualization: vmware
```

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

Relevés (extraits du journal de l'assistant, 2e tentative ; le mot de passe admin n'est pas recopié) :
```
01/12/2026 15:23:04 INFO: Starting Wazuh installation assistant. Wazuh version: 4.14.11
01/12/2026 15:23:25 INFO: Installation cleaned.
01/12/2026 15:37:15 INFO: Wazuh repository added.
01/12/2026 15:38:05 INFO: Wazuh indexer cluster initialized.
01/12/2026 15:40:59 INFO: wazuh-manager service started.
01/12/2026 15:41:13 INFO: filebeat service started.
01/12/2026 15:47:09 INFO: wazuh-dashboard service started.
01/12/2026 15:49:31 INFO: Installation finished.
```
wazuh-control info : `WAZUH_VERSION="v4.14.11"`, `WAZUH_REVISION="rc2"`, `WAZUH_TYPE="server"`.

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

chronyc tracking sur poste-01 (extrait) : `Reference ID : 0A0A0A0A (10.10.10.10)`, `Stratum : 4`, `System time : 0.000000111 seconds fast of NTP time`, `Leap status : Normal`.

Sortie de compare.py pour TEST2 :
```
RUN=TEST2
écrites            : 81
reçues (distinctes): 81
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 1.1 s, max 1.9 s
lignes avec un écart > 5 s : 0
```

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

Fichiers bruts des tests : gardés sur le PC dans Labo-Wazuh/results/test/ (app.log et archives.json, qui contiennent TEST1, TEST2 et TEST3) ; empreintes en annexe A6.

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

Fichiers bruts : gardés sur le PC dans Labo-Wazuh/results/E00-temoin-r1/ (app.log, archives.json, agent-ossec.log, chrony.txt, debut.txt, resultat.txt) ; empreintes en annexe A6.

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

## [p. 12] 2026-12-01 - E01 : serveur arrêté 1, 2 et 6 min, et bilan de la série

> **En bref :** on arrête le serveur Wazuh pendant 1, 2 puis 6 min. Contrairement à H1, on perd des lignes dès 1 min (593, puis 1 734, puis 6 379). L'agent garde environ 1 024 lignes, quelle que soit la durée, puis jette toutes les suivantes jusqu'au retour du serveur.

Objectif :
Tester H1 (p. 05) avec une panne franche : arrêt du service wazuh-manager sur siem-01.

Prédictions écrites avant le premier essai (p. 05 et 06) :
- si H1 est vraie (l'agent garde jusqu'à 5 000 événements) : 0 perte à 1 et 2 min, environ 2 200 à 6 min
- si rien n'est gardé pendant la coupure (autre version du forum, p. 02) : presque toutes les lignes de la coupure perdues

Protocole (protocole v1, p. 06) :
Retour au snapshot, agent Active, `chronyc sources` affiche "^* 10.10.10.10". Deux fenêtres SSH, une sur siem-01 et une sur poste-01. Seules la durée de la panne et celle du générateur changent d'un essai à l'autre :

| Essai | Durée de panne (DUREE) | Générateur (TOTAL) |
|---|---|---|
| E01-stop-1min-r1 | 60 s | 480 s |
| E01-stop-2min-r1 | 120 s | 540 s |
| E01-stop-6min-r1 | 360 s | 780 s |

1. Sur siem-01, taper la commande de panne sans appuyer sur Entrée (ici pour 1 min) :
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
3. Le générateur s'arrête seul. Attendre encore 2 min, puis sur siem-01 : `sudo cp /var/ossec/logs/archives/archives.json $D/`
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
Les heures en epoch sont converties en heure de Paris avec `date -d @<epoch> +%H:%M:%S.%3N`. Fichiers bruts de chaque essai : sur le PC, dans Labo-Wazuh/results/<nom de l'essai>/ ; empreintes en annexe A6.

Pour comprendre :
Comment lire la sortie de compare.py (code en annexe A2) :
- « perdues » : les numéros SEQ écrits sur le poste et jamais arrivés, avec les plages de numéros et leurs heures d'écriture
- « écart » : le retard entre l'écriture d'une ligne et l'heure que Wazuh lui a donnée
- « lignes avec un écart > 5 s » : celles gardées pendant la panne et arrivées en retard (en temps normal, l'écart est d'environ 1 s, p. 11)

### E01-stop-1min-r1 (1 min)

Horloge avant l'essai (chrony.txt) : System time 0.000000027 seconds slow of NTP time, Stratum 11.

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

| Événement | Heure |
|---|---|
| début du générateur | 19:19:28.860 |
| début de panne (arrêt du manager) | 19:21:21.234 |
| première ligne perdue (SEQ 3227) | 19:22:10.4 |
| fin de panne (redémarrage demandé) | 19:22:23.265 |
| dernière ligne perdue (SEQ 3819) | 19:22:40.0 |

Journal de l'agent (lignes clés) :
```
19:21:21 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
19:21:21 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
19:22:11 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
19:22:41 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations :
- L'agent voit la panne dans la seconde ("Lost connection" à 19:21:21).
- 50 s plus tard, le logcollector écrit "message queue is full (1024)". À 20 lignes/s, 1 024 lignes prennent 51,2 s.
- Les pertes commencent au moment où cette file est pleine et s'arrêtent juste avant la reconnexion (19:22:41).
- Le manager a mis environ 18 s à redémarrer : l'agent est resté bloqué 80 s, pas 60.
- 1 007 lignes arrivées en retard (jusqu'à 81,9 s), aucun doublon.
- Écart au protocole : panne démarrée 112 s après le générateur au lieu de 120 s (Entrée validée un peu avant). Sans effet, les heures sont enregistrées.

Pour comprendre :
Le schéma du début du cahier aide ici. wazuh-logcollector lit le fichier et passe les lignes à wazuh-agentd, qui les envoie au serveur. Entre les deux, il y a une file d'attente de 1 024 lignes. Dès que la connexion est perdue, le logcollector se met en pause (« Process locked ») : il lit encore, mais ne peut plus rien transmettre. Sa file se remplit en 51 s, puis tout ce qui arrive ensuite est jeté (« Log lines may be lost »). À ce stade, on ne sait pas encore si le client_buffer de 5 000 joue un rôle : c'est l'objet de E03 (p. 14).

Interprétation :
- H1 est réfutée sur cet essai : environ 1 200 lignes pendant la coupure, bien en dessous de 5 000, et on en perd déjà 593.
- La version « rien n'est gardé » est réfutée aussi : environ 1 000 lignes écrites pendant la coupure ont été gardées puis envoyées.
- Ce qui colle : le logcollector garde 1 024 lignes puis jette les suivantes. 80 s de blocage × 20 = 1 600 lignes, moins 1 024 = 576 prévues, 593 observées.

Prédictions écrites avant les essais de 2 et 6 min (temps de redémarrage d'environ 18 s compris) :

| Coupure | Lignes pendant le blocage | Si limite 5 000 (H1) | Si limite 1 024 |
|---|---|---|---|
| 2 min | environ 2 760 | 0 | environ 1 740 |
| 6 min | environ 7 560 | environ 2 560 | environ 6 540 |

### E01-stop-2min-r1 (2 min)

Horloge avant l'essai : System time 0.000111134 seconds fast of NTP time, Stratum 11.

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

| Événement | Heure |
|---|---|
| début du générateur | 19:47:52.064 |
| début de panne | 19:49:45.476 |
| première ligne perdue (SEQ 3238) | 19:50:34.0 |
| fin de panne | 19:51:47.394 |
| dernière ligne perdue (SEQ 4971) | 19:52:00.7 |

Journal de l'agent (lignes clés) :
```
19:49:45 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
19:50:35 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
19:51:58 wazuh-agentd: INFO: Server responded. Releasing lock.
19:52:00 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
```

Observations :
- Même enchaînement qu'à 1 min : file pleine 50 s après la perte de connexion, pertes jusqu'au déblocage du logcollector (19:52:00, 2 s après l'agent).
- Manager redémarré en 10,6 s. Le module d'intégrité des fichiers (syscheckd) est lui aussi bloqué pendant la panne.
- 1 043 lignes en retard (jusqu'à 137 s), aucun doublon. Panne démarrée 113 s après le générateur.

Interprétation :
- Prédiction avec la limite de 1 024 : environ 1 740 ; observé : 1 734. Celle de H1 (0) est fausse une deuxième fois.
- Le nombre de lignes gardées ne change pas entre 1 et 2 min (1 007 et 1 043) : c'est une capacité fixe, pas une durée.

### E01-stop-6min-r1 (6 min)

Horloge avant l'essai : System time 0.001383744 seconds fast of NTP time, Stratum 11.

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

| Événement | Heure |
|---|---|
| début du générateur | 21:20:15.740 |
| début de panne | 21:22:08.810 |
| première ligne perdue (SEQ 3281) | 21:22:59.8 |
| fin de panne | 21:28:10.293 |
| dernière ligne perdue (SEQ 9659) | 21:28:18.7 |

Journal de l'agent (lignes clés) :
```
21:22:09 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
21:23:00 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
21:28:19 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations :
- Même enchaînement. Manager redémarré en 8,7 s, blocage d'environ 371 s.
- 1 034 lignes en retard (jusqu'à 372 s), aucun doublon.

Interprétation :
- Prédiction avec la limite de 1 024 : environ 6 540 (calculée avec 18 s de redémarrage) ; recalculée avec le blocage réel (371 s, 7 424 lignes) : 6 400 ; observé : 6 379.
- Celle de H1 (environ 2 560) est fausse : on perd 2,5 fois plus.

### Bilan de la série E01

| Coupure | Blocage réel | Perdues | Prévu limite 5 000 (H1) | Prévu limite 1 024 | Lignes en retard | Écart max |
|---|---|---|---|---|---|---|
| 1 min | 80 s | 593 | 0 | 576 | 1 007 | 81,9 s |
| 2 min | environ 135 s | 1 734 | 0 | environ 1 676 | 1 043 | 137,0 s |
| 6 min | environ 371 s | 6 379 | environ 2 424 | environ 6 400 | 1 034 | 372,0 s |

(colonnes « prévu » recalculées avec le blocage réel ; les prédictions faites avant chaque essai sont plus haut)

- H1 est réfutée sur les trois durées : l'agent ne garde pas 5 000 événements pendant une panne.
- « Rien n'est gardé » est réfutée aussi : environ 1 000 à 1 040 lignes sont gardées à chaque fois.
- Ce qui colle aux trois essais : pertes ≈ débit × durée du blocage - 1 024 (la file du logcollector citée dans le journal).
- Pour H4 : l'écart maximal est à chaque fois à peu près égal à la durée du blocage ; les lignes gardées sont horodatées à leur réception.
- Un seul essai par durée.

Ce que ça veut dire concrètement :
À 20 lignes par seconde, l'agent n'a qu'environ 51 s de marge. Au-delà, chaque seconde de panne coûte 20 lignes. Un poste très actif remplit la file en quelques secondes, un poste calme peut tenir plusieurs minutes. Les lignes gardées arrivent, mais rangées à l'heure de leur arrivée (jusqu'à 6 min de décalage ici).

Prochaine étape :
E02 : même question avec une coupure réseau silencieuse au lieu d'un arrêt du serveur.

Visa encadrant :            Date :

---

## [p. 13] 2026-12-01 et 2026-12-02 - E02 : réseau coupé 1, 2 et 6 min, et bilan de la série

> **En bref :** cette fois le serveur reste allumé, mais on jette en silence les paquets du poste. L'agent ne s'en aperçoit qu'au bout d'environ 60 s, et perd tout ce qu'il avait envoyé dans la connexion morte (490 à 730 lignes, le contenu du tampon TCP). S'il reste bloqué plus longtemps, on retrouve ensuite les pertes de E01.

Objectif :
Tester H1 avec une coupure réseau, plus proche d'un câble débranché ou d'un pare-feu que d'un arrêt du serveur.

Pour comprendre :
Quand on arrête le manager (E01), le système du serveur ferme la connexion et l'agent est prévenu immédiatement. Quand on jette les paquets en silence, aucun message n'arrive : l'agent continue d'envoyer et ne s'aperçoit du problème qu'en ne recevant plus de réponses. notify_time (20 s) est l'intervalle des signes de vie envoyés par l'agent ; time-reconnect (60 s) est le temps sans réponse au bout duquel il considère la connexion comme morte (annexe A3). TCP, le protocole qui transporte les données, renvoie normalement les paquets non confirmés : d'où l'idée qu'une coupure courte pourrait ne rien faire perdre.

Prédictions écrites le 2026-12-01, avant le premier essai :
1. Si H1 était vraie (limite de 5 000) : 0 perte à 1 et 2 min.
2. Avec ce qu'on a vu en E01 :
   - si la coupure est plus courte que le temps de réaction de l'agent (20 à 60 s attendus), TCP renvoie tout au retour du réseau : 0 perte, lignes en retard
   - sinon, les lignes envoyées dans la connexion morte avant sa réaction sont perdues (jusqu'à 60 s × 20 = 1 200), en plus des pertes au-delà de 1 024 pendant le blocage
3. Écart maximal d'horodatage d'environ la durée de la coupure (H4).

Protocole :
Retour au snapshot, agent Active, chrony "^* 10.10.10.10". nft testé avant (`sudo nft add table inet test && sudo nft list tables && sudo nft delete table inet test`). Le serveur n'est pas touché. Fenêtres SSH : poste-01 n°1 (générateur), poste-01 n°2 (coupure), siem-01 (récupération d'archives.json), et à partir de 2 min une fenêtre poste-01 n°3 pour relever le tampon TCP.

| Essai | Coupure (DUREE) | Générateur (TOTAL) | Relevés ss |
|---|---|---|---|
| E02-reseau-1min-r1 | 60 s | 480 s | aucun |
| E02-reseau-2min-r1 | 120 s | 540 s | 110 |
| E02-reseau-6min-r1 | 360 s | 780 s | 160 |

Fenêtre poste-01 n°2, commande de coupure tapée sans Entrée (ici pour 1 min) :
```
R=E02-reseau-1min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; nft add table inet labo; nft add chain inet labo out '{ type filter hook output priority 0; }'; nft add rule inet labo out tcp dport 1514 drop; echo COUPURE EN COURS; sleep 60; date +%s.%N > $D/panne-fin.txt; nft delete table inet labo; echo PANNE TERMINEE"
```
La règle jette (drop) les paquets du poste vers le port 1514 du serveur. Supprimer la table « labo » enlève la règle. En cas de problème : `sudo nft delete table inet labo` ; après l'essai, `sudo nft list tables` ne doit plus afficher labo.

Fenêtre poste-01 n°3 (2 et 6 min seulement), lancée juste avant le générateur :
```
for i in $(seq 1 110); do echo "--- $(date +%H:%M:%S)"; ss -tn dst 10.10.10.10:1514; sleep 5; done | tee $D/ss.txt
```
Fenêtre poste-01 n°1 : chrony, debut.txt et générateur comme en E01 (p. 12), puis Entrée tout de suite dans la fenêtre n°2. Récupération comme en E01, en ajoutant "Partial" au grep. Résumé du Send-Q : `awk '/^---/{t=$2} /1514/{print t, $1, "Send-Q=" $3}' ss.txt`.

Pour comprendre :
ss affiche les connexions réseau. La colonne Send-Q donne le nombre d'octets envoyés par un programme mais pas encore confirmés par le destinataire (le tampon d'envoi). ESTAB : connexion établie ; SYN-SENT : nouvelle connexion qui attend une réponse ; FIN-WAIT-1 : connexion en train de se fermer.

### E02-reseau-1min-r1 (1 min), 2026-12-02

Horloge avant l'essai : System time 0.000002131 seconds slow of NTP time, Stratum 11.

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

| Événement | Heure |
|---|---|
| première ligne perdue (SEQ 2215) | 09:05:46.6 |
| début de la coupure | 09:05:47.847 |
| dernière ligne perdue (SEQ 2945) | 09:06:23.1 |
| fin de la coupure | 09:06:47.865 |

Journal de l'agent (lignes clés) :
```
09:06:47 wazuh-agentd: WARNING: Partial write to server: message framing may be corrupted, reconnecting.
09:06:48 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
09:06:48 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations :
- Pendant toute la coupure, rien dans le journal : ni perte de connexion, ni file pleine.
- L'agent réagit à 09:06:47, la seconde où le réseau revient ("Partial write"), et se reconnecte aussitôt.
- 731 lignes perdues, écrites entre 1,2 s avant la coupure et 35,3 s après. Les lignes de la fin de la coupure (environ 25 s) arrivent en retard (448, jusqu'à 26,4 s).

Pour comprendre :
Quand un programme envoie des données, le système les met dans un tampon d'envoi (Send-Q) et les garde jusqu'à ce que le serveur confirme les avoir reçues. Pour l'agent, une fois déposées dans ce tampon, elles sont « envoyées ». Si le serveur ne répond plus, le tampon se remplit, et si la connexion est abandonnée, son contenu est jeté avec elle. Comme des lettres déposées dans une boîte que plus personne ne relève : si on enlève la boîte, les lettres partent avec.

Interprétation :
- Mes deux prédictions sont fausses : TCP n'a pas tout renvoyé, et l'agent n'a pas réagi entre 20 et 60 s.
- Explication proposée : l'agent a écrit dans la connexion TCP tant que le tampon d'envoi avait de la place (environ 36 s de lignes), puis a gardé les lignes suivantes chez lui. Au retour du réseau, il a abandonné l'ancienne connexion : son tampon est perdu, ce qu'il gardait est envoyé. (Corrigé après l'essai de 2 min : il ne réagit pas au retour du réseau mais au bout d'environ 60 s, qui tombaient ici au même moment.)

Prédictions écrites avant l'essai de 2 min, pour tester cette explication :
- pertes à peu près égales à celles de 1 min (environ 730), car la taille du tampon ne dépend pas de la durée
- Send-Q qui monte au début de la coupure puis reste bloqué
- si les pertes doublent (environ 1 460), l'explication est fausse

### E02-reseau-2min-r1 (2 min), 2026-12-02

Horloge avant l'essai : System time 0.000007824 seconds fast of NTP time, Stratum 11.

Écart au protocole v1 : le relevé ss n'était pas prévu, je l'ajoute pour tester l'explication. Ma première commande de résumé de ss.txt lisait la mauvaise colonne (Recv-Q au lieu de Send-Q) ; les données brutes sont bonnes, le tableau est relu avec la commande awk ci-dessus.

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

| Heure | Source | Événement |
|---|---|---|
| 09:35:25.8 | compare.py | première ligne perdue du bloc 1 |
| 09:35:26.178 | panne-debut.txt | début de la coupure |
| 09:35:29 à 09:36:04 | ss.txt | Send-Q monte : 8 076, 30 380, 45 562, 68 122, 83 066, 105 594, 120 968, 137 560 octets |
| 09:36:02.3 | compare.py | dernière ligne perdue du bloc 1 |
| 09:36:04 à 09:36:24 | ss.txt | Send-Q bloqué à 137 560 octets |
| 09:36:27 | journal | "Partial write ... reconnecting" (61 s après le début) |
| 09:36:28 | journal | "Lost connection with manager", puis nouvelle connexion en SYN-SENT |
| 09:37:18.9 | compare.py | première ligne perdue du bloc 2 |
| 09:37:19 | journal | "message queue is full (1024)" |
| 09:37:26.201 | panne-fin.txt | fin de la coupure |
| 09:37:35.8 | compare.py | dernière ligne perdue du bloc 2 |
| 09:37:36 | journal | "Connected to the server", "Releasing lock" |

Observations :
- Bloc 1 : 730 lignes, presque exactement comme à 1 min (731). Pendant ces 36 s, le Send-Q monte jusqu'à 137 560 octets puis se bloque : environ 188 octets par ligne perdue.
- L'agent réagit à 61 s, réseau encore coupé.
- Ensuite, même mécanisme que E01 : file pleine 51 s après le blocage, puis bloc 2 de 339 lignes jusqu'à la reconnexion.
- Les lignes écrites entre 36 et 61 s de coupure ne sont pas perdues : l'agent n'arrive plus à écrire dans la connexion et les garde. 1 564 lignes en retard (jusqu'à 96,7 s), aucun doublon.

Interprétation :
- L'explication est confirmée pour le bloc 1 : il correspond au contenu du tampon d'envoi TCP, perdu quand l'agent abandonne la connexion.
- Correction : l'agent réagit au bout d'environ 60 s (time-reconnect), pas au retour du réseau.
- Bloc 2 non prévu : calcul de E01, 16,9 s × 20 = 338 lignes, 339 observées.

Prédiction écrite avant l'essai de 6 min : bloc 1 d'environ 730 ; réaction vers 61 s ; blocage d'environ 309 s, soit 6 180 lignes, dont environ 5 160 perdues au-delà de 1 024 ; total environ 5 900. Si le client_buffer était la limite (H1) : environ 2 200.

### E02-reseau-6min-r1 (6 min), 2026-12-02

Horloge avant l'essai : System time 0.000000001 seconds slow of NTP time, Stratum 11. (Le « RMS offset » de 0,8 s affiché dans chrony.txt est une moyenne qui inclut la correction de l'horloge faite au démarrage ; au moment de l'essai, le décalage était de 1 ns.)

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

| Heure | Relatif | Source | Événement |
|---|---|---|---|
| 10:02:17.334 | 0 | panne-debut.txt | début de la coupure |
| 10:02:20 à 10:02:45 | | ss.txt | Send-Q monte : 7 758, 29 790, 44 414, 67 144, 82 326, 91 224 octets, puis reste bloqué |
| 10:02:41.6 | +24,3 s | compare.py | dernière ligne perdue du bloc 1 |
| 10:03:13 | +55,7 s | journal | "Partial write ... reconnecting" |
| 10:04:02.2 | +104,9 s | compare.py | première ligne perdue du bloc 2 |
| 10:04:03 | | journal | "message queue is full (1024)" |
| 10:08:17.368 | +360,0 s | panne-fin.txt | fin de la coupure |
| 10:08:23 | +365,7 s | journal | "Connected to the server", "Releasing lock" |

Observations :
- Bloc 1 : 489 lignes seulement. Le Send-Q plafonne cette fois à 91 224 octets : 187 octets par ligne, comme à 2 min.
- L'agent abandonne la connexion à 55,7 s.
- Bloc 2 : 5 222 lignes ; blocage de 311 s, 6 220 lignes, moins 1 024 = 5 196 prévues.
- 1 620 lignes en retard (jusqu'à 343,6 s), aucun doublon.

Interprétation :
- Total 5 711, proche de la prédiction (environ 5 900) et loin de H1 (environ 2 200). L'écart vient du bloc 1, plus petit que prévu.
- La perte du début ne dépend pas de la durée, mais elle n'est pas fixe : elle suit la taille atteinte par le tampon d'envoi TCP, qui varie d'un essai à l'autre. Je pense que c'est le système qui ajuste ce tampon tout seul, je ne l'ai pas vérifié.

### Bilan de la série E02

| Coupure | Réaction de l'agent | Send-Q max | Bloc 1 (tampon TCP) | Bloc 2 (après blocage) | Total | Prévu H1 | Écart max |
|---|---|---|---|---|---|---|---|
| 1 min | 60 s (fin de coupure) | non mesuré | 731 | 0 | 731 | 0 | 26,4 s |
| 2 min | environ 61 s | 137 560 o | 730 | 339 | 1 069 | 0 | 96,7 s |
| 6 min | 55,7 s | 91 224 o | 489 | 5 222 | 5 711 | environ 2 200 | 343,6 s |

Comparaison avec E01 :
- Serveur arrêté : l'agent le voit tout de suite et ne perd que ce qui dépasse 1 024 lignes.
- Réseau coupé en silence : l'agent ne voit rien pendant environ 60 s et perd en plus le tampon TCP. Ce n'est pas toujours pire : à 1 min on perd plus (731 contre 593), à 6 min moins (5 711 contre 6 379), car le blocage commence environ 56 s plus tard.
- Dans les deux cas, H1 est réfutée et l'écart maximal suit la durée de la coupure (H4).
- Un seul essai par durée, et le bloc 1 varie d'un essai à l'autre.

Prochaine étape :
E03 : savoir si la limite vient du client_buffer ou de la file du logcollector.

Visa encadrant :            Date :

---

## [p. 14] 2026-12-02 - E03, E03b, E03c : d'où vient la limite de 1 024 lignes ?

> **En bref :** trois pannes de 6 min en changeant la taille des files de l'agent. Agrandir le client_buffer seul ne change rien (E03). Agrandir aussi la file du logcollector supprime toutes les pertes (E03b). Agrandir seulement la file du logcollector ne suffit pas : le client_buffer déborde au retour du serveur (E03c). Il faut agrandir les deux.

Objectif :
E01 et E02 montrent une limite d'environ 1 024 lignes, alors que H1 parlait du client_buffer (5 000). On refait E01-stop-6min en changeant une seule chose à la fois. E03b et E03c sont des ajouts au protocole v1, décidés après E03.

Pour comprendre :
- Le client_buffer est la file de l'agent décrite par la documentation (p. 01) : 5 000 places, vidée vers le serveur à 500 événements par seconde au plus. Il se règle dans ossec.conf (ligne `<queue_size>`, annexe A3).
- La file du logcollector (1 024 places, citée dans le journal) se règle avec une « option interne » de l'agent, `logcollector.queue_size`, à mettre dans /var/ossec/etc/local_internal_options.conf. Les options internes sont des réglages avancés que la documentation officielle décrit peu ; ce fichier est prévu pour les modifier sans qu'une mise à jour les écrase. D'après une réponse sur la liste Wazuh, les valeurs vont de 128 à 220 000 (https://groups.google.com/g/wazuh/c/gDpb8ias6FM, mai 2026). Une réponse de 2021 (https://groups.google.com/g/wazuh/c/Ws24UJcRvG4) montre le même message "queue is full (1024)" malgré un client_buffer à 100 000.
- `sed -i 's#ancien#nouveau#' fichier` remplace un texte par un autre dans un fichier.

Protocole :
Comme E01-stop-6min (p. 12) : panne de 360 s, générateur de 780 s, même récupération. Après le retour au snapshot, et avant de lancer quoi que ce soit, on change la configuration de l'agent sur poste-01, puis on le redémarre :

| Essai | Client_buffer | File du logcollector | Commandes |
|---|---|---|---|
| E03-buffer20000-6min-r1 | 20 000 | 1 024 (défaut) | A |
| E03b-lcq10000-buffer20000-6min-r1 | 20 000 | 10 000 | A + B |
| E03c-lcq10000-6min-r1 | 5 000 (défaut) | 10 000 | B |

```
# A : client_buffer à 20 000
sudo sed -i 's#<queue_size>5000</queue_size>#<queue_size>20000</queue_size>#' /var/ossec/etc/ossec.conf
# B : file du logcollector à 10 000
echo "logcollector.queue_size=10000" | sudo tee -a /var/ossec/etc/local_internal_options.conf
# puis, dans tous les cas
sudo grep -n "queue_size" /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf
sudo systemctl restart wazuh-agent
sleep 10; sudo tail -5 /var/ossec/logs/ossec.log
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
sudo cp /var/ossec/etc/local_internal_options.conf $D/        # E03b et E03c
```
Vérifications faites à chaque fois : le grep affiche les valeurs attendues (ligne 29 de ossec.conf pour le client_buffer, ligne 10 de local_internal_options.conf pour la file du logcollector), et le journal ne montre aucune erreur après le redémarrage. Les empreintes des fichiers de configuration copiés (annexe A6) le confirment : en E03c, poste-01-ossec.conf a exactement l'empreinte du fichier d'origine (p. 09), donc client_buffer à 5 000 ; E03 et E03b ont la même empreinte entre eux (client_buffer à 20 000).

### E03 : client_buffer à 20 000

Prédictions écrites avant l'essai (fin de E02) :
- si le client_buffer est la limite (H1) : 0 perte, puisque environ 7 400 lignes < 20 000
- si c'est la file du logcollector : même résultat qu'en E01-stop-6min, environ 6 400 pertes

Horloge avant l'essai : System time 0.000002735 seconds fast of NTP time, Stratum 11.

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

Journal de l'agent (lignes clés) :
```
10:42:09 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
10:42:10 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
10:43:00 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
10:48:29 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations : panne à 10:42:08.924, fin à 10:48:11.388, reconnexion à 10:48:29, soit 380 s de blocage. Pertes de 10:42:59.4 (file pleine) à 10:48:28.2 (juste avant la reconnexion). Aucun message sur le client_buffer.

Interprétation :
- 380 × 20 - 1 024 = 6 576 prévues, 6 577 observées. Quatre fois plus de place dans le client_buffer ne change rien.
- Pendant la déconnexion, le logcollector est en pause : les lignes restent dans sa file de 1 024 et n'arrivent jamais jusqu'au client_buffer. La limite est la file du logcollector.

Prédictions écrites avant E03b (même essai, file du logcollector à 10 000 en plus) :
- 0 perte si l'option est prise en compte et que c'est la seule limite (environ 7 600 lignes < 10 000), écart maximal autour de 380 s
- environ 6 500 pertes si l'option n'est pas prise en compte
- à surveiller : un message de client_buffer plein au retour, quand tout repart d'un coup

### E03b : file du logcollector à 10 000 et client_buffer à 20 000

Horloge avant l'essai : System time 0.000000184 seconds slow of NTP time, Stratum 11.

```
RUN=E03b-lcq10000-buffer20000-6min-r1
écrites            : 15600
reçues (distinctes): 15600
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.1 s, médiane 2.0 s, max 372.0 s
lignes avec un écart > 5 s : 7669
```

Journal de l'agent (lignes clés) :
```
11:27:15 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
11:27:16 wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
11:33:25 wazuh-agentd: INFO: Server responded. Releasing lock.
11:33:26 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
```
(Le grep a aussi remonté des lignes « Monitoring full output of command », qui contiennent seulement le mot « full » : des commandes que l'agent surveille par défaut, sans rapport.)

Observations : panne à 11:27:15.290, fin à 11:33:16.587, reconnexion à 11:33:25, soit 370 s de blocage (environ 7 400 lignes). Logcollector en pause comme d'habitude, mais **aucun** message "queue is full", et aucun message de client_buffer plein.

Interprétation :
- Prédiction juste : 0 perte. L'option est bien prise en compte par l'agent 4.14.11.
- Le mécanisme de H1 (garder, puis jeter au-delà d'une capacité) est juste ; ce qui était faux, c'est la file concernée.
- 7 669 lignes en retard : les environ 7 400 du blocage, plus environ 270 écrites juste après la reconnexion. Explication probable, non vérifiée : au retour, l'agent envoie au plus 500 événements par seconde ; vider 7 400 lignes en attente prend environ 15 s, pendant lesquelles les nouvelles lignes attendent aussi.
- Limite : coût en mémoire de ces grandes files non mesuré.

Prédictions écrites avant E03c (file du logcollector à 10 000, client_buffer laissé à 5 000) :
- 0 perte si le client_buffer se vide assez vite au retour
- s'il déborde parce que 7 400 lignes arrivent d'un coup dans 5 000 places : pertes au moment de la reconnexion, et un message de client_buffer plein dans le journal

### E03c : file du logcollector à 10 000, client_buffer par défaut

Horloge avant l'essai : System time 0.000071558 seconds fast of NTP time, Stratum 11.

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

Journal de l'agent (lignes clés) :
```
11:47:30 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
11:53:40 wazuh-agentd: INFO: Server responded. Releasing lock.
11:53:41 wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
11:53:41 wazuh-agentd: WARNING: Agent buffer at 90 %.
11:53:41 wazuh-agentd: WARNING: Agent buffer is full: Events may be lost.
11:53:45 wazuh-agentd: INFO: Agent buffer is under 70 %. Working properly again.
```

Observations :
- Panne à 11:47:30.374, reconnexion à 11:53:40 : 370 s de blocage, 7 400 lignes. Pas de "queue is full" pendant la panne.
- Une seconde après la reconnexion, le client_buffer est plein ("Agent buffer is full"), pour la première fois dans nos essais. Il repasse sous 70 % 4 s plus tard.
- Les lignes perdues sont les plus récentes du blocage (écrites de 11:51:38.9 à 11:53:39.7), plus 13 lignes juste après. Les environ 5 000 plus anciennes sont arrivées.
- Quelques lignes isolées arrivent entre les blocs (SEQ 7422, 7886, 8355, 8818, 9278), sans doute quand une place se libère dans le client_buffer pendant qu'il se vide ; non vérifié.

Pour comprendre :
Deux salles d'attente l'une derrière l'autre. La première (logcollector, agrandie à 10 000) garde les 7 400 lignes de la panne. Au retour du serveur, elle se vide d'un coup dans la seconde (client_buffer, 5 000 places, qui ne laisse sortir que 500 lignes par seconde). Les 5 000 premières lignes entrent, les suivantes sont refusées.

Interprétation :
- Deuxième prédiction juste : 7 400 - 5 000 = 2 400 pertes prévues, 2 424 observées, avec le message prévu.
- C'est exactement la formule de H1 : H1 décrivait bien le rôle du client_buffer, mais il ne se voit que si la file du logcollector, plus petite par défaut, ne déborde pas avant lui. Et les pertes ont lieu au retour du serveur, pas pendant la coupure.

### Bilan des essais E03

| Essai | File logcollector | Client_buffer | Plus petite | Prévu | Observé | Écart max |
|---|---|---|---|---|---|---|
| E01-6min (p. 12) | 1 024 | 5 000 | 1 024 | 6 400 | 6 379 | 372 s |
| E03 | 1 024 | 20 000 | 1 024 | 6 576 | 6 577 | 382 s |
| E03b | 10 000 | 20 000 | 10 000 | 0 | 0 | 372 s |
| E03c | 10 000 | 5 000 | 5 000 | 2 400 | 2 424 | 372 s |

(« prévu » calculé avec le blocage réel de chaque essai)

- Formule qui colle aux quatre essais : pertes ≈ max(0, débit × blocage - la plus petite des deux files).
- Pour tenir une panne sans perte, il faut agrandir les deux files ; la plus petite fixe la durée supportée (taille / débit).
- H1 est réfutée telle qu'écrite, mais son mécanisme est juste. H4 : l'écart maximal suit toujours la durée du blocage, même sans aucune perte (E03b).
- Un seul essai par variante.

Prochaine étape :
Réduire le protocole (p. 15), puis E04 (H2).

Visa encadrant :            Date :

---

## [p. 15] 2026-12-02 - Protocole v2

> **En bref :** le protocole v1 prévoyait 5 répétitions par cas, soit environ 85 essais : impossible dans le temps du projet. Décision : pas de répétition des essais déjà faits, un essai par variante pour la suite (E04, E05, E06).

Pourquoi changer :
Avec les essais ajoutés en cours de route (E03b, E03c), le protocole v1 donnerait environ 17 cas × 5 répétitions = 85 essais, dont environ 70 restent à faire. À 20 ou 25 min par essai, plus de 25 h, alors que le projet entier en compte 16.

Ce qui change :
- les essais déjà faits (E00 à E03c) ne sont pas répétés ; chaque résultat repose sur un seul essai, ce sera écrit comme une limite
- pour la suite, un essai par variante : E04 (2 essais), E05 (2), E06 (2)
- le reste ne change pas : retour au snapshot, configuration par défaut sauf la variable testée (file du logcollector 1 024, client_buffer 5 000), 20 lignes/s, empreintes avant traitement, prédictions écrites avant chaque essai

| ID | Hypothèse | Ce qu'on fait | Essais |
|---|---|---|---|
| E04 | H2 | serveur arrêté 3 min ; agent arrêté de 1 min à 1 min 30 après le début de la panne ; only-future-events yes puis no | 2 |
| E05 | H3 | panne de 2 min, rotation du fichier à 1 min, en mode create puis copytruncate | 2 |
| E06 | H3 (témoin) | mêmes rotations sans panne | 2 |

Limite : avec un seul essai par cas, on ne connaît pas la dispersion. Les essais déjà faits montrent toutefois que les calculs tombent juste à quelques dizaines de lignes près et que les messages du journal apparaissent toujours dans le même ordre.

Visa encadrant :            Date :

---

## [p. 16] 2026-12-02 - E04 : agent redémarré pendant la panne (only-future-events yes et no), et bilan

> **En bref :** pendant une panne de 3 min, on arrête l'agent 30 s. Tout ce qu'il avait en mémoire est perdu. Avec le réglage par défaut, les lignes écrites pendant son arrêt ne sont jamais lues ; avec only-future-events à no, elles sont relues, mais comme le serveur est toujours absent, elles prennent la place d'autres lignes. Au total on perd autant dans les deux cas (2 916 et 2 912). H2 se vérifie.

Objectif :
Tester H2 (p. 05) : un redémarrage de l'agent pendant la coupure fait perdre ce qui attendait en mémoire ; ensuite, les lignes écrites pendant l'arrêt sont perdues avec only-future-events à yes et récupérées avec no.

Pour comprendre :
only-future-events est un réglage de chaque fichier surveillé. D'après la documentation, par défaut (yes), le logcollector lit au démarrage les logs écrits à partir de ce moment ; avec no, il lit ceux écrits depuis son arrêt (https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html). Un membre de l'équipe Wazuh précise qu'avec no, l'agent reprend au dernier « marque-page » enregistré à son arrêt (https://groups.google.com/g/wazuh/c/ID1pk4hUYr8/m/s1Ow818OBQAJ), c'est-à-dire la position jusqu'où il avait lu. Quand on arrête l'agent (signal "SIGNAL [(15)-(Terminated)]" dans le journal), ses programmes s'arrêtent proprement, mais ce qu'ils avaient en mémoire vive disparaît.

Déroulé (temps comptés depuis le début de la panne) : 0 s arrêt du manager ; 60 s arrêt de l'agent ; 90 s redémarrage de l'agent ; 180 s redémarrage du manager. Générateur de 600 s (120 s avant la panne, 300 s après).

Protocole :
Retour au snapshot, chrony synchronisé (attendre que `chronyc tracking` affiche Stratum 11). Trois fenêtres SSH, avec `sudo -v` d'abord dans chacune pour que la demande de mot de passe ne décale pas les heures. Pour E04-no seulement, ajout de l'option sous la ligne location du fichier surveillé (le `&` remet le texte trouvé, `\n` ajoute un retour à la ligne) :
```
sudo sed -i 's#<location>/var/log/testgen/app.log</location>#&\n    <only-future-events>no</only-future-events>#' /var/ossec/etc/ossec.conf
sudo grep -n -B2 -A2 "testgen" /var/ossec/etc/ossec.conf
sudo systemctl restart wazuh-agent
```
Commandes (ici pour E04-yes ; pour E04-no, R=E04-redemarrage-no-r1) :
```
# fenêtre poste-01 n°2 (arrêt de l'agent), tapée sans Entrée
R=E04-redemarrage-yes-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; mkdir -p $D; sudo bash -c "sleep 180; date +%s.%N > $D/agent-arret.txt; systemctl stop wazuh-agent; sleep 30; date +%s.%N > $D/agent-relance.txt; systemctl start wazuh-agent; echo AGENT RELANCE"
# fenêtre siem-01 (panne de 3 min), tapée sans Entrée
R=E04-redemarrage-yes-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 180; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# fenêtre poste-01 n°1
R=E04-redemarrage-yes-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo grep -c "only-future-events" /var/ossec/etc/ossec.conf        # 0 pour E04-yes : réglage par défaut
sudo cp /var/ossec/etc/ossec.conf $D/poste-01-ossec.conf
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 600 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
Dès que le générateur tourne : Entrée dans la fenêtre siem-01, puis dans la fenêtre poste-01 n°2. Récupération comme en E01 (p. 12), avec `cat debut.txt panne-debut.txt agent-arret.txt agent-relance.txt panne-fin.txt` et le grep `"Lost|lock|Connected to|queue|buffer|flood|SIGNAL|Started"`.

Prédictions écrites avant E04-yes :
- de 0 à 51 s, le logcollector garde 1 024 lignes ; de 51 à 60 s, la file est pleine, environ 180 lignes jetées
- à 60 s, l'agent s'arrête : les 1 024 lignes en mémoire sont perdues ; bilan, environ 1 200 lignes perdues (les 60 premières secondes)
- de 60 à 90 s, environ 600 lignes écrites, jamais lues avec yes : perdues
- de 90 s à la reconnexion (environ 190 s), même mécanisme qu'en E01 : environ 2 000 lignes, 1 024 gardées, environ 980 perdues
- total environ 2 800, les deux premiers blocs n'en formant qu'un
- H2 serait réfutée s'il n'y avait aucune perte autour de l'arrêt de l'agent, ou des pertes identiques avec yes et no

### E04-yes (réglage par défaut)

Horloge avant l'essai : **Stratum 0** (voir écarts au protocole).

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

| Événement | Heure | Relatif |
|---|---|---|
| première ligne perdue du bloc 1 | 12:09:40.8 | -1,6 s |
| début de panne | 12:09:42.412 | 0 |
| "queue is full (1024)" | 12:10:32 | +50 s |
| arrêt de l'agent | 12:10:44.837 | +62,4 s |
| redémarrage de l'agent | 12:11:16.021 | +93,6 s |
| dernière ligne perdue du bloc 1 | 12:11:17.1 | +94,7 s |
| première ligne perdue du bloc 2 / "queue is full" | 12:12:07.7 / 12:12:09 | +145 s |
| fin de panne | 12:12:43.643 | +181,2 s |
| reconnexion | 12:12:57 | +195 s |

Journal de l'agent (lignes clés) :
```
12:09:42 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
12:10:32 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
12:10:44 wazuh-logcollector: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
12:11:17 wazuh-logcollector: INFO: Started (pid: 2533).
12:12:09 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
12:12:57 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
```

Observations :
- Bloc 1 : 1 927 lignes d'un seul tenant, de 1,6 s avant la panne à 1,1 s après le redémarrage de l'agent : celles qui attendaient en mémoire et celles écrites pendant les 31 s d'arrêt.
- Bloc 2 : 989 lignes. Le logcollector redémarré remplit de nouveau sa file en 52 s, puis jette tout jusqu'à la reconnexion (49,4 s × 20 = 988).
- 1 011 lignes en retard (jusqu'à 102 s) : celles gardées après le redémarrage. Aucun doublon.

Écarts au protocole :
- Panne démarrée 127 s après le générateur (Entrée un peu tardive). Sans effet.
- chrony n'était pas encore synchronisé au moment du relevé (Stratum 0, même contenu exact qu'en E00) : essai lancé trop vite après le démarrage.
- Le générateur a écrit 12 022 lignes au lieu de 12 000. Vérification dans app.log, en cherchant deux lignes consécutives séparées de plus de 0,2 s ou dans le désordre :
```
grep "RUN=E04-redemarrage-yes-r1 " app.log | awk -F'WRITTEN=' '{w=$2+0; if (NR>1 && (w-p>0.2 || w-p<0)) printf "SEQ %d : %.3f -> %.3f (%.3f s)\n", NR, p, w, w-p; p=w}' | head
```
```
SEQ 786 : 1796209694.745 -> 1796209695.884 (1.139 s)
```
Un seul saut, à 12:08:14.7, 88 s avant la panne : chrony a avancé l'horloge d'environ 1,09 s, et gen.py, qui règle son rythme sur l'horloge, a écrit 22 lignes d'un coup pour rattraper (1,09 × 20 = 22). Tous les événements de la panne ont eu lieu après, sur une horloge juste ; seul le temps entre debut.txt et la panne est surestimé d'environ 1 s. Le comptage par numéro SEQ n'est pas touché.

Interprétation :
- H2 vérifiée pour le réglage par défaut. Bloc 1 : 93,6 s × 20 = 1 872, plus environ 32 lignes juste avant la panne et 22 juste après le redémarrage = 1 926 prévues, 1 927 observées. Les 32 lignes d'avant la panne attendaient sans doute dans agentd (en E01 elles partaient au retour du serveur) ; les 22 d'après ont été écrites pendant le démarrage du logcollector. Ces deux explications sont probables, non vérifiées.
- Prédiction totale (environ 2 800) juste à 4 % près.

Prédictions écrites avant E04-no (avec les durées de E04-yes) :
- bloc perdu du début de la panne à l'arrêt de l'agent : environ 1 250 + 32 lignes (déjà lues, le marque-page est après elles)
- les environ 620 lignes de l'arrêt sont relues au redémarrage et ne manquent pas
- elles remplissent la file plus vite : pleine environ 20 s après le redémarrage au lieu de 52 s, bloc 2 plus gros d'environ 620 lignes
- total à peu près le même (environ 2 900), mais pas les mêmes lignes

### E04-no (only-future-events à no)

Résultat du grep de configuration :
```
206:    <location>/var/log/testgen/app.log</location>
207-    <only-future-events>no</only-future-events>
```
Horloge avant l'essai : System time 0.000024888 seconds fast of NTP time, Stratum 11. 12 000 lignes écrites, sans recalage.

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

| Événement | Heure | Relatif |
|---|---|---|
| début de panne | 12:30:54.322 | 0 |
| "queue is full (1024)" | 12:31:44 | +50 s |
| dernière ligne perdue du bloc 1 | 12:31:54.9 | +60,6 s |
| arrêt de l'agent | 12:31:56.002 | +61,7 s |
| redémarrage de l'agent | 12:32:27.170 | +92,8 s |
| première ligne perdue du bloc 2 / "queue is full" | 12:32:45.8 / 12:32:47 | +112 s |
| fin de panne | 12:33:55.641 | +181,3 s |
| reconnexion | 12:34:07 | +193 s |

Observations :
- Bloc 1 : 1 241 lignes, qui s'arrête 1,1 s **avant** l'arrêt de l'agent (en E04-yes, il continuait jusqu'au redémarrage).
- Les 1 018 lignes suivantes (dernière seconde avant l'arrêt, 31 s d'arrêt, 18,6 s après le redémarrage) sont arrivées : ce sont exactement les 1 018 lignes en retard.
- File pleine 18 s après le redémarrage. Bloc 2 : 1 671 lignes jusqu'à la reconnexion. Aucun doublon.
- Écart maximal 136 s : les plus anciennes lignes arrivées sont celles d'avant l'arrêt de l'agent.

Interprétation :
- Toutes les prédictions se vérifient (bloc 1 de 1 241 pour environ 1 280, file pleine à 18 s pour environ 20, bloc 2 plus gros de 682 pour environ 620, total 2 912 pour environ 2 900).
- Le marque-page est juste après la dernière ligne lue : les lignes lues et en attente dans la file sont perdues, celles de la dernière seconde, pas encore lues, sont relues.

### Bilan de E04 (H2)

| | E04-yes | E04-no |
|---|---|---|
| lignes de la file perdues à l'arrêt de l'agent | oui | oui |
| lignes écrites pendant l'arrêt | perdues | relues et envoyées |
| file pleine après le redémarrage | au bout de 52 s | au bout de 18 s |
| bloc 2 | 989 | 1 671 |
| total perdu | 2 916 | 2 912 |
| écart maximal | 102 s | 136 s |

- H2 est vérifiée sur ses deux points.
- Nuance : quand le serveur est toujours injoignable au redémarrage, no ne réduit pas le total des pertes, il change seulement quelles lignes sont perdues.
- Non testé : un redémarrage de l'agent alors que le serveur répond, probablement le cas où no est vraiment utile.
- Un seul essai par variante.

Prochaine étape :
E05 et E06 (H3, rotation du fichier).

Visa encadrant :            Date :

---

## [p. 17] 2026-12-02 - E05 et E06 : rotation du fichier pendant une panne et sans panne, et bilan

> **En bref :** on « tourne » le fichier de log (on le remplace par un fichier vide) pendant une panne (E05) puis sans panne (E06), de deux façons. Pendant une panne, la rotation n'ajoute pas de perte visible : celles de la panne recouvrent tout. Sans panne, le mode create ne perd rien et le mode copytruncate perd environ une seconde de lignes. Dans les deux modes, les lignes écrites juste après la rotation arrivent jusqu'à une minute en retard.

Objectif :
Tester H3 (p. 05) : une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné. E06 sert de témoin : il montre l'effet de la rotation seule.

Pour comprendre :
logrotate remplace régulièrement les fichiers de log pour qu'ils ne grossissent pas sans fin. Deux façons de faire :
- **create** : app.log est renommé en app.log.1, puis un nouvel app.log vide est créé. Le programme qui écrit doit être prévenu ; ici logrotate envoie le signal SIGHUP à gen.py, qui rouvre app.log (annexe A1).
- **copytruncate** : app.log est copié dans app.log.1, puis vidé sur place. Le programme qui écrit n'a rien à faire. Défaut connu : la documentation de Filebeat (un autre agent de logs) indique que copier puis vider peut faire perdre des événements écrits après la copie et avant le vidage (https://www.elastic.co/guide/en/beats/filebeat/7.14/file-log-rotation.html).

D'après une réponse sur le forum Wazuh (2021, https://groups.google.com/g/wazuh/c/fp5VssdY-UU), le logcollector garde les fichiers ouverts et ne vérifie que toutes les 64 s (option interne logcollector.vcheck_files) s'ils ont été vidés (taille plus petite que la position où il en est) ou remplacés (numéro d'identité du fichier, l'inode, différent).

Mise en place (sur poste-01, après chaque retour au snapshot, le snapshot ne contenant pas ces fichiers) :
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
- `su labo labo` : app.log et son dossier appartiennent à labo ; sans cette ligne, logrotate refuse de travailler dans un dossier qui n'appartient pas à root.
- `rotate 1` : un seul ancien fichier (app.log.1) ; `nocompress` : pas de compression, pour que compare.py puisse le lire.
- `pkill -HUP -f "^python3 .*gen.py"` : SIGHUP au seul processus python. Le `^python3` est important : la commande timeout qui lance gen.py contient aussi "gen.py" et s'arrêterait si elle recevait SIGHUP.

Protocole (configuration par défaut de l'agent, chrony synchronisé, `sudo -v` dans chaque fenêtre) :

| Essai | Panne du manager | Rotation (SLEEP_ROT) | Générateur | Fichier de rotation |
|---|---|---|---|---|
| E05-rotation-create-r1 | 120 s, commencée 120 s après le début | 180 s après le début | 540 s | create |
| E05-rotation-copytruncate-r1 | idem | 180 s | 540 s | copytruncate |
| E06-rotation-create-r1 | aucune | 120 s | 300 s | create |
| E06-rotation-copytruncate-r1 | aucune | 120 s | 300 s | copytruncate |

```
# fenêtre poste-01 n°1 (ici E05-create)
R=E05-rotation-create-r1
D=/mnt/hgfs/Labo-Wazuh/results/$R
mkdir -p $D
sudo cp /etc/labo-rotation-create.conf $D/
ls -l /var/log/testgen/                    # seulement app.log, appartenant à labo
# fenêtre siem-01 (E05 seulement), tapée sans Entrée
R=E05-rotation-create-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 120; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# fenêtre poste-01 n°2 (rotation), tapée sans Entrée
R=E05-rotation-create-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo bash -c "sleep 180; date +%s.%N > $D/rotation.txt; logrotate -f -v -s /tmp/labo-logrotate.state /etc/labo-rotation-create.conf > $D/logrotate.txt 2>&1; echo ROTATION FAITE"
# fenêtre poste-01 n°1 : générateur, puis Entrée dans les autres fenêtres
chronyc tracking > $D/chrony.txt
date +%s.%N > $D/debut.txt
timeout -s INT 540 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
```
`-f` force la rotation, `-v` écrit le détail dans logrotate.txt, `-s` utilise un fichier d'état à part pour ne pas toucher à la rotation normale du système. Récupération comme en E01, en copiant les deux fichiers (`cp /var/log/testgen/app.log /var/log/testgen/app.log.1 .`), en comparant avec les deux (`compare.py $R archives.json app.log.1 app.log`), et avec un grep limité au jour de l'essai : `grep -iE "testgen|truncat|Lost|lock|queue|buffer|Connected to" agent-ossec.log | grep "2026/12/02"`.

Prédictions écrites avant E05-create :
- E05 (pendant la panne) : E01 a montré que pendant la panne le logcollector continue de lire et jette ce qui dépasse 1 024 lignes. À la rotation (60 s après le début de la panne, file pleine depuis environ 51 s), il ne reste presque plus de lignes non lues dans l'ancien fichier. Je m'attends aux mêmes pertes qu'en E01 pour la même durée de blocage (environ 1 700 pour 2 min), plus l'effet propre au mode. Si la rotation ajoute nettement plus, H3 est vérifiée telle qu'écrite.
- create, effet propre : le logcollector lit encore l'ancien fichier jusqu'à sa vérification suivante (au plus 64 s). S'il lit ensuite le nouveau depuis le début : 0 perte, mais des lignes en retard jusqu'à 64 s. S'il se place à la fin : jusqu'à 1 280 lignes perdues.
- copytruncate, effet propre : quelques lignes perdues au moment de la rotation (écrites entre la copie et le vidage, moins de 20), puis le même délai. Si le vidage n'était pas vu, toutes les lignes jusqu'à la fin de l'essai seraient perdues.

### E05-create (panne de 2 min, rotation create)

Horloge : System time 0.000011131 seconds fast of NTP time, Stratum 11. 10 800 lignes écrites.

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
logrotate.txt (lignes utiles) : `renaming /var/log/testgen/app.log to /var/log/testgen/app.log.1`, `creating new /var/log/testgen/app.log mode = 0644 uid = 1000 gid = 1000`, `running postrotate script`. Après l'essai : app.log.1 (371 588 octets, 16:09) et le nouvel app.log (716 967 octets).

| Événement | Heure | Relatif |
|---|---|---|
| début de panne | 16:08:10.489 | 0 |
| première ligne perdue / "queue is full" | 16:09:00.9 / 16:09:01 | +50 s |
| rotation | 16:09:13.977 | +63,5 s |
| fin de panne | 16:10:11.875 | +121,4 s |
| dernière ligne perdue / reconnexion | 16:10:29.7 / 16:10:30 | +139,5 s |

Observations :
- Un seul bloc, du remplissage de la file jusqu'à la reconnexion, comme en E01 ; la rotation tombe au milieu. Pas de deuxième bloc après la reconnexion. Aucun doublon.
- Le logcollector n'écrit aucun message quand il voit la rotation.

Interprétation :
- Calcul de E01 : 140 s de blocage (16:08:10 à 16:10:30) × 20 - 1 024 = 1 776 prévues, 1 777 observées. La rotation n'ajoute pas de perte visible.
- Les lignes écrites dans le nouveau fichier entre la rotation et la reconnexion sont perdues, celles d'après arrivent. Le plus probable : le logcollector a vu la rotation pendant la panne (au plus 64 s après, donc avant la reconnexion), a lu le nouveau fichier et a jeté ces lignes faute de place. Non vérifiable directement.
- La rotation tombant au milieu des pertes, son effet propre ne se voit pas ici : c'est le rôle de E06.

### E05-copytruncate (panne de 2 min, rotation copytruncate)

Horloge : System time 0.000019779 seconds slow of NTP time, Stratum 11. 10 800 lignes écrites.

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
logrotate.txt : `copying /var/log/testgen/app.log to /var/log/testgen/app.log.1`, `truncating /var/log/testgen/app.log`. Après l'essai : app.log.1 (402 434 octets, la copie) et app.log, le même fichier vidé puis rempli (750 921 octets).

| Événement | Heure | Relatif |
|---|---|---|
| début de panne | 16:29:05.751 | 0 |
| première ligne perdue / "queue is full" | 16:29:55.7 / 16:29:56 | +50 s |
| rotation (copie puis vidage) | 16:30:14.142 | +68,4 s |
| fin de panne | 16:31:07.042 | +121,3 s |
| dernière ligne perdue | 16:31:14.5 | +128,7 s |
| reconnexion | 16:31:16 | +130 s |

Observations :
- Un seul bloc, la rotation au milieu, aucun doublon, aucun message du logcollector sur le vidage.
- Après la reconnexion, toutes les lignes arrivent, alors qu'elles sont écrites à des positions bien plus petites que celle où le logcollector en était (environ 400 Ko) : il a vu le vidage et repris au début. Sinon il aurait attendu environ 3 min que le fichier redépasse cette taille (environ 2,1 Ko écrits par seconde).

Interprétation :
- Calcul de E01 : 130 à 131 s de blocage, 1 580 à 1 600 prévues ; 1 577 observées. Pas de perte en plus visible.
- La prédiction pessimiste (vidage non vu) est fausse.
- Les lignes perdues au moment du vidage, s'il y en a, sont noyées dans le bloc de la panne.

### E06-create (rotation create, sans panne)

Horloge : System time 0.000105182 seconds fast of NTP time, Stratum 11. Rotation à 16:47:57.585.

```
RUN=E06-rotation-create-r1
écrites            : 5997
reçues (distinctes): 5997
perdues            : 0
doublons           : 0
écart timestamp Wazuh - heure d'écriture : min 0.0 s, médiane 1.2 s, max 56.4 s
lignes avec un écart > 5 s : 1078
```

Observations :
- Aucune perte, aucun doublon, aucun message dans le journal de l'agent.
- 1 078 lignes en retard (54 s d'écriture), jusqu'à 56,4 s, alors qu'il n'y a pas de panne : ce sont les lignes écrites juste après la rotation.
- 5 997 lignes au lieu de 6 000 (0,15 s) : je n'ai pas d'explication sûre ; dans les autres essais, le compte tombait juste. Sans effet sur la mesure, compare.py part des lignes réellement écrites.
- La rotation a eu lieu 114 s après debut.txt (commande lancée quelques secondes avant le générateur). Sans effet.

Interprétation :
- Première prédiction juste : le logcollector garde l'ancien fichier ouvert, ne voit le changement qu'à sa vérification suivante (ici environ 56 s après, sous les 64 s annoncées), puis lit le nouveau fichier depuis le début. Rien n'est perdu, mais tout ce qui a été écrit entre-temps arrive en retard.

### E06-copytruncate (rotation copytruncate, sans panne)

Horloge : System time 0.000082451 seconds slow of NTP time, Stratum 11. 6 000 lignes écrites. Lancement de logrotate à 17:03:53.714.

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

Observations :
- 28 lignes perdues, toutes écrites dans les 1,4 s qui précèdent le lancement de logrotate (17:03:52.3 à 17:03:53.7). Aucune perte après.
- 831 lignes en retard (41,5 s d'écriture), jusqu'à 44,6 s. Aucun doublon, aucun message dans le journal.

Pour comprendre :
Le logcollector ne lit pas le fichier en continu, il passe le lire régulièrement : c'est ce qui explique l'écart normal d'environ 1 s (E00, p. 11). Il y a donc toujours à peu près la dernière seconde de lignes écrites mais pas encore lues. En mode create, ce n'est pas grave : l'ancien fichier reste ouvert et il finit de le lire. En mode copytruncate, ces lignes sont copiées dans app.log.1 (que l'agent ne surveille pas) puis effacées de app.log : il ne les verra jamais.

Interprétation :
- Prédiction juste sur le fond (quelques lignes perdues, puis des lignes en retard), pas sur le détail : 28 lignes au lieu de moins de 20, écrites avant la copie et pas encore lues, plutôt qu'entre la copie et le vidage.
- C'est le mécanisme de H3, à petite échelle et seulement en mode copytruncate.

### Bilan de E05 et E06 (H3)

| | create | copytruncate |
|---|---|---|
| sans panne (E06) | 0 perte ; lignes en retard jusqu'à 56 s | 28 pertes (lignes pas encore lues) ; lignes en retard jusqu'à 45 s |
| pendant une panne de 2 min (E05) | 1 777 = calcul de E01 (1 776) | 1 577 = calcul de E01 (environ 1 580) |

- H3 n'est vérifiée qu'en partie : pendant une panne, la rotation n'ajoute pas de perte visible ; sans panne, rien en create, environ une seconde de lignes en copytruncate.
- Les deux modes retardent les lignes écrites juste après la rotation, jusqu'à environ une minute (H4).
- Un seul essai par variante.

Visa encadrant :            Date :

---

## [p. 18] 2026-12-02 - Bilan final

> **En bref :** quand le serveur Wazuh est injoignable, l'agent ne garde qu'environ 1 024 lignes avec les réglages par défaut, soit moins d'une minute à 20 lignes par seconde ; tout le reste est perdu. Les lignes gardées arrivent sans doublon, mais rangées à l'heure de leur réception, jusqu'à 6 min trop tard dans nos essais. Les pertes se règlent en agrandissant deux files de l'agent.

Rappel de la question (p. 05) :
Quand le serveur Wazuh est injoignable, est-ce que les logs du poste remontent tous au retour, sans perte, sans doublon, avec la bonne heure ? Selon la panne, sa durée et la configuration de l'agent ?

Cadre des résultats : Wazuh 4.14.11, deux VM Ubuntu 24.04 sur un réseau isolé, un fichier texte au format syslog, 20 lignes par seconde, pannes de 1 à 6 min, un seul essai par cas.

### Tous les essais

| Essai | Page | Situation | Lignes perdues | Prédiction écrite avant | Doublons | Écart max |
|---|---|---|---|---|---|---|
| E00 | 11 | sans panne | 0 sur 3 598 | 0 | 0 | 2,3 s |
| E01-1min | 12 | serveur arrêté 1 min | 593 | 0 (H1) : fausse | 0 | 82 s |
| E01-2min | 12 | serveur arrêté 2 min | 1 734 | environ 1 740 (file de 1 024) | 0 | 137 s |
| E01-6min | 12 | serveur arrêté 6 min | 6 379 | environ 6 540 (file de 1 024) | 0 | 372 s |
| E02-1min | 13 | réseau coupé 1 min | 731 | 0 : fausse | 0 | 26 s |
| E02-2min | 13 | réseau coupé 2 min | 1 069 | environ 730 : en partie | 0 | 97 s |
| E02-6min | 13 | réseau coupé 6 min | 5 711 | environ 5 900 | 0 | 344 s |
| E03 | 14 | 6 min, client_buffer 20 000 | 6 577 | environ 6 400 (file de 1 024) | 0 | 382 s |
| E03b | 14 | 6 min, file logcollector 10 000 + client_buffer 20 000 | 0 | 0 | 0 | 372 s |
| E03c | 14 | 6 min, file logcollector 10 000 seule | 2 424 | débordement du client_buffer | 0 | 372 s |
| E04-yes | 16 | 3 min, agent redémarré, only-future-events yes | 2 916 | environ 2 800 | 0 | 102 s |
| E04-no | 16 | 3 min, agent redémarré, only-future-events no | 2 912 | environ 2 900 | 0 | 136 s |
| E05-create | 17 | 2 min, rotation create | 1 777 | calcul de E01 (1 776) | 0 | 142 s |
| E05-copytruncate | 17 | 2 min, rotation copytruncate | 1 577 | calcul de E01 (environ 1 580) | 0 | 132 s |
| E06-create | 17 | rotation create, sans panne | 0 | 0, lignes en retard | 0 | 56 s |
| E06-copytruncate | 17 | rotation copytruncate, sans panne | 28 | moins de 20 | 0 | 45 s |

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

- Un seul essai par cas (protocole v2, p. 15) : on ne connaît pas la dispersion des résultats. Les calculs tombent juste à quelques dizaines de lignes près et les messages du journal se répètent dans le même ordre, ce qui laisse penser que le comportement est stable, sans le prouver.
- Une seule version de Wazuh (4.14.11), un seul débit (20 lignes par seconde, régulier), un seul type de source (un fichier texte), pannes de 6 min au plus.
- Coupure réseau (E02) testée seulement avec la configuration par défaut.
- Pas testé : redémarrage de l'agent alors que le serveur répond, coût en mémoire des grandes files, débit irrégulier, plusieurs fichiers surveillés, Wazuh 5.0 (envoi par lots en HTTPS, p. 01).
- Trois petits écarts au protocole, sans effet sur les comptages : relevé chrony fait trop tôt en E00 et E04-yes, recalage de l'horloge de 1,1 s pendant E04-yes (vérifié, p. 16), 5 997 lignes au lieu de 6 000 en E06-create (non expliqué, p. 17).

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
| L'agent garde jusqu'à 5 000 lignes pendant une panne (H1) | documentation Wazuh | on perd des lignes dès 1 min de panne (593), bien avant 5 000 lignes | p. 12 |
| Pendant une panne, l'agent ne garde rien | forum Wazuh, 2021 | environ 1 000 lignes sont gardées puis envoyées à chaque essai | p. 12 |
| Si le réseau revient vite, TCP renvoie tout et rien n'est perdu | ma prédiction pour E02 | 731 lignes perdues pour 1 min de coupure | p. 13 |
| L'agent ne réagit qu'au retour du réseau | mon explication après E02 1 min | à 2 et 6 min, il réagit au bout d'environ 60 s, réseau encore coupé | p. 13 |
| La perte du début de E02 a une taille fixe | mon interprétation après E02 2 min | 730 lignes puis 489 : elle suit la taille du tampon TCP, qui varie | p. 13 |
| C'est le client_buffer qui limite (avec les réglages par défaut) | documentation Wazuh, H1 | avec 20 000 places au lieu de 5 000, on perd exactement autant ; en agrandissant la file du logcollector à la place, on ne perd plus rien | p. 14 |
| Agrandir seulement la file du logcollector suffit | mon hypothèse après E03b | avec le client_buffer par défaut, il déborde au retour du serveur : 2 424 pertes | p. 14 |
| only-future-events à no évite les pertes d'un redémarrage de l'agent | H2, documentation Wazuh | les lignes de l'arrêt sont relues, mais si le serveur est toujours absent elles prennent la place d'autres lignes : 2 912 pertes contre 2 916 | p. 16 |
| Une rotation pendant la coupure fait perdre beaucoup de lignes non lues | H3 | la rotation n'ajoute pas de perte visible pendant une panne ; sans panne, rien en mode create, 28 lignes en mode copytruncate | p. 17 |
| Les pertes ont lieu pendant la coupure | H1 | quand le client_buffer est la limite, elles ont lieu au retour du serveur, quand tout repart d'un coup | p. 14 |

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

Valeurs par défaut qui comptent et qui ne sont pas écrites dans le fichier : only-future-events = yes (p. 01), file du logcollector = 1 024 (message du journal, p. 12 ; réglable avec l'option interne logcollector.queue_size, p. 14).

Changements par essai (faits après le retour au snapshot, jamais enregistrés dans le snapshot) :

| Essai | Changement |
|---|---|
| E03 | queue_size du client_buffer 5000 → 20000 (sed, p. 14) |
| E03b | comme E03, plus `logcollector.queue_size=10000` ajouté à /var/ossec/etc/local_internal_options.conf (p. 14) |
| E03c | seulement `logcollector.queue_size=10000` dans local_internal_options.conf, client_buffer laissé à 5000 (p. 14) |
| E04-no | `<only-future-events>no</only-future-events>` ajouté dans le bloc localfile de app.log (p. 16) |
| E05, E06 | aucun changement de l'agent ; fichiers de configuration de logrotate créés dans /etc (p. 17) |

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

### A6. Empreintes SHA-256 des fichiers bruts

Les fichiers bruts de chaque essai sont gardés sur le PC, dans Labo-Wazuh/results/<nom de l'essai>/. Leurs empreintes ont été calculées avec `sha256sum * > SHA256SUMS` juste après la récupération, avant tout traitement : refaire `sha256sum -c SHA256SUMS` dans le dossier permet de vérifier qu'aucun fichier n'a été modifié depuis. resultat.txt est créé après, il n'a donc pas d'empreinte.

<details><summary>test (TEST1 à TEST3, p. 09 et 10)</summary>

```
fe74d7bcd0d339c3cc0baa58a7865c6e86eb04b9eb79f7dc86af6a1f1add4b5f  app.log
20af30ce63c9e861224e767fe60fc9c6f47dfa3aab3c4d8f602c03be328e388e  archives.json
```

</details>

<details><summary>E00-temoin-r1</summary>

```
a4ed2622dc946347abc04ca340de28863151791893e7f309e9f64d5d47ab4343  agent-ossec.log
02b0d2cc7b8b1f6fb6c7f682f265916433069d9ea17b089f87f00be0ffaafd34  app.log
dd49fb6bbaec893bd68b964e67d54f3c914a91bc82ad28539104b0c79455af29  archives.json
e8b4923edd7b5dd3d95a66ed19d64187275c7e9e4aa9e4e63b3ee537efc7bdf6  chrony.txt
bd277d3d17d19c20d2e39c5fd23cecac9102a057cbebc48aebf19f0f8093e9fb  debut.txt
```

</details>

<details><summary>E01-stop-1min-r1</summary>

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

<details><summary>E01-stop-2min-r1</summary>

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

<details><summary>E01-stop-6min-r1</summary>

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

<details><summary>E02-reseau-1min-r1</summary>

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

<details><summary>E02-reseau-2min-r1</summary>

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

<details><summary>E02-reseau-6min-r1</summary>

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

<details><summary>E03-buffer20000-6min-r1</summary>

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

<details><summary>E03b-lcq10000-buffer20000-6min-r1</summary>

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

<details><summary>E03c-lcq10000-6min-r1</summary>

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

<details><summary>E04-redemarrage-yes-r1</summary>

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

<details><summary>E04-redemarrage-no-r1</summary>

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

<details><summary>E05-rotation-create-r1</summary>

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

<details><summary>E05-rotation-copytruncate-r1</summary>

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

<details><summary>E06-rotation-create-r1</summary>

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

<details><summary>E06-rotation-copytruncate-r1</summary>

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
