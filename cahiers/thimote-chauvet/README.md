# Cahier de labo - Thimoté Chauvet

Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

## Sommaire

| Page | Date | Titre |
|---|---|---|
| 01 | 2026-12-01 | Lecture : documentation Wazuh |
| 02 | 2026-12-01 | Lecture : forum Wazuh sur l'agent déconnecté |
| 03 | 2026-12-01 | Lecture : Arnus (2017) |
| 04 | 2026-12-01 | Sources écartées |
| 05 | 2026-12-01 | Fiche projet |
| 06 | 2026-12-01 | Protocole v1 |
| 07 | 2026-12-01 | Installation des VM |
| 08 | 2026-12-01 | Installation de Wazuh 4.14.11 |
| 09 | 2026-12-01 | Agent, fichier surveillé, horloges, premiers tests |
| 10 | 2026-12-01 | Coupure d'Internet et snapshot témoin |
| 11 | 2026-12-01 | E00 : témoin |
| 12 | 2026-12-01 | E01 : serveur arrêté 1 min |
| 13 | 2026-12-01 | E01 : serveur arrêté 2 min |
| 14 | 2026-12-01 | E01 : serveur arrêté 6 min + bilan E01 |
| 15 | 2026-12-01 | E02 : prédictions |
| 16 | 2026-12-02 | E02 : réseau coupé 1 min |
| 17 | 2026-12-02 | E02 : réseau coupé 2 min + mesure du tampon TCP |
| 18 | 2026-12-02 | E02 : réseau coupé 6 min + bilan E02 |

---

## [p. 01] 2026-12-01 - Lecture : documentation Wazuh

Sources : [file de l'agent](https://documentation.wazuh.com/current/user-manual/agent/agent-management/antiflooding.html), [client_buffer](https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/client-buffer.html), [localfile](https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html), [agent 5.0](https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/agent.html) (consultées le 01/12).

Ce qu'on y trouve :
- l'agent met les événements dans une file en mémoire (client_buffer) : 5 000 par défaut, envoyés à 500/s max ; quand elle est pleine, les nouveaux sont jetés
- la doc la présente comme une protection contre la saturation, pas comme une réserve en cas de panne
- only-future-events = yes par défaut : au démarrage, l'agent ne lit que les nouvelles lignes
- 5.0 : envoi en HTTPS (port 1517), <batch> remplace <client_buffer>, rien sur le comportement hors ligne

Limites : rien sur ce que deviennent les lignes écrites pendant une coupure.

Ce que j'en retiens : 5 000 donne une prédiction chiffrée pour H1, et only-future-events est une variable pour H2.

---

## [p. 02] 2026-12-01 - Lecture : forum Wazuh sur l'agent déconnecté

Sources : fils de [2021](https://groups.google.com/g/wazuh/c/kohKf5vMmj8), [2023](https://groups.google.com/g/wazuh/c/iBKKOx63-cc), [2024](https://groups.google.com/g/wazuh/c/Rr9fDCdDcLY), [2025](https://groups.google.com/g/wazuh/c/R3a7ahQyd0M) et [OSSEC](https://groups.google.com/g/ossec-list/c/F_izIq3zEi4).

Les réponses se contredisent :
- 2023 et OSSEC : l'agent met la lecture en pause et renvoie tout au retour du serveur
- 2021 (quelqu'un de chez Wazuh), 2024, 2025 : rien n'est ajouté à la file pendant la déconnexion, des logs sont perdus après des pannes longues
- 2025 : un serveur bloqué (disque plein) avec le port ouvert, les agents continuent d'envoyer sans vérification

Limites : pas de version, pas d'expérience. Pas une source scientifique.

Ce que j'en retiens : c'est cette contradiction qui justifie le sujet. H1 est construite pour trancher.

---

## [p. 03] 2026-12-01 - Lecture : Arnus (2017)

Référence : S. Arnus, *Providing Reliable Log Delivery and Integrity of Logs*, mémoire de master, TalTech, 2017. [PDF](https://digikogu.taltech.ee/en/Download/cf17ba97-4850-4fde-a64f-3c61713c9a35)

Méthode : rsyslog 8.25, syslog-ng et Fluentd sur EC2 (3 émetteurs, 1 collecteur), 8 scénarios de panne (redémarrages, arrêts et coupure réseau d'une minute), config par défaut puis avec tampons, messages perdus comptés.

Résultat : en config par défaut, tout le monde perd des messages ; avec tampons, plus de perte pour une source fichier.

Limites : pas d'UDP ni de TLS, pas d'agent de SIEM, coupures d'une minute max, versions de 2017.

Ce que j'en retiens : messages numérotés et comptage des manquants, comparaison config par défaut / modifiée. Nous on va jusqu'à 6 min.

---

## [p. 04] 2026-12-01 - Sources écartées

- Dörre et Ottenhues, scellement des logs journald (KIT, 2023) : intégrité locale, pas d'envoi vers un SIEM
- Scheer (Liège, 2022) : relais syslog sur routeur 4G, trop éloigné
- articles de blog sur les "log shippers" : pas de mesure

---

## [p. 05] 2026-12-01 - Fiche projet

Équipe : Thimoté Chauvet, Yassine Abbas, Nathan Buonomo.
Titre provisoire : que deviennent les logs d'un poste quand le SIEM est hors ligne ?

Question : quand le serveur Wazuh est injoignable, est-ce que les logs du poste remontent tous au retour, sans perte, sans doublon, avec la bonne heure ? Selon la panne, sa durée et la config de l'agent ?

Hypothèses :
- H1 (capacité) : pendant une coupure, l'agent continue de lire et garde jusqu'à 5 000 événements, puis jette les nouveaux. Pertes ≈ max(0, débit × durée - 5 000).
- H2 (redémarrage) : un redémarrage de l'agent pendant la coupure fait perdre la file (en mémoire). Lignes écrites pendant l'arrêt : perdues avec only-future-events = yes, récupérées avec no.
- H3 (rotation) : une rotation pendant la coupure fait perdre les lignes pas encore lues du fichier tourné. Dépend de H1.
- H4 (horodatage) : le timestamp Wazuh est l'heure de réception, décalée de la durée de la coupure ; l'heure d'origine reste dans full_log.

Métriques : lignes perdues, doublons, écart timestamp Wazuh - heure d'écriture, heures de déconnexion et reconnexion.

Environnement : 2 VM Ubuntu 24.04 isolées (Wazuh 4.14 tout-en-un + poste avec agent), chrony, nftables, gen.py et compare.py.

Sources clés : doc Wazuh (p. 01), Arnus 2017 (p. 03), forum Wazuh (p. 02).

Risques : Wazuh trop lourd (couper le dashboard), manque de temps (H1 d'abord), horloges (chrony, décalage noté à chaque essai).

Visa encadrant :            Date :

---

## [p. 06] 2026-12-01 - Protocole v1

Environnement prévu : siem-01 (4 vCPU, 8 Go, Wazuh 4.14, logall_json activé) et poste-01 (2 vCPU, 2 Go, agent même version), réseau interne "labo" isolé (10.10.10.10 et .20), chrony avec siem-01 comme référence, snapshot témoin.

Fichier surveillé : /var/log/testgen/app.log. [gen.py](outils/gen.py) écrit une ligne numérotée avec l'heure d'écriture :
`Dec 01 10:15:02 poste-01 testgen[812]: RUN=E01-stop-2min-r1 SEQ=123 WRITTEN=1796119382.242`
[compare.py](outils/compare.py) compare app.log et archives.json : perdues, doublons, écart d'horodatage.

Variables testées : type de panne, durée, client_buffer, only-future-events, rotation. Fixé : 20 lignes/s.

| ID | Hyp. | Essai |
|---|---|---|
| E00 | témoin | 3 min sans coupure |
| E01 | H1 | serveur arrêté 1, 2, 6 min |
| E02 | H1 | réseau coupé (nft) 1, 2, 6 min |
| E03 | H1 | serveur arrêté 6 min, client_buffer à 20 000 |
| E04 | H2 | redémarrage de l'agent pendant la coupure, only-future-events yes puis no |
| E05 | H3 | rotation pendant la coupure (create, copytruncate) |
| E06 | H3 | mêmes rotations sans coupure |

H4 est mesurée dans tous les essais.

Prédictions E01/E02 (seuil 5 000 atteint vers 4 min 10) : 1 min → 0 perte si H1, presque tout si "rien n'est ajouté" ; 2 min → pareil ; 6 min → environ 2 200 si H1.

Un essai : retour au snapshot, décalage d'horloge noté, générateur, 2 min normales, panne, retour, 5 min, attente de 2 min, récupération des fichiers, sha256 avant traitement, compare.py. 5 répétitions par cas après un premier essai.

Visa encadrant :            Date :

---

## [p. 07] 2026-12-01 - Installation des VM

VMware Workstation (version à noter). Ubuntu Server 24.04.5 LTS, noyau 6.8.0-151-generic, sans LVM, anglais, clavier français, Europe/Paris, OpenSSH, utilisateur labo. Paquets ajoutés : open-vm-tools, chrony, nftables.

| VM | vCPU / RAM / disque | ens33 (NAT) | ens34 (LAN segment "labo") |
|---|---|---|---|
| siem-01 | 4 / 8 Go / 50 Go | 192.168.142.144 | 10.10.10.10 |
| poste-01 | 2 / 2 Go / 20 Go | 192.168.142.146 | 10.10.10.20 |

Dossier partagé Labo-Wazuh monté dans /mnt/hgfs (fstab : `.host:/ /mnt/hgfs fuse.vmhgfs-fuse defaults,allow_other,nofail 0 0`).

Problèmes :
- "Error -107 cannot open connection" au montage : le partage n'était pas activé dans VMware pour la VM, réglé en l'activant
- ligne fstab d'abord sans nofail, corrigée (risque de blocage au démarrage)
- pas de copier-coller dans la console VMware : je passe par SSH depuis Windows

Fichiers : [results/install/](results/install/) ([siem-01-ip.txt](results/install/siem-01-ip.txt), [siem-01-systeme.txt](results/install/siem-01-systeme.txt), [poste-01-ip.txt](results/install/poste-01-ip.txt), [poste-01-systeme.txt](results/install/poste-01-systeme.txt))

Visa encadrant :            Date :

---

## [p. 08] 2026-12-01 - Installation de Wazuh 4.14.11

```
curl -sO https://packages.wazuh.com/4.14/wazuh-install.sh && sudo bash ./wazuh-install.sh -a | tee wazuh-install.log
```

- 1re tentative : la connexion SSH tombe à 15:15:58 pendant l'installation du manager ("client_loop: send disconnect: Connection reset"), l'installation s'arrête. Cause inconnue.
- 2e tentative dans tmux avec `-a -o` (supprime l'installation partielle). apt reste bloqué environ 10 min sur security.ubuntu.com ("Ign:5"), puis repart. "Installation finished" à 15:49:31.
- Version : v4.14.11, révision rc2.
- logall_json passé à yes dans /var/ossec/etc/ossec.conf pour archiver tous les événements dans archives.json.
- Mot de passe admin noté hors du dépôt.

Fichiers : [siem-01-wazuh-install.log](results/install/siem-01-wazuh-install.log) (sans le mot de passe), [siem-01-wazuh-version.txt](results/install/siem-01-wazuh-version.txt), [siem-01-ossec.conf](results/install/siem-01-ossec.conf)

Visa encadrant :            Date :

---

## [p. 09] 2026-12-01 - Agent, fichier surveillé, horloges, premiers tests

- Agent 4.14.11 installé avec la commande du dashboard (WAZUH_MANAGER='10.10.10.10'), Active côté serveur.
- Bloc ajouté à l'ossec.conf de l'agent : `<localfile><log_format>syslog</log_format><location>/var/log/testgen/app.log</location></localfile>`
- chrony : siem-01 sert l'heure (`allow 10.10.10.0/24`, `local stratum 10`), poste-01 le suit (`server 10.10.10.10 iburst`). Décalage mesuré : 0,1 ms.

Tests :
- TEST1 : 2 lignes reçues sur 58. Le fichier n'existait pas au redémarrage de l'agent (créé par gen.py), il a sans doute commencé à lire à la fin du fichier en le découvrant. Pas vérifié dans le journal. Conséquence : le fichier doit exister avant chaque essai (il est dans le snapshot).
- TEST2 : 81 / 81 reçues, 0 doublon, écart médian 1,1 s (max 1,9 s).

Fichiers : [poste-01-wazuh-version.txt](results/install/poste-01-wazuh-version.txt), [poste-01-ossec.conf](results/install/poste-01-ossec.conf), [poste-01-chrony.txt](results/install/poste-01-chrony.txt), [results/test/](results/test/)

Visa encadrant :            Date :

---

## [p. 10] 2026-12-01 - Coupure d'Internet et snapshot témoin

ens33 passé de NAT à Host-only dans VMware : plus d'Internet, SSH toujours possible. Nouvelles adresses : siem-01 192.168.100.128, poste-01 192.168.100.129. (Juste après le changement, ens33 n'avait plus d'IPv4 ; réglé en renouvelant la config réseau.)

TEST3 sans Internet : 107 / 107 reçues, écart médian 1,0 s. chrony toujours synchronisé.

Snapshot "temoin-2026-12-01" pris VM éteintes, pour que chrony remette l'heure au démarrage après chaque retour au snapshot.

Visa encadrant :            Date :

---

## [p. 11] 2026-12-01 - E00 : témoin

But : vérifier que rien ne se perd hors panne. Vérifié avant : `ping 8.8.8.8` → "Network is unreachable" sur les deux VM.

```
timeout -s INT 180 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 E00-temoin-r1
```

1re tentative ratée : j'ai fait Ctrl+C à 84 s (1 674 lignes) au lieu d'attendre timeout. Fichiers pas récupérés, dossier gardé sous [E00-temoin-r1-interrompu](results/E00-temoin-r1-interrompu/). gen.py corrigé ensuite pour qu'un 2e Ctrl+C n'interrompe plus le message de fin.

Résultat E00-temoin-r1 : 3 598 écrites, 3 598 reçues, 0 perdue, 0 doublon, écart médian 1,1 s (max 2,3 s).

Conclusion : la chaîne ne perd rien hors panne. L'écart normal est d'environ 1 s, donc un écart au-dessus de 2-3 s viendra de la coupure.

Fichiers : [E00-temoin-r1/](results/E00-temoin-r1/) ([resultat.txt](results/E00-temoin-r1/resultat.txt))

Visa encadrant :            Date :

---

## [p. 12] 2026-12-01 - E01 : serveur arrêté 1 min

Prédiction : 1 200 lignes pendant la coupure → 0 perte si H1, presque tout si "rien n'est ajouté".

Commandes (identiques pour 2 et 6 min, seules la durée et le timeout changent) :
```
# siem-01
sudo bash -c "sleep 120; date +%s.%N > $D/panne-debut.txt; systemctl stop wazuh-manager; sleep 60; date +%s.%N > $D/panne-fin.txt; systemctl start wazuh-manager"
# poste-01
timeout -s INT 480 python3 /mnt/hgfs/Labo-Wazuh/outils/gen.py /var/log/testgen/app.log 20 E01-stop-1min-r1
```

Résultat : 9 597 écrites, **593 perdues** (SEQ 3227 à 3819, un seul bloc), 0 doublon, 1 007 lignes avec plus de 5 s de retard, max 81,9 s.

Journal de l'agent :
```
19:21:21 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
19:22:11 wazuh-logcollector: WARNING: Target 'agent' message queue is full (1024). Log lines may be lost.
19:22:41 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations : panne à 19:21:21, vue tout de suite par l'agent. File pleine 50 s après (1 024 lignes à 20/s = 51 s). Pertes de 19:22:10 à 19:22:40, jusqu'à la reconnexion. Le manager a mis 18 s à redémarrer, donc 80 s de blocage. Panne lancée 112 s après le générateur au lieu de 120 (sans effet).

Interprétation :
- H1 réfutée : 593 pertes au lieu de 0.
- "Rien n'est ajouté" réfutée aussi : environ 1 000 lignes gardées puis envoyées.
- Ce qui colle : la file du logcollector (1 024, citée par le journal) se remplit puis les nouvelles lignes sont jetées. 80 s × 20 - 1 024 = 576 prévues, 593 observées.
- H4 : les lignes gardées arrivent jusqu'à 82 s après leur écriture.

Prédictions pour la suite : 2 min → 0 si limite 5 000, environ 1 740 si limite 1 024 ; 6 min → environ 2 560 ou 6 540.

Fichiers : [E01-stop-1min-r1/](results/E01-stop-1min-r1/) ([resultat.txt](results/E01-stop-1min-r1/resultat.txt), [agent-ossec.log](results/E01-stop-1min-r1/agent-ossec.log))

Visa encadrant :            Date :

---

## [p. 13] 2026-12-01 - E01 : serveur arrêté 2 min

Prédiction (p. 12) : 0 si limite 5 000, environ 1 740 si limite 1 024.

Résultat : 10 799 écrites, **1 734 perdues** (SEQ 3238 à 4971), 0 doublon, 1 043 lignes en retard, max 137,0 s.

Même enchaînement qu'à 1 min : perte de connexion à 19:49:45, file pleine à 19:50:35, pertes jusqu'au déblocage du logcollector (19:52:00). Redémarrage du manager en 10,6 s.

Interprétation : la prédiction avec 1 024 est juste (1 734 pour environ 1 740), celle de H1 fausse. Le nombre de lignes gardées ne change pas avec la durée (1 007 puis 1 043) : c'est une capacité fixe.

Fichiers : [E01-stop-2min-r1/](results/E01-stop-2min-r1/) ([resultat.txt](results/E01-stop-2min-r1/resultat.txt), [agent-ossec.log](results/E01-stop-2min-r1/agent-ossec.log))

Visa encadrant :            Date :

---

## [p. 14] 2026-12-01 - E01 : serveur arrêté 6 min + bilan E01

Prédiction (p. 12) : environ 2 560 si limite 5 000, environ 6 540 si limite 1 024.

Résultat : 15 599 écrites, **6 379 perdues** (SEQ 3281 à 9659), 0 doublon, 1 034 lignes en retard, max 372,0 s. Blocage réel 371 s (redémarrage en 8,7 s).

Bilan E01 (prévisions recalculées avec le blocage réel) :

| Coupure | Blocage | Perdues | Prévu H1 (5 000) | Prévu 1 024 | Écart max |
|---|---|---|---|---|---|
| 1 min | 80 s | 593 | 0 | 576 | 82 s |
| 2 min | 135 s | 1 734 | 0 | 1 676 | 137 s |
| 6 min | 371 s | 6 379 | 2 424 | 6 400 | 372 s |

Conclusion : H1 réfutée sur les 3 durées. L'agent garde environ 1 024 lignes (file du logcollector) puis jette tout jusqu'à la reconnexion. Pertes ≈ débit × blocage - 1 024. H4 : l'écart max suit la durée du blocage. Un seul essai par durée, à répéter.

Fichiers : [E01-stop-6min-r1/](results/E01-stop-6min-r1/) ([resultat.txt](results/E01-stop-6min-r1/resultat.txt), [agent-ossec.log](results/E01-stop-6min-r1/agent-ossec.log))

Visa encadrant :            Date :

---

## [p. 15] 2026-12-01 - E02 : prédictions

E02 : le serveur reste allumé, on jette en silence les paquets du poste vers le port 1514 :
```
nft add table inet labo
nft add chain inet labo out '{ type filter hook output priority 0; }'
nft add rule inet labo out tcp dport 1514 drop
nft delete table inet labo      # fin de la coupure
```

Config de l'agent : notify_time 20, time-reconnect 60. Je m'attends à ce qu'il mette 20 à 60 s à voir la panne, en continuant d'envoyer dans une connexion morte.

Prédictions :
- H1 : 0 perte à 1 et 2 min
- coupure plus courte que la réaction de l'agent : TCP renvoie tout, 0 perte, lignes en retard
- sinon : perte des lignes envoyées dans la connexion morte (jusqu'à 1 200) + pertes au-delà de 1 024

Visa encadrant :            Date :

---

## [p. 16] 2026-12-02 - E02 : réseau coupé 1 min

Résultat : 9 600 écrites, **731 perdues** (SEQ 2215 à 2945), 0 doublon, 448 lignes en retard, max 26,4 s.

Journal de l'agent : rien pendant la coupure, puis à 09:06:47 (fin de la coupure) :
```
09:06:47 wazuh-agentd: WARNING: Partial write to server: message framing may be corrupted, reconnecting.
09:06:48 wazuh-agentd: ERROR: (1137): Lost connection with manager. Setting lock.
09:06:48 wazuh-agentd: INFO: Server responded. Releasing lock.
```

Observations : les lignes perdues vont de 1,2 s avant la coupure à 35,3 s après. Celles des 25 dernières secondes de coupure sont arrivées en retard.

Interprétation : mes deux prédictions sont fausses (ni 0 perte, ni réaction entre 20 et 60 s). H1 encore réfutée, mais pas à cause d'une file pleine. Explication à tester : l'agent a écrit dans le tampon d'envoi TCP pendant environ 36 s, puis a gardé les lignes chez lui ; à la reconnexion, le contenu de l'ancien tampon est perdu. (Corrigé p. 17 : l'agent ne réagit pas au retour du réseau mais au bout d'environ 60 s.)

Prédictions pour 2 min : environ 730 pertes, pareil qu'à 1 min, et un Send-Q qui monte puis se bloque. Environ 1 460 si l'explication est fausse.

Fichiers : [E02-reseau-1min-r1/](results/E02-reseau-1min-r1/) ([resultat.txt](results/E02-reseau-1min-r1/resultat.txt), [agent-ossec.log](results/E02-reseau-1min-r1/agent-ossec.log))

Visa encadrant :            Date :

---

## [p. 17] 2026-12-02 - E02 : réseau coupé 2 min + mesure du tampon TCP

Ajout au protocole (pour tester p. 16) : relevé de la connexion toutes les 5 s dans une 4e fenêtre.
```
for i in $(seq 1 110); do echo "--- $(date +%H:%M:%S)"; ss -tn dst 10.10.10.10:1514; sleep 5; done | tee $D/ss.txt
```
(Ma 1re commande de résumé lisait Recv-Q au lieu de Send-Q ; tableau relu avec `awk '/^---/{t=$2} /1514/{print t, $1, "Send-Q=" $3}' ss.txt`.)

Résultat : 10 800 écrites, **1 069 perdues** en deux blocs, 0 doublon, 1 564 lignes en retard, max 96,7 s.

| Heure | Événement |
|---|---|
| 09:35:26 | début de la coupure |
| 09:35:26 → 09:36:04 | Send-Q monte de 0 à 137 560 octets, puis reste bloqué |
| 09:35:25 → 09:36:02 | bloc 1 : 730 lignes perdues |
| 09:36:27 | "Partial write", puis "Lost connection" (61 s après le début), connexion en SYN-SENT |
| 09:37:19 | "message queue is full (1024)" |
| 09:37:26 | fin de la coupure |
| 09:37:19 → 09:37:36 | bloc 2 : 339 lignes perdues, reconnexion à 09:37:36 |

Interprétation :
- Explication de p. 16 confirmée : le bloc 1 (730, contre 731 à 1 min) correspond au contenu du tampon TCP, perdu quand l'agent abandonne la connexion. Environ 188 octets par ligne.
- Correction de p. 16 : l'agent réagit au bout d'environ 60 s (time-reconnect = 60), pas au retour du réseau.
- Bloc 2 non prévu : après la réaction, même mécanisme que E01 (16,9 s × 20 = 338 prévues, 339 observées).
- Entre la fin du bloc 1 et la réaction de l'agent, les lignes sont gardées.

Prédiction pour 6 min : environ 730 + 5 160 = 5 900 pertes. Environ 2 200 si H1.

Fichiers : [E02-reseau-2min-r1/](results/E02-reseau-2min-r1/) ([resultat.txt](results/E02-reseau-2min-r1/resultat.txt), [ss.txt](results/E02-reseau-2min-r1/ss.txt), [agent-ossec.log](results/E02-reseau-2min-r1/agent-ossec.log))

Visa encadrant :            Date :

---

## [p. 18] 2026-12-02 - E02 : réseau coupé 6 min + bilan E02

Résultat : 15 600 écrites, **5 711 perdues** (bloc 1 : 489, bloc 2 : 5 222), 0 doublon, 1 620 lignes en retard, max 343,6 s.

Observations : Send-Q bloqué à 91 224 octets cette fois (contre 137 560), soit 187 octets par ligne perdue au début, comme en p. 17. L'agent abandonne à 55,7 s. Blocage 311 s → 6 220 - 1 024 = 5 196 prévues pour le bloc 2, 5 222 observées.

Interprétation : total proche de la prédiction (5 900) et loin de H1 (2 200). La perte du début ne dépend pas de la durée, mais elle n'est pas fixe : elle suit la taille du tampon TCP, qui varie d'un essai à l'autre (sans doute ajustée par le système, pas vérifié).

Bilan E02 :

| Coupure | Réaction agent | Send-Q max | Bloc 1 | Bloc 2 | Total | Prévu H1 | Écart max |
|---|---|---|---|---|---|---|---|
| 1 min | 60 s | non mesuré | 731 | 0 | 731 | 0 | 26 s |
| 2 min | 61 s | 137 560 o | 730 | 339 | 1 069 | 0 | 97 s |
| 6 min | 56 s | 91 224 o | 489 | 5 222 | 5 711 | 2 200 | 344 s |

Comparaison avec E01 : serveur arrêté, l'agent voit la panne tout de suite et ne perd que ce qui dépasse 1 024 lignes. Réseau coupé, il ne voit rien pendant environ 60 s et perd en plus le tampon TCP. À 1 min on perd plus (731 contre 593), à 6 min moins (5 711 contre 6 379) car le blocage commence plus tard. H1 réfutée dans les deux cas, H4 confirmée (l'écart max suit la coupure). Un essai par durée, à répéter.

Prochaine étape : E03, serveur arrêté 6 min avec client_buffer à 20 000. Prédiction : 0 perte si le client_buffer est la limite, environ 6 400 si c'est la file du logcollector.

Fichiers : [E02-reseau-6min-r1/](results/E02-reseau-6min-r1/) ([resultat.txt](results/E02-reseau-6min-r1/resultat.txt), [ss.txt](results/E02-reseau-6min-r1/ss.txt), [agent-ossec.log](results/E02-reseau-6min-r1/agent-ossec.log))

Visa encadrant :            Date :

---
