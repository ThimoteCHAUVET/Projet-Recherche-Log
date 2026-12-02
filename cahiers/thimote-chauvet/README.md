# Cahier de labo - Thimoté Chauvet

Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

## Sommaire

| Page | Date | Titre |
|---|---|---|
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

---

## [p. 01] 2026-12-01 - Fiche de lecture : documentation Wazuh (file de l'agent, localfile)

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

- Dörre et Ottenhues, Security Analysis of Forward Secure Log Sealing in Journald (KIT, 2023) : parle de l'intégrité des logs sur la machine, pas de leur envoi vers un SIEM.
- Scheer, Distributed Logging Transport for Unreliable and Lossy Networks (Université de Liège, 2022) : relais syslog sur un routeur 4G, contexte trop éloigné.
- Articles de blog qui comparent des "log shippers" : pas de mesure, pas de protocole.

---

## [p. 05] 2026-12-01 - Fiche projet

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

Métriques envisagées :
Lignes perdues, doublons, écart entre timestamp Wazuh et heure d'écriture, heures de déconnexion et de reconnexion.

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
Générateur : [gen.py](outils/gen.py), une ligne par événement avec l'identifiant de l'essai, un numéro et l'heure d'écriture :
Dec 01 10:15:02 poste-01 testgen[812]: RUN=E01-stop-2min-r1 SEQ=123 WRITTEN=1796119382.242

Variables :
- testées : type de panne (serveur arrêté / réseau coupé), durée de coupure, taille du client_buffer, only-future-events, mode de rotation
- fixées : débit de 20 lignes/s, même fichier, même config d'agent sauf la variable testée
- contrôle : décalage d'horloge entre les VM, relevé avant chaque essai

Métriques (calculées par [compare.py](outils/compare.py)) :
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
9. récupérer app.log (et app.log.1 s'il y a eu rotation), archives.json et ossec.log de l'agent dans results/<ID>/
10. calculer les sha256 avant tout traitement
11. lancer compare.py et noter le résultat dans le cahier

Pannes :
- serveur arrêté : sudo systemctl stop wazuh-manager, puis start
- réseau coupé : règle nft sur le poste qui jette les paquets vers le port 1514, puis suppression de la table

Répétitions : un premier essai par cas pour vérifier que tout marche, puis 5 répétitions. On garde aussi les essais ratés.

Nommage : E<numéro>-<panne>-<durée>-r<répétition>, par exemple E01-stop-2min-r3. Le même nom sert dans gen.py, dans results/ et dans le cahier.

Risques :
- si le témoin E00 perd des lignes, on arrête et on corrige la config avant le reste
- si siem-01 manque de mémoire, on coupe le dashboard pendant les mesures

Prochaine étape :
Installer les deux VM et faire le témoin E00.

Visa encadrant :            Date :

---

## [p. 07] 2026-12-01 - Installation des deux VM (Ubuntu, réseau, dossier partagé)

Objectif :
Préparer l'environnement prévu dans le protocole v1 (p. 06) : deux VM Ubuntu Server reliées par un réseau isolé.

Environnement :
- Hyperviseur : VMware Workstation (version à noter : Help > About)
- siem-01 : Ubuntu Server 24.04.5 LTS, noyau 6.8.0-151-generic, 4 vCPU, 8 Go, disque 50 Go sans LVM
- poste-01 : Ubuntu Server 24.04.5 LTS, noyau 6.8.0-151-generic, 2 vCPU, 2 Go, disque 20 Go sans LVM
- installation en anglais, clavier français, fuseau Europe/Paris, OpenSSH installé, utilisateur labo
- paquets ajoutés : open-vm-tools, chrony, nftables (après apt update && apt upgrade)

Réseau :

| VM | ens33 (NAT, DHCP) | ens34 (LAN segment "labo", fixe) |
|---|---|---|
| siem-01 | 192.168.142.144/24 | 10.10.10.10/24 |
| poste-01 | 192.168.142.146/24 | 10.10.10.20/24 |

Le réseau interne a été configuré pendant l'installation (IPv4 manuelle, sans passerelle ni DNS).

Dossier partagé :
Dossier Labo-Wazuh du PC partagé avec les deux VM (VMware, Options > Shared Folders, Always enabled), monté dans /mnt/hgfs avec cette ligne dans /etc/fstab :
```
.host:/ /mnt/hgfs fuse.vmhgfs-fuse defaults,allow_other,nofail 0 0
```

Commandes de relevé (sur chaque VM) :
```
ip a | tee /mnt/hgfs/Labo-Wazuh/results/install/$(hostname)-ip.txt
{ hostnamectl; uname -r; timedatectl; } | tee /mnt/hgfs/Labo-Wazuh/results/install/$(hostname)-systeme.txt
```

Résultats bruts :
dossier [results/install/](results/install/) : [siem-01-ip.txt](results/install/siem-01-ip.txt), [siem-01-systeme.txt](results/install/siem-01-systeme.txt), [poste-01-ip.txt](results/install/poste-01-ip.txt), [poste-01-systeme.txt](results/install/poste-01-systeme.txt)

Observations :
- La deuxième carte s'appelle ens34 et pas ens37 comme je pensais.
- Sur poste-01, sudo mount -a a d'abord donné "Error -107 cannot open connection!", et vmware-hgfsclient n'affichait rien. Le dossier partagé n'était pas encore activé dans les réglages VMware de la VM. Après l'avoir activé, vmware-hgfsclient affiche Labo-Wazuh et le montage fonctionne.
- J'avais d'abord ajouté la ligne fstab sans nofail. Je l'ai corrigée avec sed, parce qu'un partage absent au démarrage aurait pu bloquer le boot.
- Le copier-coller ne marche pas dans la console VMware d'Ubuntu Server. Je passe par SSH depuis Windows (ssh labo@<adresse ens33>).
- Les deux VM ont "System clock synchronized: yes" et "NTP service: active" (tant que la carte NAT donne accès à Internet).

Interprétation :
L'environnement correspond au protocole v1. Les horloges sont synchronisées pour l'instant grâce à Internet. Il faudra configurer chrony avec siem-01 comme référence avant de couper la carte NAT.

Prochaine étape :
Vérifier le ping dans les deux sens sur 10.10.10.0/24, puis installer Wazuh 4.14 sur siem-01.

Visa encadrant :            Date :

---

## [p. 08] 2026-12-01 - Installation de Wazuh 4.14.11 sur siem-01

Objectif :
Installer le serveur Wazuh tout-en-un (manager, indexer, dashboard) sur siem-01 et activer l'archivage de tous les événements, comme prévu dans le protocole v1 (p. 06).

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

Résultats bruts :
[siem-01-wazuh-install.log](results/install/siem-01-wazuh-install.log) (sans le mot de passe), [siem-01-wazuh-version.txt](results/install/siem-01-wazuh-version.txt), [siem-01-ossec.conf](results/install/siem-01-ossec.conf)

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
(/var/log/testgen créé et donné à l'utilisateur labo, puis redémarrage de wazuh-agent)

Horloges (chrony) :
- siem-01 : /etc/chrony/conf.d/labo.conf avec "allow 10.10.10.0/24" et "local stratum 10"
- poste-01 : lignes pool commentées dans /etc/chrony/chrony.conf, /etc/chrony/conf.d/labo.conf avec "server 10.10.10.10 iburst"
- chronyc sources sur poste-01 : "^* 10.10.10.10", stratum 3
- chronyc tracking : Reference ID 0A0A0A0A (10.10.10.10), System time 0.000000111 s fast, RMS offset 0.000106 s

Tests de la chaîne :
```
python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 5 TEST1
python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 5 TEST2
sudo grep -c "RUN=TEST1" /var/ossec/logs/archives/archives.json
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py TEST2 archives.json app.log
```

Résultats bruts :
[poste-01-wazuh-version.txt](results/install/poste-01-wazuh-version.txt), [poste-01-ossec.conf](results/install/poste-01-ossec.conf), [poste-01-chrony.txt](results/install/poste-01-chrony.txt) ; dossier [results/test/](results/test/) : [archives.json](results/test/archives.json), [app.log](results/test/app.log)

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

Objectif :
Isoler le labo d'Internet comme le demandent les règles, en gardant l'accès SSH depuis le PC, puis figer l'état témoin.

Ce que j'ai fait :
- Sur les deux VM, la carte 1 (ens33) passe de NAT à Host-only dans VMware (Settings > Hardware > Network Adapter).
- Le LAN segment "labo" (ens34) ne change pas.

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

Résultats bruts :
dossier [results/test/](results/test/) : [archives.json](results/test/archives.json), [app.log](results/test/app.log) (contiennent aussi TEST1 et TEST2)

Observations :
- Juste après le passage en host-only, ens33 n'avait plus d'adresse IPv4. sudo dhclient n'existe pas sur Ubuntu 24.04. Après renouvellement de la configuration réseau, ens33 a obtenu une adresse en 192.168.100.x.
- TEST3 : 107 écrites, 107 reçues, 0 perdue, 0 doublon. Écart timestamp Wazuh - heure d'écriture : min 0,1 s, médiane 1,0 s, max 1,8 s.
- chronyc sources sur poste-01 : "^* 10.10.10.10", stratum 3, reach 377, dernier écart -58 µs.

Snapshot :
Les deux VM éteintes (sudo poweroff), puis snapshot "temoin-2026-12-01" sur chacune. Je les ai prises éteintes pour qu'au retour au snapshot l'horloge soit remise à l'heure par chrony au démarrage, et pas restaurée à l'heure de la prise.

Interprétation :
Sans Internet, la chaîne ne perd toujours rien et l'écart d'horodatage reste autour de 1 s, comme dans TEST2. L'environnement témoin est prêt.

Prochaine étape :
Essai E00 (témoin, 3 min sans coupure) en partant du snapshot.

Visa encadrant :            Date :

---

## [p. 11] 2026-12-01 - E00 : témoin sans coupure

Objectif :
Vérifier que la chaîne complète ne perd rien et ne double rien en fonctionnement normal, et mesurer l'écart d'horodatage de référence. Si le témoin perd des lignes, les autres essais n'ont pas de sens.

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

Résultats bruts :
dossier [results/E00-temoin-r1/](results/E00-temoin-r1/) : [resultat.txt](results/E00-temoin-r1/resultat.txt), [app.log](results/E00-temoin-r1/app.log), [archives.json](results/E00-temoin-r1/archives.json), [agent-ossec.log](results/E00-temoin-r1/agent-ossec.log), [chrony.txt](results/E00-temoin-r1/chrony.txt), [debut.txt](results/E00-temoin-r1/debut.txt), [SHA256SUMS](results/E00-temoin-r1/SHA256SUMS)
dossier [results/E00-temoin-r1-interrompu/](results/E00-temoin-r1-interrompu/) (chrony.txt et debut.txt seulement)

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

Objectif :
Tester H1 avec une coupure franche du serveur (arrêt du service wazuh-manager) pendant 1 min.

Hypothèse et prédictions (p. 05 et p. 06) :
1 min à 20 lignes/s, soit environ 1 200 lignes écrites pendant la coupure.
- Si H1 est vraie (l'agent garde jusqu'à 5 000 événements) : 0 perdue.
- Si rien n'est ajouté pendant la coupure (autre version du forum) : presque toutes les lignes de la coupure perdues.

Protocole (protocole v1, p. 06) :
Retour au snapshot, agent Active, chronyc sources "^* 10.10.10.10" (stratum 10 maintenant que siem-01 n'a plus Internet). Générateur 480 s à 20 lignes/s. Panne lancée par un script sur siem-01 : 120 s d'attente, arrêt du manager, 60 s, redémarrage.

Commandes :
```
# siem-01
R=E01-stop-1min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; sudo mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 60; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager; echo PANNE TERMINEE"
# poste-01
timeout -s INT 480 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 $R
# après la fin + 2 min
sudo cp /var/ossec/logs/archives/archives.json $D/      (siem-01)
cp /var/log/testgen/app.log . ; sudo cp /var/ossec/logs/ossec.log agent-ossec.log
sha256sum * > SHA256SUMS
python3 /mnt/hgfs/Labo-Wazuh/outils/compare.py $R archives.json app.log | tee resultat.txt
```

Résultats bruts :
dossier [results/E01-stop-1min-r1/](results/E01-stop-1min-r1/) : [resultat.txt](results/E01-stop-1min-r1/resultat.txt), [app.log](results/E01-stop-1min-r1/app.log), [archives.json](results/E01-stop-1min-r1/archives.json), [agent-ossec.log](results/E01-stop-1min-r1/agent-ossec.log), [chrony.txt](results/E01-stop-1min-r1/chrony.txt), [debut.txt](results/E01-stop-1min-r1/debut.txt), [panne-debut.txt](results/E01-stop-1min-r1/panne-debut.txt), [panne-fin.txt](results/E01-stop-1min-r1/panne-fin.txt), [SHA256SUMS](results/E01-stop-1min-r1/SHA256SUMS)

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
Récupération des fichiers, empreintes et comparaison comme en p. 12.

Résultats bruts :
dossier [results/E01-stop-2min-r1/](results/E01-stop-2min-r1/) : [resultat.txt](results/E01-stop-2min-r1/resultat.txt), [app.log](results/E01-stop-2min-r1/app.log), [archives.json](results/E01-stop-2min-r1/archives.json), [agent-ossec.log](results/E01-stop-2min-r1/agent-ossec.log), [chrony.txt](results/E01-stop-2min-r1/chrony.txt), [debut.txt](results/E01-stop-2min-r1/debut.txt), [panne-debut.txt](results/E01-stop-2min-r1/panne-debut.txt), [panne-fin.txt](results/E01-stop-2min-r1/panne-fin.txt), [SHA256SUMS](results/E01-stop-2min-r1/SHA256SUMS)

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

Résultats bruts :
dossier [results/E01-stop-6min-r1/](results/E01-stop-6min-r1/) : [resultat.txt](results/E01-stop-6min-r1/resultat.txt), [app.log](results/E01-stop-6min-r1/app.log), [archives.json](results/E01-stop-6min-r1/archives.json), [agent-ossec.log](results/E01-stop-6min-r1/agent-ossec.log), [chrony.txt](results/E01-stop-6min-r1/chrony.txt), [debut.txt](results/E01-stop-6min-r1/debut.txt), [panne-debut.txt](results/E01-stop-6min-r1/panne-debut.txt), [panne-fin.txt](results/E01-stop-6min-r1/panne-fin.txt), [SHA256SUMS](results/E01-stop-6min-r1/SHA256SUMS)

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

Prochaine étape :
E02 (réseau coupé avec nft au lieu d'arrêter le serveur), puis E03 (client_buffer à 20 000), qui dira directement si le client_buffer joue un rôle. Les répétitions viendront ensuite.

Visa encadrant :            Date :

---

## [p. 15] 2026-12-01 - E02 : prédictions avant les essais (réseau coupé)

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

Réglages de l'agent concernés (results/install/poste-01-ossec.conf) :
notify_time 20, time-reconnect 60, client_buffer queue_size 5000.

Ce qui change par rapport à E01 :
Dans E01, l'agent a vu la panne dans la seconde ("Lost connection"). Ici, il ne peut s'en rendre compte qu'en ne recevant plus de réponse du serveur. Avec notify_time à 20 s et time-reconnect à 60 s, je m'attends à ce qu'il mette entre 20 et 60 s à réagir. Pendant ce temps, il continue d'envoyer dans une connexion qui ne passe plus.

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

Objectif :
Premier essai de coupure réseau silencieuse (prédictions en p. 15).

Protocole :
Retour au snapshot, agent Active, chrony "^* 10.10.10.10". Test de nft avant l'essai (table inet test créée puis supprimée : OK). Générateur 480 s à 20 lignes/s dans une fenêtre SSH, coupure dans une 2e fenêtre sur poste-01 :
```
R=E02-reseau-1min-r1; D=/mnt/hgfs/Labo-Wazuh/results/$R; mkdir -p $D; sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; nft add table inet labo; nft add chain inet labo out '{ type filter hook output priority 0; }'; nft add rule inet labo out tcp dport 1514 drop; echo COUPURE EN COURS; sleep 60; date +%s.%N > $D/panne-fin.txt; nft delete table inet labo; echo PANNE TERMINEE"
```
Récupération, empreintes et comparaison comme pour E01.

Résultats bruts :
dossier [results/E02-reseau-1min-r1/](results/E02-reseau-1min-r1/) : [resultat.txt](results/E02-reseau-1min-r1/resultat.txt), [app.log](results/E02-reseau-1min-r1/app.log), [archives.json](results/E02-reseau-1min-r1/archives.json), [agent-ossec.log](results/E02-reseau-1min-r1/agent-ossec.log), [chrony.txt](results/E02-reseau-1min-r1/chrony.txt), [debut.txt](results/E02-reseau-1min-r1/debut.txt), [panne-debut.txt](results/E02-reseau-1min-r1/panne-debut.txt), [panne-fin.txt](results/E02-reseau-1min-r1/panne-fin.txt), [SHA256SUMS](results/E02-reseau-1min-r1/SHA256SUMS)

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

Objectif :
Tester l'explication de p. 16 (tampon d'envoi TCP perdu à la reconnexion) avec une coupure de 2 min, et mesurer ce tampon.

Prédictions (écrites p. 16, avant l'essai) :
pertes à peu près égales à celles de 1 min (environ 730) ; Send-Q qui monte au début de la coupure puis reste bloqué. Si les pertes doublent (environ 1 460), l'explication est fausse.

Protocole :
Comme p. 16, avec 120 s de coupure, un générateur de 540 s, et une mesure ajoutée dans une 4e fenêtre SSH sur poste-01 :
```
for i in $(seq 1 110); do echo "--- $(date +%H:%M:%S)"; ss -tn dst 10.10.10.10:1514; sleep 5; done | tee $D/ss.txt
```
Écart au protocole v1 : cette mesure n'était pas prévue, je l'ajoute pour tester l'explication de p. 16. Elle ne change rien à l'agent.
Ma première commande de résumé de ss.txt lisait la mauvaise colonne (Recv-Q au lieu de Send-Q). Les données brutes sont bonnes ; le tableau ci-dessous est relu avec :
```
awk '/^---/{t=$2} /1514/{print t, $1, "Send-Q=" $3}' ss.txt
```

Résultats bruts :
dossier [results/E02-reseau-2min-r1/](results/E02-reseau-2min-r1/) : [resultat.txt](results/E02-reseau-2min-r1/resultat.txt), [ss.txt](results/E02-reseau-2min-r1/ss.txt), [app.log](results/E02-reseau-2min-r1/app.log), [archives.json](results/E02-reseau-2min-r1/archives.json), [agent-ossec.log](results/E02-reseau-2min-r1/agent-ossec.log), [chrony.txt](results/E02-reseau-2min-r1/chrony.txt), [debut.txt](results/E02-reseau-2min-r1/debut.txt), [panne-debut.txt](results/E02-reseau-2min-r1/panne-debut.txt), [panne-fin.txt](results/E02-reseau-2min-r1/panne-fin.txt), [SHA256SUMS](results/E02-reseau-2min-r1/SHA256SUMS)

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
