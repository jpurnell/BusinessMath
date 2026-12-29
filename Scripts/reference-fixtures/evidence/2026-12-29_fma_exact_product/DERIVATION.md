# The exact product by a fused multiply-add on arm64: same two words as Dekker's product, and where

Written 2026-12-28/29, before the comparison in `RESULT.txt` was run and before any library code was changed. Standalone; the
code it describes is `exactProduct` and `exactProductBySplitting` in
`Sources/BusinessMath/Statistics/SpecialFunctions/doubleWordArithmetic.swift`.

## The owner's constraints, as given

Hardware FMA only, and only on arm64 (`#if arch(arm64)`, where `Double.addingProduct` is the `fmadd` instruction, part of the
base AArch64 instruction set). No C library `fma` may decide any result. No software emulation on other platforms. Every
other platform keeps Dekker's product, unchanged, so its results and its code path are untouched by construction.

## Notation

IEEE 754 binary64, rounding to nearest, ties to even: precision `p = 53`, `emin = -1022`, smallest subnormal `2^-1074`.
`RN` is the rounding. For a nonzero finite `x`, `e(x)` is its exponent: `2^e(x) <= |x| < 2^(e(x)+1)`; for a subnormal `x`,
`e(x)` is still the exponent of its leading bit. `ulp(x) = 2^(max(e(x), emin) - 52)`.

## The two forms

**Dekker's product with Veltkamp's splitting** (what the library has), with `C = 2^27 + 1`:

```
split(x):   s = RN(C x);  g = RN(s - x);  h = RN(s - g);  l = RN(x - h)          returns (h, l)
dekker(x, y):
  p  = RN(x y)
  (xh, xl) = split(x);  (yh, yl) = split(y)
  t1 = RN(RN(xh yh) - p)
  t2 = RN(t1 + RN(xh yl))
  t3 = RN(t2 + RN(xl yh))
  e  = RN(t3 + RN(xl yl))                                                         returns (p, e)
```

**The fused form:**

```
fused(x, y):
  p = RN(x y)
  e = RN(x y - p)          one fused multiply-add: the exact product less p, rounded once     returns (p, e)
```

Both begin with the same multiplication, so **`p` is the same bit pattern in both for every input whatever**, including
NaNs, infinities and zeros. Only `e` can differ.

## The common domain

**Claim.** Let `x`, `y` be finite and nonzero with

- (D1) `e(x) + e(y) >= emin + p - 1 = -970`,
- (D2) `|x y| < 2^1024 (1 - 2^-54)` (the product does not overflow), and
- (D3) `|x| < 2^996` and `|y| < 2^996` (the splitting does not overflow).

Then both forms return `e = x y - p` exactly, hence the same two words.

*The fused form.* Write `x = X 2^(e(x)-52)`, `y = Y 2^(e(y)-52)` with integers `|X|, |Y| < 2^53` (true of subnormals too, with
`e` replaced by `emin`, which only makes the grid finer than needed). Then `x y` is an integer multiple of `g = 2^(e(x)+e(y)-104)`.
So is `p`: it is `x y` rounded to a grid at least as coarse (`ulp(p) >= 2^(e(x)+e(y)-52) >= g` when `p` is normal, and under
(D1) `p` is normal, since `|x y| >= 2^(e(x)+e(y)) >= 2^-970`). So `d = x y - p` is an integer multiple of `g`, and
`|d| <= ulp(p) / 2 <= 2^(e(x)+e(y)+1-53) = 2^52 g`. A multiple of `g` of magnitude at most `2^52 g` is a `Double` whenever
`g >= 2^-1074`, which is (D1). So the fused multiply-add, which rounds `d` once, returns `d`.

*Dekker's form.* This is the classical theorem (Dekker 1971; Muller et al., *Handbook of Floating-Point Arithmetic*, 2nd
ed., Theorem 4.8): in radix 2 with precision `p`, splitting at `s = ceil(p/2) = 27`, if no overflow occurs and
`e(x) + e(y) >= emin + p - 1`, then `e = x y - p` exactly. (D3) and (D2) are "no overflow": the largest intermediate is
`C x` and `C y`, below `2^996 (2^27 + 1) < 2^1024`, and the partial products are at most `|x y|` in sum. (D1) is the same
condition as for the fused form, for the same reason: the smallest partial product, `xl yl`, is a multiple of `g`.

So on (D1)–(D3) the two forms agree in both words, bit for bit. Signs of zero: `d = 0` can occur (an exactly representable
product). The fused form returns `RN(x y - p)` with `x y = p` exactly, which is `+0` under round-to-nearest. Dekker's last
additions also sum to an exact zero of terms that are not all `-0`... this is **not** derived here; whether the two zeros
have the same sign in every case is left to the guard below (which does not exclude it) and to the bitwise comparison, which
includes exactly representable products in every category. If the comparison shows a signed-zero disagreement inside the
guard, the guard must exclude `d = 0` or the change is not made.

## Outside the common domain: what each returns

| Input | Dekker's form | Fused form | Same? |
|---|---|---|---|
| `x` or `y` a NaN | `(nan, nan)` | `(nan, nan)` | payloads not derived |
| an infinity times a nonzero finite | `(±inf, nan)`: `RN(C·inf)` is inf, `g = inf - inf = nan` | `(±inf, nan)`: `inf - inf` inside the fused operation... `fma(inf, y, -inf)` is `nan` | both words nan-or-inf; not derived further |
| `x = ±0` or `y = ±0`, the other finite | `(±0, e)` with `e` a zero whose sign comes from five additions | `(±0, ±0)` | **signs of the second word not derived** |
| `|x| >= 2^996` or so, product finite ((D3) fails) | `(p, nan)`: `C x` overflows, `s - g` is `inf - inf` | `(p, x y - p)` exactly | **differ** |
| product overflows ((D2) fails) | `(±inf, nan)` | `(±inf, ∓inf)` or `nan` | may differ |
| `e(x) + e(y) < -970` ((D1) fails), product not zero | `e` is a sum of partial products some of which were rounded to the subnormal grid or to zero: not `x y - p` in general | `e = RN(x y - p)`, the true error rounded once to the subnormal grid | **may differ**; neither is exact in general |

So the two forms are **not** the same function. They are the same on (D1)–(D3), and the library must not let the fused form
answer anywhere else, because the rule is that no result at any input the code can reach may differ from today's.

## The guard

Showing that every caller stays inside (D1)–(D3) is possible for most (the scaled arithmetic keeps leading words within
`2^±64`; `DoubleDiscrete` checks `2^±960`), but not cleanly for all: `canSplitWithReciprocal` admits operands to about
`2^±995`, the gamma series' first term divides numbers down to `2^-990`, and several callers form products of raw arguments
(`exactProduct(t, t)`, `exactProduct(delta, delta)`) whose range is whatever the user passed. So the fused form is
**guarded**, and everything outside the guard takes Dekker's form exactly as today:

```
exactProduct(x, y), binary64 format, arm64:
  p = RN(x y)
  if 2^-960 <= |p| <= 2^960  and  |x| <= 2^960  and  |y| <= 2^960:
        return (p, RN(x y - p))          fused
  return dekker(x, y)                    unchanged; recomputes p, to the same bits
```

**The guard implies (D1)–(D3).** If the guard holds then `x`, `y` are finite (an infinity or a NaN fails `|·| <= 2^960`; a NaN
`p` fails both comparisons) and nonzero (`|p| >= 2^-960 > 0`).
(D3): `|x|, |y| <= 2^960 < 2^996`. (D2): `|p| <= 2^960` is finite, so the product did not overflow.
(D1): `|x y| >= |p| (1 - 2^-53) >= 2^-960 (1 - 2^-53) > 2^-961`, and `|x y| < 2^(e(x)+e(y)+2)`, so `e(x) + e(y) > -963`.

Four comparisons and three absolute values, on numbers already in registers; the fused branch is then 2 operations where
Dekker's is 17.

**What the guard costs in reach.** A product below `2^-960` or above `2^960`, or with an operand above `2^960`, takes
Dekker's form: the same result as today, at today's speed. No caller's hot path is there.

**The claim of the change, in one line.** On arm64, for every pair of `Double`s, `exactProduct` returns the same two bit
patterns after the change as before it: inside the guard by the theorem above, outside it because the same code runs.

## What the comparison must show (run after this was written)

`ExactProductComparisonTests` draws operand pairs from `DeterministicRNG` and compares the two forms bitwise:

1. **Inside the guard: zero disagreements in either word**, in every category (random, powers of two, near the guard's
   edges from inside, exactly representable products, operands with few bits, equal operands, cancellation in the
   splitting). Any disagreement means the derivation is wrong, and the change stops.
2. Outside the guard: counted by class (split overflow, product overflow, underflow below (D1), zeros with each sign, an
   infinity, a NaN), with whether they agree, for the record. These are what the guard exists to send to Dekker's form.

## Not covered

Any format but binary64 (the decimal type already takes a fused product, in its own radix, and is not touched; `Float` and
80-bit types keep Dekker's form); any platform but arm64; directed rounding modes.
