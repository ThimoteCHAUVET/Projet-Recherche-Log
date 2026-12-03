# Cahier de labo - Nathan Buonomo

Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-02

Ce cahier contient tout ce qu'il faut pour comprendre et refaire mes essais : sources, hypothèses, protocole, commandes, configurations, tableaux de mesures et empreintes des fichiers bruts. Les fichiers bruts (lignes écrites, événements reçus, journaux de l'agent et du serveur) sont trop gros pour être recopiés : ils sont dans le dépôt, sous `results/2026-12-02-banc-nathan/`, et leurs empreintes SHA-256 sont notées à chaque essai. Les résultats sont donnés sous forme de tableaux de mesures, sans capture d'écran.

Outils : travail fait avec l'aide de Claude (IA). Les commandes et les essais ont été lancés par moi, sur mon banc.

## Sommaire

| Page | Date | Titre |
|---|---|---|
| - | - | Le projet en bref, le chemin d'une ligne de log, le glossaire (juste après ce sommaire) |
| 01 | 2026-12-02 | Fiche de lecture : documentation Wazuh, côté agent (file d'attente, lecture des fichiers, options internes) |
| 02 | 2026-12-02 | Fiche de lecture : documentation Wazuh, côté serveur (archives, file de réception, dashboard) |
| 03 | 2026-12-02 | Fiche de lecture : guide ANSSI sur l'architecture d'un système de journalisation |
| 04 | 2026-12-02 | Question de recherche et hypothèses |
| 05 | 2026-12-02 | Montage de mon banc sous VMware |
| 06 | 2026-12-02 | Essai de rodage R0 : le banc mesure-t-il juste ? |
| 07 | 2026-12-02 | Protocole des essais H1 à H4, prédictions et lancement |
| 08 | 2026-12-02 | Résultats H1 : combien de lignes l'agent garde pendant une coupure |
| 09 | 2026-12-02 | Résultats H2 : redémarrage de l'agent pendant la coupure |
| 10 | 2026-12-02 | Résultats H3 : rotation du fichier pendant la coupure |
| 11 | 2026-12-02 | Résultats H4 : quelle heure voit le dashboard |
| B | 2026-12-02 | Bilan : ce qui tient et ce qui tombe |
| A | - | Annexes : outils, configurations |

## Le projet en bref

Dans une entreprise, chaque poste et chaque serveur produisent des journaux (logs) : connexions, erreurs, commandes lancées. Un **SIEM** les rassemble au même endroit pour repérer une attaque et, après coup, reconstituer ce qui s'est passé. Sur chaque machine, un **agent** lit les journaux et les envoie au SIEM. Ici, le SIEM est **Wazuh** 4.14.11.

**Ma question :** que deviennent les lignes écrites sur un poste pendant que le serveur Wazuh est injoignable ? Est-ce qu'elles arrivent toutes au retour du serveur, une seule fois, et avec la bonne heure ? Si des lignes se perdent, une action faite pendant une panne peut disparaître de l'enquête.

**Ma méthode :** deux machines virtuelles, un serveur Wazuh et un poste avec l'agent. Sur le poste, un programme écrit 20 lignes numérotées par seconde dans un fichier surveillé. On provoque une panne, puis on compare les numéros écrits et les numéros reçus par le serveur : ce qui manque, ce qui arrive en double, et avec quel retard.

## Le chemin d'une ligne de log

```
POSTE (poste-01, 10.10.10.20)
  gen.py écrit une ligne numérotée dans /var/log/gen/gen.log
     |
     v
  wazuh-logcollector : lit le fichier toutes les 2 s
     |   file interne du logcollector (le journal de l'agent la donne à 1024 lignes)
     v
  wazuh-agentd : envoie au serveur
     |   client_buffer : 5 000 événements, 500 par seconde au plus (d'après la doc, p. 01)
     v
  tampon d'envoi TCP du système
     |
     |   réseau isolé du banc, TCP port 1514
     v
SERVEUR (wazuh-server, 10.10.10.10)
  wazuh-manager : reçoit l'événement et lui donne une heure (champ timestamp)
     |
     +--> /var/ossec/logs/archives/archives.json   (tout ce qui a été reçu : c'est là que je compte)
     |
     +--> Filebeat --> indexeur --> dashboard        (ce que voit un analyste)
```

## Glossaire

| Terme | Sens dans ce cahier |
|---|---|
| SIEM | Serveur qui centralise les journaux des machines pour détecter et enquêter. |
| Agent, manager | L'agent tourne sur le poste et envoie les journaux ; le manager est la partie du serveur Wazuh qui les reçoit. |
| logcollector, agentd | Deux programmes de l'agent : le premier lit les fichiers, le second envoie au serveur. |
| File d'attente, tampon | Zone où des données attendent d'être traitées. Pleine, elle refuse les nouvelles. |
| client_buffer | File de l'agent décrite dans la doc (5 000 places par défaut). |
| Témoin | Essai sans panne, qui vérifie que le banc lui-même ne perd rien. |
| Blocage | Temps pendant lequel l'agent n'a pas de connexion au serveur. Il dure plus que la panne, le temps que le serveur redémarre. |
| timestamp | Heure que Wazuh donne à un événement, celle qui sert à trier dans le dashboard. |
| full_log, predecoder.timestamp | Le texte complet de la ligne reçue, et l'heure que Wazuh a lue au début de cette ligne. |
| only-future-events | Réglage de l'agent : au démarrage, lire seulement les nouvelles lignes (yes) ou reprendre celles écrites pendant son arrêt (no). |
| Rotation (create, copytruncate) | Remplacement d'un fichier de log par un fichier vide : soit on le renomme et on en crée un nouveau, soit on le copie puis on le vide. |
| Instantané (snapshot) | Photo d'une VM. Y revenir remet la VM exactement dans cet état. |
| Segment LAN | Réseau virtuel de VMware qui ne relie que les VM choisies. |
| chrony | Programme qui met les horloges à la même heure. Le poste se cale sur le serveur. |
| SHA-256 | Empreinte d'un fichier : elle change si un seul caractère change. Prouve que les fichiers bruts n'ont pas été modifiés. |
| R0, N-r01… | R0 : mon essai de rodage. N-r01 à N-r03 : mes trois séries d'essais. |

---

## [p. 01] 2026-12-02 - Fiche de lecture : documentation Wazuh, côté agent (file d'attente, lecture des fichiers, options internes)

> **En bref :** la documentation officielle décrit une file de 5 000 événements dans l'agent. C'est la base de mon hypothèse H1. Elle ne dit pas ce que devient cette file quand le serveur est injoignable.

Référence :
Documentation officielle Wazuh, consultée le 2026-12-02.
- Wazuh agent queue (anti-flooding) : https://documentation.wazuh.com/current/user-manual/agent/agent-management/antiflooding.html
- localfile : https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html
- Internal configuration : https://documentation.wazuh.com/current/user-manual/reference/internal-options.html
- Fil de la liste Wazuh « Agent Buffer is full message » (2021) : https://groups.google.com/g/wazuh/c/Ws24UJcRvG4

Question traitée :
Comment l'agent garde les événements avant de les envoyer, et comment il lit un fichier.

Méthode :
Documentation de référence, pas d'expérience.

Ce qu'on y trouve :
- L'agent met les événements dans une file (le « leaky bucket ») de **5 000 événements par défaut**, et les envoie au serveur à **500 par seconde au plus**. Quand la file est pleine, les nouveaux événements sont jetés, et une alerte est envoyée au serveur.
- Ces valeurs se règlent dans le bloc `<client_buffer>` de `ossec.conf`.
- `only-future-events` : par défaut, le logcollector ne lit que ce qui est écrit à partir de son démarrage ; avec `no`, il reprend ce qui a été écrit pendant son arrêt (dans la limite de `max-size`, 10 Mo par défaut).
- Les réglages avancés (« options internes ») se mettent dans `/var/ossec/etc/local_internal_options.conf`, parce que `internal_options.conf` est écrasé aux mises à jour. Le logcollector relit les fichiers toutes les 2 s par défaut (`logcollector.loop_timeout`).
- Sur la liste Wazuh (2021), un utilisateur a un client_buffer réglé à 100 000 et voit quand même des pertes ; la réponse renvoie vers une autre option interne du logcollector.

Pour comprendre :
Une file d'attente, c'est une salle d'attente : les événements y patientent avant de partir vers le serveur. Si la salle est pleine, les nouveaux arrivants sont refusés, donc perdus. La doc présente cette file comme un régulateur de débit, pour ne pas inonder le serveur, pas comme une réserve pour les pannes. Mon travail consiste justement à mesurer si elle sert de réserve.

Limites que je vois :
- Aucune page ne dit ce que fait l'agent pendant une coupure du serveur.
- Le fil de 2021 montre qu'une autre file que le client_buffer peut limiter. La doc ne la met pas en avant.

Ce que j'en retiens pour le projet :
- 5 000 donne une prédiction chiffrée pour H1.
- `only-future-events` est la variable naturelle pour H2.
- La lecture toutes les 2 s explique un retard normal de 0 à 2 s entre l'écriture d'une ligne et son envoi.
---

## [p. 02] 2026-12-02 - Fiche de lecture : documentation Wazuh, côté serveur (archives, file de réception, dashboard)

> **En bref :** pour compter toutes les lignes reçues, il faut activer l'archivage (`logall_json`). Dans le dashboard, les archives sont triées sur le champ `timestamp`. C'est la base de mon hypothèse H4.

Référence :
- Event logging : https://documentation.wazuh.com/current/user-manual/manager/event-logging.html
- Queuing mechanisms (file de réception du serveur) : https://documentation.wazuh.com/4.14/user-manual/manager/wazuh-server-queue.html

Question traitée :
Où le serveur garde ce qu'il reçoit, et avec quelle heure il le montre.

Ce qu'on y trouve :
- Par défaut, le serveur ne garde que les événements qui déclenchent une alerte. Avec `<logall_json>yes</logall_json>`, il écrit **tous** les événements reçus dans `/var/ossec/logs/archives/archives.json`.
- Pour les voir dans le dashboard, il faut activer les archives dans Filebeat, puis créer le modèle d'index `wazuh-archives-*` avec **`timestamp` comme champ de temps**.
- Le serveur a sa propre file de réception (131 072 places par défaut). Ses compteurs (dont les messages jetés, `discarded_count`) sont dans `/var/ossec/var/run/wazuh-remoted.state`.

Pour comprendre :
`archives.json` est mon « registre d'arrivée » : une ligne JSON par événement reçu, avec le texte complet de la ligne (`full_log`) et l'heure donnée par le serveur (`timestamp`). Si le dashboard trie sur `timestamp`, une action faite à 10:00 mais reçue à 10:06 apparaîtra à 10:06.

Limites que je vois :
La doc ne dit pas si `timestamp` est l'heure d'écriture sur le poste ou l'heure de réception. C'est ce que H4 doit trancher.

Ce que j'en retiens pour le projet :
- Je compte dans `archives.json`, pas dans le dashboard.
- Pour H4, je relève en plus ce que contient l'indexeur (ce que voit le dashboard) pour un essai long (`indexeur.sh`, annexe A2).
---

## [p. 03] 2026-12-02 - Fiche de lecture : guide ANSSI sur l'architecture d'un système de journalisation

> **En bref :** le guide officiel français sur la journalisation. Il demande de prévoir du stockage local pendant les pannes du collecteur et de vérifier que la chaîne fonctionne. Il sert de grille pour juger les résultats.

Référence :
ANSSI, *Recommandations de sécurité pour l'architecture d'un système de journalisation*, guide ANSSI-PA-012, version 2.0, 28/01/2022.
https://messervices.cyber.gouv.fr/documents-guides/anssi-guide-recommandations_securite_architecture_systeme_journalisation.pdf

Question traitée :
Comment construire une chaîne de journalisation fiable et sûre.

Méthode :
Guide de bonnes pratiques (recommandations R1 à R31), pas d'expérience.

Ce qu'on y trouve (ce qui touche mon sujet) :

| Reco | En bref |
|---|---|
| §2.5.2 | Sous une charge anormale prolongée, des événements peuvent être perdus si les ressources manquent. |
| R3 à R5 | Horodater tous les événements, avec des réglages homogènes, et synchroniser les horloges. |
| R8 | Prévoir l'espace de stockage local des journaux, y compris quand les serveurs de collecte sont indisponibles. |
| R11 | Collecteurs intermédiaires qui gardent une copie et la renvoient au retour du serveur central. |
| R12 | Vérifier régulièrement que toutes les machines journalisent et transmettent. |
| R16 | TCP seul n'empêche pas les pertes : il faut un cache et un accusé de réception côté application. |
| R24 | Garder les journaux sur la source plus longtemps que l'intervalle entre deux envois. |

Pour comprendre :
Ce guide ne parle d'aucun produit. Il dit ce qu'une bonne chaîne de journalisation doit garantir. Je m'en sers pour transformer mes mesures en conclusions concrètes : « avec les réglages par défaut, telle recommandation n'est pas tenue ».

Limites :
Générique, sans mesure.

Ce que j'en retiens pour le projet :
- R8 et R16 donnent la question « est-ce que l'agent tient une panne ? » en langage de bonne pratique.
- R3 à R5 rejoignent H4 : même avec des horloges justes, l'heure affichée peut être fausse si le serveur date à la réception.
- R12 : si l'agent ne signale pas ses pertes, seul un contrôle côté serveur peut les voir.
---

## [p. 04] 2026-12-02 - Question de recherche et hypothèses

> **En bref :** la question, les quatre hypothèses que je teste, chacune avec une prédiction chiffrée qu'une mesure peut contredire, et ce que je mesure.

Question de recherche :
Quand le serveur Wazuh est injoignable, est-ce que les lignes écrites sur le poste arrivent toutes une fois le serveur revenu, sans perte, sans doublon, avec la bonne heure ? Est-ce que ça dépend de la durée de la panne, d'un redémarrage de l'agent ou d'une rotation du fichier ?

Hypothèses (débit de 20 lignes par seconde) :

| | Hypothèse | Prévision | Réfutée si |
|---|---|---|---|
| H1, capacité | Pendant une coupure, l'agent continue de lire et garde jusqu'à 5 000 événements, puis jette les nouveaux. Pertes ≈ max(0, débit × durée − 5 000). | 0 perte tant que la coupure produit moins de 5 000 lignes (250 s à 20/s). | Des pertes pour une coupure courte, ou des pertes très différentes de la formule. |
| H2, redémarrage | Un redémarrage de l'agent pendant la coupure fait perdre ce qui attendait dans la file. Les lignes écrites pendant l'arrêt sont perdues avec `only-future-events` à yes, récupérées avec no. | yes : perte de la file + des lignes de l'arrêt. no : perte de la file seulement. | Aucune perte au redémarrage, ou le même résultat avec yes et no. |
| H3, rotation | Une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné. Dépend de H1. | Si l'agent lit pendant la coupure (H1), il a déjà lu le fichier avant la rotation : rien de perdu en plus. | Des pertes liées à la rotation alors que l'agent a lu jusqu'au bout. |
| H4, horodatage | Le `timestamp` utilisé par le dashboard est l'heure de réception, décalée de la durée de la coupure. L'heure d'origine ne reste que dans `full_log` ou le prédécodeur. | Écart `timestamp` − heure d'écriture ≈ 1 s hors panne, ≈ durée de la coupure pour les lignes de la coupure. | Écart proche de 1 s aussi pour les lignes de la coupure. |

Les hypothèses expliquées :
- **H1.** Pendant la coupure, l'agent met les lignes de côté dans sa file. Tant qu'elle n'est pas pleine, rien n'est perdu. Exemple : 6 min de coupure font environ 7 200 lignes ; 5 000 seraient gardées, environ 2 200 perdues.
- **H2.** La file est en mémoire vive. Si l'agent redémarre (mise à jour, redémarrage du poste), elle disparaît. Ensuite, soit il reprend le fichier là où il s'était arrêté (`no`), soit il ne lit que les nouvelles lignes (`yes`, le défaut).
- **H3.** Les fichiers de log sont régulièrement remplacés (rotation). Si l'agent est en retard au moment du remplacement, les lignes qu'il n'a pas encore lues dans l'ancien fichier risquent d'être oubliées.
- **H4.** Une ligne a deux heures : celle où elle est écrite sur le poste, celle où le serveur la reçoit. Après une panne, elles peuvent différer de plusieurs minutes. Si le dashboard trie sur l'heure de réception, la chronologie d'une enquête est fausse.

Mesures :
- lignes perdues : numéros écrits mais jamais reçus, avec le moment où ils ont été écrits ;
- doublons : numéros reçus plusieurs fois ;
- lignes altérées : contenu reçu différent du contenu écrit ;
- écart d'heure : `timestamp` du serveur moins heure d'écriture (médiane et maximum) ;
- `predecoder.timestamp` : l'heure d'origine retrouvée ou non ;
- moments clés dans le journal de l'agent : détection de la panne, file pleine, reconnexion.

Risques et plan de repli :
- Pas le temps de tout faire : H1 et H4 en priorité.
- Horloges décalées : chrony, décalage relevé avant et après chaque essai.
- Banc qui perd des lignes sans panne : on corrige avant tout le reste (témoin).
---

## [p. 05] 2026-12-02 - Montage de mon banc sous VMware

> **En bref :** montage de deux VM isolées (serveur Wazuh et poste avec l'agent) avec les scripts du dépôt. Six blocages pendant le montage, tous expliqués et corrigés. À la fin, les horloges des deux VM sont à 5 µs l'une de l'autre.

Objectif :
Avoir un banc reproductible : un serveur Wazuh 4.14.11, un poste avec l'agent de même version, un réseau isolé, des horloges synchronisées et des instantanés pour repartir du même état.

Pour comprendre :
Les deux VM ont chacune deux cartes réseau. La carte 1 (NAT) sert seulement à l'installation, puis elle est débranchée. La carte 2 est sur un segment LAN qui ne relie que les deux VM : c'est par là que passent les logs. Le montage est automatisé par des scripts du dépôt (`outils/mesure-vm/vmware/`, lancés par `lancer-banc.bat`), qui pilotent VMware avec `vmrun`. Je n'ai rien à installer à la main, mais il faut lire leur journal.

Environnement :

| Élément | Valeur |
|---|---|
| Hôte | PC Windows, VMware Workstation 25.0.0 build-24995812 |
| Serveur `wazuh-server` | OVA officielle Wazuh 4.14.11 : Amazon Linux 2023.12.20261119, noyau 6.1.190-237.442.amzn2023, wazuh-manager, indexer et dashboard 4.14.11-1, filebeat 7.10.2, chrony 4.3 ; 4 vCPU, 8 Go |
| Poste `poste-01` | Ubuntu Server 24.04.5 LTS, noyau 6.8.0-149-generic (bloqué), wazuh-agent 4.14.11-1 (bloqué), chrony 4.5, nftables 1.0.9, logrotate 3.21.0, Python 3.12.3 ; 2 vCPU, 2 Go |
| Réseau du banc | segment LAN `banc-wazuh` : serveur 10.10.10.10, poste 10.10.10.20 |
| Horloges | poste calé sur le serveur (chrony), les deux en UTC ; signe − : poste en retard |

Images utilisées : OVA officielle Wazuh 4.14.11 et ISO Ubuntu Server 24.04.5 (live-server), téléchargées depuis les sites officiels ; l'empreinte de l'ISO a été comparée au fichier `SHA256SUMS` publié par Ubuntu (identique).

Ajouts locaux (hors dépôt) : mots de passe générés aléatoirement dans `secrets\` (jamais déposés), et ISO d'installation automatique `seed-poste-01.iso`.

Déroulé (d'après `journal.txt` du script, dans l'ordre) :

| Étape | Ce qui s'est passé | Cause | Correction |
|---|---|---|---|
| import | `ECHEC : import de l'OVA rate` ; `ovftool.txt` : `Failed to read from file: wazuh-4.14.11.ova` | le dossier du banc était dans un sous-dossier en trop ; le script cherche l'OVA dans le dossier parent du sien | dossier déplacé dans `Downloads` ; import réussi |
| installation du poste | installateur Ubuntu : `Malformed autoinstall in 'late-commands' section` | la commande `echo 'banc ALL=(ALL) NOPASSWD: ALL' > …` n'est pas entre guillemets : le `: ` la fait lire comme une paire clé/valeur YAML au lieu d'une commande | ligne mise entre guillemets dans une copie locale du modèle, ISO refaite (sha256 `67b75855c40f876ed2cdae9745cca34e10ff9839aa70090a23a088aa3491ee39`) ; installation automatique réussie |
| configuration | `ECHEC: cartes réseau introuvables` | le script a cherché la route par défaut juste après le démarrage, sans doute avant la fin du DHCP | relance du script |
| configuration | `ECHEC: changement du mot de passe` ; journal : `chpasswd: line 1: missing new password` | le script envoie l'ancien mot de passe à `sudo -S` puis la ligne `utilisateur:nouveau` ; sur l'OVA, `sudo` ne demande pas de mot de passe, donc `chpasswd` reçoit l'ancien mot de passe seul | mot de passe du compte `wazuh-user` changé par une commande SSH (`echo wazuh-user:<nouveau> \| chpasswd`), sortie `MDP-OK` ; à la relance, le script trouve le nouveau mot de passe et saute ce changement |
| serveur | `chronyd` ne redémarre pas : `ln: failed to create symbolic link '/run/chrony.d/ntp-pool.sources': File exists` | le service d'Amazon Linux recrée ce lien à chaque démarrage, sauf si `/run/chrony.d/.configured` existe | `touch /run/chrony.d/.configured` puis redémarrage de chronyd. `/run` est vidé au démarrage : le problème ne revient pas après restauration d'un instantané |
| réseau | carte du banc du serveur : `eth1` éteinte, `no-carrier`, alors que `10.10.10.10/24` est configuré | dans VMware, la « Carte réseau 2 » des deux VM était déconnectée et sans segment | segment LAN `banc-wazuh` créé dans l'interface et « Connecté » coché sur les deux VM ; le ping de 10.10.10.10 vers 10.10.10.20 répond |
| configuration | `ECHEC: banc-manager.sh via 10.10.10.10` ; `Permission denied (publickey,…)` | journal SSH du serveur : `userauth_pubkey: signature algorithm ssh-ed25519 not in PubkeyAcceptedAlgorithms` ; l'OVA refuse les clés ed25519, et le script en crée une | clé du poste remplacée par une clé ECDSA 256 bits au même emplacement (`ssh-keygen -t ecdsa -b 256 -f /root/.ssh/banc_ed25519`) ; le serveur n'est pas modifié |
| fin | `banc configure`, puis `instantanes base-v2 pris` sur les deux VM | | |

Avant d'accuser la clé, j'ai vérifié que le poste parlait bien au serveur par la carte du banc : `ip route get 10.10.10.10` donne `dev ens192 src 10.10.10.20`, et l'empreinte de la clé du serveur vue sur 10.10.10.10 est la même que celle vue par le NAT.

Relevés :

<details><summary>Versions relevées sur le poste au début du rodage (versions-poste.txt, lignes de `/etc/os-release` retirées sauf PRETTY_NAME)</summary>

```
== poste
poste-01
2026-12-02T10:15:20.255908839Z
PRETTY_NAME="Ubuntu 24.04.5 LTS"
noyau: 6.8.0-149-generic #149-Ubuntu SMP PREEMPT_DYNAMIC Fri Oct 23 13:21:10 UTC 2026 x86_64
paquets noyau retenus (hold): linux-image-6.8.0-149-generic linux-modules-6.8.0-149-generic wazuh-agent 
chrony 4.5-1ubuntu4.2
linux-image-6.8.0-149-generic 6.8.0-149.149
logrotate 3.21.0-2build1
nftables 1.0.9-1ubuntu0.1
openssh-client 1:9.6p1-3ubuntu13.20
python3 3.12.3-0ubuntu2.1
wazuh-agent 4.14.11-1
WAZUH_VERSION="v4.14.11"
WAZUH_REVISION="rc2"
WAZUH_TYPE="agent"
Python 3.12.3
nftables v1.0.9 (Old Doc Yak #3)
Timezone=UTC
NTPSynchronized=yes
47a01746be9eb7695d562890091d1fa72d9e81f44c73bddc06b0c5dd502a77e3  /var/ossec/etc/ossec.conf
73252a6f47fff93d8ce62ca70a8f9196a216d5e09dc2228758fcf0b0ac77133f  /var/ossec/etc/local_internal_options.conf
a8fea9eab99daa09abd369d1991a2195269d73bcdbc016434c7836fe4eb47221  /var/ossec/etc/internal_options.conf
               total        used        free      shared  buff/cache   available
Mem:            1967         398        1151           1         594        1569
Swap:           2047           0        2047
2
```

</details>

<details><summary>Versions relevées sur le serveur au début du rodage (versions-manager.txt, lignes de `/etc/os-release` retirées sauf PRETTY_NAME)</summary>

```
== manager
wazuh-server
2026-12-02T10:15:21.352424943Z
PRETTY_NAME="Amazon Linux 2023.12.20261119"
Amazon Linux release 2023.12.20261119 (Amazon Linux)
noyau: 6.1.190-237.442.amzn2023.x86_64 #1 SMP PREEMPT_DYNAMIC Thu Nov 12 01:09:55 UTC 2026 x86_64
wazuh-manager-4.14.11-1.x86_64
wazuh-indexer-4.14.11-1.x86_64
wazuh-dashboard-4.14.11-1.x86_64
filebeat-7.10.2-2.x86_64
chrony-4.3-1.amzn2023.0.6.x86_64
WAZUH_VERSION="v4.14.11"
WAZUH_REVISION="rc2"
WAZUH_TYPE="server"
logall_json: <logall_json>yes</logall_json>
    archives:
      enabled: true
86ce3e76098feba31358654da34b937a9dd08ba2c0f6aced6aef535721b611aa  /var/ossec/etc/ossec.conf
a8fea9eab99daa09abd369d1991a2195269d73bcdbc016434c7836fe4eb47221  /var/ossec/etc/internal_options.conf
73252a6f47fff93d8ce62ca70a8f9196a216d5e09dc2228758fcf0b0ac77133f  /var/ossec/etc/local_internal_options.conf
               total        used        free      shared  buff/cache   available
Mem:            7944        5385        1346          10        1213        2283
Swap:              0           0           0
4
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1        50G   19G   32G  37% /
```

</details>

<details><summary>chronyc tracking sur le poste avant le rodage</summary>

```
Reference ID    : 0A0A0A0A (10.10.10.10)
Stratum         : 11
Ref time (UTC)  : Wed Dec 02 10:14:54 2026
System time     : 0.000005082 seconds slow of NTP time
Last offset     : -0.000006101 seconds
RMS offset      : 0.000010225 seconds
Frequency       : 2.716 ppm fast
Residual freq   : -0.008 ppm
Skew            : 0.489 ppm
Root delay      : 0.000137450 seconds
Root dispersion : 0.000126399 seconds
Update interval : 32.6 seconds
Leap status     : Normal
```

</details>

Observations :
- Les deux images sont les images officielles.
- Six blocages, tous liés à l'installation, aucun à ce qu'on mesure (agent, fichier surveillé, serveur).
- Décalage d'horloge du poste au départ : 5 µs.
- `journal.txt` du script contient les mots de passe en clair : il n'est pas déposé.

Interprétation :
Le banc est prêt et ses versions sont connues exactement. Les scripts de montage n'avaient jamais tourné face à la vraie OVA : les blocages venaient tous de différences entre ce que les scripts supposaient et la vraie OVA (guillemets YAML, `sudo`, `chronyd`, segment VMware, type de clé SSH).

Prochaine étape :
Vérifier que le banc mesure juste avant les vrais essais (p. 06).
---

## [p. 06] 2026-12-02 - Essai de rodage R0 : le banc mesure-t-il juste ?

> **En bref :** trois essais de contrôle. Sans panne, 8 383 lignes écrites et 8 383 reçues : le banc compte juste. Avec le serveur arrêté 60 s, 373 lignes perdues alors que H1 n'en prévoit aucune, et l'agent écrit lui-même « file pleine (1024) ». Avec le réseau coupé 60 s, 560 lignes perdues, par un autre mécanisme.

Objectif :
Vérifier la chaîne de mesure (comptage, horloges, champs d'heure) avant les vrais essais, et voir si les ordres de grandeur sont ceux attendus.

Hypothèse :
- sans panne : 0 perte, 0 doublon, écart d'heure d'environ 1 s ;
- avec une panne de 60 s (environ 1 400 lignes avec le temps de reconnexion, moins que 5 000) : 0 perte si H1 est vraie.

Protocole :
Série lancée par le script de montage, après restauration des instantanés `base-v2`, cartes NAT débranchées et 5 min d'attente. Dans les fichiers, ce rodage porte l'identifiant technique `E10`.

Déroulé d'un essai (scripts `essai.sh` et `serie.sh` du dépôt, annexe A1) :
1. remise à zéro de l'agent (configuration du banc, position de lecture effacée, redémarrage), attente de la connexion ;
2. générateur à 20 lignes/s, 120 s normales ;
3. panne (T0), 60 s ;
4. fin de panne, 300 s normales, arrêt du générateur ;
5. attente que plus rien n'arrive au serveur depuis 120 s ;
6. collecte, empreintes SHA-256, puis analyse (`analyse.py`).

Les trois essais :

| Essai | Fichiers | Panne |
|---|---|---|
| R0-témoin | `E10-S0-r01/` | aucune |
| R0-arrêt | `E10-S1b-r01/` | `systemctl stop wazuh-manager` pendant 60 s, puis `start` |
| R0-réseau | `E10-S2b-r01/` | règles nft `drop` sur le port 1514 dans les deux sens, sur le poste, pendant 60 s |

Pour comprendre :
- Arrêter le serveur, c'est une panne franche : le serveur ferme la connexion, l'agent est prévenu tout de suite.
- Couper le réseau avec une règle `drop`, c'est une panne silencieuse : les paquets disparaissent sans réponse, comme un câble débranché. L'agent ne le sait pas.

Horloges :

| Essai | Décalage du poste avant | Décalage après |
|---|---|---|
| R0-témoin | −5,1 µs | +4,5 µs |
| R0-arrêt | −4,6 µs | +3,9 µs |
| R0-réseau | −2,9 µs | −4,4 µs |

Fichiers bruts : dans `results/2026-12-02-banc-nathan/`. `sha256sum -c SHA256SUMS` dans chaque dossier : 0 échec. Empreintes complètes :

<details><summary>SHA256SUMS de R0-témoin (E10-S0-r01)</summary>

```
7e733e5fd157c2cdd443e0d016fc7dc27ae7195a1f34f9a5b4830dc0a076275b  archives.jsonl
407a5d12df36e6745e6b367829782c971a8ed26327b20c1c905c60b009da655b  chrony-manager-apres.txt
afa11a0a793efcda88c857bcc553040f875cb492140c00d139e422b9ab033f48  chrony-manager-avant.txt
b7ce2314354f1fe6e2dbdca03b4c50795cbab9845c9bf9fb9f575e289f3a24ed  chrony-poste-apres.txt
cc224cbf56b102d597cfefa893653b93ef40cc8cbf7d16b626cdf89189b506f1  chrony-poste-avant.txt
cc250247265baa5a885c14b164c254c9ec92439206dc5cfcf31f36e666714f56  deroule.log
efcf9e55909727264e8e13ce809930db3674cd30a66ea277783b04915d959f2c  fichiers-gen.txt
8c81b04e95cf4cc2e7ad40505d7a06e86e92ae8e0d87948edda88bd6c53ee42d  file_status.json
57b34c874a072db7e54d714f369b0b86d116ddaba9f440c9893a93d8aecd4016  local_internal_options.conf
8428b1577e47da864566e325e791db4fc19388241be7fa3e8cc288ff1207d12f  ossec-agent-horodate.log
dfec7187270d758432780643cfba50f7dbde2853e3e6271ee8181daf417bc3fb  ossec-agent.log
67a1d74c0800a953aae09c0212c3f95b6e5eb8d943f51e79339f5f5e2fcbc16b  ossec.conf
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  ossec-manager.log
d2d3f4304e552e7dfcb2c06ebbad508516cf8c2077002776b0a8b6fa766d72f8  sent.csv
fb5278a55aa4ec5abcff159b08ed07d7236b33baba376628f08d3fdbb6f7980a  temps.env
12e6f33d5d61983da7d7a84b92d269abb80b0c8bc8d4bcb4487522225ab481d9  versions-manager.txt
c2694f2b1e5d620a8ff0a0e07162e0a09d4424f93c6d2aa6654566229c25402c  versions-poste.txt
```

</details>

<details><summary>SHA256SUMS de R0-arrêt (E10-S1b-r01)</summary>

```
339bf96b2c100c31dc92a2648e01baab6e3b037ce6d8a1726ec5bc1487b6b5cd  archives.jsonl
a3723793c79dc9616cb44a6a8fe413588b17ee3837414d7b7a1e0065034fecf9  chrony-manager-apres.txt
4ad513fbd81f95fcbf10a5a70eb53ff2dfde5372dee4b7b26d1229d7b3ab2ef2  chrony-manager-avant.txt
fb2d77f11ab721275d18fcf3c2765ada4ac2752e2645ecd6a56618dace20e342  chrony-poste-apres.txt
9813855e5534ac28283f019a9d9dd032bf30e2c2728f956be9e6201286a1cd83  chrony-poste-avant.txt
b29f08761109508f3a17f65cfe29be2c23b23509bbb4f217866d5a00958024f2  deroule.log
11d642917897cf45fffbb7c5e3df86bc99fca744ccc120f99ab395c2c2024a23  fichiers-gen.txt
67487d174592ee1a918e4ceabf9c23fb15c79437cb3c08d49e3332b16dfe1624  file_status.json
57b34c874a072db7e54d714f369b0b86d116ddaba9f440c9893a93d8aecd4016  local_internal_options.conf
e94505b276e08f90abf6bbd85d8bb11f33c6d1cabc2c0d24036b3107c74c1b4e  mgr-start.txt
9d3662cb19b1a67dba82a00afd5f616ebdbdeb1ae087e84a5a3fe34a1875ec42  mgr-stop.txt
fc2d864519abef93589481957677cfaba7c46975845e82a317a3afc170ce9b48  ossec-agent-horodate.log
52b01ef2a151c06a76df17441921955898194f18b9e0554a78f3ba26bfdeb5ef  ossec-agent.log
67a1d74c0800a953aae09c0212c3f95b6e5eb8d943f51e79339f5f5e2fcbc16b  ossec.conf
1d0802b8e53f9ce5894bbecdd58793a447dec8b2061efe8f8af0c2b31adfe345  ossec-manager.log
6da24d38114c627129c347941e7ecf1bd89b5b12590b7e1a5d982b58aef4f1ad  sent.csv
16bccb70a7c023a60dd1df5d369ebfad419a8b03b2ffe3b2df70312769d07349  temps.env
675fba036f4cd2610c45af70867fca52976b969bb765d25afb49160063bc4b39  versions-manager.txt
fce59cfc6338f181b95e542141b71b9e25dc74d1eb20128b098d9a733ba987ad  versions-poste.txt
```

</details>

<details><summary>SHA256SUMS de R0-réseau (E10-S2b-r01)</summary>

```
7c34f4cf320af70d5073a78b3ce616aee261a18b415d2f4fb2cdc86d4c248e9f  archives.jsonl
403f79c1b80b388ec207b511289f87923afbb1050464fd0346d7e4c6098c2912  chrony-manager-apres.txt
dda91ec63158a7340fbd29398ce866d3d928f09974706269f8d8f5d7672d4da6  chrony-manager-avant.txt
2f9429c768d4b733f7a7a5d2bbf0bf0dc903cc135658d308728c7a2c2cce2dda  chrony-poste-apres.txt
462dd6d6e4f1970785048450039e70d470271dab62fe3bfba029dd1002da1b00  chrony-poste-avant.txt
0ee620ee0bafb5fe4f03075380e60ffbaef18814322f8308d768ecd032a98c53  deroule.log
ee0b6b0ead5b9b926d7e0b11857e34b19b9e7f97ef6ca2cb832322b110a95136  fichiers-gen.txt
e9946f901586638afe8c09e4f23a6c91aa48d7e5630d96f710ba6da5a9a5919b  file_status.json
57b34c874a072db7e54d714f369b0b86d116ddaba9f440c9893a93d8aecd4016  local_internal_options.conf
0487ecbfd0cd423ece521abe9f79e8a491a90d5bf24c825bbf11d73aef5a3f69  nft-regles.txt
f76130ca6852f13cf44026ad4e1367c2bc7fe76291c4a4f66ffa02c21135ab5a  ossec-agent-horodate.log
1d8ba94f69c794fa01a8f789e9dba207876daad4050114d96e53810e0056593c  ossec-agent.log
67a1d74c0800a953aae09c0212c3f95b6e5eb8d943f51e79339f5f5e2fcbc16b  ossec.conf
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  ossec-manager.log
cf99fb720df0ff60350be66196bce430edbaf0d93746ad14c24eda5be5341050  sent.csv
73a36818080a2218e03fea0e26f4113354e05433d7efa553ad0f358984ee5631  temps.env
51f08e82e3e42c5cc3327a183a0222149caac0ac7d7df68fe7f45f90460b9233  versions-manager.txt
3d763477c9fd4d73c08ed1bc1f3a35bf9e29ee3b72684b0488d00569096b4153  versions-poste.txt
```

</details>

L'empreinte de `ossec.conf` est la même dans les trois essais : configuration de l'agent identique.

Résultats :

| | R0-témoin | R0-arrêt (60 s) | R0-réseau (60 s) |
|---|---|---|---|
| Lignes écrites (hors lignes avec octet nul) | 8 383 | 9 845 | 9 582 |
| Lignes reçues | 8 383 | 9 472 | 9 022 |
| Lignes perdues | **0** | **373** | **560** |
| Numéros perdus | – | 3427 à 3749 et 3751 à 3800 | 2381 à 2749 et 2751 à 2941 |
| Écrites entre (s après T0) | – | 51,3 et 70,0 | −1,0 et 27,0 |
| Doublons | 0 | 0 | 0 |
| Détection de la panne par l'agent | – | 0,4 s | 60,2 s |
| Message « file pleine (1024) » | – | 52,0 s | jamais |
| Reconnexion | – | 70,5 s | 60,2 s |
| Écart d'heure hors panne : médiane (min / max) | 1,05 s (0,09 / 2,00) | 1,05 s (… / 4,14) | 1,06 s (… / 6,65) |
| Écart d'heure des lignes de la panne : médiane / max | – | 47,4 s / 72,0 s | 22,4 s / 38,1 s |
| `predecoder.timestamp` = heure d'origine | 8 383 / 8 383 | 9 472 / 9 472 | 9 022 / 9 022 |
| Lignes de 70 Ko reçues tronquées à 65 278 octets | 42 / 42 | 47 / 47 | 45 / 45 |
| Lignes avec octet nul reçues | 0 / 17 | 0 / 20 | 0 / 19 |

Journal de l'agent, R0-arrêt (temps depuis T0, horodaté à la milliseconde par le banc ; les messages « Large message size » sont retirés) :
```
+0.4 s  wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
+0.4 s  wazuh-agentd: ERROR: (1216): Unable to connect to '[10.10.10.10]:1514/tcp': 'Transport endpoint is not connected'.
+2.0 s  wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
+10.4 s, +20.4 s, +30.4 s, +40.4 s  wazuh-agentd: INFO: Trying to connect to server ([10.10.10.10]:1514/tcp). (puis le même ERROR 1216)
+40.5 s wazuh-agentd: INFO: Requesting a key from server: 10.10.10.10
+40.5 s wazuh-agentd: ERROR: (1208): Unable to connect to enrollment service at '[10.10.10.10]:1515'
+50.5 s wazuh-agentd: WARNING: (4101): Waiting for server reply (not started). Tried: '10.10.10.10'. …
+50.5 s wazuh-agentd: WARNING: Unable to connect to any server.
+52.0 s wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
+60.5 s wazuh-agentd: INFO: Trying to connect to server ([10.10.10.10]:1514/tcp). (puis le même ERROR 1216)
+62.6 s (fin de panne : le banc lance le redémarrage du serveur)
+70.5 s wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
+70.5 s wazuh-agentd: INFO: Server responded. Releasing lock.
+72.0 s wazuh-logcollector: INFO: Agent is now online. Process unlocked, continuing...
```
Commande d'arrêt du serveur : 2,2 s (`mgr-stop.txt`) ; commande de redémarrage : 10,2 s (`mgr-start.txt`). La panne dure 60 s entre la fin de la commande d'arrêt et le lancement du redémarrage ; l'agent reste sans serveur 70,1 s (de 0,4 à 70,5 s).

Journal de l'agent, R0-réseau (extrait, temps depuis T0) :
```
+59.2 s wazuh-agentd: WARNING: Partial write to server: message framing may be corrupted, reconnecting.
+60.2 s wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
+60.2 s wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
+60.2 s wazuh-agentd: INFO: Server responded. Releasing lock.
+65.2 s wazuh-agentd: INFO: Agent is now online. Process unlocked, continuing...
```
Avant 59,2 s, aucun message : l'agent ne voit pas la coupure. Les lignes écrites de 27,1 s à 61,0 s (numéros 2942 à 3621) sont toutes arrivées, entre 65,2 et 66,9 s. Les 560 lignes perdues font 337 604 octets.

Observations :
- Témoin : aucune perte, aucun doublon. L'écart d'heure va de 0,09 à 2,00 s, avec une médiane de 1,05 s.
- Arrêt du serveur : l'agent voit la panne en 0,4 s. Le logcollector se met en pause, garde environ 1 000 lignes, puis écrit « queue is full (1024) » à 52 s. Les pertes commencent à ce moment-là et s'arrêtent juste avant la reconnexion.
- Pendant la panne, l'agent tente aussi de se réenregistrer auprès du serveur (`Requesting a key`, port 1515), sans succès.
- Coupure du réseau : rien dans le journal pendant 59 s, puis « Partial write » et reconnexion immédiate. Les pertes portent sur le début de la coupure, pas sur la fin.
- Dans les trois essais, `predecoder.timestamp` contient l'heure d'origine exacte, alors que `timestamp` est décalé jusqu'à 72 s pour les lignes de la panne.
- Les lignes de 70 Ko arrivent coupées ; le journal de l'agent contient un message `Large message size` par ligne de 70 Ko ou presque (42, 49 et 48 messages pour 42, 47 et 45 lignes). Les lignes contenant un octet nul n'arrivent jamais, sans aucun message.

Pour comprendre :
Pour la coupure réseau : quand l'agent « envoie » une ligne, le système la met dans un tampon d'envoi TCP et la garde jusqu'à ce que le serveur confirme. Pendant une coupure silencieuse, ce tampon se remplit sans que personne ne confirme. Quand il est plein (ici vers 28 s, environ 330 Ko), l'envoi bloque et les nouvelles lignes restent dans la file de l'agent. Au bout d'environ 30 s de blocage, l'agent abandonne la connexion : ce qui était dans le tampon TCP part avec elle.

Interprétation :
- **Le banc mesure juste :** 100 % reçu sans panne, 0 doublon, horloges à quelques µs. L'écart d'environ 1 s hors panne vient de la lecture du fichier toutes les 2 s (p. 01).
- **H1 est mise en doute dès le rodage :** pour 60 s de panne, H1 prévoit 0 perte (environ 1 400 lignes, moins que 5 000). J'en perds 373, et c'est l'agent lui-même qui annonce une file de 1 024 lignes. Calcul de `analyse.py` avec une file de 1 024 : 1 406 lignes écrites pendant les 70,5 s sans serveur, moins 1 024 = 382 prévues ; 373 observées. Pas encore une conclusion : un seul essai.
- **H4 va dans le sens prévu :** les lignes de la panne arrivent avec un `timestamp` décalé jusqu'à 72 s, alors que `predecoder.timestamp` garde l'heure d'origine. Il reste à vérifier ce que montre le dashboard (indexeur).
- **Une coupure réseau ne se comporte pas comme un arrêt :** ce qui se perd, c'est ce qui était parti dans le tampon TCP au début, pas ce qui dépasse la file.
- Pour H1 à H3, je teste donc avec des arrêts du serveur, dont le mécanisme est le plus simple ; la coupure réseau reste une piste pour plus tard.

Prochaine étape :
Écrire le protocole des essais H1 à H4, avec des répétitions (p. 07).
---

## [p. 07] 2026-12-02 - Protocole des essais H1 à H4, prédictions et lancement

> **En bref :** 8 essais (un témoin et 7 pannes), répétés 3 fois dans un ordre tiré au sort, soit 24 essais. Les prédictions de chaque hypothèse sont écrites ici, avant les résultats. Lancement à 15:50 UTC.

Objectif :
Tester H1, H2, H3 et H4 avec des répétitions, sur mon banc, de façon automatique.

Protocole :
Même déroulé qu'en p. 06 (20 lignes/s, 120 s avant la panne, 300 s après, attente que plus rien n'arrive). La panne est l'**arrêt du serveur**, sauf pour le témoin. Les essais sont décrits dans `scenarios-nathan.tsv` (annexe A2).

| Essai | Panne | Action pendant la panne | `only-future-events` | Teste |
|---|---|---|---|---|
| T0 | aucune | – | yes | témoin |
| H1a | arrêt 60 s | – | yes | H1, H4 |
| H1b | arrêt 4 min | – | yes | H1, H4 |
| H1c | arrêt 6 min | – | yes | H1, H4 (et relevé de l'indexeur) |
| H2y | arrêt 30 s | redémarrage de l'agent à 15 s | yes | H2 |
| H2n | arrêt 30 s | redémarrage de l'agent à 15 s | no | H2 |
| H3c | arrêt 30 s | rotation (renommage + nouveau fichier) à 15 s | yes | H3 |
| H3t | arrêt 30 s | rotation (`copytruncate` : copie puis vidage) à 15 s | yes | H3 |

Pourquoi ces choix :
- **H1 : 60 s, 4 min et 6 min.** Avec environ 10 s de reconnexion, ça fait environ 1 400, 5 000 et 7 400 lignes pendant le blocage. 4 min est juste au seuil annoncé par H1 et 6 min au-dessus : les deux encadrent les 5 000. Si la limite est en fait de 1 024 (indice de p. 06), les trois durées perdent des lignes.
- **H2 et H3 : coupure de 30 s.** Environ 800 lignes avec la reconnexion, donc moins que 1 024 : si des lignes manquent, ça vient du redémarrage ou de la rotation, pas d'une file pleine.
- **H2 : yes puis no**, en changeant seulement `only-future-events`.
- **H3 : les deux modes de rotation**, parce qu'ils ne laissent pas le fichier dans le même état.
- **H4 :** mesurée dans tous les essais. Pour l'essai le plus long (H1c), `indexeur.sh` relève aussi `@timestamp`, `timestamp` et `predecoder.timestamp` dans l'indexeur, c'est-à-dire ce que voit le dashboard.
- **Témoin à chaque série :** si le témoin perd des lignes, la série ne compte pas.

Prédictions (écrites avant les essais) :

| Essai | Si l'hypothèse testée est vraie | Si la limite est la file de 1 024 lignes (indice de p. 06) |
|---|---|---|
| T0 | 0 perte | 0 perte |
| H1a | 0 perte | ≈ 1 400 − 1 024 ≈ 380 pertes |
| H1b | 0 perte | ≈ 5 000 − 1 024 ≈ 4 000 pertes |
| H1c | ≈ 7 400 − 5 000 ≈ 2 400 pertes | ≈ 7 400 − 1 024 ≈ 6 400 pertes |
| H2y | perte des lignes en file au redémarrage (≈ 300) + des lignes écrites pendant l'arrêt de l'agent | idem (file non pleine à 15 s) |
| H2n | perte des lignes en file seulement ; lignes de l'arrêt récupérées | idem |
| H3c | 0 perte de plus que l'arrêt seul | idem |
| H3t | 0 perte de plus que l'arrêt seul | idem |
| H4 (tous) | écart médian ≈ 1 s hors panne ; ≈ durée du blocage pour les lignes de la panne ; `predecoder.timestamp` = heure d'origine ; dashboard trié sur l'heure de réception | idem |

Répétitions et ordre :
3 séries. Avant chaque série, les deux VM repartent de l'instantané `base-v2`, les cartes NAT sont débranchées, puis on attend 5 min. L'ordre des essais est tiré au sort une fois (graine 20261202), pour qu'une dérive au fil de la soirée ne tombe pas toujours sur le même essai :

| Série | Ordre |
|---|---|
| N-r01 | H1c H3c H2n H1a T0 H3t H2y H1b |
| N-r02 | H2n H2y H1a H3c H3t H1b T0 H1c |
| N-r03 | H2n H1c H1a H3t H3c H2y T0 H1b |

Un essai ne compte pas (il est gardé, noté, puis refait) si : décalage d'horloge > 5 ms, agent non connecté au départ, ou intervention sur le PC pendant l'essai.

Commandes :
```
# sur Windows, dans Downloads\banc-wazuh\
lancer-serie-nathan.bat
```
Le script (annexe A2) enchaîne les trois séries : restauration des instantanés, ajout de mes essais à la liste du banc, `serie.sh N <série> <ordre>`, relevé de l'indexeur pour H1c, puis copie des résultats dans `resultats\N-r0X.tgz`. Durée prévue : environ 1 h 40 par série.

Lancement :
```
[2026-12-02T15:50:24Z] ===== serie-nathan.ps1, repetitions : 1, 2, 3
[2026-12-02T15:50:24Z] ----- N-r01 : H1c H3c H2n H1a T0 H3t H2y H1b
```

Fin des séries (journal de `serie-nathan.ps1`) :
```
[2026-12-02T15:50:24Z] ----- N-r01 : H1c H3c H2n H1a T0 H3t H2y H1b
[2026-12-02T15:55:55Z] N-r01 lancee : ne plus toucher au PC (environ 1 h 40)
[2026-12-02T17:31:06Z] N-r01 terminee, resultats dans resultats\N-r01.tgz
[2026-12-02T17:36:37Z] N-r02 lancee : ne plus toucher au PC (environ 1 h 40)
[2026-12-02T19:12:12Z] N-r02 terminee, resultats dans resultats\N-r02.tgz
[2026-12-02T19:18:08Z] N-r03 lancee : ne plus toucher au PC (environ 1 h 40)
[2026-12-02T20:54:06Z] N-r03 terminee, resultats dans resultats\N-r03.tgz
[2026-12-02T20:54:06Z] ===== termine
```

Résultats bruts (fichiers dans results/) :
`N-r01.tgz`, `N-r02.tgz`, `N-r03.tgz` (empreintes en annexe A6), extraits dans `results/2026-12-02-banc-nathan/`. Dans chacun des 24 dossiers d'essai, `sha256sum -c SHA256SUMS` : 0 échec.

Validité des séries :

| Contrôle | Résultat |
|---|---|
| Essais terminés « OK » (journal de série) | 24 / 24 |
| Témoins T0 : lignes reçues / écrites | 8 383 / 8 383 dans les 3 séries |
| Doublons, tous essais | 0 |
| Décalage d'horloge du poste, avant et après chaque essai | 12 µs au plus (seuil : 5 ms) |
| Configuration de l'agent | même empreinte (`67a1d74c…`) dans les 21 essais en `only-future-events` yes, et `06634b80…` pour les 3 essais H2n (seule ligne changée : `<only-future-events>no</only-future-events>`) |
| Essais à refaire | aucun |

Observations et interprétation : pages 08 à 11, une par hypothèse.
---

## [p. 08] 2026-12-02 - Résultats H1 : combien de lignes l'agent garde pendant une coupure

> **En bref :** H1 est **réfutée**. L'agent ne garde pas 5 000 lignes, mais environ 1 024 : sa file de lecture est pleine 51 s après le début de la panne, et tout ce qui est écrit ensuite est perdu jusqu'au retour du serveur. Les trois répétitions donnent exactement le même nombre de pertes. La formule qui marche est pertes ≈ lignes écrites pendant le blocage − 1 024.

Objectif :
Tester H1 : l'agent garde jusqu'à 5 000 lignes, pertes ≈ max(0, débit × durée − 5 000).

Rappel du protocole :
Arrêt du serveur pendant 60 s (H1a), 4 min (H1b) et 6 min (H1c), 3 répétitions chacun (p. 07). « Blocage » : de la détection de la panne par l'agent à sa reconnexion.

Résultats (temps en secondes depuis le début de la panne) :

| Essai | Lignes écrites | Lignes reçues | File pleine à | Reconnexion à | Lignes écrites pendant le blocage | Lignes perdues | Perdues : écrites entre | Prévu avec une file de 1 024 | Doublons | Alertes client_buffer |
|---|---|---|---|---|---|---|---|---|---|---|
| N-H1a-r01 | 9834 | 9461 | 51,0 | 70,4 | 1406 | **373** | 50,3 et 69,0 | 382 | 0 | 0 |
| N-H1a-r02 | 9874 | 9501 | 52,0 | 70,5 | 1407 | **373** | 51,3 et 70,0 | 383 | 0 | 0 |
| N-H1a-r03 | 9871 | 9498 | 51,0 | 70,6 | 1409 | **373** | 50,3 et 69,0 | 385 | 0 | 0 |
| N-H1b-r01 | 13413 | 9446 | 51,0 | 250,6 | 5002 | **3967** | 50,3 et 249,0 | 3978 | 0 | 0 |
| N-H1b-r02 | 13429 | 9462 | 52,0 | 250,5 | 5000 | **3967** | 51,3 et 250,0 | 3976 | 0 | 0 |
| N-H1b-r03 | 13450 | 9483 | 51,0 | 250,6 | 5001 | **3967** | 50,3 et 249,0 | 3977 | 0 | 0 |
| N-H1c-r01 | 15826 | 9463 | 51,0 | 370,6 | 7397 | **6363** | 50,3 et 369,1 | 6373 | 0 | 0 |
| N-H1c-r02 | 15793 | 9430 | 51,0 | 370,5 | 7396 | **6363** | 50,3 et 369,1 | 6372 | 0 | 0 |
| N-H1c-r03 | 15817 | 9454 | 51,0 | 370,6 | 7397 | **6363** | 50,3 et 369,1 | 6373 | 0 | 0 |

(Lignes écrites : hors lignes avec octet nul, qui ne sont jamais reçues, voir p. 11. Les plages perdues sont coupées tous les 500 numéros : ce sont ces lignes avec octet nul, comptées à part.)

Prédiction contre mesure (moyenne des 3 répétitions) :

| Essai | Prévu par H1 (file de 5 000) | Prévu avec une file de 1 024 | Mesuré |
|---|---|---|---|
| H1a, 60 s | 0 | 383 | 373 |
| H1b, 4 min | ≈ 0 (5 001 lignes, juste au seuil) | 3 977 | 3 967 |
| H1c, 6 min | ≈ 2 397 | 6 373 | 6 363 |

Observations :
- Les pertes sont **identiques** dans les 3 répétitions : 373, 3 967 et 6 363.
- Dans tous les essais, l'agent écrit « `Target 'agent' message queue is full (1024)` » 51 à 52 s après le début de la panne, et les pertes commencent à ce moment-là (lignes écrites à partir de 50,3 ou 51,3 s).
- Les pertes s'arrêtent 0,5 à 1,6 s avant la reconnexion.
- Lignes écrites pendant le blocage et quand même reçues : de 1 033 à 1 036 par essai, quelle que soit la durée de la panne.
- L'écart avec le modèle à 1 024 est toujours de −9 à −12 lignes (un peu moins de pertes que prévu).
- Aucune alerte du client_buffer (« buffer full », « flooded ») dans aucun essai : la file de 5 000 ne se remplit jamais.

Pour comprendre :
Il y a deux salles d'attente dans l'agent, l'une derrière l'autre. La première (celle du logcollector, 1 024 places) se remplit pendant la panne parce que rien ne part vers le serveur. Quand elle est pleine, le logcollector jette les nouvelles lignes. La seconde (le client_buffer de 5 000, celle de la documentation) est derrière : elle ne voit jamais arriver plus de lignes que la première ne lui en passe, donc elle ne se remplit jamais. C'est la petite file qui décide.

Interprétation :
- **H1 réfutée** : la capacité pendant une coupure est d'environ 1 024 lignes, pas 5 000. À 20 lignes/s, le poste ne tient que 51 s de panne sans perte.
- Formule observée : pertes ≈ max(0, lignes écrites pendant le blocage − 1 024), à 12 lignes près, sur 9 essais.
- Les lignes perdues ne sont pas les plus anciennes mais **les plus récentes** : on garde le début de la panne et on perd tout ce qui suit la 51e seconde, jusqu'au retour du serveur.
- Le blocage dure environ 10 s de plus que la panne (temps de redémarrage du serveur et de reconnexion) : ces 10 s comptent aussi.
- Côté ANSSI (p. 03), R8 et R16 ne sont pas tenues avec les réglages par défaut : pas de réserve locale réelle, et rien n'avertit le serveur de la perte (seul le journal de l'agent, sur le poste, la mentionne).

Limites :
- Un seul débit (20 lignes/s) : la durée tenue sans perte change avec le débit, pas le nombre de lignes (1 024).
- Arrêt du serveur seulement : la coupure réseau perd par un autre mécanisme (p. 06).
- La taille de cette file se règle (`logcollector.queue_size`) ; je ne l'ai pas changée, je n'ai donc pas vérifié qu'agrandir la file supprime les pertes.

Prochaine étape :
H2 (p. 09).
---

## [p. 09] 2026-12-02 - Résultats H2 : redémarrage de l'agent pendant la coupure

> **En bref :** H2 est **confirmée**. Quand l'agent redémarre pendant la panne, les lignes lues mais pas encore envoyées (320) sont perdues dans tous les cas. Avec `only-future-events` à yes, on perd en plus les lignes écrites autour du redémarrage (76 à 96 lignes, 4 à 5 s) ; avec no, elles sont récupérées.

Objectif :
Tester H2 : un redémarrage pendant la coupure fait perdre la file ; les lignes écrites pendant l'arrêt de l'agent sont perdues avec yes et récupérées avec no.

Rappel du protocole :
Arrêt du serveur 30 s ; à mi-panne, `systemctl restart wazuh-agent` sur le poste. H2y : `only-future-events` à yes (défaut) ; H2n : à no. Rien d'autre ne change. Une panne de 30 s seule ne fait rien perdre (moins de 1 024 lignes, p. 08), donc toute perte vient du redémarrage.

Résultats (temps en secondes depuis le début de la panne) :

| Essai | Redémarrage lancé à | Redémarrage fini à | Reconnexion à | Lignes écrites | Lignes reçues | Lignes perdues | Perdues : écrites entre | Numéros perdus | Doublons |
|---|---|---|---|---|---|---|---|---|---|
| N-H2y-r01 | 16,6 | 23,9 | 47,8 | 9341 | 8925 | **416** | −1,0 et 19,8 | 2381–2749, 2751–2797 | 0 |
| N-H2y-r02 | 16,6 | 22,9 | 48,8 | 9344 | 8928 | **416** | −1,0 et 19,8 | 2381–2749, 2751–2797 | 0 |
| N-H2y-r03 | 16,6 | 23,9 | 48,8 | 9401 | 9005 | **396** | 0,0 et 19,8 | 2401–2749, 2751–2797 | 0 |
| N-H2n-r01 | 16,6 | 24,9 | 48,8 | 9383 | 9063 | **320** | −1,0 et 15,0 | 2381–2700 | 0 |
| N-H2n-r02 | 16,6 | 23,9 | 48,8 | 9411 | 9091 | **320** | 0,0 et 16,0 | 2401–2720 | 0 |
| N-H2n-r03 | 16,8 | 24,2 | 49,1 | 9433 | 9113 | **320** | 0,0 et 16,0 | 2401–2720 | 0 |

Journal de l'agent, N-H2y-r01 (extrait, temps depuis le début de la panne) :
```
+0.5  wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
+1.0  wazuh-logcollector: WARNING: Process locked due to agent is offline. Waiting for connection...
+16.7 wazuh-logcollector: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
+16.7 wazuh-agentd: INFO: (1225): SIGNAL [(15)-(Terminated)] Received. Exit Cleaning...
+17.8 wazuh-agentd: INFO: Started (pid: 5696).
+19.8 wazuh-logcollector: INFO: (1950): Analyzing file: '/var/log/gen/gen.log'.
+19.8 wazuh-logcollector: INFO: Started (pid: 5724).
+47.8 wazuh-agentd: INFO: (4102): Connected to the server ([10.10.10.10]:1514/tcp).
```
Dans N-H2n-r01, mêmes messages ; le logcollector redémarre à +20,9 s.

Différence entre yes et no (même série) :

| Série | Pertes H2y | Pertes H2n | Différence | Lignes en plus perdues avec yes : écrites entre |
|---|---|---|---|---|
| r01 | 416 | 320 | 96 | 15,0 et 19,8 s (numéros 2701 à 2797) |
| r02 | 416 | 320 | 96 | 16,0 et 19,8 s (numéros 2721 à 2797, 76 lignes) et −1,0 et 0,0 s (2381 à 2400, 20 lignes) |
| r03 | 396 | 320 | 76 | 16,0 et 19,8 s (numéros 2721 à 2797) |

(La ligne 2750 manquante est une ligne avec octet nul, comptée à part.)

Observations :
- Avec no, les pertes sont les mêmes dans les 3 répétitions (320) et s'arrêtent à 15,0 ou 16,0 s : tout ce qui est écrit ensuite, y compris pendant l'arrêt de l'agent, arrive.
- Avec yes, les pertes vont jusqu'à 19,8 s dans les 3 répétitions, c'est-à-dire jusqu'au redémarrage du logcollector.
- Les lignes perdues commencent au début de la panne ou 1 s avant : elles avaient été lues mais pas encore envoyées.
- Aucun message du journal ne signale ces pertes.

Pour comprendre :
La file d'attente est en mémoire vive : un redémarrage l'efface, comme une page non enregistrée quand on ferme un logiciel. L'agent note sur disque jusqu'où il a lu le fichier. Avec no, il reprend à cette position au redémarrage, donc il relit ce qui a été écrit pendant son arrêt. Mais la position notée est celle de la lecture, pas de l'envoi : les lignes lues et restées dans la file ne sont pas relues. Avec yes, il repart de la fin du fichier et saute ce qui a été écrit depuis sa dernière lecture.

Interprétation :
- **H2 confirmée**, avec une précision : ce qui est perdu au redémarrage, c'est la file du logcollector (lignes lues depuis le début du blocage, ≈ 16 s ici), pas les 5 000 du client_buffer.
- La différence entre yes et no (76 à 96 lignes) correspond aux lignes écrites entre la dernière lecture avant le redémarrage et la reprise du logcollector (19,8 s), soit 4 à 5 s ici. Un arrêt plus long (redémarrage du poste) en ferait perdre davantage avec yes.
- `only-future-events` à no ne protège pas contre la perte de la file : même avec no, 320 lignes manquent.
- Si la panne avait duré plus de 51 s avant le redémarrage, la file aurait été pleine : on perdrait les pertes de H1 **plus** les 1 024 lignes de la file.

Limites :
- Redémarrage de l'agent seul, pas du poste entier.
- Un seul moment de redémarrage (mi-panne).
- Panne courte (30 s) : la file ne se remplit pas. Dans une panne plus longue, les lignes relues avec no prendraient de la place dans la file de 1 024 et pourraient faire perdre d'autres lignes plus tard ; l'avantage de no serait alors plus petit. Non mesuré.

Prochaine étape :
H3 (p. 10).
---

## [p. 10] 2026-12-02 - Résultats H3 : rotation du fichier pendant la coupure

> **En bref :** H3 est **en partie confirmée**. Avec une rotation `create`, aucune perte. Avec `copytruncate`, 32 à 34 lignes perdues à chaque fois : celles écrites dans les 1,7 s avant la rotation, que l'agent n'avait pas encore lues. Comme l'agent continue de lire pendant la panne (p. 08), il n'a jamais plus de 2 s de retard, d'où des pertes faibles. Dans les deux cas, le nouveau fichier n'est lu que 25 s après la reconnexion.

Objectif :
Tester H3 : une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné, et cela dépend de H1.

Rappel du protocole :
Arrêt du serveur 30 s ; à mi-panne, rotation de `/var/log/gen/gen.log` :
- H3c (`create`) : `mv gen.log gen.log.1`, puis signal HUP au générateur, qui rouvre un nouveau `gen.log` ;
- H3t (`copytruncate`) : `cp gen.log gen.log.1`, puis `: > gen.log` (vidé sur place).
(Commandes de `essai.sh` ; ce sont les deux modes de logrotate, mais faits par le script, pas par le service logrotate.)

Résultats (temps en secondes depuis le début de la panne) :

| Essai | Rotation à | Reconnexion à | Lignes écrites | Lignes reçues | Lignes perdues | Perdues : écrites entre | Numéros perdus | Doublons |
|---|---|---|---|---|---|---|---|---|
| N-H3c-r01 | 16,6 | 40,5 | 9236 | 9236 | **0** | – | – | 0 |
| N-H3c-r02 | 17,6 | 40,4 | 9255 | 9255 | **0** | – | – | 0 |
| N-H3c-r03 | 16,7 | 40,5 | 9273 | 9273 | **0** | – | – | 0 |
| N-H3t-r01 | 16,7 | 40,5 | 9239 | 9205 | **34** | 15,0 et 16,7 | 2701–2734 | 0 |
| N-H3t-r02 | 16,6 | 40,5 | 9257 | 9225 | **32** | 15,0 et 16,6 | 2701–2732 | 0 |
| N-H3t-r03 | 16,7 | 40,5 | 9269 | 9235 | **34** | 15,0 et 16,7 | 2701–2734 | 0 |

Moment de réception des lignes écrites après la rotation (de 3 à 10 s après) :

| Essai | Rotation à | Reçues entre |
|---|---|---|
| N-H3c-r01 | 16,6 | 65,1 et 65,5 s |
| N-H3c-r02 | 17,6 | 67,1 et 67,5 s |
| N-H3c-r03 | 16,7 | 66,1 et 66,5 s |
| N-H3t-r01 | 16,7 | 65,1 et 65,5 s |
| N-H3t-r02 | 16,6 | 65,1 et 65,5 s |
| N-H3t-r03 | 16,7 | 65,1 et 65,5 s |

Pour comparer : en H1a-r01 (même panne, sans rotation), les lignes écrites au même moment sont reçues entre 71,9 et 72,0 s, juste après la reconnexion de 70,4 s.

Observations :
- `create` : 0 perte, 0 doublon, dans les 3 répétitions.
- `copytruncate` : 32 à 34 pertes, toujours les lignes écrites entre 15,0 s et le moment de la rotation.
- Les lignes de l'ancien fichier écrites dans les 5 s avant la rotation arrivent dès la reconnexion (r01 : entre 41,6 et 41,9 s). Celles du nouveau fichier n'arrivent qu'à environ 65 s, soit 25 s après la reconnexion, dans les 6 essais.
- Aucun message dans le journal de l'agent au moment de la rotation.

Pour comprendre :
L'agent lit le fichier toutes les 2 s. Avec `copytruncate`, les lignes écrites depuis sa dernière lecture partent dans la copie (`gen.log.1`), que l'agent ne surveille pas, et le fichier d'origine est vidé : elles ne sont plus nulle part où il regarde. Avec `create`, rien n'est vidé : l'ancien fichier existe toujours sous un autre nom, et les mesures montrent que ses dernières lignes sont bien lues (sans doute parce que l'agent le garde ouvert), puis le nouveau fichier est lu plus tard.

Interprétation :
- **H3 confirmée pour `copytruncate`** : les lignes pas encore lues au moment de la rotation sont perdues. **Réfutée pour `create`** : rien n'est perdu.
- **Le lien avec H1 se vérifie** : comme le logcollector continue de lire pendant les 51 premières secondes d'une panne (p. 08), il n'a au plus qu'un cycle de lecture de retard (2 s, environ 34 lignes ici). Si la rotation tombait après que sa file est pleine (au-delà de 51 s), il aurait pris du retard et les pertes avec `copytruncate` seraient bien plus grandes. Je ne l'ai pas mesuré.
- Le retard de 25 s pour lire le nouveau fichier ne fait rien perdre ici, mais il décale encore l'heure de réception (H4).
- Piste pour ce retard, non vérifiée : le logcollector ne revérifie ses fichiers qu'à intervalle régulier, réglé par l'option interne `logcollector.vcheck_files` (64 par défaut). La documentation la décrit tantôt comme un nombre de lectures avant vérification (https://documentation.wazuh.com/3.4/user-manual/reference/internal-options.html), tantôt comme un nombre de secondes (page `localfile`, p. 01). Je ne l'ai pas fait varier.

Limites :
- Une seule rotation, à mi-panne, pendant une panne courte.

Prochaine étape :
H4 (p. 11).
---

## [p. 11] 2026-12-02 - Résultats H4 : quelle heure voit le dashboard

> **En bref :** H4 est **confirmée**. Le champ de temps du dashboard est l'heure de réception. Après 6 min de panne, des lignes écrites au début de la panne s'affichent environ 6 min trop tard (371 s au plus), toutes serrées dans les 3 secondes qui suivent la reconnexion. L'heure exacte d'écriture reste dans `predecoder.timestamp` et dans le texte de la ligne, pour 100 % des lignes.

Objectif :
Tester H4 : le `timestamp` utilisé par le dashboard est l'heure de réception, décalée de la durée de la coupure ; l'heure d'origine ne reste que dans `full_log` ou le prédécodeur.

Méthode :
- dans tous les essais, `analyse.py` compare `timestamp` (dans `archives.json`) à l'heure d'écriture notée dans `sent.csv` ;
- pour H1c, `indexeur.sh` relève dans l'indexeur (`wazuh-archives-*`, ce que lit le dashboard) `@timestamp`, `timestamp`, `predecoder.timestamp` et `full_log` de toutes les lignes de l'essai.

Résultats dans `archives.json` (écarts `timestamp` − heure d'écriture, en secondes) :

| Essai | Hors panne : médiane | Hors panne : 95 % sous | Lignes de la panne reçues | Lignes de la panne : médiane | Lignes de la panne : max | `predecoder.timestamp` = heure d'écriture |
|---|---|---|---|---|---|---|
| N-T0-r01 / r02 / r03 | 1,05 / 1,05 / 1,05 | 1,90 / 1,90 / 1,90 | – | – | – | 8383/8383 ×3 |
| N-H1a-r01 | 1,05 | 1,91 | 1033 | 46,5 | 71,0 | 9461 / 9461 |
| N-H1a-r02 | 1,05 | 1,91 | 1034 | 47,4 | 72,0 | 9501 / 9501 |
| N-H1a-r03 | 1,05 | 1,91 | 1036 | 46,4 | 71,0 | 9498 / 9498 |
| N-H1b-r01 | 1,05 | 1,91 | 1035 | 226,4 | 251,1 | 9446 / 9446 |
| N-H1b-r02 | 1,05 | 1,91 | 1033 | 227,4 | 252,0 | 9462 / 9462 |
| N-H1b-r03 | 1,05 | 1,91 | 1034 | 226,5 | 251,1 | 9483 / 9483 |
| N-H1c-r01 | 1,05 | 1,91 | 1034 | 346,5 | 371,1 | 9463 / 9463 |
| N-H1c-r02 | 1,05 | 1,91 | 1033 | 346,5 | 371,1 | 9430 / 9430 |
| N-H1c-r03 | 1,05 | 1,91 | 1034 | 346,5 | 371,1 | 9454 / 9454 |
| N-H2y-r01 / r02 / r03 | 1,05 / 1,05 / 1,06 | 1,92 / 1,91 / 1,92 | 558 / 578 / 579 | 18,7 / 18,3 / 18,2 | 32,0 / 32,0 / 32,0 | 100 % ×3 |
| N-H2n-r01 / r02 / r03 | 1,06 / 1,06 / 1,06 | 1,92 / 1,92 / 1,92 | 675 / 655 / 660 | 21,8 / 21,3 / 21,4 | 37,9 / 36,9 / 37,1 | 100 % ×3 |
| N-H3c-r01 / r02 / r03 | 1,10 / 1,12 / 1,11 | 6,54 / 8,51 / 6,52 | 810 / 808 / 810 | 35,1 / 35,6 / 36,0 | 48,3 / 49,4 / 49,3 | 100 % ×3 |
| N-H3t-r01 / r02 / r03 | 1,11 / 1,10 / 1,11 | 6,54 / 6,54 / 6,54 | 776 / 777 / 775 | 35,4 / 35,5 / 35,5 | 48,3 / 48,4 / 48,3 | 100 % ×3 |

(« Hors panne : 95 % sous » est plus haut en H3 à cause des 25 s d'attente avant la lecture du nouveau fichier, p. 10.)

Résultats dans l'indexeur, essais H1c (temps en secondes depuis le début de la panne) :

| Essai | Lignes dans l'indexeur | Lignes dans `archives.json` | `@timestamp` = `timestamp` | `predecoder.timestamp` = heure d'écriture | Lignes de la panne : écrites entre | Lignes de la panne : affichées entre | Lignes écrites après la reconnexion affichées avant une ligne de la panne |
|---|---|---|---|---|---|---|---|
| N-H1c-r01 | 9463 | 9463 | 9463 / 9463 | 9463 / 9463 | 0,0 et 370,6 | 371,1 et 373,7 | 0 |
| N-H1c-r02 | 9430 | 9430 | 9430 / 9430 | 9430 / 9430 | 0,0 et 370,5 | 371,1 et 373,7 | 0 |
| N-H1c-r03 | 9454 | 9454 | 9454 / 9454 | 9454 / 9454 | 0,0 et 370,6 | 371,1 et 373,7 | 0 |

(Les lignes de la panne reçues sont celles écrites de 0 à ≈ 50 s et de 369 à 370,6 s ; celles du milieu sont perdues, p. 08.)

Exemple tiré de l'indexeur (N-H1c-r01, première ligne de l'essai, hors panne) :
```
full_log             : 2026-12-02T15:56:09.321224+00:00 poste-01 gen[3293]: RUN=N-H1c-r01 SEQ=0000001 CAT=std ...
predecoder.timestamp : 2026-12-02T15:56:09.321224+00:00
timestamp            : 2026-12-02T15:56:10.261+0000
@timestamp           : 2026-12-02T15:56:10.261Z
```

Observations :
- Hors panne, l'écart est d'environ 1 s (lecture du fichier toutes les 2 s), comme en R0.
- Pour les lignes de la panne, l'écart va jusqu'à la durée du blocage : 71 s, 251 s, 371 s pour des pannes de 60 s, 4 min, 6 min.
- Dans l'indexeur, `@timestamp` est égal à `timestamp` pour 100 % des lignes : le dashboard affiche donc l'heure de réception.
- Les lignes de la panne (≈ 1 034 lignes écrites sur environ 6 min) sont affichées dans une fenêtre de 2,6 s, juste après la reconnexion.
- `predecoder.timestamp` contient l'heure exacte d'écriture pour 100 % des lignes, dans les 24 essais et dans l'indexeur.
- Toutes les lignes avec un octet nul manquent, dans tous les essais (0 reçue sur 17 à 32), sans message.
- Toutes les lignes de 70 Ko arrivent tronquées (« lignes altérées » : 42 à 48 par essai).

Pour comprendre :
Si un attaquant agit sur le poste 10 s après le début d'une panne de 6 min, un analyste qui trie le dashboard sur l'heure verra cette action 6 min plus tard, au milieu de ce qui s'est passé au retour du serveur. Pour avoir la vraie chronologie, il faut lire ou trier sur `predecoder.timestamp`, ou relire l'heure dans le texte de la ligne.

Interprétation :
- **H4 confirmée** : le dashboard date à la réception ; le décalage vaut, pour les premières lignes de la panne, la durée du blocage.
- L'heure d'origine n'est pas perdue : elle est dans `predecoder.timestamp` (et dans `full_log`), à condition que la ligne commence par une date que Wazuh sait lire.
- Les horloges étaient justes à quelques µs : le décalage vient uniquement de la façon de dater, pas d'une horloge fausse. C'est un point que les recommandations R3 à R5 de l'ANSSI (synchroniser les horloges) ne suffisent pas à couvrir.

Limites :
- Format syslog avec date ISO 8601 au début : avec un autre format, `predecoder.timestamp` pourrait être vide.
- Relevé de l'indexeur pour H1c seulement ; pour les autres essais, la mesure porte sur `archives.json`.
---

## [Bilan] 2026-12-02 - Ce qui tient et ce qui tombe

> **En bref :** sur mon banc, avec les réglages par défaut et 20 lignes/s, l'agent Wazuh ne tient qu'environ 51 s de panne sans perte ; un redémarrage de l'agent ou une rotation `copytruncate` pendant la panne ajoutent des pertes ; et le dashboard affiche les lignes de la panne à leur heure de réception.

| Hypothèse | Prévision | Mesure (3 répétitions) | Verdict | Page |
|---|---|---|---|---|
| H1, capacité | 0 perte sous 5 000 lignes ; ≈ 2 400 pour 6 min | 373 / 3 967 / 6 363 pertes pour 60 s / 4 min / 6 min ; file pleine à 51 s ; limite ≈ 1 024 lignes | **réfutée** | p. 08 |
| H2, redémarrage | perte de la file ; lignes de l'arrêt perdues avec yes, récupérées avec no | yes : 396 à 416 ; no : 320 ; l'écart (76 à 96) correspond aux lignes écrites pendant le redémarrage | **confirmée** | p. 09 |
| H3, rotation | perte des lignes pas encore lues, dépend de H1 | `create` : 0 ; `copytruncate` : 32 à 34 (≈ 1,7 s de lignes) | **confirmée pour `copytruncate`, réfutée pour `create`** | p. 10 |
| H4, horodatage | `timestamp` = réception, décalé de la coupure ; origine dans le prédécodeur | décalage jusqu'à 72 / 252 / 371 s ; `@timestamp` = `timestamp` 100 % ; prédécodeur exact 100 % | **confirmée** | p. 11 |

| Idée | D'où elle vient | État | Page |
|---|---|---|---|
| L'agent garde 5 000 lignes pendant une panne | documentation Wazuh | écartée : la file du logcollector (1 024) se remplit d'abord ; le client_buffer ne se remplit jamais | p. 08 |
| Le banc perd des lignes par lui-même | risque du protocole | écartée : 4 témoins à 100 %, 0 doublon sur 27 essais | p. 06, 07 |
| `only-future-events` à no évite les pertes au redémarrage | intuition | écartée : 320 lignes perdues quand même | p. 09 |
| Une rotation pendant une panne fait perdre beaucoup | intuition | écartée pour une panne courte : 0 ou ≈ 34 lignes | p. 10 |
| Le décalage d'heure vient des horloges | intuition | écartée : horloges à quelques µs, décalage de 371 s quand même | p. 11 |
| Une coupure réseau se comporte comme un arrêt du serveur | intuition | écartée : autre mécanisme (tampon TCP), un seul essai | p. 06 |
| Les scripts de montage marchent tels quels sur l'OVA | – | écartée : 6 corrections nécessaires | p. 05 |

Ce que ça veut dire en pratique :
- Une panne du SIEM de plus d'une minute, sur un poste qui écrit 20 lignes/s, fait perdre des logs, et rien ne le signale côté serveur.
- Avec `copytruncate`, une rotation fait perdre les lignes pas encore lues ; `create` ne perd rien ici.
- Pour une enquête après une panne, il faut trier sur `predecoder.timestamp`, pas sur l'heure affichée par défaut.

Pistes non testées :
- agrandir `logcollector.queue_size` et vérifier que les pertes disparaissent ;
- coupure réseau répétée (un seul essai en R0) ;
- rotation tardive dans une panne longue (après que la file est pleine) ;
- autres débits.

---

## [Annexes]

### A1. Outils du dépôt utilisés tels quels

Dossier `outils/mesure-vm/` du dépôt, copié automatiquement sur le poste au montage (`/root/banc/`). Empreintes des versions relues pour ce cahier :

| Fichier | Rôle | SHA-256 |
|---|---|---|
| `gen.py` | écrit 20 lignes/s numérotées (numéro, heure ISO 8601 à la µs, empreinte de la ligne), et tient la liste de tout ce qu'il écrit dans `sent.csv`, hors du fichier surveillé. Mélange 5 sortes de lignes : courtes, accentuées, 2 Ko, 70 Ko (1 sur 200) et avec octet nul (1 sur 500). | `9c1463b2882fa910e46e168e5c480b2a9a87b0a37842b081d31a967318db716f` |
| `essai.sh` | déroule un essai : remise à zéro de l'agent, générateur, panne, action à mi-panne, attente, collecte, `SHA256SUMS`, analyse | `6605eabff8a056b0291a25f9d69b427ecec369ceef4d09961636f6b46d601527` |
| `serie.sh` | enchaîne les essais d'une série dans l'ordre donné, en évitant de chevaucher minuit UTC | `e6daac8936f2c0a10b051efdf8ec43ccd07c01e8f34555e8d5bd63818c58a394` |
| `analyse.py` | compare `sent.csv` et `archives.jsonl` : perdues (avec leurs numéros et leur moment), doublons, altérées, écarts d'heure, `predecoder.timestamp`, moments clés du journal | `0c5590707d72e9c62a407edeac4a07846a7220279bba4c871cbec85a0d043501` |
| `banc-manager.sh` | commandes sur le serveur : arrêt et démarrage, extraction des archives d'un essai, versions | `40070e8e8f6b2e1cac0ca95a0b0dc4de9b12e1ce7cca168c81b28fea699e98fb` |

Corrections locales faites au montage (p. 05) : guillemets dans le modèle d'installation `user-data.template`, clé SSH du poste en ECDSA. Aucune correction dans les outils de mesure.

### A2. Mes fichiers pour les séries H1 à H4

`scenarios-nathan.tsv`, ajouté à la liste des essais du banc avant chaque série (colonnes : id, panne, durée en s, action à mi-panne, file du logcollector, notify_time, time-reconnect, only-future-events, description) :
```
T0	none	0	none	1024	20	60	yes	Temoin sans panne (Nathan)
H1a	stop	60	none	1024	20	60	yes	H1 capacite : arret du manager 60 s
H1b	stop	240	none	1024	20	60	yes	H1 capacite : arret du manager 4 min
H1c	stop	360	none	1024	20	60	yes	H1 capacite : arret du manager 6 min
H2y	stop	30	restart-agent	1024	20	60	yes	H2 redemarrage : arret 30 s + redemarrage agent, only-future-events yes
H2n	stop	30	restart-agent	1024	20	60	no	H2 redemarrage : arret 30 s + redemarrage agent, only-future-events no
H3c	stop	30	rot-create	1024	20	60	yes	H3 rotation : arret 30 s + rotation create
H3t	stop	30	rot-copytruncate	1024	20	60	yes	H3 rotation : arret 30 s + rotation copytruncate
```
La valeur 1024 de la colonne « file du logcollector » est la valeur par défaut de l'agent, écrite en clair : je ne la change dans aucun essai.

`indexeur.sh` (relevé H4 dans l'indexeur, lancé sur le poste après chaque série) :
```bash
#!/bin/bash
# H4 : releve, dans l'indexeur Wazuh (ce que lit le dashboard), des champs d'heure des lignes d'un essai.
# Usage : indexeur.sh RUN   -> ecrit /root/mesures/RUN/indexeur.json (fichier ajoute apres coup, hors SHA256SUMS)
RUN=${1:?RUN}
OUT=/root/mesures/$RUN/indexeur.json
BODY='{"size":10000,"_source":["@timestamp","timestamp","predecoder.timestamp","full_log"],"query":{"match_phrase":{"full_log":"RUN='"$RUN"'"}}}'
ssh -i /root/.ssh/banc_ed25519 -o BatchMode=yes wazuh-user@10.10.10.10 \
  "curl -sk -u admin:admin -H 'Content-Type: application/json' 'https://localhost:9200/wazuh-archives-*/_search' -d '$BODY'" > "$OUT" 2>&1
sha256sum "$OUT" > "$OUT.sha256"
echo "indexeur $RUN : $(wc -c < "$OUT") octets"
```

`serie-nathan.ps1` (lancé par `lancer-serie-nathan.bat`), en résumé : pour chaque série N-r01 à N-r03 qui n'est pas déjà faite, il éteint les VM, restaure `base-v2` sur les deux, les redémarre, attend les VMware Tools, débranche les cartes NAT, attend 5 min, copie `scenarios-nathan.tsv` et `indexeur.sh` sur le poste, relève `chronyc tracking`, lance `serie.sh N <série> <ordre>` dans `tmux`, attend la fin (5 h au plus), lance `indexeur.sh N-H1c-r0X`, archive `/root/mesures` et le copie dans `resultats\N-r0X.tgz`. Chaque étape est horodatée dans `journal-nathan.txt`.

### A3. Configuration de l'agent pendant les essais

Générée par `essai.sh` à chaque essai (empreinte identique dans les 3 essais du rodage : `67a1d74c…`). Blocs utiles :
```xml
<client>
  <notify_time>20</notify_time>
  <time-reconnect>60</time-reconnect>
  <force_reconnect_interval>0s</force_reconnect_interval>
</client>

<client_buffer>
  <disabled>no</disabled>
  <queue_size>5000</queue_size>
  <events_per_second>500</events_per_second>
</client_buffer>

<!-- modules désactivés pour que seul le fichier de test passe par les files de l'agent -->
<rootcheck><disabled>yes</disabled></rootcheck>
<syscheck><disabled>yes</disabled></syscheck>
<sca><enabled>no</enabled></sca>
<wodle name="syscollector"><disabled>yes</disabled></wodle>
<wodle name="cis-cat"><disabled>yes</disabled></wodle>
<wodle name="osquery"><disabled>yes</disabled></wodle>
<active-response><disabled>yes</disabled></active-response>

<localfile>
  <log_format>syslog</log_format>
  <location>/var/log/gen/gen.log</location>
  <only-future-events>yes</only-future-events>   <!-- no pour H2n -->
</localfile>
```

`/var/ossec/etc/local_internal_options.conf` :
```
logcollector.queue_size=1024
agent.remote_conf=0
```
(1024 : valeur par défaut, écrite en clair. `agent.remote_conf=0` : l'agent refuse une configuration envoyée par le serveur, pour que seul le banc décide.)

### A4. Configuration du serveur

OVA Wazuh 4.14.11, avec :
- `<logall_json>yes</logall_json>` dans la section `<global>` de `/var/ossec/etc/ossec.conf` ;
- archives activées dans Filebeat (`archives: enabled: true`) ;
- carte du banc `eth1` en 10.10.10.10/24 (systemd-networkd) ;
- chrony : sert l'heure au poste (`allow`, `local stratum 10`).

### A5. Configuration de chrony du poste

Sources Internet commentées, une seule source :
```
server 10.10.10.10 iburst minpoll 4 maxpoll 6
```

### A6. Empreintes des résultats des séries

Archives reçues de mon banc :
```
26cc4829b95d358f97a9c245a33c96ae2856ee9fd0de52e2242b4d1fc3f6c2e0  N-r01.tgz
7a3133a907af8675844b1ca275101f81dbca04a7a479e3fa5e3434165cb2d9d0  N-r02.tgz
4e04ee9ec951ec5ed279e50d800d7ae69cdd0922de87d364506e4fd97f303eb8  N-r03.tgz
```

Relevés de l'indexeur (fichiers ajoutés après l'essai, hors `SHA256SUMS`) :
```
b3959a65e016392c79a85ec6e1df3b823731008431ab1abef8a4c334261f61fd  /root/mesures/N-H1c-r01/indexeur.json
96462e559c09d7372eea8b5f8d7af3ca3a8c666522bb5c237aeef4b645990df9  /root/mesures/N-H1c-r02/indexeur.json
39a2c2521591b93e3187bd838ed9fb73abe16ffe91312f9b65f988404464e77b  /root/mesures/N-H1c-r03/indexeur.json
```

Début de l'empreinte de `archives.jsonl` de chaque essai (l'empreinte complète est dans le `SHA256SUMS` du dossier) :

| Série | T0 | H1a | H1b | H1c | H2y | H2n | H3c | H3t |
|---|---|---|---|---|---|---|---|---|
| r01 | 2ae6e2adb211b740 | 4e6784efb4700490 | f53176060bd7e222 | ddcdcbbbb5484b9f | 629f8c00e1614c47 | 8fe00b5dc4f1f883 | 201c287dee2e529d | 0f8a3adce51e70e9 |
| r02 | cd7fa6f53490c0e9 | 3bd25c9309c67f2b | 30e2ddf673b9f82c | ba9cda6195df512c | 3fc255b6f1ed7351 | 930661a83af8c33b | 55c64a30e10236b8 | 0fb5e600ae526011 |
| r03 | ab27976c0afeb182 | 3a419bf2b676683a | aaa6365fd9cdaff1 | 3ff8e87eac797da5 | 74f84b41b4926856 | fcb8dacc1ff44764 | e5e8a6d6d7abb421 | 93b4d86976fba492 |

Horloges du poste juste avant chaque série (`chronyc tracking`) :

| Série | System time |
|---|---|
| N-r01 | 0.000002277 seconds slow of NTP time |
| N-r02 | 0.000000093 seconds slow of NTP time |
| N-r03 | 0.000001322 seconds fast of NTP time |

