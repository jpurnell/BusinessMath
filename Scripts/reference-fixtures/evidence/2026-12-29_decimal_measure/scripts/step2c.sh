#!/bin/bash
# step2c.sh: the new constant-fact tests and the regenerated fixtures (tree s4), then the same tests on s4m, a copy
# with one unit added to five constants (halfPi, sineSeries[3], cosineSeries[11], arctangentSeries[2],
# arctangentTable[32]), to show they fail.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
cd $d/s4/BusinessMath
swift test --scratch-path $d/build-s4-tests --filter "Float192TrigConstantFacts|Float192ConstantFacts|DecimalFastPath|RealDecimal128Trigonometry|ZivRounding" > $r/test-s4.log 2>&1
echo $? > $r/test-s4.exit
cd $d/s4m/BusinessMath
swift test --scratch-path $d/build-s4m-tests --filter "Float192TrigConstantFacts" > $r/test-s4m.log 2>&1
echo $? > $r/test-s4m.exit
echo done > $r/step2c.done
