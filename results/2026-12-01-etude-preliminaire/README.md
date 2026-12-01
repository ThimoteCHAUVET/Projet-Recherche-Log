# Résultats : étude préliminaire du 1er décembre 2026

Ces résultats ont été produits par Claude (assistant IA d'Anthropic) à la demande de Thimoté Chauvet, avec le banc `outils/banc-preliminaire/`. Ils ne viennent **pas** de nos VM et n'utilisent **pas** un vrai manager Wazuh. Le contexte, les hypothèses et l'interprétation sont dans `cahiers/cahier-thimote-chauvet.md`, p. 01 à 07.

## Contenu

- `brut/` : une archive par essai.
  - Essais 4.14 : `events.tsv` (lignes reçues par le faux manager, avec l'heure de réception), `control.tsv` (connexions et messages de contrôle), `times` (début et fin de panne), `agent-ossec.log`, `ossec.conf` et `local_internal_options.conf` de l'agent.
  - Essais 5.0 : `events.tsv`, `drv.log` (journal du pilote et du module), `mock.log` et `times`.
- `syntheses/` : la sortie de `analyze.py` pour chaque essai, avec un extrait du journal de l'agent.
- `SHA256SUMS` : empreintes de tous les fichiers.

**Écart à nos règles :** le sha256 a été calculé à l'import dans le dépôt, le 2026-12-01. C'est **après** la production des synthèses, alors que nos règles demandent de le calculer avant tout traitement. Les fichiers bruts n'ont pas été modifiés.

## Correspondance des noms

| Archive / synthèse | Agent | Panne | Durée | Débit | Option |
|---|---|---|---|---|---|
| s1 | 4.14 | arrêt du service | 60 s | 10/s | |
| s2 | 4.14 | arrêt du service | 60 s | 50/s | |
| s3 | 4.14 | arrêt du service | 60 s | 50/s | `client_buffer` queue_size=100000 |
| s4 | 4.14 | arrêt du service | 60 s | 50/s | `logcollector.queue_size=220000` |
| b1 | 4.14 | réseau coupé (DROP) | 60 s | 10/s | |
| b2 | 4.14 | réseau coupé | 60 s | 50/s | |
| b3 | 4.14 | réseau coupé | 60 s | 10/s | `logcollector.queue_size=220000` |
| b4 | 4.14 | réseau coupé | 60 s | 10/s | notify_time 5, time-reconnect 15 |
| k1 | 4.14 | port ouvert, événements jetés (sink) | 60 s | 10/s | |
| st1 | 4.14 | port ouvert, socket plus lue (stall) | 60 s | 10/s | |
| r0c / r0t | 4.14 | aucune | | 10/s | rotation create / copytruncate |
| r1 / r2 | 4.14 | arrêt du service | 60 s | 10/s | rotation create / copytruncate |
| L30stop / L30bh | 4.14 | arrêt / réseau coupé | 1800 s | 10/s | |
| a1 / a2 | 5.0 | arrêt du service | 60 s | 10/s / 50/s | |
| c1 / c2 | 5.0 | réseau coupé | 60 s | 10/s / 50/s | |
| e1 | 5.0 | réponse 503 | 60 s | 10/s | |
| e2 | 5.0 | réponse 503 | 300 s | 200/s | |
| f1 | 5.0 | réponse 202 puis événements jetés | 60 s | 10/s | |
| d1 | 5.0 | manager lent (12 s) | 60 s | 10/s | |
| g1 / g2 | 5.0 | arrêt / réseau coupé | 300 s | 10/s | |
| L50stop | 5.0 | arrêt du service | 1800 s | 10/s | |

Chaque essai a été fait **une seule fois**. Il n'y a pas de répétitions.
