# Banc d'essai préliminaire (1er décembre 2026)

Ces scripts ont été écrits et lancés par Claude (assistant IA d'Anthropic), à la demande de Thimoté Chauvet. Ils n'ont **pas** tourné dans nos VM : ils ont tourné dans un conteneur Ubuntu 24.04.5 dans le cloud, avec un manager **simulé**. Le compte rendu est dans `cahiers/cahier-thimote-chauvet.md`, p. 01 à 07.

## Contenu

| Fichier | Rôle |
|---|---|
| `build414-cc.sh` | Compile un fichier C de Wazuh 4.14.11 avec les bibliothèques système (voir plus bas) |
| `build50-cxx.sh` | Compile un fichier C++ du module `libhttps_client` de Wazuh 5.0.0-rc2 |
| `mkinst.sh` | Crée une installation d'agent 4.14 dans `/opt/NOM` (`ossec.conf`, `client.keys`, dossiers) |
| `fakemgr.py` | Faux manager 4.x (protocole sécurisé : AES-256-CBC, zlib, MD5, compteurs, ACK). Modes `normal`, `sink`, `stall` |
| `gen.py` | Générateur de lignes numérotées `seq=N written=<epoch>` à débit fixe. SIGHUP rouvre le fichier |
| `run.sh` | Lance un scénario 4.14 : `run.sh NOM PORT TYPE DUREE DEBIT [create\|copytruncate] [ATTENTE]` |
| `drv50.c` | Pilote la vraie `libhttps_client` 5.0 et reproduit le logcollector (file de 1024, blocage pendant la pause, vérifié toutes les 5 s) |
| `mock50.py` | Faux manager 5.0, dérivé du `mock_manager.py` de démo de Wazuh (GPLv2). Modes `503`, `drop`, `slow` |
| `run50.sh` | Lance un scénario 5.0 : `run50.sh NOM PORT TYPE DUREE DEBIT [ATTENTE]` |
| `analyze.py` | Compte les lignes écrites, reçues, manquantes et dupliquées, et le retard maximal |

Types de panne :

- `stop` : le processus du manager est tué (SIGTERM) puis relancé ;
- `blackhole` : `iptables -I INPUT -p tcp --dport/--sport PORT -j DROP` ;
- `sink` : le manager répond aux keep-alives mais jette les événements ;
- `stall` : le manager ne lit plus la socket ;
- `503` : le manager répond « service indisponible » ;
- `drop` : le manager répond 202 mais jette les événements ;
- `slow` : le manager répond au bout de 12 s, au-delà du timeout de 10 s de l'agent.

## Compilation de l'agent 4.14.11

Sources : `git clone --depth 1 --branch v4.14.11 https://github.com/wazuh/wazuh.git` (commit `8305693956b88042917970c8d22b1277d41865cf`).

Les dépendances de Wazuh viennent normalement de `packages.wazuh.com`, que le conteneur ne pouvait pas joindre. On a donc utilisé les paquets Ubuntu, en ajoutant des liens symboliques vers les en-têtes dans `src/external/` :

```
apt-get install libssl-dev libcjson-dev libyaml-dev zlib1g-dev libsqlite3-dev \
  libcurl4-openssl-dev libpcre2-dev libbz2-dev libmsgpack-dev
mkdir -p src/external/{cJSON,curl/include/curl,libpcre2/include,libyaml/include,sqlite,zlib}
ln -s /usr/include/cjson/cJSON.h src/external/cJSON/   # idem zlib.h, zconf.h, sqlite3.h, yaml.h, pcre2.h, curl/*.h
```

Puis, depuis `src/` :

- compilation de `config/ shared/ os_crypto/ os_net/ os_regex/ os_xml/ os_zlib/ os_auth/{ssl,check_cert}.c addagent/validate.c analysisd/logmsg.c wazuh_db/wdb_shared.c wazuh_modules/` avec `build414-cc.sh` ;
- création de l'archive `libwazuh.a` ;
- édition de liens :

```
gcc -o wazuh-agentd client-agent/*.o monitord/rotate_log.o monitord/compress_log.o libwazuh.a \
  -lssl -lcrypto -lcjson -lyaml -lz -lsqlite3 -lcurl -lpcre2-8 -lbz2 -lmsgpackc -lrt -ldl -lm -pthread
gcc -o wazuh-logcollector logcollector/*.o libwazuh.a (mêmes bibliothèques)
```

Le premier essai a échoué : 125 fichiers sur 150 ne compilaient pas, faute de `../external/zlib/zlib.h`. Les liens symboliques ci-dessus ont réglé le problème. Il restait ensuite 7 échecs, faute de `router.h` (corrigé avec `-I shared_modules/router/include`).

## Compilation du module 5.0.0-rc2

Sources : tag `v5.0.0-rc2` (commit `0a951d08bafdd194af395ca67d923ed706d3df07`) et jwt-cpp (`c0aae33`). Paquets supplémentaires : `nlohmann-json3-dev libzstd-dev`, plus un lien `src/external/nlohmann/json.hpp`.

```
build50-cxx.sh client-agent/https_client/src/*.cpp        # 35 fichiers, 0 échec
gcc -c -fPIC -I shared/include shared/src/os_cert_bundle.c
g++ -shared -o libhttps_client.so *.o -lcurl -lssl -lcrypto -lzstd -lpthread
gcc -std=gnu11 -o drv50 drv50.c -I client-agent/https_client/include \
  -I shared_modules/common -I /usr/include/cjson -lhttps_client -lpthread
```

## Versions

Ubuntu 24.04.5, noyau 6.18.44, gcc 13.3.0, Python 3.13.18, OpenSSL 3.0.13, libcurl 8.5.0, cryptography 50.0.1.

## Ce qui n'a pas marché

- `docker pull wazuh/wazuh-manager:4.14.1` : Docker Hub est bloqué par le proxy du conteneur.
- Les paquets `packages.wazuh.com` sont bloqués eux aussi.

Il n'y a donc **pas eu de vrai manager, ni d'indexeur, ni de dashboard**.
