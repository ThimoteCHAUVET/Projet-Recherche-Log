#!/bin/bash
# Enchaîne les essais d'une série dans l'ordre donné (ordre tiré au sort, voir le protocole v2).
#
# Usage : serie.sh EXPERIENCE REPETITION SCENARIO [SCENARIO ...]
#   ex.   serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b
#
# Le fichier d'archives du manager tourne à minuit (UTC) : un essai ne doit pas chevaucher minuit,
# sinon une partie des lignes reçues part dans l'archive de la veille. Avant chaque essai, le script
# attend 00:05 UTC si l'essai risque de déborder.
set -uo pipefail
BANC=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=/dev/null
source "$BANC/banc.conf"
EXP=${1:?experience}; REP=${2:?repetition}; shift 2
JOURNAL=$RESULTS_DIR/serie-$EXP-r$(printf %02d "$REP").log
mkdir -p "$RESULTS_DIR"

for SC in "$@"; do
  DUREE=$(awk -F'\t' -v s="$SC" '$1==s {print $3}' "$BANC/scenarios.tsv")
  [[ -n $DUREE ]] || { echo "scénario $SC inconnu" | tee -a "$JOURNAL"; continue; }
  besoin=$(( WARMUP + DUREE + POST + DRAIN_MAX + 300 ))
  reste=$(( 86400 - $(date -u +%s) % 86400 ))
  if (( reste < besoin )); then
    echo "[$(date -u +%T)] $SC risque de chevaucher minuit UTC : attente jusqu'à 00:05" | tee -a "$JOURNAL"
    sleep $(( reste + 300 ))
  fi
  echo "[$(date -u +%T)] début $EXP $SC r$REP" | tee -a "$JOURNAL"
  if "$BANC/essai.sh" "$SC" "$EXP" "$REP" >> "$JOURNAL" 2>&1; then
    echo "[$(date -u +%T)] fin $EXP $SC r$REP : OK" | tee -a "$JOURNAL"
  else
    echo "[$(date -u +%T)] fin $EXP $SC r$REP : ÉCHEC (à noter dans le cahier et à refaire)" | tee -a "$JOURNAL"
  fi
  sleep 30
done
