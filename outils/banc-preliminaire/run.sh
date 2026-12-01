#!/bin/bash
# usage: run.sh NAME PORT TYPE OUTAGE_SEC RATE [ROTATE:none|create|copytruncate] [RECOVER_SEC]
# TYPE: stop | blackhole | sink | stall | none
N=$1; P=$2; T=$3; D=$4; R=$5; ROT=${6:-none}; REC=${7:-120}
L=/home/claude/lab; S=/tmp/fm_$N; LOGDIR=/tmp/$N; LOG=$LOGDIR/app.log
pkill -f "/opt/$N/bin/" ; pkill -f "fakemgr.py $P " ; pkill -f "gen.py $LOG"; sleep 1
iptables -D INPUT -p tcp --dport $P -j DROP 2>/dev/null; iptables -D INPUT -p tcp --sport $P -j DROP 2>/dev/null
rm -rf $S $LOGDIR; mkdir -p $S $LOGDIR; : > $LOG
$L/mkinst.sh $N $P $LOG >/dev/null
echo normal > $S/mode
start_mgr() { nohup python3 $L/fakemgr.py $P $S >> $S/stdout 2>&1 & echo $! > $S/pid; }
start_mgr; sleep 1
/opt/$N/bin/wazuh-agentd >/dev/null 2>&1; sleep 2; /opt/$N/bin/wazuh-logcollector >/dev/null 2>&1; sleep 3
nohup python3 $L/gen.py $LOG $R $LOGDIR/seq >/dev/null 2>&1 & GEN=$!
sleep 30
T0=$(date +%s.%N); echo "OUTAGE_START $T0" > $S/times
case $T in
  stop) kill -TERM $(cat $S/pid);;
  blackhole) iptables -I INPUT -p tcp --dport $P -j DROP; iptables -I INPUT -p tcp --sport $P -j DROP;;
  sink) echo sink > $S/mode;;
  stall) echo stall > $S/mode;;
esac
if [ "$ROT" != none ]; then
  sleep $((D/2))
  if [ "$ROT" = create ]; then mv $LOG $LOG.1; kill -HUP $GEN; else cp $LOG $LOG.1; : > $LOG; fi
  echo "ROTATE $(date +%s.%N) seq=$(cat $LOGDIR/seq)" >> $S/times
  sleep $((D - D/2))
else
  sleep $D
fi
T1=$(date +%s.%N); echo "OUTAGE_END $T1 seq=$(cat $LOGDIR/seq)" >> $S/times
case $T in
  stop) start_mgr;;
  blackhole) iptables -D INPUT -p tcp --dport $P -j DROP; iptables -D INPUT -p tcp --sport $P -j DROP;;
  sink|stall) echo normal > $S/mode;;
esac
sleep 30; kill $GEN; LAST=$(cat $LOGDIR/seq); sleep 1; LAST=$(grep -c "seq=" $LOG $LOG.1 2>/dev/null | awk -F: '{s+=$2} END{print s}')
LAST=$(tail -1 $LOG | sed -n 's/.*seq=\([0-9]*\).*/\1/p')
sleep $REC
{
echo "== $N type=$T outage=${D}s rate=${R}/s rotate=$ROT"
cat $S/times
python3 $L/analyze.py $S/events.tsv $LAST
echo "-- agent log (warnings/errors/info about server):"
grep -E "WARNING|ERROR|Connected|Lost|unavailable|Waiting|Server responded|queue is full|buffer|Closing|Trying" /opt/$N/logs/ossec.log | sed 's/^[0-9/]* //' | cut -c1-170 | uniq -c | head -40
echo "-- manager control:"; grep -vE "CTRL|SUNK" $S/control.tsv | head -20; echo "sunk=$(grep -c SUNK $S/control.tsv)"
} > $L/result_$N.txt 2>&1
pkill -f "/opt/$N/bin/"; kill $(cat $S/pid) 2>/dev/null
echo done $N
