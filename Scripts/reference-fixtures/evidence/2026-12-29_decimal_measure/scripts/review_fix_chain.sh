#!/bin/bash
# review_fix_chain.sh : after the review of Stage B (2026-12-31), on Starscream, tree s11 (the fixes) against s9:
#   1. stageB_check.sh s11 s9 pow4 (the 247,054-case gate, now with the enumerated subnormal cases);
#   2. the review's subnormal tie generator (review/scripts/gen.py 7319001, its subTie* classes) through PowPublic on
#      s11 and s9, judged by the review's own oracle (review/scripts/oracle.py);
#   3. adversarial estimate draws (PowPublic adversarialG 600,000 and adversarialW 150,000, seed 20261231) through
#      PowEstimates, and pow_oracle.py ratio in 12 chunks;
#   4. GammaParts compiles against s11.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
cd $d
bash scripts/stageB_check.sh s11 s9 pow4 > results/pow4.log 2>&1
mkdir -p results/review-subtie && cd results/review-subtie
python3 $d/review/scripts/gen.py 7319001 all.txt > gen.log 2>&1
grep -E " subTie" all.txt > subtie.txt
for t in s11 s9; do $d/build-$t-PowPublic/release/PowPublic file subtie.txt $t.tsv > $t.log 2>&1; done
PYTHONPATH=$d/pylib python3 $d/review/scripts/oracle.py check s11.tsv s9.tsv chk > chk.log 2>&1; echo $? > chk.exit
cd $d/results && mkdir -p adversarial && cd adversarial
$d/build-s11-PowPublic/release/PowPublic draw adversarialG 20261231 600000 g.tsv > g.log 2>&1
$d/build-s11-PowPublic/release/PowPublic draw adversarialW 20261231 150000 w.tsv > w.log 2>&1
cat g.tsv w.tsv > all.tsv
$d/build-s11-PowEstimates-testable/release/PowEstimates all.tsv est.txt > est.log 2>&1
split -n l/12 -d est.txt estc-
for c in estc-??; do
  (PYTHONPATH=$d/pylib python3 $d/scripts/pow_oracle.py ratio $c r-$c > r-$c.out 2>&1; echo $? > r-$c.exit) &
done
wait
cd $d
TESTABLE=1 timeout 2400 bash scripts/build-tree.sh s11 GammaParts
echo done > $r/review-fix.done
