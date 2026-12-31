#!/bin/bash
# ieee_chain.sh : the IEEE 754 special cases (owner's decision 2026-12-31) on tree s13 = s12 + the rule. Targeted
# tests; the special table against Glibc's pow (PowPublic specials); one mutant per rule; the 248,299-case gate
# (stageB_check s13 s9 pow6); the trap census on s13, release and debug.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
F="DecimalPowerTests|RealDecimal128Function|WholePower"
(cd $d/s13/BusinessMath && timeout 5400 swift test --scratch-path $d/build-s13-tests --filter "$F" > $r/test-s13.log 2>&1; echo $? > $r/test-s13.exit)
cd $d && timeout 2400 bash scripts/build-tree.sh s13 PowPublic PowCensus
mkdir -p $d/results/specials && cd $d/results/specials
python3 -c "
import json
for r in json.load(open('$d/s13/BusinessMath/Tests/BusinessMathTests/Fixtures/decimalPowSpecials.json'))['cases']:
    print(r['x'], r['y'], r['expected'])
" > cases.txt
$d/build-s13-PowPublic/release/PowPublic specials cases.txt s13.tsv > s13.log 2>&1
$d/build-s9-PowPublic/release/PowPublic specials cases.txt s9.tsv > s9.log 2>&1
paste -d'\t' <(cut -d' ' -f3 cases.txt) s13.tsv > table.tsv
awk -F'\t' '{ if ($4 != "-" && $4 != $5) lm++; if ($5 != $1) rule++; if ($6 != "-" && $6 != $5) ov++ } END { print "cases " NR " libm-differs " lm+0 " ieee-differs " rule+0 " overloads-differ " ov+0 }' table.tsv > summary.txt
m=$d/s13-pm/BusinessMath; mkdir -p $m
tar -cf $d/s13-pm.tar -C $d/s13/BusinessMath . && tar -xf $d/s13-pm.tar -C $m
P=Sources/BusinessMathDecimal/DecimalPower.swift
run() {
  name=$1; expr=$2
  cp "$d/s13/BusinessMath/$P" "$m/$P"; sed -i "$expr" "$m/$P"
  diff "$d/s13/BusinessMath/$P" "$m/$P" > $r/imutant-$name.diff
  if [ ! -s $r/imutant-$name.diff ]; then echo "NO CHANGE" > $r/imutant-$name.exit; return; fi
  (cd $m && timeout 5400 swift test --scratch-path $d/build-s13-pm-tests --filter "DecimalPowerTests" > $r/imutant-$name.log 2>&1; echo $? > $r/imutant-$name.exit)
  grep -o "[0-9]* wrong: .\{0,300\}" $r/imutant-$name.log | head -1 > $r/imutant-$name-failures.txt
  cp "$d/s13/BusinessMath/$P" "$m/$P"
}
run r1zeroExponent 's/		if y.isZero { return one }/		if y.isZero, x.isFinite { return one }/'
run r2plusOne 's/if x.isFinite, x.sign == .plus, x == 1 { return one }/if x.isFinite, x.sign == .plus, x == 1, y.isFinite { return one }/'
run r3nan 's/if x.isNaN || y.isNaN { return Decimal128(shortest: Double.nan) }/if x.isNaN { return Decimal128(shortest: Double.nan) }/'
run r4zeroNegative 's/if negativeY { return oddInteger \&\& x.sign == .minus ? negativeInfinity : positiveInfinity }/if negativeY { return positiveInfinity }/'
run r5zeroPositive 's/return oddInteger \&\& x.sign == .minus ? negativeZero : positiveZero/return positiveZero/'
run r6minusOne 's/if magnitude == 1 { return one }/if magnitude == 1, y.sign == .plus { return one }/'
run r6infiniteY 's/return (magnitude > 1) == !negativeY ? positiveInfinity : positiveZero/return (magnitude > 1) == negativeY ? positiveInfinity : positiveZero/'
run r7plusInfinity 's/if x.sign == .plus { return negativeY ? positiveZero : positiveInfinity }/if x.sign == .plus { return positiveInfinity }/'
run r8minusInfinityNegative 's/if negativeY { return oddInteger ? negativeZero : positiveZero }/if negativeY { return positiveZero }/'
run r8minusInfinityPositive 's/		return oddInteger ? negativeInfinity : positiveInfinity/		return positiveInfinity/'
run overloads 's/if n == 0 || !x.isFinite || x.isZero { return ieeeSpecialPower(x, Decimal128(n)) }/if n == 0 || !x.isFinite || x.isZero { return wholePower(x, n, exact: \&exact) }/'
cd $d && bash scripts/stageB_check.sh s13 s9 pow6 > results/pow6.log 2>&1
bash scripts/census.sh $d/build-s13-PowCensus/release/PowCensus 20261231 2400000 12 $d/results/census-s13-release
echo done > $r/ieee-chain.done
