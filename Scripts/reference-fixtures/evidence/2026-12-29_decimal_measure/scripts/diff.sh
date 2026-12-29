#!/bin/bash
# diff.sh LABEL BEFORE AFTER FUNCTIONS... : the bit-identity check, untimed.
# Every function in FUNCTIONS is evaluated by DecimalDiff built against tree BEFORE and against tree AFTER, on the
# drawn classes (seed 20261229) and on results/trig_hard_arguments.txt with neighbours; the two output files of each
# job are compared with cmp. Results: results/diff/LABEL/summary.txt (one line per job: SAME or DIFFER, digests).
d=$HOME/decimal-speed-20261229; label=$1; before=$2; after=$3; shift 3
out=$d/results/diff/$label; mkdir -p $out
seed=20261229
jobs=()
for f in "$@"; do
  for spec in "moderate 1000000" "all 1000000" "short 200000" "tiny 200000"; do
    set -- $spec; cls=$1; n=$2
    jobs+=("draw $f $cls $seed $n")
  done
  [ -f $d/results/hard-$f.txt ] && jobs+=("file $f $d/results/hard-$f.txt")
done
run() { # tree job...
  tree=$1; shift
  bin=$d/build-$tree-DecimalDiff/release/DecimalDiff
  name=$(echo "$@" | tr ' /' '__' | sed 's/_home_jpurnell_decimal-speed-20261229_results_//')
  if [ "$1" = draw ]; then $bin "$@" $out/$name.$tree.txt > $out/$name.$tree.log 2>&1; else $bin file $2 $3 $out/$name.$tree.txt > $out/$name.$tree.log 2>&1; fi
  echo $? > $out/$name.$tree.exit
}
pids=()
for j in "${jobs[@]}"; do
  run $before $j & pids+=($!)
  run $after $j & pids+=($!)
  while [ $(jobs -rp | wc -l) -ge 10 ]; do sleep 1; done
done
wait
: > $out/summary.txt
for j in "${jobs[@]}"; do
  name=$(echo "$j" | tr ' /' '__' | sed 's/_home_jpurnell_decimal-speed-20261229_results_//')
  eb=$(cat $out/$name.$before.exit); ea=$(cat $out/$name.$after.exit)
  if [ "$eb" = 0 ] && [ "$ea" = 0 ] && cmp -s $out/$name.$before.txt $out/$name.$after.txt; then v=SAME; else v=DIFFER; fi
  echo "$v $name exit $eb/$ea lines $(wc -l < $out/$name.$after.txt) | $(cat $out/$name.$before.log) | $(cat $out/$name.$after.log)" >> $out/summary.txt
done
echo done > $out/done
