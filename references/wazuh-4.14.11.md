# Documentation de référence pour le protocole v2 (Wazuh 4.14.11)

Rassemblée le 2026-12-01 par Yassine Abbas (avec Claude) pour le protocole v2 (cahier de Yassine, p. 05).
Chaque information indique d'où elle vient : la doc officielle (lien), ou le code source quand la doc ne dit rien.
Code source lu : `github.com/wazuh/wazuh`, tag `v4.14.11`, commit `8305693956b88042917970c8d22b1277d41865cf` (le même que dans l'étude préliminaire de Thimoté).

## Versions retenues

| Élément | Version | Source |
|---|---|---|
| Manager, indexeur, dashboard | Wazuh 4.14.11 (OVA officielle) | [Page de l'OVA](https://documentation.wazuh.com/current/deployment-options/virtual-machine/virtual-machine.html) |
| Filebeat (dans l'OVA) | Filebeat-OSS 7.10.2 | même page |
| OS du manager | Amazon Linux 2023 | même page (la page ne donne pas la version du noyau : à relever avec `uname -r` à l'installation) |
| Agent | wazuh-agent 4.14.11-1 (paquet .deb amd64) | [Installation de l'agent Linux](https://documentation.wazuh.com/current/installation-guide/wazuh-agent/wazuh-agent-package-linux.html) |
| OS du poste | Ubuntu Server 24.04.5 LTS | [Annonce 24.04.5](https://www.omgubuntu.co.uk/2026/09/ubuntu-24-04-5-lts-released-with-linux-kernel-7-0/amp) |
| Noyau du poste | 6.8.0-149-generic (noyau GA de 24.04, version de `linux-image-generic` dans noble-updates le 2026-12-01) | [packages.ubuntu.com](https://packages.ubuntu.com/noble-updates/linux-image-generic) |
| Agent 5.0 (phase optionnelle) | 5.0.0-rc2 (dernier tag publié le 2026-12-01, la 5.0 est encore en développement) | tags du dépôt `wazuh/wazuh`, [doc 5.0-rc de l'agent](https://documentation.wazuh.com/5.0-rc/user-manual/reference/ossec-conf/agent.html) |

Pourquoi le noyau GA 6.8 et pas le noyau HWE 7.0 livré avec 24.04.5 : le noyau GA reste le même pendant toute la vie de 24.04, il est donc plus facile à refaire à l'identique et à citer.

## L'OVA (manager)

- Téléchargement : `https://packages.wazuh.com/4.x/vm/wazuh-4.14.11.ova`, somme SHA512 : `https://packages.wazuh.com/4.x/checksums/wazuh/4.14.11/wazuh-4.14.11.ova.sha512`.
- Ressources par défaut de la VM : 4 cœurs, 8 Go de RAM, 50 Go de disque, x86_64 uniquement.
- VirtualBox est la plateforme documentée. Deux réglages à faire : contrôleur graphique VMSVGA (sinon la fenêtre peut se figer), et « Hardware Clock in UTC Time » (sinon décalage d'heure).
- Comptes par défaut : système `wazuh-user` / `wazuh` (root interdit en SSH, `sudo -i` possible), dashboard `admin` / `admin`. La doc demande de changer ces mots de passe au premier démarrage, car toutes les copies de l'OVA ont les mêmes.
- Réseau par défaut : carte en mode pont, en DHCP. Pour une IP fixe, configurer les fichiers réseau d'Amazon Linux.
- Fichiers : manager `/var/ossec/etc/ossec.conf`, indexeur `/etc/wazuh-indexer/opensearch.yml`, Filebeat `/etc/filebeat/filebeat.yml`, dashboard `/etc/wazuh-dashboard/opensearch_dashboards.yml`.

## Archivage de tous les événements (manager)

Source : [Event logging](https://documentation.wazuh.com/current/user-manual/manager/event-logging.html).

- Dans `/var/ossec/etc/ossec.conf`, section `<global>` : `logall_json` à `yes` (c'est le seul format qui permet aussi de voir les événements dans le dashboard), puis `systemctl restart wazuh-manager`.
- Fichier produit : `/var/ossec/logs/archives/archives.json`. Archivage désactivé par défaut, gourmand en disque.
- Pour l'indexation : dans `/etc/filebeat/filebeat.yml`, `archives: enabled: true`, puis `systemctl restart filebeat`.
- Dans le dashboard, le modèle d'index `wazuh-archives-*` se crée avec **`timestamp` comme champ de temps**. C'est ce champ qui place les événements sur la frise du dashboard (important pour H3).

## L'agent : connexion au manager

Source : [section client](https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/client.html).

| Option | Défaut | Rôle |
|---|---|---|
| `notify_time` | 20 s | intervalle des keep-alive vers le manager |
| `time-reconnect` | 60 s | délai avant de tenter une reconnexion, à régler au-dessus de `notify_time` |
| `server/port` | 1514 | port du manager |
| `server/protocol` | tcp | |
| `server/max_retries` | 5 | nombre d'essais de connexion |
| `server/retry_interval` | 10 s | intervalle entre deux essais |
| `force_reconnect_interval` | 0 (désactivé) | |
| `crypto_method` | aes | |
| `auto_restart` | yes | redémarre l'agent quand une nouvelle configuration arrive du manager |

Options internes de l'agent ([internal options](https://documentation.wazuh.com/current/user-manual/reference/internal-options.html)), à mettre dans `/var/ossec/etc/local_internal_options.conf` (le fichier `internal_options.conf` est écrasé aux mises à jour) :

| Option | Défaut | Rôle |
|---|---|---|
| `agent.recv_timeout` | 60 s | attente maximale d'une réponse du serveur |
| `agent.send_timeout` | 30 s | durée maximale de blocage d'un `send()` |
| `agent.tcp_keepidle` / `tcp_keepintvl` / `tcp_keepcnt` | 60 s / 15 s / 4 | keepalive TCP |
| `agent.warn_level` / `agent.normal_level` | 90 % / 70 % | seuils d'alerte du buffer |
| `agent.tolerance` | 15 s | durée de buffer plein avant l'alerte « flooded » |
| `agent.min_eps` | 50 | débit minimal autorisé dans `client_buffer` |
| `agent.remote_conf` | 1 | appliquer (1) ou refuser (0) la configuration envoyée par le manager |

## L'agent : les deux files

**Le `client_buffer`** ([doc](https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/client-buffer.html), [anti-flooding](https://documentation.wazuh.com/current/user-manual/agent/agent-management/antiflooding.html)) :

- `queue_size` 5000 par défaut (de 1 à 100 000), `events_per_second` 500 par défaut (de 1 à 1000).
- Quand il est plein, les nouveaux événements sont jetés. Alertes à 90 % (warning), plein (full), plein trop longtemps (flooded), retour à 70 % (normal).
- **La doc ne dit pas ce que devient ce buffer quand le manager est injoignable.** D'après le code (étude de Thimoté), il est bloqué lui aussi pendant la coupure.

**La file du logcollector** ([internal options](https://documentation.wazuh.com/current/user-manual/reference/internal-options.html)) :

- `logcollector.queue_size` : 1024 par défaut, de 128 à 220 000, décrite seulement comme « Queue size for each type of socket ».
- C'est elle qui retient les lignes pendant une coupure (étude préliminaire de Thimoté, et code : `src/logcollector/logcollector.c`, fonction `w_msg_queue_push`).
- Autres options utiles : `logcollector.loop_timeout` 2 s (intervalle de lecture), `logcollector.vcheck_files` 64 (vérification des fichiers, rotation et troncature), `logcollector.max_lines` 10 000 (lignes lues par fichier et par tour), `logcollector.input_threads` 4.

## L'agent : lecture du fichier

[localfile](https://documentation.wazuh.com/current/user-manual/reference/ossec-conf/localfile.html) :

- `only-future-events` vaut `yes` par défaut : au démarrage, l'agent ne lit que ce qui est écrit à partir de ce moment. Avec `no`, il relit ce qui a été écrit pendant son arrêt, dans la limite de `max-size` (10 Mo par défaut, de 0 à 2 Go).
- Si le fichier tourne pendant l'arrêt avec `only-future-events` à `no`, l'agent relit le nouveau fichier depuis le début.

Ce que la doc ne dit pas et que le code montre (`src/logcollector/read_syslog.c`, `src/headers/defs.h`) :

- **Lignes trop longues.** Une ligne est lue en un bloc d'au plus `OS_MAXSTR - OS_LOG_HEADER - 1` = 65 536 − 256 − 1 = 65 279 octets. Au-delà, le dernier octet du bloc est remplacé par la fin de chaîne (65 278 octets envoyés) et **le reste de la ligne est jeté**. Le message `Large message size from file ...` est écrit en ERROR **une seule fois par vie du processus**, puis seulement en debug.
- **Lignes avec un octet nul.** Elles sont **jetées sans avertissement** (message `Dropping line` en debug niveau 2 seulement).
- **File pleine.** Le message `Target 'agent' message queue is full (1024). Log lines may be lost.` n'est écrit **qu'une fois par vie du processus** (variable `reported`).

## Messages exacts du journal de l'agent (`/var/ossec/logs/ossec.log`)

Source : `src/error_messages/error_messages.h` (4.14.11). Ce sont les chaînes que `analyse.py` recherche.

| Événement | Message |
|---|---|
| connexion établie | `(4102): Connected to the server ([%s]:%d/%s).` |
| manager arrêté (connexion fermée) | `(1137): Lost connection with manager. Setting lock.` |
| manager muet (pas d'ACK) | `Server unavailable. Setting lock.` |
| retour du manager | `Server responded. Releasing lock.` |
| un processus bloqué en attendant l'agent | `Process locked due to agent is offline. Waiting for connection...` |
| file du logcollector pleine | `Target 'agent' message queue is full (%zu). Log lines may be lost.` |
| buffer à 90 % | `Agent buffer at %d %%.` |
| buffer plein | `Agent buffer is full: Events may be lost.` |
| buffer saturé | `Agent buffer is flooded: Producing too many events.` |
| buffer revenu à la normale | `Agent buffer is under %d %%. Working properly again.` |
| ligne trop longue | `Large message size from file '%s' (length = %ld): '...'...` |

Le journal est daté à la seconde. Pour avoir mieux, `essai.sh` horodate chaque nouvelle ligne quand elle apparaît (`suivi_journal.py`).

## Heure des événements côté manager

- `analysisd` date l'événement à sa réception (`src/analysisd/cleanevent.c` : `lf->time`), et le champ `timestamp` des archives et des alertes vient de là (étude de Thimoté, p. 06). Le dashboard place les événements selon ce champ (voir l'archivage plus haut).
- Le prédécodeur reconnaît plusieurs formats de date en début de ligne (`src/analysisd/cleanevent.c`), dont `2009-05-22T09:36:46.214994-07:00` (format rsyslog, ISO 8601 à la microseconde). C'est le format de notre générateur : l'heure d'origine doit donc se retrouver telle quelle dans `predecoder.timestamp`.

## Agent 5.0 (phase optionnelle)

Source : [doc 5.0-rc de l'agent](https://documentation.wazuh.com/5.0-rc/user-manual/reference/ossec-conf/agent.html). La doc précise que la 5.0 est encore en développement.

- Connexion en HTTPS sur le port **1517** (`<agent><manager><endpoint>`), plus de port d'enrôlement séparé.
- `<batch>` remplace `<client_buffer>` : `size` 1 MiB par défaut, `interval` 10 s.
- `notify_time` 10 s par défaut ; `time-reconnect` n'a plus d'effet. Les anciens `protocol`, `max_retries` et `retry_interval` sont ignorés : la boucle de nouvel essai a été supprimée.
- Enrôlement par jeton (`WAZUH_ENROLLMENT_TOKEN`), le mot de passe d'enrôlement n'existe plus.
- Pas d'OVA 5.0 : la phase 5.0 demande d'installer un manager 5.0.0-rc2 à part. Elle n'est pas couverte en détail par le protocole v2.

## Outils système

- nftables (règles de coupure) : [wiki nftables](https://wiki.nftables.org/wiki-nftables/index.php/Main_Page), `man nft`.
- chrony (synchronisation des horloges) : [doc chrony](https://chrony-project.org/documentation.html), `man chrony.conf` (directives `server`, `local stratum`, `allow`).
- logrotate (modes `create` et `copytruncate`) : `man logrotate`.
- VirtualBox (réseau interne, instantanés, horloge) : [manuel VBoxManage](https://www.virtualbox.org/manual/ch08.html).
