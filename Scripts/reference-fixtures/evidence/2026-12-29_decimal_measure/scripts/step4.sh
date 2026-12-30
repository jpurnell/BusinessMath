#!/bin/bash
# step4.sh TREE MUTANT_SED : one step-4 family on tree TREE (against s6 = 2d4c4792).
#   builds: testable DecimalInternals for s6 and TREE;
#   refs:   every Wide-dependent result on 8 x 50,000 drawn arguments, s6 vs TREE, cmp;
#   tests:  WideDifferential with 5,000,000 drawn pairs, then the targeted suites, on TREE;
#   mutant: TREE-m with the sed expression MUTANT_SED applied to Wide.swift, WideDifferential must fail;
#   timing: DecimalInternals time, s6 and TREE alternated, twice each, at load <= 2.
d=$HOME/decimal-speed-20261229; r=$d/results/raw; t=$1; m="$2"
source $HOME/starscream-env.sh
TESTABLE=1 bash $d/scripts/build-tree.sh s6 DecimalInternals
TESTABLE=1 bash $d/scripts/build-tree.sh $t DecimalInternals
mkdir -p $d/results/refs-$t
for seed in 1 2 3 4 5 6 7 8; do
  for tree in s6 $t; do
    $d/build-$tree-DecimalInternals-testable/release/DecimalInternals refs $seed 50000 $d/results/refs-$t/$tree-$seed.txt > $d/results/refs-$t/$tree-$seed.log 2>&1 &
  done
done
wait
: > $r/refs-$t-summary.txt
for seed in 1 2 3 4 5 6 7 8; do
  if cmp -s $d/results/refs-$t/s6-$seed.txt $d/results/refs-$t/$t-$seed.txt; then v=SAME; else v=DIFFER; fi
  echo "$v seed $seed | $(cat $d/results/refs-$t/s6-$seed.log) | $(cat $d/results/refs-$t/$t-$seed.log)" >> $r/refs-$t-summary.txt
done
cd $d/$t/BusinessMath
BM_WIDE_DIFF_PAIRS=5000000 swift test --scratch-path $d/build-$t-tests --filter WideDifferential > $r/test-$t-widediff.log 2>&1; echo $? > $r/test-$t-widediff.exit
swift test --scratch-path $d/build-$t-tests --filter "WideDifferential|GammaFastPath|DecimalFastPath|Float192TrigConstantFacts|Float192ConstantFacts|RealDecimal128Function|RealDecimal128Trigonometry|ZivRounding" > $r/test-$t.log 2>&1; echo $? > $r/test-$t.exit
mkdir -p $d/$t-m/BusinessMath
tar -cf $d/$t-m.tar -C $d/$t/BusinessMath . && tar -xf $d/$t-m.tar -C $d/$t-m/BusinessMath
sed -i "$m" $d/$t-m/BusinessMath/Sources/BusinessMathDecimal/Wide.swift
diff $d/$t/BusinessMath/Sources/BusinessMathDecimal/Wide.swift $d/$t-m/BusinessMath/Sources/BusinessMathDecimal/Wide.swift > $r/test-$t-m-mutation.diff
cd $d/$t-m/BusinessMath
swift test --scratch-path $d/build-$t-m-tests --filter WideDifferential > $r/test-$t-m.log 2>&1; echo $? > $r/test-$t-m.exit
cd $d
for i in 1 2; do
  TESTABLE=$d/build-s6-DecimalInternals-testable/release/DecimalInternals bash scripts/run.sh itime s6-$t-$i
  TESTABLE=$d/build-$t-DecimalInternals-testable/release/DecimalInternals bash scripts/run.sh itime $t-$i
done
echo done > $r/step4-$t.done
