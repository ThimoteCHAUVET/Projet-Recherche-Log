#!/bin/bash
# Lance une série du protocole v2 sur le banc Docker, de la construction des images à la copie des résultats.
# Équivalent de banc-docker.ps1, pour un shell Linux ou WSL avec Docker (Docker Desktop + intégration WSL).
#
# Usage : lancer-serie.sh [EXPERIENCE] [REPETITION] [SCENARIO ...]     (par défaut : E10 1 S0 S1b S2b)
#   ex.   lancer-serie.sh E11 1 S1q S4 S0 S2a S2b S2q S1a S1b
# Résultats : $RESULTATS/<EXP>-rNN/ (par défaut $HOME/banc-resultats).
# Avant chaque série, les conteneurs et le volume de clés sont recréés à partir des images
# (équivalent de la restauration des instantanés base-v2 dans les VM).
set -uo pipefail
ICI=$(cd "$(dirname "$0")" && pwd)
DEPOT=$(cd "$ICI/../.." && pwd)
EXP=${1:-E10}; REP=${2:-1}; shift 2 2>/dev/null || shift $#
SCENARIOS=("$@"); [[ ${#SCENARIOS[@]} -gt 0 ]] || SCENARIOS=(S0 S1b S2b)
SERIE=$(printf '%s-r%02d' "$EXP" "$REP")
RESULTATS=${RESULTATS:-$HOME/banc-resultats}
DEST=$RESULTATS/$SERIE
JOURNAL=$RESULTATS/journal-$SERIE.txt
mkdir -p "$RESULTATS"
[[ -e $DEST ]] && { echo "$DEST existe déjà : on n'écrase jamais une série" >&2; exit 1; }
log() { echo "[$(date -u +%FT%TZ)] $*" | tee -a "$JOURNAL"; }
mgr() { docker exec banc-poste ssh -i /root/.ssh/banc_ed25519 -o BatchMode=yes -o ConnectTimeout=5 wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh "$@"; }
cd "$ICI" || exit 1

log "===== série $SERIE : ${SCENARIOS[*]}"
log "docker : $(docker version --format '{{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' 2>&1)"
log "noyau des conteneurs : $(docker info --format '{{.KernelVersion}}' 2>&1)"
log "hôte : $(uname -a)"
[[ -r /proc/version ]] && log "WSL : $(cat /proc/version)"
log "dépôt : $(git -C "$DEPOT" log -1 --format='%H %s' 2>&1)"
log "état git : $(git -C "$DEPOT" status --porcelain | wc -l) fichier(s) modifié(s) non commité(s)"

log "construction des images (paquets wazuh 4.14.11-1)"
docker compose build >> "$JOURNAL" 2>&1 || { log "ECHEC : construction des images"; exit 1; }
for i in manager poste; do log "image banc/$i : $(docker image inspect --format '{{.Id}}' "banc/$i:4.14.11-1")"; done

log "recréation des conteneurs"
docker compose down -v >> "$JOURNAL" 2>&1
docker compose up -d >> "$JOURNAL" 2>&1 || { log "ECHEC : démarrage des conteneurs"; exit 1; }

log "attente du manager et de l'accès ssh depuis le poste"
ok=0
for _ in $(seq 60); do
  [[ $(mgr is-active 2>>"$JOURNAL") == active* ]] && { ok=1; break; }
  sleep 5
done
(( ok )) || { log "ECHEC : manager inactif ou ssh refusé"; docker logs banc-manager >> "$JOURNAL" 2>&1; exit 1; }
log "manager actif, 60 s d'attente avant la série"
sleep 60

mkdir -p "$DEST"
docker exec banc-poste /root/banc/versions.sh > "$DEST/versions-poste.txt" 2>&1
mgr versions > "$DEST/versions-manager.txt" 2>&1

log "série lancée : ne plus utiliser le PC jusqu'à la fin"
docker exec banc-poste /root/banc/serie.sh "$EXP" "$REP" "${SCENARIOS[@]}" 2>&1 | tee -a "$DEST/serie.txt"
log "série terminée"

docker cp banc-poste:/root/mesures/. "$DEST/" >> "$JOURNAL" 2>&1
docker exec banc-manager tar czf /tmp/archives-manager.tgz -C /var/ossec/logs archives ossec.log >> "$JOURNAL" 2>&1
docker cp banc-manager:/tmp/archives-manager.tgz "$DEST/archives-manager-complet.tgz" >> "$JOURNAL" 2>&1
cp "$JOURNAL" "$DEST/"
log "résultats copiés dans $DEST"
for d in "$DEST"/*/; do
  [[ -f $d/SHA256SUMS ]] && (cd "$d" && sha256sum -c --quiet SHA256SUMS && log "intégrité OK : $(basename "$d")" || log "INTÉGRITÉ EN ÉCHEC : $(basename "$d")")
done
log "===== fin"
