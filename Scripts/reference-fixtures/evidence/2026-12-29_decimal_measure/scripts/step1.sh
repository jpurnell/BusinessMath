#!/bin/bash
# step1.sh: after the step-1 builds. Internal counts on s1, alternated timing of the trig rows (old binary, s1
# binary, three times each), then the debug tests of the trigonometric and function suites in the s1 tree.
d=$HOME/decimal-speed-20261229; cd $d
TESTABLE=1 bash scripts/build-tree.sh s1 DecimalInternals
TESTABLE=$d/build-s1-DecimalInternals-testable/release/DecimalInternals bash scripts/run.sh icount s1
for i in 1 2 3; do
  ONLY=sin,cos,tan,atan,exp,gamma bash scripts/run.sh time old-s1cmp-$i
  PLAIN=$d/build-s1-DecimalBench/release/DecimalBench ONLY=sin,cos,tan,atan,exp,gamma bash scripts/run.sh time s1-$i
done
source $HOME/starscream-env.sh
cd $d/s1/BusinessMath
{ echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)"; } > $d/results/raw/test-s1.log
swift test --scratch-path $d/build-s1-tests --filter "RealDecimal128Trigonometry|RealDecimal128Function|DecimalFastPath|ZivRounding" >> $d/results/raw/test-s1.log 2>&1
echo $? > $d/results/raw/test-s1.exit
echo "end $(date -Is)" >> $d/results/raw/test-s1.log
echo done > $d/results/raw/step1.done
