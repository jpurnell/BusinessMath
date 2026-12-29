#!/bin/bash
# step3b.sh: after step3a and the gamma decided floor. Targeted suites on s5; then s5m, a copy of s5 with two
# mutations (the from-48 bound 172 -> 186, an unproved tightening; the gamma encoding rule removed), on the gamma and
# fast-path suites, to show they fail; then the full suite on s5. Exit codes to files; nothing piped.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
filter="GammaFastPath|DecimalFastPath|Float192TrigConstantFacts|Float192ConstantFacts|RealDecimal128Function|ZivRounding"
cd $d/s5/BusinessMath
swift test --scratch-path $d/build-s5-tests --filter "$filter" > $r/test-s5.log 2>&1; echo $? > $r/test-s5.exit
mkdir -p $d/s5m/BusinessMath
tar -cf $d/s5m.tar --exclude=.build -C $d/s5/BusinessMath . && tar -xf $d/s5m.tar -C $d/s5m/BusinessMath
f=$d/s5m/BusinessMath/Sources/BusinessMathDecimal/DecimalFastPath.swift
sed -i 's/case .relative(bits: 186): bits = 172/case .relative(bits: 186): bits = 186/; s/if function == .gamma, result.significandBitPattern % 10 == 0 { return nil }/\/\/ mutation: the gamma encoding rule removed/' $f
diff $d/s5/BusinessMath/Sources/BusinessMathDecimal/DecimalFastPath.swift $f > $r/test-s5m-mutations.diff
cd $d/s5m/BusinessMath
swift test --scratch-path $d/build-s5m-tests --filter "GammaFastPath|DecimalFastPath" > $r/test-s5m.log 2>&1; echo $? > $r/test-s5m.exit
cd $d/s5/BusinessMath
echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" > $r/suite-s5.log
swift test --scratch-path $d/build-s5-tests >> $r/suite-s5.log 2>&1; echo $? > $r/suite-s5.exit
echo "end $(date -Is)" >> $r/suite-s5.log
echo done > $r/step3b.done
