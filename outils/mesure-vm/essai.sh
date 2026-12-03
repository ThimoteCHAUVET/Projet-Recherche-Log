#!/bin/bash
# Lance UN essai du protocole v2 sur la VM poste (en root), du début à la collecte des résultats.
#
# Usage : essai.sh SCENARIO NUMERO_EXPERIENCE REPETITION
#   ex.   essai.sh S1b E05 3      -> RUN = E05-S1b-r03, résultats dans $RESULTS_DIR/E05-S1b-r03/
#
# Prérequis : /root/banc/ contient ce dossier (gen.py, scenarios.tsv, config/) et banc.conf,
# la clé ssh vers le manager fonctionne, et banc-manager.sh est installé sur le manager.
set -euo pipefail

BANC=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=/dev/null
source "$BANC/banc.conf"

SC=${1:?scenario}; EXP=${2:?numero experience}; REP=${3:?repetition}
RUN=$(printf '%s-%s-r%02d' "$EXP" "$SC" "$REP")
OUT=$RESULTS_DIR/$RUN
[[ -e $OUT ]] && { echo "$OUT existe déjà : on n'écrase jamais un essai" >&2; exit 1; }

LINE=$(awk -F'\t' -v s="$SC" '$1==s' "$BANC/scenarios.tsv")
[[ -n $LINE ]] || { echo "scénario $SC inconnu" >&2; exit 1; }
IFS=$'\t' read -r _ PANNE DUREE ACTION QUEUE NOTIFY RECONNECT OFE DESC <<<"$LINE"

mkdir -p "$OUT"
T=$OUT/temps.env
now() { date +%s.%N; }
mark() { echo "$1=$(now)" >> "$T"; }
mgr() { ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 "$MANAGER_SSH" sudo -n /usr/local/sbin/banc-manager.sh "$@"; }
log() { echo "[$(date -u +%T)] $*" | tee -a "$OUT/deroule.log"; }
# Sans systemd (banc Docker, voir outils/mesure-docker/) : wazuh-control, que l'unité systemd appelle aussi.
agent() { if [[ -d /run/systemd/system ]]; then systemctl "$1" wazuh-agent; else /var/ossec/bin/wazuh-control "$1" >/dev/null; fi; }

# Remise en état garantie, même si l'essai s'interrompt
cleanup() {
  nft delete table inet banc 2>/dev/null || true
  mgr sigcont >/dev/null 2>&1 || true
  [[ $(mgr is-active 2>/dev/null) == active ]] || mgr start >/dev/null 2>&1 || true
  [[ -n ${GEN_PID:-} ]] && kill "$GEN_PID" 2>/dev/null || true
  [[ -n ${SUIVI_PID:-} ]] && kill "$SUIVI_PID" 2>/dev/null || true
}
trap cleanup EXIT

{
  echo "RUN=$RUN"; echo "SCENARIO=$SC"; echo "PANNE=$PANNE"; echo "DUREE=$DUREE"; echo "ACTION=$ACTION"
  echo "QUEUE=$QUEUE"; echo "NOTIFY=$NOTIFY"; echo "RECONNECT=$RECONNECT"; echo "OFE=$OFE"
  echo "RATE=$RATE"; echo "WARMUP=$WARMUP"; echo "POST=$POST"; echo "DESCRIPTION=\"$DESC\""
  echo "TZ_POSTE=$(date +%z)"
} > "$T"

log "== $RUN : $DESC"

# 1. État initial : versions, horloges, journaux
"$BANC/versions.sh" > "$OUT/versions-poste.txt" 2>&1 || true
mgr versions > "$OUT/versions-manager.txt" 2>&1 || true
chronyc tracking > "$OUT/chrony-poste-avant.txt" 2>&1 || true
mgr chrony > "$OUT/chrony-manager-avant.txt" 2>&1 || true
[[ $(mgr is-active) == active ]] || { log "manager inactif au départ, essai annulé"; exit 1; }
MGR_L0=$(mgr managerlog-lines | tr -d ' ')

# 2. Remise à zéro de l'agent avec la configuration du scénario
log "remise à zéro de l'agent (queue=$QUEUE notify=$NOTIFY reconnect=$RECONNECT only-future-events=$OFE)"
agent stop
sed -e "s/@MANAGER_IP@/$MANAGER_IP/" -e "s/@NOTIFY@/$NOTIFY/" -e "s/@RECONNECT@/$RECONNECT/" -e "s/@OFE@/$OFE/" \
  "$BANC/config/ossec-agent.conf.template" > /var/ossec/etc/ossec.conf
sed -e "s/@QUEUE@/$QUEUE/" "$BANC/config/local_internal_options.conf.template" > /var/ossec/etc/local_internal_options.conf
chown root:wazuh /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf
chmod 0640 /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf
rm -f /var/ossec/queue/logcollector/file_status.json
mkdir -p "$(dirname "$GEN_LOG")"; rm -f "$GEN_LOG" "$GEN_LOG".*; : > "$GEN_LOG"
cp /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf "$OUT/"
AG_L0=$(wc -l < /var/ossec/logs/ossec.log)
# Le journal de l'agent n'est daté qu'à la seconde : on horodate chaque nouvelle ligne à la nanoseconde
# au moment où elle apparaît (suivi_journal.py, format : "<epoch> <ligne d'origine>").
python3 "$BANC/suivi_journal.py" /var/ossec/logs/ossec.log "$OUT/ossec-agent-horodate.log" &
SUIVI_PID=$!
mark T_AGENT_START
agent start
for _ in $(seq 60); do
  tail -n +"$((AG_L0 + 1))" /var/ossec/logs/ossec.log | grep -q '(4102)' && break
  sleep 1
done
tail -n +"$((AG_L0 + 1))" /var/ossec/logs/ossec.log | grep -q '(4102)' || { log "agent non connecté après 60 s, essai annulé"; exit 1; }
mark T_AGENT_CONNECTED
sleep 5

# 3. Génération normale
python3 "$BANC/gen.py" --run "$RUN" --rate "$RATE" --out "$GEN_LOG" --sent "$OUT/sent.csv" 2>>"$OUT/deroule.log" &
GEN_PID=$!
mark T_GEN_START
log "générateur lancé (pid $GEN_PID, $RATE lignes/s), $WARMUP s de fonctionnement normal"
sleep "$WARMUP"

# 4. Panne
panne_debut() {
  case $PANNE in
    none) ;;
    stop) mgr stop > "$OUT/mgr-stop.txt" ;;
    sigstop) mgr sigstop > "$OUT/mgr-sigstop.txt" ;;
    drop)
      nft add table inet banc
      nft add chain inet banc out '{ type filter hook output priority 0; policy accept; }'
      nft add chain inet banc in '{ type filter hook input priority 0; policy accept; }'
      nft add rule inet banc out ip daddr "$MANAGER_IP" tcp dport 1514 drop
      nft add rule inet banc in ip saddr "$MANAGER_IP" tcp sport 1514 drop
      nft list table inet banc > "$OUT/nft-regles.txt" ;;
  esac
}
panne_fin() {
  case $PANNE in
    none) ;;
    stop) mgr start > "$OUT/mgr-start.txt" ;;
    sigstop) mgr sigcont > "$OUT/mgr-sigcont.txt" ;;
    drop) nft delete table inet banc ;;
  esac
}
action_mi_panne() {
  case $ACTION in
    none) ;;
    rot-create) mv "$GEN_LOG" "$GEN_LOG.1"; kill -HUP "$GEN_PID" ;;
    rot-copytruncate) cp "$GEN_LOG" "$GEN_LOG.1"; : > "$GEN_LOG" ;;
    restart-agent) agent restart ;;
  esac
}

log "panne : $PANNE pendant $DUREE s, action à mi-panne : $ACTION"
mark T0
panne_debut
mark T0_FIN_COMMANDE
if [[ $ACTION != none ]]; then
  sleep $((DUREE / 2))
  mark T_ACTION
  action_mi_panne
  mark T_ACTION_FIN
  sleep $((DUREE - DUREE / 2))
else
  sleep "$DUREE"
fi
mark T1
panne_fin
mark T1_FIN_COMMANDE
log "fin de panne, $POST s de génération normale"

# 5. Suite normale puis arrêt du générateur
sleep "$POST"
kill -TERM "$GEN_PID"; wait "$GEN_PID" || true; GEN_PID=
mark T_GEN_STOP

# 6. Attente de la fin de la remontée
log "attente de la remontée (calme de $DRAIN_QUIET s, au plus $DRAIN_MAX s)"
prev=-1; calme=0; debut=$(date +%s)
while :; do
  n=$(mgr count "$RUN" | tr -d ' ')
  if [[ $n == "$prev" ]]; then calme=$((calme + 15)); else calme=0; prev=$n; fi
  (( calme >= DRAIN_QUIET )) && break
  (( $(date +%s) - debut >= DRAIN_MAX )) && { log "attente maximale atteinte"; break; }
  sleep 15
done
mark T_DRAIN_FIN
log "$prev lignes reçues pour $RUN"

# 7. Collecte
mgr extract "$RUN" > "$OUT/archives.jsonl"
mgr managerlog "$((MGR_L0 + 1))" > "$OUT/ossec-manager.log" 2>&1 || true
tail -n +"$((AG_L0 + 1))" /var/ossec/logs/ossec.log > "$OUT/ossec-agent.log"
kill "$SUIVI_PID" 2>/dev/null || true; wait "$SUIVI_PID" 2>/dev/null || true; SUIVI_PID=
cp /var/ossec/queue/logcollector/file_status.json "$OUT/" 2>/dev/null || true
ls -l --time-style=full-iso "$(dirname "$GEN_LOG")" > "$OUT/fichiers-gen.txt"
chronyc tracking > "$OUT/chrony-poste-apres.txt" 2>&1 || true
mgr chrony > "$OUT/chrony-manager-apres.txt" 2>&1 || true
(cd "$OUT" && sha256sum -- * > SHA256SUMS)
# À partir d'ici, plus rien n'est écrit dans les fichiers bruts (deroule.log compris).
echo "résultats bruts dans $OUT (SHA256SUMS calculé, ne plus modifier ces fichiers)"

# 8. Analyse (écrit dans un sous-dossier, les fichiers bruts ne sont pas touchés)
python3 "$BANC/analyse.py" "$OUT" || echo "analyse en échec, à relancer à la main : python3 $BANC/analyse.py $OUT"
