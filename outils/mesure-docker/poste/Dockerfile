# Poste pour le banc Docker : Ubuntu 24.04 et agent Wazuh 4.14.11-1 (doc « Installing Wazuh agents on Linux »).
FROM ubuntu:24.04
ARG WAZUH_VERSION=4.14.11-1
ENV DEBIAN_FRONTEND=noninteractive TZ=UTC
RUN apt-get update && apt-get install -y --no-install-recommends gnupg curl ca-certificates apt-transport-https \
      python3 nftables openssh-client logrotate procps iproute2 iputils-ping \
 && curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import \
 && chmod 644 /usr/share/keyrings/wazuh.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list \
 && apt-get update && WAZUH_MANAGER="10.10.10.10" WAZUH_AGENT_NAME="poste-01" apt-get install -y wazuh-agent=${WAZUH_VERSION} \
 && rm -f /etc/apt/sources.list.d/wazuh.list && rm -rf /var/lib/apt/lists/*
COPY mesure-vm/ /root/banc/
RUN cp /root/banc/config/banc.conf.exemple /root/banc/banc.conf && chmod +x /root/banc/*.sh /root/banc/*.py
COPY mesure-docker/poste/demarrage.sh /usr/local/sbin/demarrage.sh
RUN chmod 0755 /usr/local/sbin/demarrage.sh
CMD ["/usr/local/sbin/demarrage.sh"]
