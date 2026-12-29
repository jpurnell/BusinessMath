#!/usr/bin/env python3
"""Decimal128 arguments for the gamma bit-identity check: every whole number from 1 to 2200 (the exact branch below
200, the shifted one above), every half-integer below 2200, 1, 2 and 48 and their neighbours, powers of ten from
1e-150 to 1e3, negative arguments beside the poles,, the overflow edge 2124.5..2124.6 in steps of 0.001, and k/1000 for k = 1..3000. DecimalDiff adds
neighbours at +-1 and +-2 units in the last place. Computes; draws nothing.
    python3 -I gamma_hard_arguments.py OUT
"""
import sys

lines = [str(n) for n in range(1, 2201)]
lines += [f"{n}.5" for n in range(0, 2200)]
lines += ["1", "2", "48", "47.5", "48.5"]
lines += [f"1E{k}" for k in range(-150, 4)]
lines += [f"2124.{k:03d}" for k in range(500, 601)]
lines += [f"{k}E-3" for k in range(1, 3001)]
lines += ["80", "79.5", "80.5", "199.5", "200.25"]
# Beside the poles: -n +- 10^-k, and -n - 1/2, for n = 1..200 (the reflection branch, which has no fast path).
for n in range(1, 201):
    for k in (3, 10, 20, 30):
        lines += [f"-{n}.{'0' * (k - 1)}1", f"-{n - 1}.{'9' * k}"]
    lines.append(f"-{n}.5")
with open(sys.argv[1], "w") as f:
    f.write("# gamma_hard_arguments.py (see the docstring)\n")
    f.write("\n".join(lines) + "\n")
print(len(lines))
