#!/usr/bin/env python3
"""The input grids of `HoistedConstantBitIdentityTests`, as raw bit patterns.

    python3 generate_hoisted_constant_draws.py      # on macOS only

Writes Tests/BusinessMathTests/Fixtures/hoistedConstantDraws.json.

The fold table in `HoistedConstantExpectedFolds.swift` was recorded on macOS from inputs that the test drew itself: SplitMix64
(seed per grid), a probability `1e-6 + u (1 - 2e-6)` and two log-uniform shapes `exp(log(low) + u (log(high) - log(low)))`. The
shapes pass through the C library's `log` and `exp`, whose last bit differs between Darwin and glibc, so on Linux the test drew
different inputs and could not say whether the library's results differ. This script draws the same grids once, on Darwin, and
stores every input as the hexadecimal bit pattern of its `Double`; the test reads the file and calls no transcendental function to
make its inputs.

It must run on Darwin: Python's `math.log` and `math.exp` are the platform C library's, which is what makes these the recorded
grids. It refuses to run anywhere else. The test `HoistedConstantBitIdentityTests.fixtureIsTheDarwinDraws` (Darwin only) draws
the grids again in Swift and compares every bit pattern with this file, so the two implementations check each other.

Nothing here is random beyond SplitMix64 at the fixed seeds; there is no oracle, only inputs.
"""

import hashlib
import json
import math
import platform
import struct
import sys
from pathlib import Path

MASK = (1 << 64) - 1
OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "hoistedConstantDraws.json"

# name, seed, count, lowest shape, highest shape: the three grids of the test, in its order.
GRIDS = [
    ("main", 0x0A11, 2000, 0.05, 60.0),
    ("largeDouble", 0x0A12, 300, 60.0, 3000.0),
    ("largeDecimal", 0x0A13, 40, 60.0, 3000.0),
]


class SplitMix64:
    """Vigna's splitmix64: add the golden gamma, then mix."""

    def __init__(self, seed):
        self.state = seed & MASK

    def next(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        return z ^ (z >> 31)


def unit(rng):
    """`Double(next >> 11) / 2^53`, exact."""
    return float(rng.next() >> 11) / 9007199254740992.0


def log_uniform(rng, low, high):
    """The test's `logUniform`, operation for operation in IEEE double."""
    u = unit(rng)
    span = math.log(high) - math.log(low)
    exponent = math.log(low) + u * span
    return math.exp(exponent)


def bits(value):
    return format(struct.unpack(">Q", struct.pack(">d", value))[0], "016x")


def grid(seed, count, low, high):
    rng = SplitMix64(seed)
    rows = []
    for _ in range(count):
        u = unit(rng)
        p = 1e-6 + u * (1 - 2e-6)
        a = log_uniform(rng, low, high)
        b = log_uniform(rng, low, high)
        rows.append([bits(p), bits(a), bits(b)])
    return rows


def main():
    # arm64 macOS, not Darwin in general: x86_64 macOS's log and exp differ from arm64's at 15 of the 2,000 main draws and
    # 3 of the 300 large ones (HoistedConstantBitIdentityTests.recordedOnThisPlatform, 2026-12-23).
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        sys.exit("refusing to run: the recorded grids are arm64 macOS's log and exp; this is "
                 + platform.system() + " " + platform.machine())
    grids = {}
    for name, seed, count, low, high in GRIDS:
        grids[name] = {"seed": format(seed, "#06x"), "count": count, "shapeLow": repr(low), "shapeHigh": repr(high),
                       "draws": grid(seed, count, low, high)}
    payload = {
        "reference": "SplitMix64 draws of HoistedConstantBitIdentityTests, shapes through Darwin's log and exp "
                     "(Scripts/reference-fixtures/generate_hoisted_constant_draws.py); each draw is [p, a, b] as Double bit "
                     "patterns in hexadecimal",
        "grids": grids,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
