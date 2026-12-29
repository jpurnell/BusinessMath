#!/bin/bash
# step3c.sh: the gamma near-tie fixture rows (tree s6), then s6m: s6 with halfLogTwoPi lowered by 2^-160 (an error in
# log Gamma that no random gamma test sees), to show the committed tests now fail. Exit codes to files; nothing piped.
d=$HOME/decimal-speed-20261229; r=$d/results/raw
source $HOME/starscream-env.sh
filter="GammaFastPath|DecimalFastPath|Float192TrigConstantFacts|Float192ConstantFacts|RealDecimal128Function|ZivRounding"
cd $d/s6/BusinessMath
swift test --scratch-path $d/build-s6-tests --filter "$filter" > $r/test-s6.log 2>&1; echo $? > $r/test-s6.exit
mkdir -p $d/s6m/BusinessMath
tar -cf $d/s6m.tar -C $d/s6/BusinessMath . && tar -xf $d/s6m.tar -C $d/s6m/BusinessMath
python3 - <<'PY'
import os, re
p = os.path.expanduser("~/decimal-speed-20261229/s6m/BusinessMath/Sources/BusinessMathDecimal/Float192Constants.swift")
s = open(p).read()
m = re.search(r"static let halfLogTwoPi: Float192 = Float192\(negative: false, exponent: (\d+), high: 0x([0-9a-f]+), middle: 0x([0-9a-f]+), low: 0x([0-9a-f]+)\)", s)
e, h, mi, lo = int(m.group(1)), int(m.group(2), 16), int(m.group(3), 16), int(m.group(4), 16)
sig = (h << 128) | (mi << 64) | lo
sig -= 1 << (192 - e - 160)        # value 2^-160 lower: one unit is 2^(e-192)
h, mi, lo = sig >> 128, (sig >> 64) & (2**64 - 1), sig & (2**64 - 1)
new = f"static let halfLogTwoPi: Float192 = Float192(negative: false, exponent: {e}, high: 0x{h:016x}, middle: 0x{mi:016x}, low: 0x{lo:016x})"
s = s[:m.start()] + new + s[m.end():]
open(p, "w").write(s)
PY
diff $d/s6/BusinessMath/Sources/BusinessMathDecimal/Float192Constants.swift $d/s6m/BusinessMath/Sources/BusinessMathDecimal/Float192Constants.swift > $r/test-s6m-mutation.diff
cd $d/s6m/BusinessMath
swift test --scratch-path $d/build-s6m-tests --filter "GammaFastPath|DecimalFastPath" > $r/test-s6m.log 2>&1; echo $? > $r/test-s6m.exit
echo done > $r/step3c.done
