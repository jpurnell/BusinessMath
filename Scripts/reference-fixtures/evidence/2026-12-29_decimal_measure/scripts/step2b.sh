#!/bin/bash
# step2b.sh: tree s3 = the trigonometric fast path with the +-1 rule and atan. Builds, the bit-identity check against
# e840487e for sin cos tan atan, the Ziv differential and the mpmath bound check, alternated timing, the debug tests of
# the touched suites, then the full suite. Every exit code to a file; nothing piped.
d=$HOME/decimal-speed-20261229; cd $d; r=$d/results/raw
source $HOME/starscream-env.sh
cat results/trig_hard_arguments.txt $d/atan_hard_arguments.txt > results/hard-atan.txt
bash scripts/build-tree.sh s3 DecimalDiff DecimalBench
( cd $d/s3/BusinessMath && swift build -c release --product decimal-sweep --scratch-path $d/build-s3-sweep > $r/build-s3-sweep.log 2>&1; echo $? > $r/build-s3-sweep.exit )
bash scripts/diff.sh s3 old s3 sin cos tan atan
for f in sin cos tan atan; do
  $d/build-s3-sweep/release/decimal-sweep ziv $f 20261229 300000 > $r/ziv-s3-$f.txt 2> $r/ziv-s3-$f.err; echo $? > $r/ziv-s3-$f.exit
  $d/build-s3-sweep/release/decimal-sweep ziv $f 20261229 100000 40 > $r/ziv-s3-$f-widen40.txt 2> $r/ziv-s3-$f-widen40.err; echo $? > $r/ziv-s3-$f-widen40.exit
done
( cd $d/s3/BusinessMath/Scripts/reference-fixtures && PYTHONPATH=$d/pylib python3 check_fast_path.py --bin $d/build-s3-sweep/release/decimal-sweep --only sin,cos,tan,atan --count 100000 --regions > $r/checkfp-s3.txt 2>&1; echo $? > $r/checkfp-s3.exit )
for i in 1 2 3; do
  ONLY=sin,cos,tan,atan,exp bash scripts/run.sh time old-s3cmp-$i
  PLAIN=$d/build-s3-DecimalBench/release/DecimalBench ONLY=sin,cos,tan,atan,exp bash scripts/run.sh time s3-$i
done
cd $d/s3/BusinessMath
echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" > $r/test-s3.log
swift test --scratch-path $d/build-s3-tests --filter "RealDecimal128Trigonometry|RealDecimal128Function|DecimalFastPath|ZivRounding|Float192" >> $r/test-s3.log 2>&1
echo $? > $r/test-s3.exit
echo "end $(date -Is)" >> $r/test-s3.log
echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" > $r/suite-s3.log
swift test --scratch-path $d/build-s3-tests >> $r/suite-s3.log 2>&1
echo $? > $r/suite-s3.exit
echo "end $(date -Is)" >> $r/suite-s3.log
echo done > $r/step2b.done
