#!/bin/zsh
# quiet_bench.sh OUT BASE_BIN HEAD_BIN OPS_BASE OPS_HEAD [MAX_LOAD] [MAX_WAIT_SECONDS]
# Waits until the 1-minute load average is at or below MAX_LOAD (default 12) and no build or test process is running (never
# kills anything), then runs each binary's benchmark twice, alternated, recording the load before and after each run.
set -u
out=$1; base=$2; head=$3; opsbase=$4; opshead=$5; maxload=${6:-12}; maxwait=${7:-14400}
busy() { ps -Ao pid,comm | awk '{n=$2; sub(".*/","",n)} n=="quality-gate"||n=="swift-test"||n=="swift-build"||n=="xctest"||n=="swiftpm-testing-helper"||n=="swift-frontend" {print $1, n}' }
load1() { sysctl -n vm.loadavg | awk '{print $2}' }
start=$(date +%s)
while true; do
	b=$(busy); l=$(load1)
	if [[ -z "$b" ]] && (( l <= maxload )); then break; fi
	if (( $(date +%s) - start > maxwait )); then echo "GAVE UP WAITING after ${maxwait}s: load $l; busy: $(echo $b | tr '\n' ' ')" > $out; exit 3; fi
	sleep 20
done
{
	echo "waited $(( $(date +%s) - start ))s for load1 <= $maxload and no build or test process; $(date)"
	for run in 1 2; do
		echo "== BASE run $run load before: $(sysctl -n vm.loadavg)"
		$base bench --only $opsbase | grep -E "^[a-zA-Z].*[0-9]x"
		echo "   load after: $(sysctl -n vm.loadavg)  busy: $(busy | tr '\n' ' ')"
		echo "== HEAD run $run load before: $(sysctl -n vm.loadavg)"
		$head bench --only $opshead | grep -E "^[a-zA-Z].*[0-9]x"
		echo "   load after: $(sysctl -n vm.loadavg)  busy: $(busy | tr '\n' ' ')"
	done
	echo "finished $(date)"
} > $out 2>&1
