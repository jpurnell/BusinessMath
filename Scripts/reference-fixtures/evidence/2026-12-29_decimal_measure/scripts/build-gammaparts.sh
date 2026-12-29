#!/bin/bash
# build-gammaparts.sh: the GammaParts target (@testable import BusinessMath), release with -enable-testing.
d=$HOME/decimal-speed-20261229
source $HOME/starscream-env.sh
export BM_TREE=$d/BusinessMath
cd $d/harness
{ echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)"; swift --version; } > $d/results/raw/build-gammaparts.log 2>&1
swift build -c release -Xswiftc -enable-testing --product GammaParts --scratch-path $d/build-testable-bm >> $d/results/raw/build-gammaparts.log 2>&1
echo $? > $d/results/raw/build-gammaparts.exit
echo "end $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" >> $d/results/raw/build-gammaparts.log
