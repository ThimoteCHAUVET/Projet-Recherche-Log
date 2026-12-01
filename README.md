# Projet-research-log

Projet de recherche pour le module Durcissement des systèmes (4e année).

Équipe : Thimoté Chauvet, Yassine Abbas et Nathan Buonomo
Encadrant : William de Mallmann

## Le sujet

On étudie ce qui arrive aux logs d'un poste quand le SIEM est hors ligne. Est-ce que l'agent garde les logs en attendant que le serveur revienne ? Est-ce qu'on récupère tout ensuite, sans perte, sans doublons et avec la bonne heure ?

On travaille avec Wazuh : l'agent 4.14, et si possible le nouvel agent 5.0 pour comparer.

## Organisation du dépôt

- `fiche-projet.md` : notre fiche projet (séance 1)
- `etat-de-l-art.md` : nos notes de lecture
- `cahiers/` : un cahier de labo par personne (Thimoté, Yassine, Nathan)
- `results/` : les résultats bruts (on le crée à la première mesure)
- `outils/` : les scripts de mesure (`banc-preliminaire/` : étude préliminaire faite avec Claude le 2026-12-01)

## Nos règles

Pour les cahiers :
- les entrées sont écrites dans l'ordre, avec la date et un numéro de page
- on ne supprime rien : une erreur se barre avec `~~texte~~` et on explique juste en dessous
- on sépare ce qu'on observe et ce qu'on en pense
- on note les versions et les commandes exactes
- on garde les mesures ratées et les impasses
- chacun modifie seulement son propre cahier

Pour Git :
- au moins un commit par séance
- pas de force push, pas de rebase, pas d'amend
- un fichier de résultats n'est jamais modifié après coup, on calcule son sha256 avant de le traiter

Toutes les manips se font dans nos VM, sur un réseau isolé.

## Modèle d'entrée

```
## [p. 03] 2026-12-07 - Expérience E01 : coupure de 1 min

Objectif :
Hypothèse :
Protocole (version utilisée) :
Environnement (versions, commandes) :
Résultats bruts (fichiers dans results/) :
Observations :
Interprétation :
Prochaine étape :

Visa encadrant :            Date :
```

Pour une fiche de lecture : la référence, la question traitée, la méthode, le résultat principal, les limites, et ce qu'on en retient pour notre projet.

## Avancement

- [ ] S1 : état de l'art, fiche projet validée
- [ ] S2 : protocole v1 et mesures de référence
- [ ] S3 : protocole v2, répétitions, résultats consolidés
- [ ] S4 : analyse, conclusion et présentation
