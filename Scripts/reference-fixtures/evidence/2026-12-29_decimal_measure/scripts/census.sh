#!/bin/bash
# census.sh BIN SEED TOTAL CHUNKS OUTDIR : the trap census. CHUNKS processes, each over its share of indices 0..<TOTAL of
# PowCensus's draws. A process that dies (any nonzero exit) has trapped at the index after the last line it wrote; the
# index, the exit status and the input go to OUTDIR/traps.txt and the run resumes at the next index.
bin=$1; seed=$2; total=$3; chunks=$4; out=$5
mkdir -p $out; : > $out/traps.txt
per=$(( (total + chunks - 1) / chunks ))
for c in $(seq 0 $((chunks - 1))); do
  (
    start=$(( c * per )); end=$(( start + per )); [ $end -gt $total ] && end=$total
    f=$out/chunk-$c.tsv; : > $f
    while [ $start -lt $end ]; do
      $bin run $seed $end $start $f > /dev/null 2> $out/chunk-$c.err
      status=$?
      [ $status -eq 0 ] && break
      last=$(tail -n 1 $f | cut -f1)
      if [ -z "$last" ] || [ "$last" -lt "$start" ]; then crash=$start; else crash=$((last + 1)); fi
      echo "$crash status $status input $($bin input $seed $end $crash)" >> $out/traps.txt
      start=$((crash + 1))
    done
    echo "chunk $c done $(wc -l < $f) lines" > $out/chunk-$c.done
  ) &
done
wait
total_lines=$(cat $out/chunk-*.tsv | wc -l)
echo "lines $total_lines traps $(wc -l < $out/traps.txt)" > $out/summary.txt
