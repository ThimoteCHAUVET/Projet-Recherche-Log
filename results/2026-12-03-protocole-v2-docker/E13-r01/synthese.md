| Scénario | Description | Répét. | % reçues | Perdues | Prévues (modèle) | Perdues dans la fenêtre | Doublons | Altérées | Octet nul reçues | Détection (s) | Fenêtre effective (s) | Écart d'heure médian dans la fenêtre (s) | Écart d'heure max (s) | Rattrapage (s) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| S2k | Comme S2b, keep-alive court (notify 5 s, reconnexion 15 s) | 1 | 93.425 | 630 | 647 | 610 | 0 | 44 | 0 | 15 | 83.7 | 46.475 | 71.919 | 3.5 |
| S3c | Arrêt 15 s + rotation en mode create à mi-panne | 1 | 98.161 | 175 | 180 | 175 | 0 | 47 | 0 | 0.3 | 60.3 | 36.309 | 60.997 | 2.8 |
| S3t | Arrêt 15 s + rotation en mode copytruncate à mi-panne | 1 | 99.716 | 27 | 179 | 27 | 0 | 47 | 0 | 0.2 | 60.2 | 32.814 | 61.025 | 5.8 |
| S3t0 | Témoin copytruncate sans panne (rotation à 30 s) | 1 | 99.791 | 20 | 0 | 0 | 0 | 47 | 0 | - | 0 | - | 34.969 | - |
| S6 | Arrêt 15 s + redémarrage de l'agent à mi-panne | 1 | 92.342 | 784 | 723 | 723 | 0 | 47 | 0 | 0.2 | 87.5 | 31.935 | 56.5 | 6.1 |

Valeurs : médiane sur les répétitions, [min ; max] quand elles diffèrent.
