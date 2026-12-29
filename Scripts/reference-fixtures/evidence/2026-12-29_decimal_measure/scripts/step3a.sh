#!/bin/bash
# step3a.sh: gamma fast path (tree s5) against tree s4 (df14b483's library: steps 1-2 and their tests, no gamma
# fast path). Rerun from the start after the WIP commit fb6824b5 (the first run was stopped before any result).
# Builds; bit identity s4 vs s5 for gamma (drawn classes and inputs/gamma_hard_arguments.txt); the Ziv differential
# and the mpmath ratio check (a required gate); the fixtures regenerated with gamma; alternated timing. No pipes.
d=$HOME/decimal-speed-20261229; cd $d; r=$d/results/raw
source $HOME/starscream-env.sh
cp $d/gamma_hard_arguments.txt results/hard-gamma.txt
# s4's DecimalDiff and DecimalBench were built at 13:38 from df14b483's library (build-s4-*.log).
bash scripts/build-tree.sh s5 DecimalDiff DecimalBench
( cd $d/s5/BusinessMath && swift build -c release --product decimal-sweep --scratch-path $d/build-s5-sweep > $r/build-s5-sweep.log 2>&1; echo $? > $r/build-s5-sweep.exit )
bash scripts/diff.sh s5 s4 s5 gamma
B=$d/build-s5-sweep/release/decimal-sweep
$B ziv gamma 20261229 300000 > $r/ziv-s5-gamma.txt 2> $r/ziv-s5-gamma.err; echo $? > $r/ziv-s5-gamma.exit
$B ziv gamma 20261229 100000 40 > $r/ziv-s5-gamma-widen40.txt 2> $r/ziv-s5-gamma-widen40.err; echo $? > $r/ziv-s5-gamma-widen40.exit
cd $d/s5/BusinessMath/Scripts/reference-fixtures
PYTHONPATH=$d/pylib python3 check_fast_path.py --bin $B --only gamma --count 100000 --regions > $r/checkfp-s5-gamma.txt 2>&1; echo $? > $r/checkfp-s5-gamma.exit
PYTHONPATH=$d/pylib python3 check_fast_path.py --bin $B --fixture > $r/fixture-gen-s5.txt 2>&1; echo $? > $r/fixture-gen-s5.exit
PYTHONPATH=$d/pylib python3 check_fast_path.py --bin $B --bound-fixture > $r/bound-fixture-gen-s5.txt 2>&1; echo $? > $r/bound-fixture-gen-s5.exit
cd $d
for i in 1 2 3; do
  PLAIN=$d/build-s4-DecimalBench/release/DecimalBench ONLY=gamma,logGamma,exp,sin bash scripts/run.sh time s4-gcmp-$i
  PLAIN=$d/build-s5-DecimalBench/release/DecimalBench ONLY=gamma,logGamma,exp,sin bash scripts/run.sh time s5-$i
done
echo done > $r/step3a.done
