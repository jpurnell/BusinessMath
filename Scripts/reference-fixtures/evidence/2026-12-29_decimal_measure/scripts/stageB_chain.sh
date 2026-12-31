#!/bin/bash
# stageB_chain.sh : after Stage B's gates, on Starscream: rebuild PowBench and MoneyStress on s10; time s9 against s10
# (stageB_time.sh); the mutants (stageB_mutants.sh); the full test suite on s10; the stress test on s10 at the same seed.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
cd $d
timeout 2400 bash scripts/build-tree.sh s10 PowBench MoneyStress
bash scripts/stageB_time.sh s9 s10
bash scripts/stageB_mutants.sh s10
cd $d/s10/BusinessMath
echo "start $(date -Is) load $(cat /proc/loadavg)" > $r/suite-s10.log
timeout 10800 swift test --scratch-path $d/build-s10-tests >> $r/suite-s10.log 2>&1; echo $? > $r/suite-s10.exit
echo "end $(date -Is)" >> $r/suite-s10.log
cd $d/results && mkdir -p stress-s10 && cd stress-s10
$d/build-s10-MoneyStress/release/MoneyStress 20261231 1000 stress-20261231.tsv > run.log 2>&1; echo $? > run.exit
echo done > $r/chain-stageB.done
