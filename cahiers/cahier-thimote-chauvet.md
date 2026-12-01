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
Générateur : gen.py, une ligne par événement avec l'identifiant de l'essai, un numéro et l'heure d'écriture :
Dec 01 10:15:02 poste-01 testgen[812]: RUN=E01-stop-2min-r1 SEQ=123 WRITTEN=1796119382.242

Variables :
- testées : type de panne (serveur arrêté / réseau coupé), durée de coupure, taille du client_buffer, only-future-events, mode de rotation
- fixées : débit de 20 lignes/s, même fichier, même config d'agent sauf la variable testée
- contrôle : décalage d'horloge entre les VM, relevé avant chaque essai

Métriques (calculées par compare.py) :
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
results/install/siem-01-ip.txt, siem-01-systeme.txt, poste-01-ip.txt, poste-01-systeme.txt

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
results/install/siem-01-wazuh-install.log (sans le mot de passe), siem-01-wazuh-version.txt, siem-01-ossec.conf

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
