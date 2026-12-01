# Cahier de labo - Thimoté Chauvet

Équipe : Thimoté Chauvet, Yassine Abbas et Nathan Buonomo
Autres cahiers : `cahier-yassine-abbas.md`, `cahier-nathan-buonomo.md`
Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le :

## Sommaire

| Page | Date | Titre |
| 01 | 2026-12-01 | Protocole v1 |
| | | |

---
## [p. 01] 2026-12-01 - Protocole v1

Objectif :
Écrire le protocole avant de toucher aux VM. On veut savoir ce que deviennent les logs d'un poste quand le serveur Wazuh est injoignable, et vérifier nos 4 hypothèses.

Hypothèses :

H1 (capacité) : pendant une coupure, l'agent continue de lire le fichier et garde les événements jusqu'à 5 000 (taille par défaut du client_buffer). Au-delà, il jette les nouveaux.
Prédiction : pertes ≈ max(0, débit × durée - 5 000).
Si l'agent n'ajoute plus rien à sa file une fois déconnecté (ce que disent certaines réponses du forum Wazuh), on perdra presque tout dès la première minute. L'essai doit permettre de trancher entre les deux.

H2 (redémarrage) : si l'agent redémarre pendant une coupure, il perd ce qui attendait dans sa file, parce qu'elle est en mémoire. Pour les lignes écrites pendant que l'agent est arrêté, ça dépend de only-future-events : perdues avec yes (défaut), récupérées avec no.

H3 (rotation) : si le fichier tourne pendant la coupure, les lignes du fichier tourné que l'agent n'a pas encore lues sont perdues. H3 dépend de H1 : si l'agent continue de lire pendant la coupure, la rotation ne devrait rien coûter de plus.

H4 (horodatage) : le champ timestamp utilisé par le dashboard et les règles est l'heure de réception. Les événements rattrapés sont donc décalés de la durée de la coupure. L'heure d'origine ne reste que dans full_log, ou dans le prédécodeur pour une ligne au format syslog.

Environnement prévu :
- siem-01 : Ubuntu Server 24.04, 4 vCPU, 8 Go, 50 Go, Wazuh 4.14 tout-en-un, logall_json activé
- poste-01 : Ubuntu Server 24.04, 2 vCPU, 2 Go, 20 Go, agent Wazuh de la même version
- réseau interne "labo" isolé (10.10.10.10 et 10.10.10.20), carte NAT seulement pour l'installation
- horloges : chrony, siem-01 sert de référence pour poste-01
- snapshot témoin des deux VM pris avant le premier essai
(les versions exactes seront notées à l'installation)

Fichier surveillé : /var/log/testgen/app.log, format syslog.
Générateur : gen.py, une ligne par événement avec un identifiant d'essai, un numéro et l'heure d'écriture :
Dec 01 10:15:02 poste-01 testgen[812]: RUN=E01-stop-2min-r1 SEQ=123 WRITTEN=1796119382.242

Variables :
- testées : type de panne (serveur arrêté / réseau coupé), durée de coupure, taille du client_buffer, only-future-events, mode de rotation
- fixées : débit 20 lignes/s, même fichier, même config d'agent sauf la variable testée
- contrôle : décalage d'horloge entre les VM, relevé avant chaque essai

Métriques (calculées par compare.py) :
- lignes écrites, lignes reçues, lignes perdues (avec les numéros)
- doublons
- écart entre le timestamp Wazuh et l'heure d'écriture (min, médiane, max)
- heure de déconnexion et de reconnexion lues dans /var/ossec/logs/ossec.log de l'agent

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

Prédictions pour E01 et E02 à 20 lignes/s (seuil à 5 000 lignes, atteint vers 4 min 10) :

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
11. lancer compare.py et noter le résultat ici

Pannes :
- serveur arrêté : sudo systemctl stop wazuh-manager, puis start
- réseau coupé : règle nft sur le poste qui jette les paquets vers le port 1514, puis suppression de la table

Répétitions : un premier essai par cas pour vérifier que tout marche, puis 5 répétitions. On garde aussi les essais ratés.

Nommage : E<numéro>-<panne>-<durée>-r<répétition>, par exemple E01-stop-2min-r3. Le même nom sert dans gen.py, dans results/ et dans le cahier.

Risques :
- si le témoin E00 perd des lignes, on arrête et on corrige la config avant le reste
- si siem-01 manque de mémoire, on coupe le dashboard pendant les mesures
- si on n'a pas le temps de tout faire : E00, E01 et E02 en priorité

Prochaine étape :
Installer les deux VM et faire le témoin E00.

Visa encadrant :            Date :
