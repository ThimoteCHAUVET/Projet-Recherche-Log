| Scénario | Description | Répét. | % reçues | Perdues | Prévues (modèle) | Perdues dans la fenêtre | Doublons | Altérées | Octet nul reçues | Détection (s) | Fenêtre effective (s) | Écart d'heure médian dans la fenêtre (s) | Écart d'heure max (s) | Rattrapage (s) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| S0 | Témoin, sans panne | 1 | 100 | 0 | 0 | 0 | 0 | 42 | 0 | - | 0 | - | 1.994 | - |
| S1a | Arrêt du manager 15 s (sous le seuil de la file) | 1 | 98.175 | 174 | 179 | 174 | 0 | 47 | 0 | 0.2 | 60.2 | 36.339 | 61.026 | 2.9 |
| S1b | Arrêt du manager 60 s (au-dessus du seuil) | 1 | 90.685 | 972 | 977 | 972 | 0 | 48 | 0 | 0.2 | 100.2 | 76.33 | 101.018 | 2.9 |
| S1q | Comme S1b, file du logcollector à 220000 | 1 | 100 | 0 | 0 | 0 | 0 | 52 | 0 | 0.3 | 100.3 | 52.952 | 101.005 | 4.9 |
| S2a | Réseau coupé 30 s (fin avant la détection attendue) | 1 | 100 | 0 | 1102 | 0 | 0 | 45 | 0 | 55.2 | 55.2 | 30.412 | 55.188 | 6.2 |
| S2b | Réseau coupé 60 s | 1 | 94.166 | 559 | 1190 | 539 | 0 | 45 | 0 | 59.6 | 60.6 | 17.481 | 33.605 | 1.4 |
| S2q | Comme S2b, file du logcollector à 220000 | 1 | 94.156 | 560 | 1192 | 540 | 0 | 45 | 0 | 59.7 | 60.7 | 22.498 | 38.626 | 6.4 |
| S4 | wazuh-analysisd suspendu 60 s, port 1514 ouvert | 1 | 100 | 0 | 1202 | 0 | 0 | 48 | 0 | 50 | 60.5 | 30.222 | 60.404 | 1 |

Valeurs : médiane sur les répétitions, [min ; max] quand elles diffèrent.
