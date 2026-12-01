#!/bin/bash
# usage: run50.sh NAME PORT TYPE OUTAGE RATE [LINGER]
# TYPE: stop | blackhole | 503 | drop | none
N=$1; P=$2; T=$3; D=$4; R=$5; LING=${6:-150}
L=/home/claude/lab; S=/tmp/m50_$N; KEY=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
rm -rf $S; mkdir -p $S; echo normal > $S/mode
start_mock() { MOCK_STATE=$S nohup python3 $L/mock50.py --port $P --cert $L/srv.crt --key $L/srv.key --key-hex $KEY >> $S/mock.log 2>&1 & echo $! > $S/pid; sleep 1; }
start_mock
TOTAL=$((30 + D + 30))
nohup $L/drv50 127.0.0.1 $P $KEY $R $TOTAL $LING > $S/drv.log 2>&1 &
sleep 30; echo "OUTAGE_START $(date +%s.%N)" > $S/times
case $T in
 stop) kill -TERM $(cat $S/pid);;
 blackhole) iptables -I INPUT -p tcp --dport $P -j DROP; iptables -I INPUT -p tcp --sport $P -j DROP;;
 503|drop|slow) echo $T > $S/mode;;
esac
sleep $D; echo "OUTAGE_END $(date +%s.%N)" >> $S/times
case $T in
 stop) start_mock;;
 blackhole) iptables -D INPUT -p tcp --dport $P -j DROP; iptables -D INPUT -p tcp --sport $P -j DROP;;
 503|drop|slow) echo normal > $S/mode;;
esac
while pgrep -f "drv50 127.0.0.1 $P " >/dev/null; do sleep 5; done
LAST=$(grep -o "SUMMARY last_seq=[0-9]*" $S/drv.log | cut -d= -f2)
{ echo "== 5.0 $N type=$T outage=${D}s rate=${R}/s"; cat $S/times; python3 $L/analyze.py $S/events.tsv $LAST; grep -E "PAUSE|LEVEL|SUMMARY|hc:[123]|undeliverable|Retry|retry" $S/drv.log | cut -c1-200 | head -30; [ -f $S/dropped.cnt ] && echo "manager-side dropped (202 sent): $(paste -sd+ $S/dropped.cnt | bc)"; } > $L/result50_$N.txt 2>&1
kill $(cat $S/pid) 2>/dev/null; echo done
