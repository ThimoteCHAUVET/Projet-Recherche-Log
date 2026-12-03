# Cahier de labo - Yassine Abbas

Équipe : Thimoté Chauvet, Yassine Abbas et Nathan Buonomo
Autres cahiers : `cahier-thimote-chauvet.md`, `cahier-nathan-buonomo.md`
Sujet : les logs d'un poste quand le SIEM est hors ligne
Ouvert le : 2026-12-01

## Sommaire

| Page | Date | Titre |
|---|---|---|
| 01 | 2026-12-01 | Relecture du protocole v0 : ce qui peut fausser nos mesures |
| 02 | 2026-12-01 | Proposition d'hypothèses révisées (à valider en équipe) |
| 03 | 2026-12-01 | Proposition de protocole v1 (brouillon pour la séance 2) |
| 04 | 2026-12-01 | Écart entre la doc et le comportement réel : ma H1 réfutée par l'étude préliminaire de Thimoté |
| 05 | 2026-12-01 | Protocole v2 : versions figées, hypothèses, prévisions chiffrées, plan d'expériences et outils de mesure |
| 06 | 2026-12-02 | Montage du banc sous VMware et E10 (essai de rodage, avant visa) |
| 07 | 2026-12-03 | Passage du banc des VM à Docker : protocole v2-docker et ses limites |

---

## [p. 01] 2026-12-01 - Relecture du protocole v0 : ce qui peut fausser nos mesures

Objectif :
Relire la fiche projet et le protocole v0 avant la séance 2, et repérer ce qui risque de donner des résultats faux ou impossibles à interpréter.

Hypothèse :
Aucune ici, c'est une relecture.

Protocole (version utilisée) :
Protocole v0 de `fiche-projet.md`.

Environnement (versions, commandes) :
Pas de manip. Vérifications faites dans la doc Wazuh (pages `client_buffer`, `antiflooding` et `localfile`).

Résultats bruts (fichiers dans results/) :
Aucun.

Observations (ce que dit la doc, vérifié) :
- La file de l'agent 4.x contient 5 000 événements par défaut et se vide à 500 événements/s au maximum. Quand elle est pleine, les nouveaux événements sont jetés.
- `only-future-events` vaut `yes` par défaut : au démarrage, l'agent ne lit que ce qui est écrit à partir de ce moment. Avec `no`, il relit ce qui a été écrit pendant son arrêt, dans la limite de `max-size` (10 Mo par défaut).
- La doc précise aussi que si le fichier tourne pendant l'arrêt avec `only-future-events` à `no`, l'agent relit le nouveau fichier depuis le début.
- Pour l'agent 5.0 (d'après notre état de l'art) : envoi en HTTPS sur le port 1517, et la section `<batch>` remplace `<client_buffer>`.

Interprétation (points à corriger) :

1. **Nos durées de coupure ne sont pas calées sur la taille de la file.** À 20 lignes/s, 5 000 événements font 250 s, soit environ 4 min. La coupure d'1 min reste en dessous (1 200 lignes) et celle de 30 min est très au-dessus (36 000 lignes). Avec seulement ces deux durées, la coupure de 30 min mesurera surtout la taille de la file, et on ne verra pas à quel moment les pertes commencent. Il faut ajouter une durée juste sous le seuil (3 min) et une juste au-dessus (6 min).

2. **H1 suppose déjà la réponse que les sources contredisent.** H1 dit « l'agent arrête de lire pendant la coupure ». C'est précisément ce sur quoi le forum se contredit (lecture en pause selon 2023 et OSSEC, rien d'ajouté à la file selon 2021, 2024 et 2025). Mieux vaut une hypothèse chiffrée, qui départage les deux versions (voir p. 02).

3. **Le temps de rattrapage est trop court pour être mesuré.** Le retard ne peut pas dépasser 5 000 événements, donc le rattrapage dure 10 s au maximum à 500 événements/s, pendant que de nouvelles lignes continuent d'arriver. Pour le mesurer proprement, il faut un essai avec `events_per_second` baissé (par exemple à 50).

4. **H3 est peut-être vraie par construction.** Il me semble que le champ `timestamp` des archives est l'heure de réception par le manager, et que l'heure d'origine reste seulement dans `full_log`, ou dans un champ du prédécodeur s'il reconnaît le format de date. Le témoin S0 le dira en quelques minutes. Si c'est confirmé, la vraie question devient : quel champ les règles et le dashboard utilisent-ils ?

5. **La détection de la panne par l'agent n'est pas mesurée.** Avec un `drop` nft, l'agent ne voit pas tout de suite la coupure, et ce qu'il envoie entre-temps peut rester dans le tampon TCP puis se perdre. Il faut relever dans le `ossec.log` de l'agent l'heure de perte de connexion et les alertes de remplissage de la file (« buffer at 90 % », « buffer full », d'après la page antiflooding), puis les comparer à l'heure de la coupure. C'est ce qui permettra d'expliquer les pertes, et pas seulement de les compter.

6. **La 5.0 demande sa propre règle et son propre seuil.** Le port est 1517 et non 1514, et `<batch>` remplace `<client_buffer>`. Le seuil de saturation devra être recalculé avec ses valeurs par défaut.

7. **Une source pointe vers la mauvaise version.** Dans l'état de l'art, le lien `client_buffer` pointe vers la doc 5.0-beta, alors que l'agent principal testé est le 4.14. Il faut citer la doc de la version installée.

Ce qui est déjà bien dans le v0 et à garder : la comparaison entre arrêt du serveur (S1) et coupure nft (S2), le cas du serveur bloqué avec le port ouvert (S4), chrony avec le décalage noté avant chaque essai, l'identifiant `RUN` dans chaque ligne, et les 5 répétitions.

Prochaine étape :
En parler avec Thimoté et Nathan au début de la séance 2. Si on est d'accord, on met à jour la fiche projet ensemble.

Visa encadrant :            Date :

---

## [p. 02] 2026-12-01 - Proposition d'hypothèses révisées (à valider en équipe)

Objectif :
Reformuler les hypothèses pour que chacune puisse être réfutée par une mesure précise, en gardant celles de la fiche projet qui tiennent déjà.

Hypothèses proposées :

**H1, la capacité de la file (remplace l'ancienne H1).**
Pendant une coupure, l'agent 4.14 continue de lire le fichier et garde les événements dans sa file jusqu'à 5 000, puis jette les nouveaux.
Prédiction : lignes perdues ≈ max(0, débit × durée de coupure − 5 000).
Ce qui la réfute : si une coupure de 3 min (3 600 lignes, sous le seuil) perd déjà presque tout, l'agent n'ajoute rien à sa file pendant la déconnexion, ce qui donne raison aux réponses du forum de 2021, 2024 et 2025.

**H2, le serveur bloqué avec le port ouvert (celle de la fiche, inchangée).**
Si le serveur est planté mais que son port reste ouvert, l'agent continue d'envoyer et des logs sont perdus sans que le poste s'en aperçoive.
Ce qui la réfute : aucune perte en S4, ou une alerte côté agent.

**H3, l'heure dans le SIEM (reformulée).**
Les lignes envoyées en retard sont datées dans le SIEM à leur heure de réception. Elles apparaissent donc décalées de la durée de la coupure dans le champ utilisé par le dashboard et les règles. L'heure d'origine ne subsiste que dans `full_log` ou dans le champ du prédécodeur.
Ce qui la réfute : un écart médian proche de zéro pour les lignes écrites pendant la coupure.

**H4, l'agent 5.0 (celle de la fiche, inchangée).**
L'agent 5.0 ne se comporte pas comme le 4.14 sur au moins un des scénarios S0 à S3.

**H5, la rotation pendant la coupure (nouvelle, dépend de H1).**
Si la rotation a lieu pendant la coupure, les lignes du fichier tourné que l'agent n'a pas encore lues sont perdues.
Attention : si H1 est vraie (l'agent continue de lire pendant la coupure), il a déjà lu le fichier avant la rotation, et on s'attend à aucune perte en plus sous le seuil. H5 n'a donc de sens que si H1 tombe. Il faut regarder les deux résultats ensemble.

**H6, le redémarrage de l'agent pendant la coupure (`only-future-events` à `no`, comme prévu dans la fiche).**
Les lignes qui attendaient dans la file en mémoire sont perdues, et celles écrites pendant l'arrêt de l'agent sont relues au redémarrage.
Ce qui la réfute : pas de perte (la file survit au redémarrage), ou la perte de lignes écrites pendant l'arrêt.

**Mesure secondaire : le rattrapage.**
Avec `events_per_second` à 50, le rattrapage d'une coupure de 3 min devrait durer environ 3 600 ÷ 50 ≈ 72 s. Si le temps mesuré est très supérieur, c'est cohérent avec le ticket Wazuh #23213.

Récapitulatif :

| Hypothèse | Scénarios | Prédiction | Réfutée si |
|---|---|---|---|
| H1 | S2 à 1, 3, 6 et 30 min | 0, 0, ≈ 2 200, ≈ 31 000 pertes | pertes massives dès 3 min |
| H2 | S4 | pertes sans alerte côté poste | aucune perte, ou alerte |
| H3 | toutes, comparées à S0 | écart ≈ durée de coupure | écart ≈ 0 |
| H4 | S0 à S3 avec la 5.0 | au moins une différence | résultats identiques |
| H5 | S3 (3 min + rotation) | 0 perte si H1 est vraie | pertes alors que H1 est vraie |
| H6 | S6 | perte de la file seulement | autre schéma de perte |

Prochaine étape :
Valider ou corriger avec l'équipe, puis reporter la version retenue dans la fiche projet.

Visa encadrant :            Date :

---

## [p. 03] 2026-12-01 - Proposition de protocole v1 (brouillon pour la séance 2)

Objectif :
Écrire un protocole assez précis pour que n'importe qui de l'équipe puisse refaire un essai à l'identique.

Hypothèse :
H1 à H6 de la p. 02.

Protocole (version utilisée) :
v1, brouillon. Reprend le v0 de la fiche projet avec les corrections de la p. 01.

### 1. Environnement

À noter avant le premier essai : la version exacte de Wazuh (agent et manager), l'OS des VM, leur RAM et leurs CPU, et la machine hôte.

**VM serveur (Wazuh tout-en-un)**, dans `/var/ossec/etc/ossec.conf`, section `<global>` :

```xml
<logall_json>yes</logall_json>
```

On compte les lignes dans `/var/ossec/logs/archives/archives.json`. Pour vérifier H3 dans le dashboard, il faut aussi activer l'indexation des archives dans Filebeat (`archives: enabled: true`).

**VM poste**, dans `/var/ossec/etc/ossec.conf` de l'agent 4.14. Les valeurs par défaut sont écrites en clair pour que le cahier ne dépende pas de la version :

```xml
<client_buffer>
  <disabled>no</disabled>
  <queue_size>5000</queue_size>
  <events_per_second>500</events_per_second>
</client_buffer>

<localfile>
  <log_format>syslog</log_format>
  <location>/var/log/gen/gen.log</location>
  <only-future-events>yes</only-future-events>
</localfile>
```

Pour S6, `only-future-events` passe à `no`. Pour S7, `events_per_second` passe à 50.

**Sur les deux VM** : chrony synchronisé sur la même source. Avant chaque série, on note la sortie de `chronyc tracking`. Si le décalage dépasse quelques millisecondes, on corrige avant de mesurer.

### 2. Le générateur

Un script Python sur le poste écrit 20 lignes/s dans `/var/log/gen/gen.log` (avec un flush après chaque ligne). En parallèle, il tient un fichier `sent.csv` hors du dossier surveillé (`RUN`, `SEQ`, heure d'écriture, `SHA`, longueur). Ce fichier sert de vérité terrain, parce que `gen.log` est déplacé par la rotation en S3.

Format d'une ligne (celui de la fiche projet) :

```
2026-12-07T10:15:02.123456+01:00 poste-01 gen[812]: RUN=E03-S2-r04 SEQ=0000123 SHA=<sha256> MSG=<texte>
```

- `SHA` est l'empreinte de `RUN|SEQ|heure|MSG`.
- Contenu de `MSG` : une ligne sur 10 avec des accents (`éèàçœ€`), une sur 50 longue de 2 Ko, et une sur 200 longue de 70 Ko. Cette dernière dépasse la taille maximale d'un événement (64 Ko), ce qui permet de tester la troncature.
- Le `RUN` est unique pour chaque essai : on filtre les archives dessus, donc pas besoin de restaurer le serveur entre deux essais.
- À vérifier au témoin : est-ce que le prédécodeur Wazuh reconnaît cette date ISO 8601 et la met dans un champ à part ?

### 3. Scénarios

Les numéros reprennent ceux de la fiche projet. Ce qui est ajouté par rapport au v0 est marqué « nouveau ».

| # | Panne | Durée | Agent | Hypothèse |
|---|---|---|---|---|
| S0 | aucune (témoin) | - | 4.14 | référence, H3 |
| S1 | arrêt du serveur (`systemctl stop wazuh-manager`) | 3 min et 30 min | 4.14 | H1 |
| S2 | coupure nft en `drop` | 1, 3 (nouveau), 6 (nouveau) et 30 min | 4.14 | H1 |
| S3 | coupure nft + rotation à mi-coupure | 3 min | 4.14 | H5 |
| S4 | serveur bloqué, port ouvert | à définir | 4.14 | H2 |
| S5 | S0 à S3 refaits | idem | 5.0 | H4 |
| S6 | coupure nft + redémarrage de l'agent à mi-coupure, `only-future-events` à `no` | 3 min | 4.14 | H6 |
| S7 (nouveau) | coupure nft, `events_per_second` à 50 | 3 min | 4.14 | rattrapage |

Pour S3 et S6, je prends 3 min exprès : sous le seuil de la file, une perte éventuelle ne vient que de la rotation ou du redémarrage, pas de la saturation. Ça isole l'effet qu'on veut mesurer.

Pour S4, on doit encore trouver comment reproduire « serveur bloqué, port ouvert » (disque plein sur la VM serveur ? processus d'analyse suspendu avec `kill -STOP` ?). C'est à tester à part avant de l'intégrer.

### 4. Déroulé d'un essai

1. **Remise à zéro** : restaurer le snapshot de la VM poste (ça remet aussi à zéro la position de lecture de l'agent), vérifier la config du scénario, démarrer l'agent et attendre qu'il apparaisse « active » côté serveur. Noter `chronyc tracking` sur les deux VM.
2. **T − 2 min** : lancer le générateur avec le `RUN` de l'essai.
3. **T0, la panne**. Pour S2, S3, S6 et S7, sur la VM poste :
   ```
   date +%s.%N
   nft add table inet coupure
   nft add chain inet coupure out '{ type filter hook output priority 0; }'
   nft add rule inet coupure out tcp dport 1514 drop
   ```
   (avec l'agent 5.0 : `dport 1517`). Pour S1, sur le serveur : `date +%s.%N` puis `systemctl stop wazuh-manager`.
4. **Pendant la panne** :
   - S3 : `logrotate -f /etc/logrotate.d/gen` à mi-coupure, en mode `create` (renommage du fichier) et pas `copytruncate`. Noter l'heure.
   - S6 : `systemctl restart wazuh-agent` à mi-coupure. Noter l'heure.
5. **T0 + durée, le retour** : `date +%s.%N` puis `nft delete table inet coupure` (ou `systemctl start wazuh-manager` pour S1).
6. **5 min après le retour** : arrêter le générateur.
7. **Drainage** : attendre que plus rien n'arrive dans `archives.json` depuis 2 min.
8. **Collecte** : copier dans `results/<RUN>/` le `sent.csv`, le `ossec.log` de l'agent, l'extrait d'`archives.json` filtré sur le `RUN`, et un fichier `horaires.txt` avec toutes les heures notées. Calculer le `sha256` de chaque fichier avant tout traitement (règle du README).

Répétitions : 5 par cas, en changeant l'ordre des scénarios d'une série à l'autre. Sinon on risque de confondre l'effet d'un scénario avec l'usure de la VM au fil de la journée.

Durée estimée pour la 4.14 seule : environ 2 h 30 par série complète, soit une douzaine d'heures pour 5 séries. Si on manque de temps, priorité à S0, S2 (3 et 6 min) et S1, qui suffisent pour H1 et H3.

### 5. Mesures

Un script d'analyse compare `sent.csv` à l'extrait d'`archives.json` pour chaque `RUN` :

| Mesure | Calcul |
|---|---|
| Complétude | SEQ reçus ÷ SEQ envoyés, au total et sur la seule fenêtre de panne |
| Position des pertes | liste des SEQ manquants avec leur heure : avant la détection de la panne, à la saturation de la file, ou pendant le redémarrage ? |
| Doublons | SEQ reçus plus d'une fois |
| Lignes modifiées | `SHA` recalculé ≠ `SHA` d'origine, et longueur reçue ≠ longueur envoyée (troncature) |
| Écart d'heure | `timestamp` du serveur − heure d'écriture : médiane et max, séparés entre lignes hors panne et pendant la panne. Même calcul avec le champ du prédécodeur s'il existe |
| Rattrapage | délai entre le retour et la réception de la dernière ligne en retard |
| Détection | dans le `ossec.log` de l'agent : heure de perte de connexion et alertes de remplissage de la file, comparées à T0 |

### 6. Tableau de résultats à remplir

| Scénario | Agent | % reçus | Doublons | Lignes modifiées | Écart d'heure médian | Rattrapage | Détection de la panne |
|---|---|---|---|---|---|---|---|
| S0 | 4.14 | | | | | - | - |
| S1 3 min | 4.14 | | | | | | |
| S1 30 min | 4.14 | | | | | | |
| S2 1 min | 4.14 | | | | | | |
| S2 3 min | 4.14 | | | | | | |
| S2 6 min | 4.14 | | | | | | |
| S2 30 min | 4.14 | | | | | | |
| S3 | 4.14 | | | | | | |
| S4 | 4.14 | | | | | | |
| S6 | 4.14 | | | | | | |
| S7 | 4.14 | | | | | | |
| S0 à S3 | 5.0 | | | | | | |

### 7. Ce qui peut fausser les résultats (à citer dans le rapport)

- Le décalage d'horloge entre les VM, contrôlé par chrony et noté avant chaque série.
- La charge de la machine hôte, qui peut ralentir le serveur. On ne fait rien d'autre sur le PC pendant une série.
- La méthode de coupure : un `reject` au lieu d'un `drop` pourrait donner d'autres résultats. À signaler comme limite.
- Les résultats ne valent que pour les versions testées et pour un débit de 20 lignes/s.

Environnement (versions, commandes) :
Rien d'installé pour l'instant.

Résultats bruts (fichiers dans results/) :
Aucun. Pas encore de mesure.

Observations :
Aucune, c'est un brouillon de protocole.

Interprétation :
Rien à interpréter avant les premières mesures.

Prochaine étape :
Faire valider le v1 par l'équipe et l'encadrant, écrire le générateur et le script d'analyse, puis lancer S0 pour vérifier la chaîne de mesure (comptage, `SHA`, champ d'heure) avant les vrais scénarios.

Visa encadrant :            Date :

---

## [p. 04] 2026-12-01 - Écart entre la doc et le comportement réel : ma H1 réfutée par l'étude préliminaire de Thimoté

Objectif :
Relire l'étude préliminaire de Thimoté (branche `etude-preliminaire-2026-12-01`, PR #2, pages 01 à 07 de son cahier), la confronter à mes hypothèses des p. 02 et 03, et noter ce qu'elle change.

Hypothèse :
Ma H1 de la p. 02 : pendant une coupure, l'agent 4.14 garde les événements dans `client_buffer` jusqu'à 5 000, ce qui donne un seuil de perte vers 250 s à 20 lignes/s.

Protocole (version utilisée) :
Lecture de son cahier, de ses scripts (`outils/banc-preliminaire/`) et de plusieurs synthèses (`results/2026-12-01-etude-preliminaire/syntheses/`). Recalcul de ses chiffres à la main. Vérification de la doc Wazuh des options internes.

Environnement (versions, commandes) :
Pas de manip de ma part. Son banc : agent 4.14.11 compilé depuis les sources, manager simulé, un essai par cas (voir son cahier, p. 02).

Résultats bruts (fichiers dans results/) :
Les siens, dans `results/2026-12-01-etude-preliminaire/`. Je n'ai rien ajouté.

Observations :

- **Ce que dit son étude (code et mesures).** Pendant une coupure, `client_buffer` est bloqué lui aussi. Le logcollector continue de lire le fichier et empile les lignes dans sa propre file de 1024 lignes (`logcollector.queue_size`), puis jette les suivantes sans jamais les relire. Le message `Target 'agent' message queue is full (1024)` apparaît dans le journal du vrai binaire, une seule fois par vie du processus.
- **Ses chiffres collent à ce modèle**, à condition de compter environ 10 s de reconnexion après le retour du manager :
  - s1 (arrêt 60 s, 10 lignes/s) : 70 × 10 = 700 lignes, moins que 1024 : 0 perte prévue, 0 mesurée.
  - s2 (arrêt 60 s, 50 lignes/s) : 70 × 50 − 1024 = 2 476 prévues, 2 477 mesurées.
  - L30stop (arrêt 1800 s, 10 lignes/s) : 1810 × 10 − 1024 = 17 076 prévues, 17 079 mesurées.
  - s3 (`client_buffer` à 100 000) : 2 476 pertes, comme s2. Agrandir `client_buffer` ne change rien.
  - s4 (`logcollector.queue_size` à 220 000) : 0 perte.
- **Ce que dit la doc.** La page antiflooding présente `client_buffer` (5 000 événements, 500/s) comme le tampon de l'agent. `logcollector.queue_size` est bien documenté, mais seulement dans la page des options internes, avec la description « Queue size for each type of socket », une valeur par défaut de 1024 et une plage de 128 à 220 000. Aucune des deux pages ne dit quelle file s'applique pendant une déconnexion du manager.

Interprétation :

- **Ma H1 est réfutée**, au moins dans son banc. Le seuil réel à 20 lignes/s est d'environ 1024 ÷ 20 ≈ 51 s de lignes bloquées, soit vers 40 s de coupure en comptant la reconnexion. Une coupure d'1 min le dépasse déjà, et mes durées de 3 et 6 min (p. 03) ne servent plus à encadrer le seuil.
- **Je garde les p. 02 et 03 telles quelles.** Elles montrent ce qu'on prédit quand on se fie à la doc. L'écart entre cette prédiction et le comportement réel est en lui-même un résultat du projet.
- **Formulation à retenir** : la doc n'est pas fausse, elle est trompeuse par omission. Le paramètre qui détermine les pertes pendant une coupure (`logcollector.queue_size`) existe et est documenté, mais rien ne dit qu'il joue ce rôle, et le paramètre mis en avant (`client_buffer`) n'en joue aucun pendant une coupure. C'est plus défendable que « la doc a tort », parce que c'est vérifiable ligne par ligne.

Limites de son étude, à garder en tête :

- Le manager est simulé et tout passe par le loopback. Les tampons TCP n'y ont pas la taille d'un vrai réseau, donc la fenêtre de 46 s avant détection, et les pertes qui vont avec, peuvent changer dans nos VM.
- Un seul essai par cas.
- Dans le tableau d'EP1, la colonne « lignes écrites pendant la panne » ne compte pas les ~10 s de reconnexion, alors que les pertes les incluent (dans s2, les lignes manquent jusqu'à seq 4949, alors que la panne s'arrête à seq 4500). Il faudrait parler de « fenêtre effective = panne + délai de reconnexion », sinon les pourcentages de perte sont faussés.
- H2 est montrée par construction (le faux manager jette parce qu'on le lui demande). L'argument le plus fort est la lecture du code : l'ACK du keep-alive part avant analysisd.
- Pour la 5.0, seul le module d'envoi est réel ; le logcollector et la pause du producteur sont reproduits. Je mettrais H4 en « plausible » plutôt qu'en « confirmée », sauf pour les doublons de d1, qui viennent de la vraie bibliothèque.
- Son générateur ouvre le fichier en mode append, donc la perte avec `copytruncate` sans panne (r0t, r2) ne vient pas du piège du fichier creux. Le résultat tient, mais l'explication par `vcheck_files` n'est pas encore vérifiée.

Prochaine étape :

- Reproduire le résultat dans nos VM avec un vrai manager : S2 à 20 lignes/s avec une coupure sous le seuil (30 s) et une au-dessus (1 min et 30 min), 5 répétitions.
- Refaire les mêmes essais avec `logcollector.queue_size=220000`. Si les pertes disparaissent, la démonstration de l'écart entre la doc et la réalité est complète.
- Garder dans le protocole v1 ce que mes p. 02 et 03 ajoutent à son étude : `sent.csv` comme vérité terrain, les lignes avec accents et les lignes longues (troncature), et la question du champ d'heure utilisé par le dashboard.
- Vérifier avec l'encadrant que le travail fait avec Claude (son étude comme mes pages) est accepté pour le module, et que chacun de nous sait expliquer le résultat sur la file de 1024 à l'oral.

Visa encadrant :            Date :

---

## [p. 05] 2026-12-01 - Protocole v2 : versions figées, hypothèses, prévisions chiffrées, plan d'expériences et outils de mesure

Objectif :
Écrire un protocole assez précis pour refaire dans nos VM, avec un vrai manager, ce que l'étude préliminaire a montré dans un banc simulé, et pour que n'importe qui de l'équipe obtienne le même essai en suivant les mêmes étapes. Il remplace le brouillon de la p. 03 (gardé tel quel).

Documents liés (tout est sur la branche de ce cahier) :
- `references/wazuh-4.14.11.md` : versions retenues, doc officielle de chaque réglage, et ce que le code source dit quand la doc ne dit rien (avec le fichier source).
- `outils/mesure-vm/README.md` : le mode d'emploi, avec toutes les commandes d'installation des deux VM et de lancement des essais.
- `outils/mesure-vm/` : les scripts de mesure (générateur, déroulé d'un essai, analyse, synthèse).

### 1. Versions figées

| Élément | Version |
|---|---|
| Manager, indexeur, dashboard | OVA Wazuh 4.14.11 (Amazon Linux 2023, Filebeat-OSS 7.10.2) |
| Noyau du manager | celui de l'OVA, à relever avec `uname -r` à l'installation (la doc ne le donne pas) |
| Poste | Ubuntu Server 24.04.5 LTS, noyau GA 6.8.0-149-generic (bloqué avec `apt-mark hold`) |
| Agent | wazuh-agent 4.14.11-1, bloqué avec `dpkg --set-selections` |
| Code source de référence | `wazuh/wazuh` tag v4.14.11, commit `8305693956b88042917970c8d22b1277d41865cf` |
| Hyperviseur | VirtualBox, version à relever (`VBoxManage --version`) |

Pourquoi ces choix : 4.14.11 est la dernière version stable le 2026-12-01 (la 5.0 n'existe qu'en 5.0.0-rc2), c'est la version de l'OVA officielle, et c'est le code que Thimoté a lu. Le noyau GA 6.8 ne change pas pendant toute la vie d'Ubuntu 24.04, contrairement au noyau HWE (7.0 avec 24.04.5).

### 2. Hypothèses testées

Je reprends les hypothèses de la fiche projet et de mes p. 02 et 04, plus deux comportements trouvés dans le code en préparant ce protocole.

| Id | Hypothèse | Origine |
|---|---|---|
| HQ | Pendant une coupure, c'est `logcollector.queue_size` (1024) qui fixe les pertes, pas `client_buffer` (5000), contrairement à ce que laisse penser la doc | étude de Thimoté, p. 04 |
| HD | Quand le réseau est coupé sans réponse, tout ce qui est envoyé avant que l'agent détecte la panne est perdu, et agrandir la file n'y change rien | étude de Thimoté (b1, b3) |
| H2 | Si le manager reçoit mais ne traite plus (port ouvert), les lignes sont perdues sans alerte côté poste | fiche projet |
| H3 | Les lignes rattrapées sont datées à leur réception dans le champ `timestamp`, celui que le dashboard utilise ; l'heure d'origine reste dans `predecoder.timestamp` | fiche projet, p. 02 |
| H5 | Une rotation en mode `create` pendant une coupure ne fait rien perdre de plus | p. 02, étude de Thimoté (r1) |
| HC | `copytruncate` fait perdre des lignes, même sans panne | étude de Thimoté (r0t, r2) |
| H6 | Un redémarrage de l'agent pendant une coupure fait perdre ce qui attendait dans la file en mémoire | p. 02 |
| HL | Une ligne de plus de 65 279 octets arrive tronquée à 65 278 octets, le reste est jeté, et l'erreur n'est signalée qu'une fois | code (`read_syslog.c`) |
| HN | Une ligne qui contient un octet nul est jetée sans aucun avertissement au niveau de journal par défaut | code (`read_syslog.c`) |
| HR | Le rattrapage d'une grosse file se fait à 500 lignes/s au plus (`events_per_second`), et c'est seulement là que le `client_buffer` entre en jeu : s'il reçoit plus de 5 000 lignes d'un coup au retour du manager, il peut déborder | ancienne H4 du rattrapage, ticket Wazuh #23213 |

H1 de la fiche (« rien n'est perdu ») est couverte par HQ et HD. H4 (la 5.0) est renvoyée à une phase B.

### 3. Ce qui est fixé et ce qui varie

Fixé pour tous les essais (sauf indication du scénario) :
- débit 20 lignes/s ; 120 s de fonctionnement normal avant la panne ; 300 s de génération après la panne ; fin de l'essai quand plus rien n'arrive au manager depuis 120 s (au plus 30 min d'attente) ;
- agent : un seul fichier surveillé, tous les autres modules coupés (syscheck, rootcheck, SCA, syscollector, cis-cat, osquery, active response), configuration envoyée par le manager refusée (`agent.remote_conf=0`) ;
- `client_buffer` 5000 / 500, `notify_time` 20 s, `time-reconnect` 60 s, `only-future-events` à `yes`, `logcollector.queue_size` 1024 ;
- horloges : le poste se cale sur le manager avec chrony, les deux VM en UTC.

Le générateur (`gen.py`) écrit des lignes numérotées avec leur heure ISO 8601 à la microseconde et leur empreinte SHA-256, de cinq catégories : ligne courte (cas général), accents, 2 Ko, 70 Ko (une sur 200, pour HL) et octet nul (une sur 500, pour HN). Il tient la liste de tout ce qu'il écrit dans `sent.csv`, hors du dossier surveillé.

### 4. Scénarios et prévisions

Les prévisions sont calculées à 20 lignes/s avec le modèle de l'étude préliminaire : l'agent garde au plus Q = 1024 lignes pendant la coupure, et la « fenêtre effective » va de T0 à la reconnexion (fin de panne + délai de redémarrage du manager + jusqu'à 10 s d'attente avant le nouvel essai de connexion). Ce délai δ n'est pas connu d'avance : il est mesuré à chaque essai, et `analyse.py` recalcule la prévision avec la fenêtre réelle.

| Scénario | Panne | Hypothèses | Prévision | Réfutée si |
|---|---|---|---|---|
| S0 | aucune | référence, H3, HL, HN | 0 perte (hors octet nul) ; lignes de 70 Ko reçues à 65 278 octets ; 0 ligne à octet nul reçue ; écart d'heure < 1 s ; `predecoder.timestamp` identique à l'heure d'origine | pertes ou écart > 1 s : la chaîne de mesure est à revoir avant tout le reste |
| S1a | arrêt du manager 15 s | HQ | 0 perte tant que 20 × (15 + δ) < 1024, soit δ < 36 s | pertes alors que la fenêtre contient moins de 1024 lignes |
| S1b | arrêt 60 s | HQ | 20 × (60 + δ) − 1024, au moins 176 | écart au modèle de plus de 20 lignes (1 s) |
| S1q | arrêt 60 s, Q = 220 000 | HQ | 0 perte | pertes : ce n'est pas cette file qui décide |
| S1c | arrêt 30 min | HQ | environ 36 000 + 20δ − 1024, soit environ 97 % des lignes de la fenêtre | écart au modèle de plus de 20 lignes |
| S1cq | arrêt 30 min, Q = 220 000 | HQ, HR, H3 | pas de perte pendant la coupure. Mais au retour, environ 36 000 lignes sortent d'un coup de la file du logcollector vers le `client_buffer` (5 000, vidé à 500/s). Deux issues possibles : soit il déborde (pertes après la reconnexion, alerte « Agent buffer is full »), soit il suit et le rattrapage dure environ 36 000 ÷ 500 ≈ 72 s. Dans les deux cas, les lignes rattrapées sont datées jusqu'à 30 min trop tard | pertes pendant la coupure, ou rattrapage nettement plus lent que 500 lignes/s sans débordement |
| S2a | réseau coupé 30 s | HD | la coupure finit avant la détection (46 s dans l'étude préliminaire) : TCP renvoie ce qui était en vol, 0 perte attendue | pertes sans détection : le tampon TCP ne suffit pas, ou `agent.send_timeout` (30 s) intervient |
| S2b | réseau coupé 60 s | HD, HQ | lignes écrites avant la détection perdues (environ 46 × 20 ≈ 920), puis le reste tient dans la file | pas de pertes avant la détection |
| S2q | réseau coupé 60 s, Q = 220 000 | HD | comme S2b (environ 920) : la file ne protège pas les lignes déjà parties | pertes nettement plus faibles qu'en S2b |
| S2c | réseau coupé 30 min | HD, HQ | environ 920 + 20 × (1800 − 46 + δ) − 1024 | écart au modèle de plus de 20 lignes |
| S2k | réseau coupé 60 s, keep-alive court (5 s / 15 s) | HD | détection plus rapide, donc moins de pertes qu'en S2b (l'étude préliminaire trouvait 101 au lieu de 460 à 10 lignes/s) | pertes égales à S2b |
| S3c | arrêt 15 s + rotation `create` à mi-panne | H5 | 0 perte, comme S1a | pertes alors que S1a n'en a pas |
| S3t0 | pas de panne, rotation `copytruncate` | HC | deux issues possibles selon que l'agent voit la troncature avant que le fichier ait regrossi (vérification toutes les `vcheck_files`) : soit 0 perte, soit une perte de l'ordre du nombre de lignes du fichier au moment de la troncature (environ 3 000) | sans objet : on note l'issue et on la compare à S3t |
| S3t | arrêt 15 s + rotation `copytruncate` | HC | comme S3t0 | issue différente de S3t0 |
| S4 | `wazuh-analysisd` suspendu 60 s, port ouvert | H2 | lignes écrites pendant la suspension (environ 1 200) perdues, aucune alerte dans le journal de l'agent | lignes récupérées après la reprise (elles auraient attendu dans la file de `remoted`), ou alerte côté poste |
| S6 | arrêt 15 s + redémarrage de l'agent, `only-future-events` à `no` | H6 | perte des lignes en file au moment du redémarrage (environ 20 × 7,5 ≈ 150) ; les lignes écrites pendant l'arrêt de l'agent sont relues | aucune perte, ou perte de lignes écrites pendant l'arrêt de l'agent |

Pourquoi 15 s et pas 30 s pour S1a, S3c, S3t et S6 : avec 30 s, la fenêtre effective (30 s + redémarrage du manager + attente de reconnexion) risque de frôler 1024 lignes à 20 lignes/s, et on ne pourrait plus séparer l'effet de la rotation ou du redémarrage de celui de la file pleine.

### 5. Déroulé d'un essai

Tout est automatisé par `essai.sh`, qui note l'heure de chaque étape à la nanoseconde dans `temps.env` :

1. Relevé des versions et des horloges des deux VM ; vérification que le manager tourne.
2. Remise à zéro de l'agent : arrêt, configuration du scénario (générée à partir des modèles de `config/`), suppression de la position de lecture (`file_status.json`) et du fichier surveillé, redémarrage, attente du message `(4102)`.
3. Lancement du générateur, 120 s de fonctionnement normal.
4. T0 : panne (`systemctl stop wazuh-manager`, règles nft `drop` dans les deux sens sur le port 1514, ou `kill -STOP` sur `wazuh-analysisd`). Action à mi-panne s'il y en a une. T1 : fin de panne.
5. 300 s de génération normale, arrêt du générateur.
6. Attente de la fin de la remontée (plus rien de nouveau au manager depuis 120 s).
7. Collecte : extrait d'`archives.json` pour ce RUN, journaux de l'agent et du manager, configuration, horloges. Calcul des `SHA256SUMS` avant toute analyse.
8. Analyse automatique (`analyse.py`), écrite dans un sous-dossier : les fichiers bruts ne sont jamais modifiés.

Le journal de l'agent n'est daté qu'à la seconde, ce qui représente 20 lignes d'incertitude. `essai.sh` horodate donc chaque nouvelle ligne du journal au moment où elle apparaît (`suivi_journal.py`), à environ 10 ms près.

### 6. Mesures

Calculées par `analyse.py` pour chaque essai :

| Mesure | Comment |
|---|---|
| Complétude | lignes reçues ÷ lignes envoyées (hors catégorie octet nul, comptée à part) |
| Où sont les pertes | chaque ligne perdue est classée selon le moment où elle a été écrite : avant la détection, après la détection, après l'action à mi-panne, après la reconnexion |
| Confrontation au modèle | pertes prévues (calculées avec la fenêtre réelle) et pertes observées dans la fenêtre, et leur écart |
| Doublons | numéros reçus plus d'une fois |
| Altération | empreinte recalculée à l'arrivée différente de l'originale, ou longueur différente ; par catégorie |
| Heure d'origine | `predecoder.timestamp` identique ou non à l'heure écrite dans la ligne |
| Écart d'heure | `timestamp` du manager moins heure d'écriture : médiane, 95e centile et max, hors fenêtre et dans la fenêtre |
| Temps | détection, file pleine, fin de panne et reconnexion, comptés depuis T0 |
| Rattrapage | délai entre la reconnexion et la réception de la dernière ligne en retard |
| Alertes | alertes du `client_buffer` et messages « Large message size » dans le journal de l'agent |
| Horloges | décalage du poste par rapport au manager (chrony) avant et après l'essai |

`synthese.py` regroupe les répétitions par scénario (médiane, min et max) et produit le tableau de résultats.

### 7. Plan d'expériences

| Expérience | Contenu | Durée machine estimée |
|---|---|---|
| E10 | Vérification de la chaîne : S0, S1b et S2b, une fois chacun | environ 35 min |
| E11 | Cœur du sujet (P1) : S0, S1a, S1b, S1q, S2a, S2b, S2q, S4 ; 5 séries | environ 1 h 30 par série, 7 h 30 en tout |
| E12 | Coupures longues (P2) : S1c, S1cq, S2c ; 5 séries | environ 2 h par série, 10 h en tout |
| E13 | Compléments (P3) : S2k, S3c, S3t0, S3t, S6 ; 5 séries | environ 1 h par série, 5 h en tout |

On ne passe à E11 que si E10 remplit ces conditions : S0 à 100 % (hors octet nul), `predecoder.timestamp` identique pour toutes les lignes reçues, écart d'heure médian sous 1 s, décalage chrony sous 5 ms, et pour S1b des pertes et un message `queue is full (1024)` dans le journal de l'agent.

Ordre des scénarios, tiré au sort une fois pour toutes (graine 20261201), pour qu'un effet de l'heure ou de l'usure des VM ne se confonde pas avec un effet du scénario :

| Série | E11 (P1) | E12 (P2) | E13 (P3) |
|---|---|---|---|
| r01 | S1q S4 S0 S2a S2b S2q S1a S1b | S2c S1cq S1c | S3c S6 S2k S3t S3t0 |
| r02 | S2a S1q S2b S0 S1b S2q S4 S1a | S1c S1cq S2c | S2k S3t S3t0 S3c S6 |
| r03 | S0 S2b S1q S2q S2a S4 S1b S1a | S2c S1cq S1c | S3c S3t0 S2k S6 S3t |
| r04 | S4 S1a S1b S0 S2b S2a S1q S2q | S2c S1c S1cq | S3t S2k S3c S3t0 S6 |
| r05 | S1q S1a S2q S2a S1b S2b S0 S4 | S2c S1cq S1c | S6 S3t S2k S3t0 S3c |

Exemple : `serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b`. Avant chaque série : restauration des instantanés `base-v2` des deux VM, carte NAT débranchée, 5 min d'attente, contrôle de `chronyc tracking`.

Si on manque de temps : E10 et E11 en entier d'abord (ils suffisent pour HQ, HD, H2 et H3), puis E12 avec 3 séries au lieu de 5 (à écrire dans les conclusions).

### 8. Quand un essai ne compte pas

Un essai est déclaré invalide (il est gardé, noté dans le cahier, et refait avec le numéro de répétition suivant, par exemple r06) si :
- le décalage chrony du poste dépasse 5 ms avant ou après l'essai ;
- le manager n'était pas actif au départ, ou l'agent ne s'est pas connecté ;
- l'essai a chevauché minuit UTC (le fichier d'archives tourne à minuit ; `serie.sh` l'évite normalement) ;
- quelqu'un est intervenu sur les VM ou sur l'hôte pendant l'essai.

### 9. Ce qui peut fausser les résultats

- La charge de l'hôte : ne rien faire d'autre sur le PC pendant une série.
- Le réseau virtuel de VirtualBox ne se comporte pas comme un vrai réseau (tampons, latence quasi nulle) : la durée de détection et les pertes avant détection peuvent être différentes sur un vrai réseau.
- La coupure par `drop` n'est qu'un type de panne réseau. Un `reject`, ou une coupure côté manager, peut donner d'autres résultats.
- Les prévisions viennent d'un modèle tiré du code et d'un banc simulé. Si elles se vérifient, c'est une confirmation ; si elles ne se vérifient pas, c'est un résultat aussi, à noter tel quel.
- Les résultats ne valent que pour les versions de la partie 1 et pour un débit de 20 lignes/s.

### 10. Phase B (plus tard) : agent 5.0

À préparer à part : il n'y a pas d'OVA 5.0, il faudra installer un manager 5.0.0-rc2. L'agent 5.0 se connecte en HTTPS sur le port 1517 (la règle nft change), `<batch>` remplace `<client_buffer>` et `time-reconnect` n'a plus d'effet. Le générateur et `analyse.py` resteront valables. La recherche du texte des messages du journal sera à adapter.

Environnement (versions, commandes) :
Pas encore de VM montée. Outils testés le 2026-12-01 sans Wazuh (voir la fin de `outils/mesure-vm/README.md`) : générateur, analyse sur une sortie Wazuh simulée, déroulé complet d'`essai.sh` avec des commandes simulées, `shellcheck`.

Résultats bruts (fichiers dans results/) :
Aucun. Pas encore de mesure dans nos VM.

Observations :
Aucune pour l'instant.

Interprétation :
Rien à interpréter avant E10.

Prochaine étape :
Faire relire le protocole v2 par Thimoté et Nathan et le faire valider par l'encadrant. Ensuite, monter les deux VM en suivant le mode d'emploi, et lancer E10.

Visa encadrant :            Date :

---

## [p. 06] 2026-12-02 - Montage du banc sous VMware et E10 (essai de rodage, avant visa)

Objectif :
Monter les deux VM du protocole v2 sur mon PC et lancer E10 (S0, S1b, S2b) pour vérifier la chaîne de mesure.

Statut :
Essai de rodage. Le protocole v2 n'a pas encore été relu par Thimoté et Nathan ni visé par l'encadrant : E10 sert à vérifier les outils, ses résultats ne comptent pas dans les conclusions tant que le protocole n'est pas validé.

Protocole (version utilisée) :
Protocole v2 (p. 05), avec les écarts ci-dessous.

Environnement (versions, commandes) :
- Hôte : PC Windows, VMware Workstation Pro (version relevée dans `journal.txt` au lancement).
- Images téléchargées le 2026-12-01 et vérifiées le 2026-12-02 :
  - `wazuh-4.14.11.ova` (5 717 852 160 octets), SHA512 `407652ec…3b87918b6c8`, identique à `wazuh-4.14.11.ova.sha512` de packages.wazuh.com ;
  - `ubuntu-24.04.5-live-server-amd64.iso` (4 080 486 400 octets), SHA256 `97f3d7ff…5c4fd3f5`, identique à `SHA256SUMS` de releases.ubuntu.com.
- Montage automatisé par `outils/mesure-vm/vmware/` (mode d'emploi dans `vmware/README.md`), lancé avec `lancer-banc.bat`.

Écarts au protocole v2 (à faire valider avec le reste) :
1. VMware Workstation Pro au lieu de VirtualBox. La synchronisation d'heure de VMware est coupée dans les `.vmx` et dans les VM, l'horloge matérielle est en UTC. Le réseau virtuel n'est pas celui de VirtualBox : la détection d'une coupure et les pertes avant détection (HD) peuvent différer.
2. Ubuntu installé par autoinstall, avec les mêmes choix que l'installation à la main.
3. Noyau 6.8.0-149-generic gardé seul (autres noyaux et métapaquets `linux-generic*` purgés) au lieu de `apt-mark hold linux-generic` plus choix dans GRUB.
4. Manager configuré par ssh depuis le poste, sur le réseau NAT, avant l'instantané `base-v2`.
5. Mots de passe du dashboard et de l'indexeur non changés ; celui de `wazuh-user` changé.

Résultats bruts (fichiers dans results/) :
Aucun : E10 n'a pas été lancé sous VMware.

Observations :
- L'import de l'OVA par `ovftool` fonctionne (avertissement : pas d'empreinte dans le manifeste pour le disque), mais la VM arrive en matériel virtuel version 99, que VMware Workstation 17.6.4 refuse de démarrer. Corrigé en version 19.
- La VM poste en `vmxnet3` ne démarre pas sans ponts PCIe déclarés dans le `.vmx` (« No PCIe slot available for Ethernet0 »). Corrigé dans le script.
- Le montage complet (deux VM, 10 Go de RAM, installation d'Ubuntu) est lourd pour un PC qui sert aussi à autre chose.

Interprétation :
Rien à interpréter sur Wazuh. Côté méthode : l'OVA officielle est faite pour VirtualBox, la faire tourner sous VMware demande des corrections à la main du `.vmx`, ce qui éloigne encore le banc de « l'OVA telle que livrée ».

Prochaine étape :
Abandonné le 2026-12-03 au profit d'un banc Docker plus léger (p. 07). Les scripts restent dans `outils/mesure-vm/vmware/` pour mémoire.

---

## [p. 07] 2026-12-03 - Passage du banc des VM à Docker : protocole v2-docker et ses limites

Objectif :
Remplacer les deux VM par deux conteneurs pour lancer E10 plus vite et à moindre coût machine, sans changer les scripts de mesure ni les versions de Wazuh.

Statut :
Essai de rodage, comme la p. 06. Changement de banc à faire valider par Thimoté, Nathan et l'encadrant avant E11.

Protocole (version utilisée) :
Protocole v2 (p. 05), banc décrit dans `outils/mesure-docker/README.md` (« v2-docker »). Seules adaptations des scripts : `essai.sh` et `banc-manager.sh` utilisent `wazuh-control` quand il n'y a pas de systemd (même commande que celle de l'unité systemd de Wazuh).

Environnement (versions, commandes) :
- Manager : image construite sur `ubuntu:24.04` avec le paquet officiel `wazuh-manager 4.14.11-1`. Il n'existe pas d'image officielle `wazuh/wazuh-manager:4.14.11` sur Docker Hub (relevé le 2026-12-03 : 4.14.10 et 4.14.11-rc2 seulement), d'où ce choix pour garder la version figée.
- Poste : `ubuntu:24.04` + `wazuh-agent 4.14.11-1`.
- Réseau Docker interne `10.10.10.0/24`, manager en .10, poste en .20, sans accès extérieur.
- Versions de Docker, du noyau des conteneurs et de Windows : relevées dans `resultats/journal-E10-r01.txt` à chaque série.
- Lancement : sous WSL, `outils/mesure-docker/lancer-serie.sh` (par défaut `E10 1 S0 S1b S2b`), par une session Claude Code autonome qui suit `outils/mesure-docker/MODE-OPERATOIRE-AGENT.md`.

Ce que ce banc change par rapport au protocole v2 (limites à citer dans le rapport) :
1. Noyau partagé, celui de Docker Desktop (WSL2), au lieu du 6.8.0-149 figé. HD (pertes avant détection d'une coupure `drop`, scénarios S2) dépend de la pile TCP du noyau : les résultats S2 ne vaudront que pour ce noyau.
2. Réseau virtuel par pont et paires veth dans le même noyau, encore plus « idéal » que le réseau des VM (latence quasi nulle, aucun vrai lien).
3. Une seule horloge pour le poste et le manager : l'écart d'heure (H3) est mesuré sans erreur d'horloge, mais le banc ne dit rien d'un vrai décalage entre un poste et un SIEM. Le critère E10 « chrony sous 5 ms » est sans objet.
4. Manager sans indexeur, dashboard ni Filebeat : on mesure ce qui arrive dans `archives.json`, comme avant, mais rien sur la suite de la chaîne.
5. Pas de systemd : arrêts et redémarrages par `wazuh-control` (S1, S6), sans les délais et relances de systemd.
6. Manager sur Ubuntu 24.04 au lieu d'Amazon Linux 2023 (OVA) : même code Wazuh, pas le même système.
7. Charge de l'hôte partagée avec Windows : ne rien faire d'autre pendant une série.

Hypothèses peu touchées par ce changement : HQ, H2, H3, HC, HL, HN, H6 et HR dépendent du logcollector, du client_buffer et du manager, pas de la machine. HD est la plus exposée (point 1).

Plan réduit (décidé le 2026-12-03, rendu le 2026-12-04) :
Faute de temps, le plan d'expériences de la p. 05 (83 essais, environ 24 h de machine) est réduit à ce qui tient en 4 h 30 rédaction comprise, dans cet ordre : E10 (S0, S1b, S2b), puis E11 série r01 (S1q, S4, S0, S2a, S2b, S2q, S1a, S1b), puis E13 série r01 (S3c, S6, S2k, S3t, S3t0, ou seulement S6 et S3t0 s'il reste moins d'une heure). Points de contrôle horaires et règles d'arrêt : `outils/mesure-docker/MODE-OPERATOIRE-AGENT.md`, partie « Plan réduit et horaires ».
Conséquences à écrire dans le rapport :
- un seul essai par scénario (deux pour S0, S1b et S2b) : pas de médiane ni de dispersion, les résultats sont des observations, pas des mesures répétées ;
- E12 n'est pas fait : les coupures de 30 min, HR (rattrapage d'une grosse file) et S1cq ne sont pas testés ;
- E11 est lancé sans attendre la relecture de Thimoté et Nathan ni le visa de l'encadrant, si la chaîne de mesure est bonne à l'issue de E10.

Conditions de passage à E11, adaptées : S0 à 100 % (hors octet nul), `predecoder.timestamp` identique pour toutes les lignes reçues, écart d'heure médian sous 1 s, pour S1b des pertes et un message `queue is full (1024)` dans le journal de l'agent. Le critère chrony est retiré (point 3).

Résultats bruts (fichiers dans results/) :
À venir (`results/<date>-protocole-v2-docker/`).

Observations :
À venir.

Interprétation :
À venir.

Prochaine étape :
Lancer E10 sur le banc Docker, puis vérifier les conditions de passage ci-dessus.
