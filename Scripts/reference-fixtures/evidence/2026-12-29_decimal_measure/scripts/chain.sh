#!/bin/bash
# chain.sh: the timed passes, one after another, each gated by run.sh on load1 <= 2 and no build running.
cd $HOME/decimal-speed-20261229
for label in 1 2 3; do bash scripts/run.sh time $label; done
for label in 1 2; do bash scripts/run.sh itime $label; done
echo done > results/raw/chain.done
