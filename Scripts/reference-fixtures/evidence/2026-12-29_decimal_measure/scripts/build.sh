#!/bin/bash
# build.sh: release builds of the harness on Starscream, against ~/decimal-speed-20261229/BusinessMath
# (git archive of e840487e). Two binaries, two scratch paths:
#   plain:    decimal-bench (DecimalBench), plain release build. Every public-API timing comes from this one.
#   testable: DecimalInternals, release with -enable-testing (needed for @testable import). Internal counts,
#             internal per-operation times, and a re-timing of public functions to show what the flag changes.
# Exit codes and logs go to files; nothing is piped.
d=$HOME/decimal-speed-20261229
mkdir -p $d/results/raw
source $HOME/starscream-env.sh
export BM_TREE=$d/BusinessMath
cd $d/harness
{ echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)"; swift --version; } > $d/results/raw/build-plain.log 2>&1
swift build -c release --product DecimalBench --scratch-path $d/build-plain >> $d/results/raw/build-plain.log 2>&1
echo $? > $d/results/raw/build-plain.exit
echo "end $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" >> $d/results/raw/build-plain.log
{ echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)"; swift --version; } > $d/results/raw/build-testable.log 2>&1
swift build -c release -Xswiftc -enable-testing --product DecimalInternals --scratch-path $d/build-testable >> $d/results/raw/build-testable.log 2>&1
echo $? > $d/results/raw/build-testable.exit
echo "end $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" >> $d/results/raw/build-testable.log
