#!/bin/bash
# trap_chain.sh : after the re-review's trap report (2026-12-31). Tree s12 = s11 + the guard. On Starscream:
#   targeted tests on s12; the guard mutant (the old UInt128 loop restored) on a copy; PowCensus built release against
#   s11 and s12 and debug against s12; the census: s11 release over 240,000 (it must find the trap), s12 release and
#   s12 debug over 2,400,000 each (seed 20261231).
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
F="DecimalPowerTests|RealDecimal128Function|WholePower"
(cd $d/s12/BusinessMath && timeout 5400 swift test --scratch-path $d/build-s12-tests --filter "$F" > $r/test-s12.log 2>&1; echo $? > $r/test-s12.exit)
m=$d/s12-pm/BusinessMath; mkdir -p $m
tar -cf $d/s12-pm.tar -C $d/s12/BusinessMath . && tar -xf $d/s12-pm.tar -C $m
P=Sources/BusinessMathDecimal/DecimalPower.swift
python3 - "$m/$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = """			guard let two = boundedPower(2, UInt(k - twos), below: tenTo35),
				  let five = boundedPower(5, UInt(k - fives), below: tenTo35) else { return nil }
			base = two * five"""
new = """			var reciprocal: UInt128 = 1
			for _ in 0..<(k - twos) { reciprocal *= 2 }
			for _ in 0..<(k - fives) { reciprocal *= 5 }
			base = reciprocal"""
assert old in s
open(p, "w").write(s.replace(old, new))
PY
diff $d/s12/BusinessMath/$P $m/$P > $r/tmutant-guard.diff
(cd $m && timeout 5400 swift test --scratch-path $d/build-s12-pm-tests --filter "$F" > $r/tmutant-guard.log 2>&1; echo $? > $r/tmutant-guard.exit)
cd $d
timeout 2400 bash scripts/build-tree.sh s11 PowCensus
timeout 2400 bash scripts/build-tree.sh s12 PowCensus
(cd harness && BM_TREE=$d/s12/BusinessMath timeout 3600 swift build -c debug --product PowCensus --scratch-path $d/build-s12-PowCensus-debug > $r/build-s12-PowCensus-debug.log 2>&1; echo $? > $r/build-s12-PowCensus-debug.exit)
bash scripts/census.sh $d/build-s11-PowCensus/release/PowCensus 20261231 240000 12 $d/results/census-s11
bash scripts/census.sh $d/build-s12-PowCensus/release/PowCensus 20261231 2400000 12 $d/results/census-s12-release
bash scripts/census.sh $d/build-s12-PowCensus-debug/debug/PowCensus 20261231 2400000 12 $d/results/census-s12-debug
echo done > $r/trap-chain.done
