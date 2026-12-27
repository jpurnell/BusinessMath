#!/bin/zsh
# quiet_harness.sh OUTDIR MAXLOAD MAXWAIT : waits until the 1-minute load is below MAXLOAD and no build or test process runs
# (never kills anything), then times trees A (45a6ae7d), C (1deba122) and D (head) twice each, alternated, logging the load.
set -u
W=/Users/jpurnell/agent-work; out=$1; maxload=${2:-3}; maxwait=${3:-43200}
mkdir -p $out
busy() { ps -Ao pid,comm | awk '{n=$2; sub(".*/","",n)} n=="quality-gate"||n=="swift-test"||n=="swift-build"||n=="xctest"||n=="swiftpm-testing-helper"||n=="swift-frontend" {print $1, n}' }
load1() { sysctl -n vm.loadavg | awk '{print $2}' }
start=$(date +%s)
while true; do
	b=$(busy); l=$(load1)
	if [[ -z "$b" ]] && (( l < maxload )); then break; fi
	if (( $(date +%s) - start > maxwait )); then echo "GAVE UP WAITING after ${maxwait}s: load $l; busy: $(echo $b | tr '\n' ' ')" > $out/log.txt; exit 3; fi
	sleep 20
done
{
	echo "waited $(( $(date +%s) - start ))s for load1 < $maxload and no build or test process; $(date)"
	for run in 1 2; do
		for t in A C D; do
			echo "== tree $t run $run load before: $(sysctl -n vm.loadavg) busy: $(busy | tr '\n' ' ')"
			$W/ds-trees/build-$t/release/DecimalBench time --out $out/$t-time-$run.csv --run $run > $out/$t-time-$run.log 2>&1
			echo "   exit $? load after: $(sysctl -n vm.loadavg) busy: $(busy | tr '\n' ' ')"
		done
	done
	echo "finished $(date)"
} > $out/log.txt 2>&1
