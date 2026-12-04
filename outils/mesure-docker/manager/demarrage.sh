#!/bin/bash
# Démarrage du conteneur manager : clé du poste (volume partagé /cles), sshd, puis le manager Wazuh.
set -u
for _ in $(seq 120); do [[ -s /cles/banc_ed25519.pub ]] && break; sleep 1; done
install -d -m 700 -o wazuh-user -g wazuh-user /home/wazuh-user/.ssh
install -m 600 -o wazuh-user -g wazuh-user /cles/banc_ed25519.pub /home/wazuh-user/.ssh/authorized_keys
ssh-keygen -A >/dev/null
/usr/sbin/sshd
/var/ossec/bin/wazuh-control start
exec sleep infinity
