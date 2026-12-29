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
(D1) `p` is normal, since `|x y| >= 2^(e(x)+e(y)) >= 2^-970`). So `d = x y - p` is an integer multiple of `g`. For its size take the binade of `x y`, not of `p` *(review: the first version
bounded `|d|` by `ulp(p) / 2`, which is twice too small a claim when `p` rounds up to the next power of two)*: with
`E = e(x) + e(y)`, `2^E <= |x y| < 2^(E+2)`, so `x y` lies in the binade of exponent `E` or `E + 1`, where `Double`s are
`2^(E-52)` or `2^(E-51)` apart, and rounding to nearest moves it by at most half that spacing, whichever `Double` it lands
on (a power of two at the top of the binade included): `|d| <= 2^(E-52) = 2^52 g`. A multiple of `g` of magnitude at most `2^52 g` is a `Double` whenever
`g >= 2^-1074`, which is (D1). So the fused multiply-add, which rounds `d` once, returns `d`.

*Dekker's form.* This is the classical theorem (Dekker 1971; Muller et al., *Handbook of Floating-Point Arithmetic*, 2nd
ed., Theorem 4.8): in radix 2 with precision `p`, splitting at `s = ceil(p/2) = 27`, if no overflow occurs and
`e(x) + e(y) >= emin + p - 1`, then `e = x y - p` exactly. (D3) and (D2) are "no overflow": the largest intermediate is
`C x` and `C y`, below `2^996 (2^27 + 1) < 2^1024`, and the partial products are at most `|x y|` in sum. (D1) is the same
condition as for the fused form, for the same reason: the smallest partial product, `xl yl`, is a multiple of `g`.

So on (D1)–(D3) the two forms agree in both words, bit for bit, wherever `x y - p` is not zero.

*Where the error is exactly zero* (the product is a `Double`), the sign of the zero has to agree too. The fused form returns
`RN(x y - p)` with `x y = p`, an exact zero from operands that are not both zeros of one sign, which is `+0` in
round-to-nearest. In Dekker's form, `t1 = RN(RN(xh yh) - p)`: if it is zero it is a difference of equal nonzero numbers, `+0`.
Each later step adds a term to a running value; an exact-zero sum in round-to-nearest is `-0` only if both addends are `-0`,
and the running value is never `-0` (it starts as `+0` or nonzero, and a sum that is exactly zero with a `+0` or two
cancelling nonzero addends is `+0`). So `e = +0` whenever it is zero, in both forms. (With a zero *operand* this argument
fails, because `p` is itself a zero and `t1` can be `-0`; zero operands are outside (D1)–(D3) and outside the guard, and the
comparison finds 16 of 258 such pairs differing in the second word's sign.)

## Outside the common domain: what each returns

| Input | Dekker's form | Fused form | Same? |
|---|---|---|---|
| `x` or `y` a NaN | `(nan, nan)` | `(nan, nan)` | yes, up to payload (measured: all 79 pairs) |
| an infinity times a nonzero finite | `(±inf, nan)`: `RN(C · inf)` is infinite and `s - g` is `inf - inf` | `(±inf, nan)`: the fused operation is `inf - inf` | yes, up to the NaN's payload (measured: all 152 pairs) |
| `x = ±0` or `y = ±0`, the other finite | `(±0, e)` with `e` a zero whose sign comes from five additions | `(±0, ±0)` | **the second word's sign differs** at some sign combinations (measured: 16 of 258 pairs) |
| `|x| >= 2^1024 / (2^27 + 1)`, just under `2^997`, product finite ((D3) fails) | `(p, nan)`: `C x` overflows, `s - g` is `inf - inf` | `(p, x y - p)` exactly | **differ** (measured: 247,102 of 294,080 pairs with an operand of `2^996` or more; the rest are below the true threshold) |
| product overflows ((D2) fails) | `(±inf, nan)` | `(±inf, ∓inf)` | **differ** (measured: all 507,394 pairs) |
| `e(x) + e(y) < -970` ((D1) fails), product not zero | `e` is a sum of partial products some of which were rounded to the subnormal grid or to zero: not `x y - p` in general | `e = RN(x y - p)`, the true error rounded once to the subnormal grid | **differ often** (measured: 619,029 of 1,620,023 pairs; and 259,529 of 518,393 where the product itself rounds to zero) |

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

## Assumptions the claim rests on that are not arithmetic *(review)*

- **`addingProduct` is fused.** The guard is taken for any type whose *format* is binary64 (`hasBinary64Format`), and the
  second word is that type's `(-p).addingProduct(x, y)`. `FloatingPoint` requires `addingProduct` to be the fused operation,
  rounded once. A conforming type whose `addingProduct` were instead `self + a * b`, rounded twice, would get a wrong second
  word here on arm64 and nothing would say so. The two types in this repository that have the format qualify: `Double`,
  whose `addingProduct` is the `fmadd` instruction on arm64, and the tests' `NotBinary`, which forwards to
  `Double.addProduct` (`Tests/BusinessMathTests/Support/NotBinary.swift:80`). The check is on the format, not on the name
  `Double`, for the reason given for the two-digit divide (a forwarding type is compared with `Double` bit for bit); I found
  no cheap test that would fail safe for a type that breaks the protocol's contract.
- **No library call.** On arm64 `Double.addingProduct` compiles to the instruction: the release binary of `decimal-sweep`
  imports no `fma` symbol and the reviewer found one `fnmul` and one `fmadd` at `-O`. Off arm64 the fused form is not
  compiled at all: `exactProductByFusedMultiplyAdd` and the branch that calls it are inside `#if arch(arm64)`, so no path
  on another architecture can reach `addingProduct` for a binary type through this file, whatever a later caller does.
- **Evidence is macOS arm64 only.** `#if arch(arm64)` also selects Linux on arm64. The instruction is the same base AArch64
  `fmadd` and the argument above does not mention the operating system, but no comparison, sweep or test has been run on
  Linux arm64 (CI's Linux is x86-64, where this change compiles to nothing). That is a gap in the evidence, not in the
  derivation.

## Not covered

Any format but binary64 (the decimal type already takes a fused product, in its own radix, and is not touched; `Float` and
80-bit types keep Dekker's form); any platform but arm64; directed rounding modes.

## What the comparison showed (added after it was run; `RESULT.txt`)

- **Inside the guard: 17,689,762 pairs, no disagreement in either word.**
- Outside the guard but inside (D1)–(D3) (an operand between `2^960` and `2^996`; a product above `2^960`; a product below
  `2^-960` with exponents summing to `-970` or more): 2,442,293 pairs, no disagreement, as the claim says.
- Outside (D1)–(D3): the classes of the table, with the counts now in it. These are what the guard sends to Dekker's form.
