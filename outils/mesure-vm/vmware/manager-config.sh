#!/bin/bash
# Configuration de la VM manager (OVA Wazuh 4.14.11) sous VMware : partie 1 du mode d'emploi.
# Copié dans /tmp et lancé en root par poste-install.sh (ssh + sudo). Idempotent.
set -uo pipefail
echo "===== $(date -u +%FT%TZ) manager-config.sh sur $(hostname)"

timedatectl set-timezone UTC

# Carte du banc : celle qui ne porte pas la route par défaut
NAT_IF=$(ip -4 route show default | awk '{print $5; exit}')
BANC_IF=$(ls /sys/class/net | grep -v -e '^lo$' -e "^${NAT_IF}$" | head -1)
echo "NAT_IF=$NAT_IF BANC_IF=$BANC_IF"
[[ -n $BANC_IF ]] || { echo "ECHEC: pas de deuxième carte"; exit 1; }
cat > /etc/systemd/network/20-banc.network <<EOF
[Match]
Name=$BANC_IF
[Network]
Address=10.10.10.10/24
EOF
systemctl restart systemd-networkd; sleep 3; ip -br addr

# Archivage de tous les événements (doc « Event logging »)
sed -i 's#<logall_json>no</logall_json>#<logall_json>yes</logall_json>#' /var/ossec/etc/ossec.conf
sed -i '/^ *archives:/{n;s/enabled: *false/enabled: true/}' /etc/filebeat/filebeat.yml
grep -o '<logall_json>[a-z]*</logall_json>' /var/ossec/etc/ossec.conf
grep -A1 '^ *archives:' /etc/filebeat/filebeat.yml
systemctl restart wazuh-manager filebeat

# Horloge de référence du banc
if ! grep -q '^# banc' /etc/chrony.conf; then
  cat >> /etc/chrony.conf <<'EOF'
# banc : le manager sert d'horloge de référence au poste
local stratum 10
allow 10.10.10.0/24
EOF
fi
systemctl restart chronyd && chronyc tracking
# VMware Tools (s'ils sont installés) ne doivent pas recaler l'heure
command -v vmware-toolbox-cmd >/dev/null && vmware-toolbox-cmd timesync disable

# Script d'aide appelé par le poste
install -m 0755 -o root -g root /tmp/banc-manager.sh /usr/local/sbin/banc-manager.sh
echo 'wazuh-user ALL=(root) NOPASSWD: /usr/local/sbin/banc-manager.sh' > /etc/sudoers.d/banc
chmod 0440 /etc/sudoers.d/banc && visudo -c
/usr/local/sbin/banc-manager.sh is-active
echo "===== manager-config.sh terminé"
