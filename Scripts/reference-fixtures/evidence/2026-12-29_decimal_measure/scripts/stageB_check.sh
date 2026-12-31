#!/bin/bash
# stageB_check.sh NEW OLD OUT [COUNT]: Stage B's gates (POW_CORRECTLY_ROUNDED.md) on Starscream.
# Builds PowPublic against trees NEW and OLD and PowEstimates (testable) against NEW, runs the enumerated cases and the
# eight drawn classes (seed 20261231, COUNT each, default 30000), then pow_oracle.py check (new and old against the
# correctly rounded value) and ratio (the estimates against their bounds). Results in results/OUT.
d=$HOME/decimal-speed-20261229; new=$1; old=$2; out=$3; count=${4:-30000}
cd $d
for t in $new $old; do timeout 1800 bash scripts/build-tree.sh $t PowPublic; done
TESTABLE=1 timeout 1800 bash scripts/build-tree.sh $new PowEstimates
for p in $new-PowPublic $old-PowPublic $new-PowEstimates; do echo "build $p exit $(cat results/raw/build-$p.exit)"; done
mkdir -p results/$out && cd results/$out
python3 $d/scripts/pow_cases.py cases.txt > /dev/null
classes="tvmWhole tvmReal general nearOne extreme wholeAll hugeWhole fraction"
for t in $new $old; do
  $d/build-$t-PowPublic/release/PowPublic file cases.txt $t-cases.tsv > /dev/null
  for c in $classes; do $d/build-$t-PowPublic/release/PowPublic draw $c 20261231 $count $t-$c.tsv > /dev/null & done
  wait
done
cat $new-*.tsv > all-new.tsv
$d/build-$new-PowEstimates-testable/release/PowEstimates all-new.tsv est-all.txt > /dev/null
split -n l/4 -d est-all.txt estc-
for f in cases $classes; do
  (PYTHONPATH=$d/pylib python3 $d/scripts/pow_oracle.py check $new-$f.tsv $old-$f.tsv chk-$f > chk-$f.out 2>&1; echo $? > chk-$f.exit) &
done
for c in estc-0?; do
  (PYTHONPATH=$d/pylib python3 $d/scripts/pow_oracle.py ratio $c r-$c > r-$c.out 2>&1; echo $? > r-$c.exit) &
done
wait
echo "exits: $(cat chk-*.exit r-*.exit | tr '\n' ' ')"
head -1 chk-cases-summary.txt
for f in cases $classes; do tail -n +2 chk-$f-summary.txt; done
cat r-estc-0?-ratio.txt
