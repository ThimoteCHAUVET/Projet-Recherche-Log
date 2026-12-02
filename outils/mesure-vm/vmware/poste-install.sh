#!/bin/bash
# Configuration de la VM poste-01 sous VMware (adaptation du mode d'emploi, parties 2 et 3).
# Lancé en root par banc-vmware.ps1 (vmrun runProgramInGuest) après l'installation automatique d'Ubuntu.
# Idempotent : on peut le relancer. Journal : /root/poste-install.log
#
# Usage : poste-install.sh MOT_DE_PASSE_MANAGER_ACTUEL NOUVEAU_MOT_DE_PASSE_MANAGER
set -uo pipefail
exec >>/root/poste-install.log 2>&1
echo "===== $(date -u +%FT%TZ) poste-install.sh"
OLD_PW=${1:?mot de passe actuel de wazuh-user}; NEW_PW=${2:?nouveau mot de passe de wazuh-user}
DEPOT=/root/depot
BRANCHE=cahier-yassine-p01-p03
etape() { echo; echo "----- $(date -u +%T) $*"; }
die() { echo "ECHEC: $*"; echo "ECHEC: $*" > /root/poste-install.etat; exit 1; }
echo "EN_COURS" > /root/poste-install.etat

etape "fuseau, mises à jour automatiques, synchro d'heure VMware Tools"
timedatectl set-timezone UTC
systemctl disable --now unattended-upgrades.service apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
vmware-toolbox-cmd timesync disable 2>/dev/null || true
vmware-toolbox-cmd timesync status 2>/dev/null || true
uname -r

etape "réseau : carte NAT (route par défaut) et carte du banc"
NAT_IF=$(ip -4 route show default | awk '{print $5; exit}')
BANC_IF=$(ls /sys/class/net | grep -v -e '^lo$' -e "^${NAT_IF}$" | head -1)
echo "NAT_IF=$NAT_IF BANC_IF=$BANC_IF"
[[ -n $NAT_IF && -n $BANC_IF ]] || die "cartes réseau introuvables"
rm -f /etc/netplan/50-cloud-init.yaml
echo 'network: {config: disabled}' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
cat > /etc/netplan/60-banc.yaml <<EOF
network:
  version: 2
  ethernets:
    $NAT_IF:
      dhcp4: true
      optional: true
    $BANC_IF:
      addresses: [10.10.10.20/24]
EOF
chmod 600 /etc/netplan/60-banc.yaml && netplan apply && sleep 5 && ip -br addr

etape "dépôt (branche $BRANCHE)"
if [[ -d $DEPOT/.git ]]; then git -C "$DEPOT" pull --ff-only; else git clone -b "$BRANCHE" https://github.com/ThimoteCHAUVET/Projet-Recherche-Log "$DEPOT"; fi || die "clone du dépôt"
git -C "$DEPOT" log -1 --format='commit %H'

etape "paquets (doc Installing Wazuh agents on Linux, version fixée)"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y gnupg apt-transport-https curl chrony nftables python3 openssh-client logrotate sshpass tmux || die "paquets"
if ! dpkg -s wazuh-agent >/dev/null 2>&1; then
  curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import && chmod 644 /usr/share/keyrings/wazuh.gpg
  echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list
  apt-get update
  apt-cache policy wazuh-agent | head -5
  WAZUH_MANAGER="10.10.10.10" WAZUH_AGENT_NAME="poste-01" apt-get install -y wazuh-agent=4.14.11-1 || die "wazuh-agent 4.14.11-1"
  echo "wazuh-agent hold" | dpkg --set-selections
  sed -i "s/^deb /#deb /" /etc/apt/sources.list.d/wazuh.list && apt-get update
fi
systemctl stop wazuh-agent 2>/dev/null || true

etape "le banc dans /root/banc"
mkdir -p /root/banc
cp -r "$DEPOT"/outils/mesure-vm/* /root/banc/
[[ -f /root/banc/banc.conf ]] || cp /root/banc/config/banc.conf.exemple /root/banc/banc.conf
chmod +x /root/banc/*.sh /root/banc/*.py /root/banc/vmware/*.sh
[[ -f /root/.ssh/banc_ed25519 ]] || { mkdir -p /root/.ssh && chmod 700 /root/.ssh && ssh-keygen -t ed25519 -f /root/.ssh/banc_ed25519 -N '' -q; }

etape "recherche du manager sur le réseau NAT"
NAT_NET=$(ip -4 -o addr show "$NAT_IF" | awk '{print $4}' | head -1)
MOI=${NAT_NET%/*}; PREFIXE=${MOI%.*}
MGR_NAT=""
for pw in "$NEW_PW" "$OLD_PW"; do
  for i in $(seq 3 254); do
    ip_c="$PREFIXE.$i"; [[ $ip_c == "$MOI" ]] && continue
    timeout 0.3 bash -c "</dev/tcp/$ip_c/22" 2>/dev/null || continue
    if [[ $(sshpass -p "$pw" ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o PreferredAuthentications=password -o PubkeyAuthentication=no "wazuh-user@$ip_c" 'test -d /var/ossec && echo OK' 2>/dev/null) == OK ]]; then
      MGR_NAT=$ip_c; MGR_PW=$pw; break 2
    fi
  done
done
[[ -n $MGR_NAT ]] || die "manager introuvable sur $PREFIXE.0/24 (VM démarrée ? ssh actif ?)"
echo "manager trouvé : $MGR_NAT"

etape "configuration du manager (partie 1 du mode d'emploi, via ssh)"
SSHP=(sshpass -p "$MGR_PW" ssh -o StrictHostKeyChecking=accept-new "wazuh-user@$MGR_NAT")
sshpass -p "$MGR_PW" scp -o StrictHostKeyChecking=accept-new /root/banc/banc-manager.sh /root/banc/vmware/manager-config.sh "wazuh-user@$MGR_NAT:/tmp/" || die "copie vers le manager"
sshpass -p "$MGR_PW" ssh-copy-id -o StrictHostKeyChecking=accept-new -i /root/.ssh/banc_ed25519.pub "wazuh-user@$MGR_NAT" || die "ssh-copy-id"
"${SSHP[@]}" "printf '%s\n' '$MGR_PW' | sudo -S -p '' bash /tmp/manager-config.sh" || die "manager-config.sh"
if [[ $MGR_PW != "$NEW_PW" ]]; then
  "${SSHP[@]}" "printf '%s\n%s\n' '$MGR_PW' 'wazuh-user:$NEW_PW' | sudo -S -p '' chpasswd" && echo "mot de passe de wazuh-user changé" || die "changement du mot de passe"
fi

etape "lien du banc"
for _ in $(seq 30); do ping -c1 -W1 10.10.10.10 >/dev/null && break; sleep 2; done
ping -c 3 10.10.10.10 || die "10.10.10.10 injoignable sur $BANC_IF"
ssh -i /root/.ssh/banc_ed25519 -o StrictHostKeyChecking=accept-new -o BatchMode=yes wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh is-active || die "banc-manager.sh via 10.10.10.10"

etape "horloge (le poste se cale sur le manager)"
sed -i -e 's/^pool /#pool /' -e 's/^sourcedir /#sourcedir /' /etc/chrony/chrony.conf
grep -q '^server 10.10.10.10' /etc/chrony/chrony.conf || echo 'server 10.10.10.10 iburst minpoll 4 maxpoll 6' >> /etc/chrony/chrony.conf
systemctl restart chrony && sleep 60 && chronyc tracking && chronyc sources -v

etape "agent : enrôlement et premier démarrage"
systemctl daemon-reload && systemctl enable --now wazuh-agent
for _ in $(seq 60); do grep -q '(4102)' /var/ossec/logs/ossec.log && break; sleep 2; done
grep -E '\(4102\)|ERROR' /var/ossec/logs/ossec.log | tail
grep -q '(4102)' /var/ossec/logs/ossec.log || die "agent non connecté"

etape "versions"
/root/banc/versions.sh > /root/versions-poste.txt 2>&1
ssh -i /root/.ssh/banc_ed25519 -o BatchMode=yes wazuh-user@10.10.10.10 sudo -n /usr/local/sbin/banc-manager.sh versions > /root/versions-manager.txt 2>&1
cat /root/versions-poste.txt /root/versions-manager.txt
echo "OK" > /root/poste-install.etat
echo "===== $(date -u +%FT%TZ) poste-install.sh terminé"
