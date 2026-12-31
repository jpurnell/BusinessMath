#!/bin/bash
# stageB_time.sh OLD NEW : PowBench on the two trees, alternated three times each, every run started only when no build
# or test runs and load1 <= 2; load before and after recorded. Output results/raw/powbench-<tree>-<i>.{csv,log}.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
busy() { ps -eo pid=,comm= | awk '$2=="swift-build"||$2=="swift-test"||$2=="swift-frontend"||$2=="xctest"||$2=="swiftpm-testing"||$2=="swift-driver"||$2=="swiftpm-testing-helper"||$2=="swift-run" {print $1}'; }
wait_quiet() {
  start=$(date +%s)
  while true; do
    l=$(cut -d" " -f1 /proc/loadavg)
    if [ -z "$(busy)" ] && awk -v l=$l 'BEGIN{exit !(l<=2)}'; then return 0; fi
    [ $(( $(date +%s) - start )) -gt 7200 ] && return 1
    sleep 15
  done
}
for i in 1 2 3; do
  for t in $1 $2; do
    wait_quiet || { echo "GAVE UP" > $r/powbench-$t-$i.log; continue; }
    echo "before $(cat /proc/loadavg)" > $r/powbench-$t-$i.log
    $d/build-$t-PowBench/release/PowBench $t-$i $r/powbench-$t-$i.csv >> $r/powbench-$t-$i.log 2>&1
    echo "exit $? after $(cat /proc/loadavg)" >> $r/powbench-$t-$i.log
  done
done
echo done > $r/powbench.done
