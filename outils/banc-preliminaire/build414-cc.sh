#!/bin/bash
# compile one file; args: src
cd /home/claude/w414/src
s=$1; o=/home/claude/build414/obj/${s%.c}.o; mkdir -p $(dirname $o)
ARGV0=${ARGV0:-wazuh-agentd}
gcc -c -O1 -g -pipe -std=gnu99 -w -pthread -DOSSECHIDS -DUSER=\"wazuh\" -DGROUPGLOBAL=\"wazuh\" -DLinux -DINOTIFY_ENABLED -D_XOPEN_SOURCE=600 -D_GNU_SOURCE -DCLIENT -DARGV0=\"$ARGV0\" -I. -I./headers -I/usr/include/cjson -I./shared_modules/common -I./shared_modules -I./client-agent -I./data_provider/include -I./shared_modules/dbsync/include -I./shared_modules/rsync/include -I./wazuh_modules/syscollector/include -I./syscheckd/include -I./shared_modules/utils -I./shared_modules/router/include -I./wazuh_modules/vulnerability_scanner/include -I./shared_modules/content_manager/include -I./wazuh_modules/inventory_harvester/include $s -o $o 2>/home/claude/build414/err_$(echo $s|tr / _).txt && echo OK $s || echo FAIL $s
