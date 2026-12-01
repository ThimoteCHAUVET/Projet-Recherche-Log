# Fiche projet

## Équipe et titre provisoire

Thimoté Chauvet, Yassine Abbas et Nathan Buonomo

Titre provisoire : Que deviennent les logs d'un poste quand le SIEM est hors ligne ?

## Question de recherche

Quand le serveur Wazuh est injoignable, est-ce que les logs écrits sur le poste remontent tous une fois le serveur revenu, sans perte, sans doublon, avec le bon contenu et la bonne heure ? Et est-ce que ça change selon le type de panne, sa durée et la version de l'agent (4.14 ou 5.0) ?

## Hypothèses

**H1 :** sur un fichier surveillé, l'agent 4.14 arrête de lire pendant une coupure et reprend après, donc on ne perd rien. Si des lignes écrites pendant la coupure manquent dans le SIEM, l'hypothèse est fausse.

**H2 :** si le serveur est planté mais que son port reste ouvert, l'agent continue d'envoyer et des logs sont perdus sans que le poste s'en rende compte.

**H3 :** les logs envoyés en retard apparaissent dans le SIEM avec l'heure de réception, pas l'heure où ils ont été écrits.

**H4 :** l'agent 5.0 ne se comporte pas comme le 4.14 sur au moins un des scénarios.

## Métriques

- pourcentage de lignes reçues par rapport aux lignes écrites
- nombre de doublons
- nombre de lignes modifiées (chaque ligne contient son propre sha256, on le recalcule à l'arrivée)
- écart entre l'heure dans le SIEM et l'heure d'écriture de la ligne
- temps qu'il faut pour rattraper tout le retard

## Environnement et outils

Deux VM sur un réseau isolé :
- une VM Wazuh tout-en-un (serveur, indexeur, dashboard), environ 8 Go de RAM d'après la doc (à vérifier)
- une VM poste Linux avec l'agent et un script qui écrit des lignes de log numérotées

Outils : Wazuh 4.14 (et 5.0 si l'encadrant est d'accord, c'est encore une release candidate), nftables pour couper le réseau, logrotate, chrony pour les horloges, des scripts Python pour générer les lignes et comparer.

Il faut activer `logall_json` sur le serveur, sinon Wazuh ne garde que les alertes et on ne pourra pas compter les lignes.

## Protocole prévu (v0)

On le réécrira proprement dans le cahier au début de la séance 2.

Scénarios :
- S0 : pas de coupure (témoin)
- S1 : on arrête le serveur, 1 min puis 30 min
- S2 : on coupe le réseau avec nft (les paquets sont jetés sans réponse), 1 min puis 30 min
- S3 : coupure avec une rotation du fichier pendant la coupure
- S4 : serveur bloqué mais port toujours ouvert
- S5 : S0 à S3 refaits avec l'agent 5.0
- S6 : redémarrage de l'agent pendant la coupure, avec `only-future-events` à `no`

On ne teste pas le redémarrage avec la config par défaut : la doc dit déjà que l'agent ignore ce qui a été écrit pendant qu'il était arrêté.

Déroulé d'un essai : on restaure le snapshot, on vérifie les horloges, on lance le générateur à 20 lignes/s, 2 min normales, la panne, le retour, encore 5 min, puis on récupère les fichiers et on compare. On fait 5 répétitions par cas.

Exemple de ligne générée :

```
2026-12-07T10:15:02.123456+01:00 poste-01 gen[812]: RUN=E03-S2-r04 SEQ=0000123 SHA=<sha256> MSG=<texte>
```

Tableau qu'on veut remplir :

| Scénario | Agent | % reçus | Doublons | Lignes modifiées | Écart d'heure | Rattrapage |
|---|---|---|---|---|---|---|
| S0 | 4.14 | | | | | |
| S1 (1 min / 30 min) | 4.14 | | | | | |
| S2 (1 min / 30 min) | 4.14 | | | | | |
| S3 | 4.14 | | | | | |
| S4 | 4.14 | | | | | |
| S0 à S3 | 5.0 | | | | | |

## Sources principales

1. La doc Wazuh sur la file d'attente de l'agent (5 000 événements par défaut, 500 par seconde) et sur l'option `only-future-events`.
2. S. Arnus, *Providing Reliable Log Delivery and Integrity of Logs*, mémoire de master, TalTech, 2017.
3. E. Källqvist et J. Quach Lam, *Reliable and Tamper Resistant Centralized Logging in a High Availability System*, mémoire de master, Chalmers, 2012.

On a aussi trouvé plusieurs réponses sur le forum Wazuh qui se contredisent sur ce que fait l'agent quand il est déconnecté. C'est ce qui nous a donné envie de mesurer. Plus de détails dans `etat-de-l-art.md`.

## Risques et plan B

- Wazuh trop lourd pour nos PC : on coupe le dashboard pendant les mesures, ou on remplace le SIEM par un simple serveur rsyslog.
- La 5.0 ne marche pas ou n'est pas autorisée : on laisse tomber H4.
- On n'arrive pas à reproduire S4 : on garde S1 à S3.
- Horloges pas synchronisées : chrony sur les deux VM et on note le décalage avant chaque essai.
- Pas assez de temps : on fait d'abord S0 à S3 sur la 4.14.

## Visa de l'encadrant

Visa :

Date :
