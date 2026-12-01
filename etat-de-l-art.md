# État de l'art

Nos notes de lecture. On les recopie ensuite en fiches dans nos cahiers.

## Ce qu'on a compris pour l'instant

Ce qui est clair :
- l'agent Wazuh 4.x n'a pas de stockage sur disque, juste une file en mémoire de 5 000 événements
- si on redémarre l'agent, par défaut il ne relit pas ce qui a été écrit pendant qu'il était arrêté

Ce qui n'est pas clair :
- ce qui arrive aux lignes écrites pendant une coupure du serveur (les réponses se contredisent, personne n'a mesuré)
- ce qui se passe si le serveur est bloqué mais que son port reste ouvert
- l'heure qu'on retrouve dans le SIEM pour les logs envoyés en retard
- comment se comporte le nouvel agent 5.0 (la doc n'en parle pas)

C'est sur ces points qu'on peut apporter quelque chose.

## Sources

### Doc Wazuh

- File de l'agent : https://documentation.wazuh.com/current/user-manual/agent/agent-management/antiflooding.html
- client_buffer : https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/client-buffer.html
- localfile : https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html
- Agent 5.0 : https://documentation.wazuh.com/5.0-beta/user-manual/reference/ossec-conf/agent.html

L'agent met les événements dans une file en mémoire (le "leaky bucket") de 5 000 événements par défaut, envoyés à 500 par seconde max. Quand la file est pleine, les nouveaux événements sont jetés. C'est fait pour ne pas saturer le réseau, pas pour garder les logs pendant une panne.

L'option `only-future-events` est à `yes` par défaut : au démarrage, l'agent ne lit que les nouvelles lignes.

Pour la 5.0, l'agent passe en HTTPS (port 1517) et la section `<batch>` remplace `<client_buffer>`. Rien sur ce qui se passe quand le serveur ne répond pas.

### Forum Wazuh et OSSEC

- 2021 : https://groups.google.com/g/wazuh/c/kohKf5vMmj8
- 2023 : https://groups.google.com/g/wazuh/c/iBKKOx63-cc
- 2024 : https://groups.google.com/g/wazuh/c/Rr9fDCdDcLY
- 2025 : https://groups.google.com/g/wazuh/c/R3a7ahQyd0M
- OSSEC : https://groups.google.com/g/ossec-list/c/F_izIq3zEi4

Deux versions qui ne collent pas :
- en 2023 et à l'époque OSSEC : l'agent met la lecture en pause et envoie les lignes en retard au retour du serveur
- en 2021 (réponse de quelqu'un de chez Wazuh), 2024 et 2025 : rien n'est ajouté à la file pendant la déconnexion, et des utilisateurs disent avoir perdu des logs après une panne de plusieurs heures

En 2025, quelqu'un signale aussi un serveur bloqué (disque plein) avec le port encore ouvert : les agents continuent d'envoyer et rien ne vérifie que c'est bien enregistré.

Ce ne sont pas des sources scientifiques, mais ça montre que personne n'a vraiment la réponse.

### Arnus (2017)

S. Arnus, *Providing Reliable Log Delivery and Integrity of Logs*, mémoire de master, Tallinn University of Technology, 2017.
https://digikogu.taltech.ee/en/Download/cf17ba97-4850-4fde-a64f-3c61713c9a35

Il teste rsyslog, syslog-ng et Fluentd avec 8 scénarios de panne (redémarrages, arrêts, coupure réseau d'une minute), en config par défaut puis avec des tampons. En config par défaut tout le monde perd des messages. Avec les tampons, plus aucune perte quand la source est un fichier.

Limites : pas d'UDP ni de TLS, pas d'agent de SIEM, coupures courtes. On peut reprendre sa façon de faire (liste de scénarios, messages numérotés).

### Källqvist et Quach Lam (2012)

E. Källqvist et J. Quach Lam, *Reliable and Tamper Resistant Centralized Logging in a High Availability System*, mémoire de master, Chalmers, 2012.
https://odr.chalmers.se/server/api/core/bitstreams/9dd1a8d3-02b8-4eb1-b72e-625ea6ef29a3/content

5 VM, rsyslog et syslog-ng, en UDP, TCP et RELP, avec des bascules entre serveurs. Messages numérotés et 10 répétitions. UDP et TCP perdent des messages, RELP n'en perd presque jamais.

Limites : seulement 1 message par seconde, pas de TLS, pas de SIEM. Bon exemple pour le nombre de répétitions.

### Doc Filebeat

https://www.elastic.co/guide/en/beats/filebeat/current/how-filebeat-works.html

Filebeat garde sa position de lecture dans un fichier sur disque et peut envoyer des doublons. Elastic dit clairement que si un fichier est supprimé par la rotation pendant que la destination est indisponible, les données sont perdues. Ça nous donne une raison de tester la rotation sur Wazuh.

### Vector test harness

https://github.com/timberio/vector-test-harness/blob/master/cases/file_rotate_truncate_correctness

Un test de rotation de fichier fait par l'équipe de Vector sur plusieurs agents. Avec copytruncate, Filebeat, Fluent Bit, Fluentd et Logstash échouent, Splunk et Vector passent. C'est fait par un concurrent et ça date, mais la méthode est simple et on peut s'en inspirer.

## À lire

- Le guide ANSSI sur l'architecture d'un système de journalisation (2022), surtout la partie 2.5.2 sur la résistance à la charge : https://messervices.cyber.gouv.fr/documents-guides/anssi-guide-recommandations_securite_architecture_systeme_journalisation.pdf
- Les tickets GitHub Wazuh #23446 et #23213
- Chercher sur Google Scholar : "SIEM agent reliability", "reliable log delivery"

## Écartées

- L'article du KIT sur le scellement des logs journald (2023) : ça parle d'intégrité locale, pas d'envoi vers un SIEM.
- Le mémoire de Scheer (Liège, 2022) : relais syslog sur un routeur 4G, trop loin de notre sujet.
