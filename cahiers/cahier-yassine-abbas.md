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
