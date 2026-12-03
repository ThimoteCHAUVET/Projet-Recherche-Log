#!/bin/bash
# Démarrage du conteneur poste : clé ssh vers le manager, déposée dans le volume partagé /cles.
set -u
install -d -m 700 /root/.ssh
[[ -f /root/.ssh/banc_ed25519 ]] || ssh-keygen -t ed25519 -f /root/.ssh/banc_ed25519 -N '' -q
cp /root/.ssh/banc_ed25519.pub /cles/banc_ed25519.pub
printf 'Host 10.10.10.10\n  StrictHostKeyChecking accept-new\n' > /root/.ssh/config
exec sleep infinity
