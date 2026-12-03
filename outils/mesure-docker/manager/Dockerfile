# Manager Wazuh 4.14.11 pour le banc Docker (protocole v2 adapté, voir README.md).
# Il n'existe pas d'image officielle wazuh/wazuh-manager:4.14.11 (seulement 4.14.10 et 4.14.11-rc2 au 2026-12-03) :
# on installe le paquet officiel wazuh-manager 4.14.11-1 sur Ubuntu 24.04, comme dans la doc « Installing the Wazuh server ».
FROM ubuntu:24.04
ARG WAZUH_VERSION=4.14.11-1
ENV DEBIAN_FRONTEND=noninteractive TZ=UTC
RUN apt-get update && apt-get install -y --no-install-recommends gnupg curl ca-certificates apt-transport-https \
      openssh-server sudo procps iproute2 \
 && curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import \
 && chmod 644 /usr/share/keyrings/wazuh.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list \
 && apt-get update && apt-get install -y wazuh-manager=${WAZUH_VERSION} \
 && rm -f /etc/apt/sources.list.d/wazuh.list && rm -rf /var/lib/apt/lists/*
# Archivage de tous les événements (doc « Event logging ») ; pas de Filebeat ni d'indexeur : les mesures lisent archives.json
RUN sed -i 's#<logall_json>no</logall_json>#<logall_json>yes</logall_json>#' /var/ossec/etc/ossec.conf \
 && grep -q '<logall_json>yes</logall_json>' /var/ossec/etc/ossec.conf
# Accès du poste : ssh + sudo limité à banc-manager.sh, comme dans les VM
RUN useradd -m -s /bin/bash wazuh-user && passwd -l wazuh-user \
 && echo 'wazuh-user ALL=(root) NOPASSWD: /usr/local/sbin/banc-manager.sh' > /etc/sudoers.d/banc && chmod 0440 /etc/sudoers.d/banc \
 && mkdir -p /run/sshd && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
COPY mesure-vm/banc-manager.sh /usr/local/sbin/banc-manager.sh
COPY mesure-docker/manager/demarrage.sh /usr/local/sbin/demarrage.sh
RUN chmod 0755 /usr/local/sbin/banc-manager.sh /usr/local/sbin/demarrage.sh
CMD ["/usr/local/sbin/demarrage.sh"]
