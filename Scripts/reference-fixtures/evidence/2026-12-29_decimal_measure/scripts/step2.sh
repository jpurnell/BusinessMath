#!/bin/bash
# step2.sh: the trigonometric fast path (tree s2). Builds, the bit-identity check against e840487e, the Ziv
# differential, alternated timing, then the debug tests of the touched suites. Every exit code to a file.
d=$HOME/decimal-speed-20261229; cd $d; r=$d/results/raw
source $HOME/starscream-env.sh
bash scripts/build-tree.sh s2 DecimalDiff DecimalBench
( cd $d/s2/BusinessMath && swift build -c release --product decimal-sweep --scratch-path $d/build-s2-sweep > $r/build-s2-sweep.log 2>&1; echo $? > $r/build-s2-sweep.exit )
bash scripts/diff.sh s2 old s2 sin cos tan
for f in sin cos tan; do
  $d/build-s2-sweep/release/decimal-sweep ziv $f 20261229 300000 > $r/ziv-s2-$f.txt 2> $r/ziv-s2-$f.err; echo $? > $r/ziv-s2-$f.exit
  $d/build-s2-sweep/release/decimal-sweep ziv $f 20261229 100000 40 > $r/ziv-s2-$f-widen40.txt 2> $r/ziv-s2-$f-widen40.err; echo $? > $r/ziv-s2-$f-widen40.exit
done
for i in 1 2 3; do
  ONLY=sin,cos,tan,exp bash scripts/run.sh time old-s2cmp-$i
  PLAIN=$d/build-s2-DecimalBench/release/DecimalBench ONLY=sin,cos,tan,exp bash scripts/run.sh time s2-$i
done
cd $d/s2/BusinessMath
echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" > $r/test-s2.log
swift test --scratch-path $d/build-s2-tests --filter "RealDecimal128Trigonometry|RealDecimal128Function|DecimalFastPath|ZivRounding|Float192" >> $r/test-s2.log 2>&1
echo $? > $r/test-s2.exit
echo "end $(date -Is)" >> $r/test-s2.log
echo done > $r/step2.done
