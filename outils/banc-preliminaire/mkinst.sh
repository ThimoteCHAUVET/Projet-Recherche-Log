#!/bin/bash
# usage: mkinst.sh NAME PORT LOGFILE [extra_client_xml]
set -e
N=$1; P=$2; LOG=$3
H=/opt/$N
rm -rf $H; mkdir -p $H/{bin,etc/shared,logs,queue/{sockets,logcollector,rids,diff,alerts,syscollector,fim/db,sca},var/{run,incoming,upgrade,wodles},tmp,active-response/bin,wodles,lib}
cp /home/claude/build414/wazuh-agentd /home/claude/build414/wazuh-logcollector $H/bin/
cp /home/claude/w414/etc/internal_options.conf $H/etc/
cat > $H/etc/local_internal_options.conf <<EOT
agent.debug=1
logcollector.debug=1
${EXTRA_LIO}
EOT
echo "001 agent1 any 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" > $H/etc/client.keys
cat > $H/etc/ossec.conf <<EOT
<ossec_config>
  <client>
    <server>
      <address>127.0.0.1</address>
      <port>$P</port>
      <protocol>tcp</protocol>
    </server>
    <notify_time>${NT:-20}</notify_time>
    <time-reconnect>${TR:-60}</time-reconnect>
    <auto_restart>no</auto_restart>
    <crypto_method>aes</crypto_method>
    <enrollment><enabled>no</enabled></enrollment>
  </client>
  <client_buffer>
    <disabled>no</disabled>
    <queue_size>${QSIZE:-5000}</queue_size>
    <events_per_second>500</events_per_second>
  </client_buffer>
  <localfile>
    <log_format>syslog</log_format>
    <location>$LOG</location>
  </localfile>
  <logging><log_format>plain</log_format></logging>
</ossec_config>
EOT
touch $H/logs/ossec.log $H/etc/shared/merged.mg
chown -R root:wazuh $H; chmod -R g+rwX $H
echo installed $H
