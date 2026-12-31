#!/bin/bash
# stageB_mutants.sh TREE : each of Stage B's mutations, applied alone to a copy of TREE (TREE-pm), and the tests that
# must turn red, run with swift test (one incremental scratch path). For each: the diff, the log and the exit code in
# results/raw/mutant-<name>.*. The copy is restored from TREE before every mutation.
d=$HOME/decimal-speed-20261229; r=$d/results/raw; t=$1; m=$d/$t-pm/BusinessMath
source $HOME/starscream-env.sh
mkdir -p $m
tar -cf $d/$t-pm.tar -C $d/$t/BusinessMath . && tar -xf $d/$t-pm.tar -C $m
P=Sources/BusinessMathDecimal/DecimalPower.swift
W="Sources/BusinessMath/Time Series/TVM/wholePower.swift"
run() {
  name=$1; file=$2; expr=$3; filter=$4
  cp "$d/$t/BusinessMath/$file" "$m/$file"
  sed -i "$expr" "$m/$file"
  diff "$d/$t/BusinessMath/$file" "$m/$file" > $r/mutant-$name.diff
  if [ ! -s $r/mutant-$name.diff ]; then echo "NO CHANGE" > $r/mutant-$name.exit; return; fi
  (cd $m && echo "start $(date -Is) load $(cat /proc/loadavg)" > $r/mutant-$name.log && \
   timeout 5400 swift test --scratch-path $d/build-$t-pm-tests --filter "$filter" >> $r/mutant-$name.log 2>&1; echo $? > $r/mutant-$name.exit)
  cp "$d/$t/BusinessMath/$file" "$m/$file"
}
run tieRounding "$P" 's/if last > 5 || (last == 5 \&\& kept % 2 == 1) { kept += 1 }/if last >= 5 { kept += 1 }/' "DecimalPowerTests|RealDecimal128Function"
run midpointOff "$P" 's/guard isExactPower(candidate, place, x, y) else { return nil }/guard place == Int.min else { return nil }/' "DecimalPowerTests"
run wholeBound "$P" 's/let bits: Int = 190 - (64 - units.leadingZeroBitCount)/let bits: Int = 202 - (64 - units.leadingZeroBitCount)/' "DecimalPowerTests"
run generalBound "$P" 's/let bits: Int = 190 - Int(units.exponent)/let bits: Int = 202 - Int(units.exponent)/' "DecimalPowerTests"
run sign "$P" 's/return x.sign == .minus \&\& isOddWhole(y) ? -magnitude : magnitude/return magnitude/' "DecimalPowerTests"
run squaring "$P" 's/if exact { return squared }/if exact \&\& n == Int.min { return squared }/' "DecimalPowerTests"
run underflowThreshold "$P" '0,/if decades < -6_300 { return 0 }/s//if decades < -6_100 { return 0 }/' "DecimalPowerTests"
run wholePowerNextUp "$W" 's/return T.pow(base, exponent)$/return T.pow(base, exponent).nextUp/' "WholePowerTests"
echo done > $r/mutants-$t.done
