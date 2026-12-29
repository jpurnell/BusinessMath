#!/bin/bash
# run.sh KIND LABEL : one pass on Starscream, started only when no build/test process runs and load1 <= 2.
#   KIND = time      plain build, decimal-bench time over every row (7 alternated batches of ~20 ms per type)
#          count     plain build, decimal-bench count (untimed; library-level operation counts)
#          check     plain build, decimal-bench check (untimed; counted == plain bit for bit, both types' answers)
#          itime     testable build, DecimalInternals time (internal per-operation costs)
#          icount    testable build, DecimalInternals count (untimed; internal operation counts)
#          gcount    testable BusinessMath build, GammaParts count (untimed; parts of P(a, x) and payment)
#          gtime     testable BusinessMath build, GammaParts time
# Environment: PLAIN and TESTABLE override the binaries; ONLY=row,row restricts a time run.
# Load and the top processes are written before and after; the exit code goes to a file. Nothing is piped.
kind=$1; label=$2; maxload=2; maxwait=7200
d=$HOME/decimal-speed-20261229; r=$d/results/raw
plain=${PLAIN:-$d/build-plain/release/DecimalBench}; testable=${TESTABLE:-$d/build-testable/release/DecimalInternals}
gparts=$d/build-testable-bm/release/GammaParts
only=${ONLY:+--only $ONLY}
log=$r/$kind-$label.log; out=$r/$kind-$label.csv
busy() { ps -eo pid=,comm= | awk '$2=="swift-build"||$2=="swift-test"||$2=="swift-frontend"||$2=="xctest"||$2=="swiftpm-testing"||$2=="swift-driver"||$2=="swiftpm-testing-helper"||$2=="quality-gate"||$2=="swift-run" {print $1, $2}'; }
load1() { cut -d" " -f1 /proc/loadavg; }
start=$(date +%s)
while true; do
  b=$(busy); l=$(load1)
  if [ -z "$b" ] && awk -v l=$l -v m=$maxload 'BEGIN{exit !(l<=m)}'; then break; fi
  if [ $(( $(date +%s) - start )) -gt $maxwait ]; then echo "GAVE UP WAITING: load $l busy $b" >> $log; echo 99 > $r/$kind-$label.exit; exit 99; fi
  sleep 15
done
{ echo "kind $kind label $label waited $(( $(date +%s) - start ))s threshold load1<=$maxload; $(date -Is)"
  echo "plain $plain sha256 $(sha256sum $plain | cut -c1-16)"
  echo "testable $testable sha256 $(sha256sum $testable | cut -c1-16)"
  [ -f $gparts ] && echo "gparts $gparts sha256 $(sha256sum $gparts | cut -c1-16)"
  echo "loadavg before: $(cat /proc/loadavg)"
  ps -eo pid,pcpu,comm --sort=-pcpu | head -6; echo "busy: $(busy | tr "\n" " ")"; } >> $log
case $kind in
  time) $plain time --out $out --run $label --reps 7 --target-ms 20 $only >> $log 2>&1; c=$? ;;
  count) $plain count > $out 2>> $log; c=$? ;;
  check) $plain check > $out 2>> $log; c=$? ;;
  itime) $testable time > $out 2>> $log; c=$? ;;
  icount) $testable count > $out 2>> $log; c=$? ;;
  gcount) $gparts count > $out 2>> $log; c=$? ;;
  gtime) $gparts time > $out 2>> $log; c=$? ;;
  *) echo "unknown kind $kind" >> $log; c=2 ;;
esac
{ echo "exit $c $(date -Is)"; echo "loadavg after: $(cat /proc/loadavg)"
  ps -eo pid,pcpu,comm --sort=-pcpu | head -6; echo "busy: $(busy | tr "\n" " ")"; } >> $log
echo $c > $r/$kind-$label.exit
