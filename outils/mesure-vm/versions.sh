#!/bin/bash
# Relevé des versions sur la VM poste (appelé par essai.sh, ou à la main au début d'une série).
echo "== poste"; hostname; date -u +%FT%T.%NZ
cat /etc/os-release
echo "noyau: $(uname -r) $(uname -v) $(uname -m)"
echo "paquets noyau retenus (hold): $(apt-mark showhold | tr '\n' ' ')"
dpkg-query -W -f='${Package} ${Version}\n' wazuh-agent linux-image-generic "linux-image-$(uname -r)" python3 nftables chrony logrotate openssh-client 2>/dev/null
/var/ossec/bin/wazuh-control info 2>/dev/null
python3 --version
nft --version
timedatectl show -p Timezone -p NTPSynchronized 2>/dev/null
sha256sum /var/ossec/etc/ossec.conf /var/ossec/etc/local_internal_options.conf /var/ossec/etc/internal_options.conf 2>/dev/null
free -m; nproc
