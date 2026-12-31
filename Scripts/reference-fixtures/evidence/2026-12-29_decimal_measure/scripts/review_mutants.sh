#!/bin/bash
# review_mutants.sh TREE : the mutants added after the review (2026-12-31), as stageB_mutants.sh runs them: the
# targeted tests on TREE first (control), then each mutation alone on a copy (TREE-pm), results in raw/rmutant-*.
d=$HOME/decimal-speed-20261229; r=$d/results/raw; t=$1; m=$d/$t-pm/BusinessMath
source $HOME/starscream-env.sh
F="DecimalPowerTests|RealDecimal128Function|WholePower"
(cd $d/$t/BusinessMath && timeout 5400 swift test --scratch-path $d/build-$t-tests --filter "$F" > $r/rmutant-control.log 2>&1; echo $? > $r/rmutant-control.exit)
mkdir -p $m
tar -cf $d/$t-pm.tar -C $d/$t/BusinessMath . && tar -xf $d/$t-pm.tar -C $m
P=Sources/BusinessMathDecimal/DecimalPower.swift
run() {
  name=$1; file=$2; filter=$4; shift 4
  cp "$d/$t/BusinessMath/$file" "$m/$file"
  for expr in "$@"; do sed -i "$expr" "$m/$file"; done
  diff "$d/$t/BusinessMath/$file" "$m/$file" > $r/rmutant-$name.diff
  if [ ! -s $r/rmutant-$name.diff ]; then echo "NO CHANGE" > $r/rmutant-$name.exit; return; fi
  (cd $m && timeout 5400 swift test --scratch-path $d/build-$t-pm-tests --filter "$filter" > $r/rmutant-$name.log 2>&1; echo $? > $r/rmutant-$name.exit)
  grep -E "✘ Test|Test run with" $r/rmutant-$name.log | sed -E "s/ failed after.*//" | sort -u > $r/rmutant-$name-failures.txt
  cp "$d/$t/BusinessMath/$file" "$m/$file"
}
W='s/guard dropped >= 1, place <= ZivRounding.highestExponent else { return nil }/guard dropped == 1, digits == 35, place <= ZivRounding.highestExponent else { return nil }/'
R='s/var place: Int = Swift.max(value.exponent + Swift.max(count - 34, 0), -ZivRounding.exponentBias)/var place: Int = value.exponent + Swift.max(count - 34, 0)/'
run subnormalPositions "$P" x "DecimalPowerTests" "$W" "$R"
run subnormalReference "$P" x "DecimalPowerTests" "$R"
run subnormalWholeOnly "$P" x "DecimalPowerTests" "$W"
run generalBoundPlus1 "$P" x "DecimalPowerTests" 's/let bits: Int = 190 - Int(units.exponent)/let bits: Int = 191 - Int(units.exponent)/'
run wholeBoundPlus1 "$P" x "DecimalPowerTests" 's/let bits: Int = 190 - (64 - units.leadingZeroBitCount)/let bits: Int = 191 - (64 - units.leadingZeroBitCount)/'
run wholeBoundPlus2 "$P" x "DecimalPowerTests" 's/let bits: Int = 190 - (64 - units.leadingZeroBitCount)/let bits: Int = 192 - (64 - units.leadingZeroBitCount)/'
echo done > $r/rmutants-$t.done
