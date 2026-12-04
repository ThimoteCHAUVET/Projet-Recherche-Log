#!/bin/bash
# Script d'aide installé sur la VM manager (OVA Wazuh 4.14.11) en /usr/local/sbin/banc-manager.sh,
# appelé par essai.sh via ssh + sudo. Il limite ce que le poste peut faire sur le manager.
#
# Installation (sur le manager, une fois) :
#   sudo install -m 0755 -o root -g root banc-manager.sh /usr/local/sbin/banc-manager.sh
#   echo 'wazuh-user ALL=(root) NOPASSWD: /usr/local/sbin/banc-manager.sh' | sudo tee /etc/sudoers.d/banc
#   sudo chmod 0440 /etc/sudoers.d/banc && sudo visudo -c
set -u
ARCH=/var/ossec/logs/archives/archives.json
cmd=${1:-}
# Sans systemd (banc Docker, voir outils/mesure-docker/) : wazuh-control, que l'unité systemd appelle aussi.
svc() {
  if [[ -d /run/systemd/system ]]; then systemctl "$1" wazuh-manager; return; fi
  case $1 in
    stop|start) /var/ossec/bin/wazuh-control "$1" >/dev/null ;;
    is-active)  if pgrep -x wazuh-remoted >/dev/null && pgrep -x wazuh-analysisd >/dev/null; then echo active; else echo inactive; fi ;;
  esac
}
case "$cmd" in
  stop)      date +%s.%N; svc stop; date +%s.%N ;;
  start)     date +%s.%N; svc start; date +%s.%N ;;
  is-active) svc is-active ;;
  sigstop)   date +%s.%N; pkill -STOP -x wazuh-analysisd; date +%s.%N ;;
  sigcont)   date +%s.%N; pkill -CONT -x wazuh-analysisd; date +%s.%N ;;
  count)     # nombre de lignes reçues pour un RUN
             [[ ${2:-} =~ ^[A-Za-z0-9._-]+$ ]] || { echo "RUN invalide" >&2; exit 2; }
             grep -cF "RUN=$2 " "$ARCH" || true ;;
  extract)   [[ ${2:-} =~ ^[A-Za-z0-9._-]+$ ]] || { echo "RUN invalide" >&2; exit 2; }
             grep -F "RUN=$2 " "$ARCH" || true ;;
  managerlog) # journal du manager depuis une ligne donnée
             [[ ${2:-} =~ ^[0-9]+$ ]] || { echo "numéro de ligne invalide" >&2; exit 2; }
             tail -n +"$2" /var/ossec/logs/ossec.log ;;
  managerlog-lines) wc -l < /var/ossec/logs/ossec.log ;;
  chrony)    chronyc tracking; chronyc sources -v ;;
  versions)
             echo "== manager"; hostname; date -u +%FT%T.%NZ
             cat /etc/os-release /etc/amazon-linux-release 2>/dev/null
             echo "noyau: $(uname -r) $(uname -v) $(uname -m)"
             rpm -q wazuh-manager wazuh-indexer wazuh-dashboard filebeat chrony 2>/dev/null
             dpkg-query -W wazuh-manager 2>/dev/null
             /var/ossec/bin/wazuh-control info 2>/dev/null
             echo "logall_json: $(grep -o '<logall_json>[a-z]*</logall_json>' /var/ossec/etc/ossec.conf)"
             grep -A1 '^ *archives:' /etc/filebeat/filebeat.yml 2>/dev/null
             sha256sum /var/ossec/etc/ossec.conf /var/ossec/etc/internal_options.conf /var/ossec/etc/local_internal_options.conf 2>/dev/null
             free -m; nproc; df -h /var/ossec ;;
  *) echo "usage: $0 stop|start|is-active|sigstop|sigcont|count RUN|extract RUN|managerlog N|managerlog-lines|chrony|versions" >&2; exit 2 ;;
esac
