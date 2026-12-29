#!/bin/bash
# build-tree.sh TREE PRODUCT... : plain release builds of harness products against ~/decimal-speed-20261229/TREE/BusinessMath,
# each into its own scratch path build-TREE-PRODUCT. Logs and exit codes in results/raw/build-TREE-PRODUCT.{log,exit}.
d=$HOME/decimal-speed-20261229; tree=$1; shift
source $HOME/starscream-env.sh
export BM_TREE=$d/$tree/BusinessMath
cd $d/harness
for product in "$@"; do
  log=$d/results/raw/build-$tree-$product.log
  { echo "start $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg) tree $BM_TREE"; swift --version; } > $log 2>&1
  # TESTABLE=1 builds with -enable-testing (for @testable import), into build-TREE-PRODUCT-testable.
  if [ -n "$TESTABLE" ]; then
    swift build -c release -Xswiftc -enable-testing --product $product --scratch-path $d/build-$tree-$product-testable >> $log 2>&1
  else
    swift build -c release --product $product --scratch-path $d/build-$tree-$product >> $log 2>&1
  fi
  echo $? > $d/results/raw/build-$tree-$product.exit
  echo "end $(date -Is) load $(cut -d' ' -f1-3 /proc/loadavg)" >> $log
done
