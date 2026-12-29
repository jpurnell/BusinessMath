# The Float192 fast path of sin, cos and tan: derivation (2026-12-29)

This is the derivation behind `Sources/BusinessMathDecimal/Float192Trigonometry.swift`. It is written for review. The
code is not to be trusted until this has been reviewed.

**What is claimed.** The fast path returns a result only where a proved error bound fixes the result's rounding to 34
digits. Then the result is the correctly rounded value, and so it equals what the `Wide` path returns. The one
exception would be a `Wide` defect, and any disagreement would expose one. Everywhere else the fast path returns
`nil` and the `Wide` path answers exactly as before. **A wrong result needs a wrong bound. A loose bound only costs
speed.**

## 0. Contract used, and nothing else

Write `u = 2^-191`. The following facts are used:

- **Float192 operations** (`Float192.swift:14-35`). Each operation returns its exact result rounded toward zero, so
  the result is `exact·(1 − δ)` with `0 ≤ δ < u`. This covers `multiplied(by:)`, `multiplied(bySmall:)`,
  `divided(bySmall:)`, `adding`, `subtracting`, and does not depend on the signs. Negation is exact.
  `reciprocal()` is within `8u` relative.
- **Decimal128 to Float192.** `ZivRounding.float(x)` (`ZivRounding.swift:108-125`) returns `x̂` with `|x̂ − x| ≤ 2u|x|`.
  It returns `nil` outside the table of powers of ten (decimal exponents −150 to 150).
- **Table constants.** Each is within `2^-192 = u/2` relative (`generate_float192_constants.py`, `limbs`): `π/2`
  (`halfPi`), and the coefficients `a_j = (−1)^j/(2j+1)!` (`sineSeries`, j = 0…21) and `b_j = (−1)^j/(2j)!`
  (`cosineSeries`, j = 0…22).
- **Horner's rule.** `Float192Math.polynomial` (`Float192Functions.swift:33-42`) evaluates `p ← p·t + c_j`, and the
  step error is the recurrence stated at `Float192Functions.swift:18-22`:
  `E_k ≤ |t|E_{k+1} + u(|P_{k+1}||t| + |c_k|/2 + |P_k|)`.
- **The acceptance test.** `ZivRounding.decide` (`ZivRounding.swift:143-217`, derived at `:1-48`) accepts only when
  every number within the bound of `v` rounds, half to even, to the same Decimal128. It rejects ties outright, and
  it rejects any bound weaker than 70 bits.

The facts about the two series quoted below are asserted by `generate_float192_constants.py --check`. Its output
on 2026-12-29 (mpmath 1.4.1, 130 digits):

```
sine series: first omitted term at |r| = 0.8 is 2^-200.45129
cosine series: first omitted term at |r| = 0.8 is 2^-206.61871
sine Horner: 1.8925u absolute, |S'| <= 0.17758
cosine Horner: 2.71664u absolute, |C'| <= 0.555066
at |r| = 0.8: sin(r)/r >= 0.89669511, cos(r) >= 0.69670671
```

Second-order terms (products of two errors) are absorbed into the last digit of each stated constant, which is
rounded up, never down. Everywhere except in section 6 every error involved is at most a few hundred `u`, so a
product of two is at most about `2^-370`. **The exception is tan after reduction (section 6),** where a factor's
relative error may be as large as `2^-10`, by the guard there. Its second-order term is therefore not negligible,
and section 6 carries it explicitly.

## 1. Domain, and what happens outside it

The fast path works on `|x|`, with the sign restored at the end: sin and tan are odd, cos is even. It requires:

1. `x` finite and nonzero, with a decimal exponent in the table, so that `ZivRounding.float` succeeds. Zero, NaN and
   infinities are answered before the fast path is consulted, exactly as before (`WideTrigonometry.swift`, `sin`, `cos`,
   `tan`). The smallest such `|x|` is about `10^-150`, and arguments below it are declined.
2. `|x̂| < 2^40`: `x̂.exponent ≤ 40`, so `|x| < 2^40(1 + 2u)`, about `1.0995·10^12`.
3. The computed reduced argument satisfies `|r̂| < 0.8`: see section 2.

**Beyond any of these, the function returns `nil` and the `Wide` path answers.** That path reduces with up to 6,900
digits of 2/π and retries when digits are lost, so the whole Decimal128 range, up to `10^6145`, keeps its present
behaviour.

The derivation does not depend on how close a 34-digit decimal can come to a multiple of π/2, which is the
Kahan–McDonald/Ng question. The reduction error is bounded in *absolute* terms (section 2), and near a multiple of π/2
the result is small, so the bound becomes weak relative to it and the acceptance test rejects. The closest approach
affects only how often the test rejects. It never affects whether an accepted result is right. The supported range
needs `π/2` to 192 bits and no more: section 2 shows that the stored constant's error, `u/2` relative times `k`, is
below the error the conversion of `x` already carries.

## 2. Reduction (`trigonometricReduction`)

1. `x̂ = float(|x|)`, `|x̂ − x| ≤ 2u·x`.
2. `k = round(x̂·0.6366197723675814)` in `Double`. Any whole number serves, because step 4 checks what is needed.
   `k < 2^40·0.64 < 2^64`, so `UInt64(exactly:)` succeeds for every `x̂` in the domain.
3. If `k = 0`, then `r̂ = x̂`: no operation, so no error beyond step 1.
   Otherwise `P̂ = halfPi.multiplied(bySmall: k)` and `r̂ = x̂.subtracting(P̂)`.
4. Require `|r̂| < L`, where `L = Float192(4).divided(bySmall: 5) ≤ 0.8` (rounded toward zero, so `L ≤ 0.8`), compared
   exactly by `magnitudeIsAtLeast`. So `|r̂| < 0.8`.

**Error for `k ≥ 1`.** Write `r = x − k·π/2`, the exact value for the same `k`, with
`Ĉ = (π/2)(1 + β)`, `|β| ≤ u/2`, `P̂ = kĈ(1 − δ₁)` and `r̂ = (x̂ − P̂)(1 − δ₂)`. Then:

    r̂ − r = (x̂ − x) − (P̂ − kπ/2) − δ₂(x̂ − P̂)
    |x̂ − x|           ≤ 2u·x
    |P̂ − kπ/2|        ≤ (kπ/2)·(u/2 + u + u²/2) ≤ 1.5001u·(kπ/2)
    |δ₂(x̂ − P̂)|       = δ₂|r̂|/(1 − δ₂) ≤ 0.8001u
    kπ/2 = x − r      ≤ x + |r̂| + |r̂ − r| ≤ x + 0.8001

    E_red := |r̂ − r| ≤ 2u·x + 1.5001u·(x + 0.8001) + 0.8001u ≤ 3.5001u·x + 2.0003u.

The quadrant is `q = k mod 4`, and `x = kπ/2 + r` exactly. Then:

| q | sin x | cos x |
|---|---|---|
| 0 | sin r | cos r |
| 1 | cos r | −sin r |
| 2 | −sin r | −cos r |
| 3 | −cos r | sin r |

These identities hold for the exact `r`. The code evaluates the right-hand side at `r̂`, and the difference is charged
in section 4. That is valid even though `|r|` itself may exceed 0.8 by `E_red`: section 4 bounds `|g(r̂) − g(r)|` by
`|r̂ − r|`, because `|sin'| ≤ 1` and `|cos'| ≤ 1` everywhere.

## 3. The two series at `r̂` (`sineOfReduced`, `cosineOfReduced`)

`t̂ = r̂·r̂·(1 − δ₃)`, and `0 ≤ t̂ < 0.64`.

**Sine.** `Ŝ = polynomial(sineSeries, t̂)` approximates `S(t) = sin(√t)/√t` at `t = r̂²`. Its error has three parts:

- Horner at `|t̂| ≤ 0.64`, coefficients within `u/2`: at most `1.8925u` (checked).
- The error of `t̂`: `|S(t̂) − S(t)| ≤ max|S'|·|t̂ − t| ≤ 0.17758·0.64u = 0.1137u`.
- Truncation: the series alternates, and its terms decrease from the first omitted one, `|a_22|·t^22`, on, since
  their ratios are below `0.64/(44·45)`. So the omitted tail is below that term, which is `2^-200.45 < 0.0023u`.

So `|Ŝ − S(t)| ≤ 2.0085u`. With `S(t) ≥ 0.89669`, that is a relative `2.2399u`. Then `ŝ = r̂·Ŝ·(1 − δ₄)`, and

    |ŝ − sin r̂| ≤ 3.2400u·|sin r̂|                           (S1)

**Cosine.** `ĉ = polynomial(cosineSeries, t̂)`. Horner contributes `2.71664u`. The error of `t̂` contributes
`0.555066·0.64u = 0.35525u`. Truncation contributes `2^-206.6`. So:

    |ĉ − cos r̂| ≤ 3.0719u,   relative ≤ 3.0719/0.69670 = 4.4093u      (C1)

The Horner figures come from the recurrence of section 0, with `|P_k|` bounded by `Σ_{j≥k} |c_j| t^(j−k)` at
`t = 0.64`. That is the computation in `--check`, `horner_bound`. It bounds the exact partial sums, and the computed
ones differ by second-order terms.

## 4. The bound of sin and cos (`sineCosineBound`)

**Unreduced (`k = 0`; `x̂ < 0.8`, so `x < 0.8·(1 + 2u)`).** The result is relative to the exact `sin x` and `cos x`:

    sin: |ŝ − sin x| ≤ |ŝ − sin x̂| + |sin x̂ − sin x|
                     ≤ 3.2400u·|sin x̂| + 2u·x
         and x/sin x ≤ 1/0.89669 = 1.11521 on (0, 0.8], so 2u·x ≤ 2.2305u·sin x.
         Total ≤ (3.2400 + 2.2305 + 10^-50)u·|sin x| < 5.48u·|sin x| < 2^-188·|sin x|.
    cos: |cos x̂ − cos x| ≤ |x̂ − x|·sin(0.8001) ≤ 2u·0.8001·0.717426 = 1.1480u (sin 0.8001 = 0.717426), which is 1.6478u relative (cos x ≥ 0.6967);
         Total ≤ (4.4093 + 1.6478)u·|cos x| < 6.06u·|cos x| < 2^-188·|cos x|.

Declared: `.relative(bits: 188)`, which is `2^-188 = 8u`.

**Reduced (`k ≥ 1`).** Let `g` be the signed sine or cosine that section 2's table selects. Then:

    |v − f| ≤ |v − g(r̂)| + |g(r̂) − g(r)|
            ≤ max(3.2400u·0.71736, 3.0719u) + E_red          (|sin r̂| < sin 0.8 = 0.71736)
            ≤ 3.0719u + 3.5001u·x + 2.0003u
            = u·(3.5001·x + 5.0722).

With `e` the binary exponent of `x̂` (`x̂ < 2^e`), `x ≤ x̂(1 + 2.0001u) < 2^e·(1 + 2.0001u)`. Let `e' = max(e, 1)`. Then

    |v − f| ≤ u·(3.5002·2^e' + 5.0722) ≤ u·2^(e'+3),

because `8·2^e' − 3.5002·2^e' = 4.4998·2^e' ≥ 8.9996 > 5.0722` for `e' ≥ 1`.

Declared: `.absolute(exponent: e' − 188)`.

`ZivRounding` reads an absolute bound as `γ = (exponent of v) − 1 − ρ` bits relative (`ZivRounding.swift:60-72`), so the
window widens as `|v|` shrinks.

## 5. The acceptance test, and when it must reject

`ZivRounding.round(v, bound:)` returns the 34-digit value only when the whole interval `[v − λ|v|, v + λ|v|]` lies
strictly inside one rounding interval of the Decimal128 grid. It returns `nil` in four cases:

- the interval straddles a rounding boundary (the midpoint between two adjacent 34-digit numbers);
- `γ < 70`;
- `v = 0` (for example `r̂ = 0`);
- the result's decimal exponent is outside the table.

Every such `nil` sends the call to the `Wide` path.

No exact tie can arise. `sin`, `cos` and `tan` of a nonzero rational are transcendental (Lindemann–Weierstrass),
so the exact value is never a 34-digit number and never a midpoint. The correctly rounded value is therefore unique
and has no tie to break. Wherever the test accepts, the result is that value. The `Wide` path returns the same value
unless its 100-digit approximation lies on the wrong side of a boundary that the exact value is within about
`10^-66` of. That would be a `Wide` defect. It would show up as a mismatch in section 7, and the rule there is to stop
and report it.

### 5a. Encoding: the same value is not enough

The owner's rule is bit-identical results, and a Decimal128 value has several encodings. A decided result always has
a 34-digit coefficient: `ZivRounding.decide` returns a coefficient in `[10^33, 10^34)`. `Wide.decimal128()`
(`Wide.swift:456-486`) returns a 34-digit coefficient whenever the `Wide` value has 34 or more digits, and a shorter
one only when the `Wide` value is an exact short number.

For these four functions that happens in one place. The cosine series (`WideTrigonometry.swift`, `cosineTaylor`)
starts from `Wide.one`, a single digit. When its first term is below the stopping rule (`(r²/2)` more than 103 digits
below 1, so `|r|` below about 1e-51), the sum stays exactly one, and the reference returns `1E+0` (coefficient 1),
where the fast path returns `1.000000000000000000000000000000000` (coefficient 10^33, exponent −33).

The first bit-identity run found this: 6,839 of the million `cos` arguments of class `all`, and every one of them was
this pair of encodings (`raw/diff-s2-summary.txt`, `raw/diff-s2-cos-all-classes.txt`). The checks do not show the
sine series doing the same:

- The sine series starts from `Wide(x)`, whose coefficient is always widened to 34 digits (`Wide.swift:302-310`).
- `tan` multiplies a 34-digit sine by a reciprocal.
- `atan` sums from its argument, or subtracts from the 100-digit π/2.

**Rule** (`DecimalFastPath.value`): a decided `sin` or `cos` equal to ±1 is declined, and the reference answers. A
cosine series that stops at `Wide.one` has an exact value within about 1e-102 of ±1, which rounds to ±1, so every case
of the short encoding is declined. The cost is that arguments whose result rounds to ±1 take the slow path. Those are
arguments within about 1e-17 of a point where sine or cosine is ±1, including all `|x| < 1e-17` for `cos`.

## 6. tan (`tangentEstimate`)

`tan(kπ/2 + r)` is `sin r/cos r` for even `q` and `−cos r/sin r` for odd `q`. The code forms `ŝ·reciprocal(ĉ)`, or
`−ĉ·reciprocal(ŝ)`, at a cost of `8u` for the reciprocal and `u` for the product.

**Unreduced.** The relative errors of the two factors are `5.48u` and `6.06u`, from section 4, relative to the exact
`sin x` and `cos x`. The quotient's error is at most `5.48 + 6.06 + 8 + 1 = 20.54u` (plus second order), which is
below `32u = 2^-186`. Declared: `.relative(bits: 186)`.

**Reduced.** By section 4, each of `ŝ` and `ĉ` is within `A = 2^(e'−188)` of the exact `sin r` and `cos r`: sine
`3.24u·0.7174 + E_red`, and cosine `3.072u + E_red`, both at most `u·2^(e'+3)`. Let `es` and `ec` be the binary
exponents of `ŝ` and `ĉ`, so `|ŝ| ≥ 2^(es−1)`, and let `m = min(es, ec)`. The code requires
`A ≤ 2^(m−11)`, that is `e' − 188 ≤ m − 11`, and returns `nil` otherwise. Then:

    |sin r| ≥ |ŝ| − A ≥ 2^(es−1)·(1 − 2^-10), so rel(ŝ) ≤ A/|sin r| ≤ 2^(e'−187−es)·1.001 ≤ 2^(e'−187−m)·1.001,

and the same for `ĉ`.

**The second-order term, explicitly.** By the guard, each of `ε_s = rel(ŝ)` and `ε_c = rel(ĉ)` is at most
`2^(m−11)/(2^(es−1)(1 − 2^-10)) ≤ 2^-10·1.001`, far from negligible. Write the computed quotient as
`(1 + ε_s)(1 + ε_r)(1 − δ)/(1 + ε_c)` times the exact one, with `|ε_r| ≤ 8u` (the reciprocal) and `0 ≤ δ < u` (the
product). Its relative error is at most

    (ε_s + ε_c + 9u + ε_s·9u)/(1 − ε_c) ≤ (ε_s + ε_c)·1.0011 + 9.02u.

That is the first-order sum, times `1/(1 − 2^-10·1.001) ≤ 1.0011`. The cross term `ε_s·ε_c` does not appear,
because `(1 + ε_s)/(1 + ε_c) − 1 = (ε_s − ε_c)/(1 + ε_c)`. With `ε_s + ε_c ≤ 2·2^(e'−187−m)·1.001 =
2^(e'−186−m)·1.001`:

    rel ≤ 2^(e'−186−m)·1.001·1.0011 + 9.02u ≤ 2^(e'−186−m)·(1.0021 + 0.1415) = 2^(e'−186−m)·1.144.

The `9.02u` term is at most `2^-2.83` of the first, because `|ŝ| < 0.8` gives `es ≤ 0`, so `m ≤ 0` and
`2^(e'−186−m) ≥ 2^-185`.

The declared bound is `2^-(185 + m − e') = 2·2^(e'−186−m)`, so the slack is `1.144` against `2`.
Declared: `.relative(bits: 185 + m − e')`. Below 70 bits, `ZivRounding` rejects it outright.

## 7. The checks run on this derivation (in the evidence directory)

**The error-to-bound ratio against an exact oracle is a required gate, not supporting evidence.** This holds for this
path and for every later fast path (steps 3–6). The independent review of 2026-12-29 showed why. A mutation that
tightened the unreduced bound from 188 to 200 bits, an unproved claim, still passed bit identity everywhere: an
over-tight bound only goes wrong when an estimate falls in the gap, which no sample of millions reaches. Only
comparing each raw estimate with the exact value, as a fraction of its declared bound, caught it.

Three things must therefore hold before a fast path ships:

- `check_fast_path.py` reports a largest ratio below 1 (it fails otherwise), and below 0.5, or the derivation is read
  again;
- the committed bound fixture (`decimalFastPathBounds.json`) carries the function, so `DecimalFastPathBoundTests`
  re-checks the ratio and the declared bound in the suite;
- bit identity holds.

The empirical checks are a check on the derivation, not a substitute for it:

1. **Bit identity with the code before the change.** `scripts/diff.sh s2 old s2 sin cos tan`. DecimalDiff, built
   against `e840487e` and against the changed tree, prints `argument-bits result-bits` for:
   - 1,000,000 `moderate` arguments (34 digits, `[1e-3, 1e4)`);
   - 1,000,000 `all` arguments (1–34 digits, decimal exponent uniform over −6176…6111, which takes in subnormal
     exponents and huge values);
   - 200,000 `short` arguments (1–6 digits, exponents −8 to 6, so powers of ten among them);
   - 200,000 `tiny` arguments (`[1e-40, 1e-3)`);
   - the 76,491 constructed arguments of `scripts/trig_hard_arguments.py`, each with its neighbours at ±1 and ±2
     units in the last place (382,455). These are `round34(kπ/2)` for k = 1…20000, `m·10^j·π/2` up to `10^6140`, and
     per decimal exponent the continued-fraction coefficients nearest a multiple of π/2.

   The two files must be equal byte for byte (`cmp`). **Any difference stops the work.**
2. **The fast path against its reference.** `decimal-sweep ziv sin|cos|tan SEED COUNT` (`ZivDifferential`) compares
   every decided result with `sinReference` (`Wide`) and reports the share decided, undecided and out of range, per
   region. It is also run with `widen-bits` to make the undecided window visible.
3. The committed tests: the `RealDecimal128Trigonometry`, `RealDecimal128Function`, `DecimalFastPath` and
   `ZivRounding` suites, then the full suite.

## 8. Expected fallback rate (ESTIMATE, to be compared with item 2's measured rate)

The rate has three sources:

- **Outside the domain.** `|x| ≥ 2^40`, or a decimal exponent outside ±150. These all fall back.
- **Unreduced, `|x| < 0.8`.** `γ = 188`. The undecided share is about `2^(h+1)/2^64` with `h = b + 64 − γ ≤ −11`. That
  is the minimum window, `3/2^64`, about `10^-19`.
- **Reduced.** `γ = e_v + 187 − e'`, where `e_v` is the result's binary exponent:
  - For `|v| ≥ 2^-10` and `|x| < 2^10`, `γ ≥ 167`, a share below `2^-50`.
  - It grows near multiples of π/2, where `|v|` is small. At `|v| ≈ 2^-60` and `|x| ≈ 2`, `γ ≈ 125`, a share of
    about `2^-11`.
  - It grows with `|x|` as well. At `|x| ≈ 2^40` and `|v| ≈ 2^-3`, `γ ≈ 143`, about `2^-29`.
- **tan, reduced.** The guard `A ≤ 2^(m−11)` declines only where `sin r` or `cos r` is below about `2^(e'−177)`.

So outside the excluded domain, fallbacks should be measurable only on the constructed near-multiple arguments.

## 9. atan (`arctangentEstimate`), added after sections 1–8

Section 0's contract is used, together with these table constants, each within `u/2`: `arctangentTable[i] =
atan(i/64)` for i = 0…64, and `arctangentSeries[j] = (−1)^j/(2j+1)` for j = 0…14. `--check` asserts:

```
arctangent series: first omitted term at |z| = 2^-7 is 2^-214.9542
arctangent Horner: 1.50007u absolute, |A'| <= 0.333358
```

**Domain.** `|x|` must convert, which means a decimal exponent within ±150. Otherwise the function returns `nil`
and `Wide` answers. There is no other limit: an argument of any size in the table is inverted.

**Method.** Let `a = |x|` and `â = float(a)`, with `|â − a| ≤ 2u·a`.

- If `â > 1` (an exact comparison), the code inverts: `ŵ = reciprocal(â)`, and the result is
  `π/2 − (atan c + atan z)`.
- Otherwise `ŵ = â`, and the result is `atan c + atan z`.

The parts are:

- `i = clamp(round(64·ŵ), 0, 64)` from a `Double`; `c = i/64`, exact.
- `z = (ŵ − c)·reciprocal(1 + ŵ·c)`, with `|ẑ| < 2^-7` required. When `i = 0`, `ẑ = ŵ` with no operation.
- `atan z = z·A(z²)`, 15 terms, by Horner.

The two identities, `atan a = atan c + atan((a − c)/(1 + ac))` for `a > 0, c ≥ 0`, and `atan a = π/2 − atan(1/a)` for
`a > 0`, hold for every positive `a`. So it does not matter which branch rounding in `â` selects: the exact value
`f` is the same expression in the exact `w`.

**Error of `w`.** `ŵ = w(1 + ω)`:

- not inverted: `|ω| ≤ 2u`;
- inverted: `(1/(a(1 + α)))·(1 + ε)` with `|α| ≤ 2u` and `|ε| ≤ 8u`, so `|ω| ≤ 10.0001u`.

In both cases `w ≤ 1 + 10.0001u`.

**Error of `z`.** Write `z* = (w − c)/(1 + wc)`. Then `|∂z/∂w| = (1 + c²)/(1 + wc)² ≤ 2`, so the error of `ŵ`
contributes at most `2·10.0001u·w ≤ 20.0003u`. Relative to `(ŵ − c)/(1 + ŵc)`, the operations contribute:

- the numerator, `u`;
- the denominator, `u·ŵc/(1 + ŵc) + u ≤ 1.5u`;
- the reciprocal, `8u`;
- the product, `u`.

That is `11.5u` relative, and since `|z| < 2^-7`, it is `0.09u` absolute. So `|ẑ − z*| ≤ 20.1u`. When `i = 0` there
is no operation, so `|ẑ − z*| = |ŵ − w|`.

**Series.** `|ẑ·Â − atan ẑ| ≤ (1.50007 + 0.333358·2^-14 + 2^-23.9 + 1)u·|atan ẑ| ≤ 2.5002u·|atan ẑ|`, using
`A(t) ≥ 1 − t/3 ≥ 0.99998`.

**Unreduced (`i = 0`, not inverted).**

- `|atan â − atan a| ≤ |â − a|/(1 + a²) ≤ 2u·a/(1 + a²) ≤ 2.0001u·atan a`, because `a/((1 + a²)·atan a) ≤ 1`.
- The total is `≤ (2.5002 + 2.0001 + tiny)u` relative, which is `< 8u`.
- Declared: `.relative(bits: 188)`.

**Otherwise.** The absolute errors are:

| source | bound |
|---|---|
| `atan` is 1-Lipschitz on the error of `ẑ` | `20.1u` |
| the series, `2.5002u·2^-7` | `0.0196u` |
| the table entry, `u/2·π/4` | `0.393u` |
| the sum's rounding, `u·(π/4 + 2^-7)` | `0.794u` |
| inverted only: the constant `π/2` | `0.786u` |
| inverted only: the subtraction, `u·π/2` | `1.571u` |

The total is at most `23.66u`, which is `< 32u`. Declared: `.absolute(exponent: -186)`.

The result is at least `atan(2^-8)·(1 − ...) > 2^-9` whenever `i ≥ 1` (`i ≥ 1` needs `64ŵ ≥ 1/2`), and at least
`π/4` when inverted. So `γ ≥ −10 + 186 − 1 = 175`, and the undecided share is negligible (ESTIMATE).

**Ties.** `atan` of a nonzero rational is transcendental, so there is never a tie (Lindemann–Weierstrass, as in
section 5).

## 10. Results of the checks (tree s3, Starscream, 2026-12-29)

**Bit identity with `e840487e`** (`raw/diff-s3-summary.txt`). Every job is SAME, byte for byte:

| function | evaluations | constructed near-multiples (with ±1, ±2 ulp neighbours) |
|---|---|---|
| sin | 2,782,455 | 382,455 |
| cos | 2,782,455 | 382,455 |
| tan | 2,782,455 | 382,455 |
| atan | 2,786,850 | 386,850 (also the table points, their midpoints and reciprocals, and powers of 10 and 2) |

That is 11.13 million evaluations in all. The first run of the tree without the ±1 rule (s2) differed in 6,839 `cos`
results, all of them the encoding pair of section 5a (`raw/diff-s2-summary.txt`, `raw/diff-s2-cos-all-classes.txt`).

**Against mpmath** (`raw/checkfp-s3.txt`, `check_fast_path.py --only sin,cos,tan,atan --count 100000`, seed 20261221):

| function | largest observed error / declared bound | fast wrong | public wrong |
|---|---|---|---|
| sin | 0.328 | 0 | 0 |
| cos | 0.165 | 0 | 0 |
| tan | 0.136 | 0 | 0 |
| atan | 0.285 | 0 | 0 |

- The cos line "2600 decided results differ from the reference" is the text of the ±1 encodings again. The tool rounds
  the estimate (`rounded`), not `value`, so it does not apply the rule of section 5a. `DecimalFastPath.value` declines
  those 2,600, and the bit-identity run shows it.
- **A checker fault found on the way, not a library defect.** The first check of sin and cos, at 120 digits,
  reported about 9,200 "public wrong" results, all at `|x| > 1e200`, where only `Wide` answers. mpmath at 120 digits
  is wrong there: `sin(1e6144)` is −0.1265 at 120 digits, 0.3421 at 400 and 0.91680783854452970… at 7,000, which is
  the library's value. `check_fast_path.py` now raises the precision by the argument's digits, and the count is 0.

**Fallback.** `decimal-sweep ziv` (`raw/ziv-s3-*-summary.txt`), 300,000 draws:

| function | undecided among estimated | widened by 40 bits |
|---|---|---|
| sin | 0.078 | 0.158 |
| cos | 0.078 | 0.160 |
| tan | 0.156 | 0.236 |
| atan | 1e-19 predicted, 6 of 248,318 observed | |

- For sin, cos and tan, almost all of the undecided arguments are in the two dedicated strata within a few ulps of a
  multiple of π/2, where about half are undecided. Everywhere else, 0.
- No decided result differs from the reference, with or without widening (`mismatched 0` in every run).
- The arguments outside the domain, `|x| ≥ 2^40` or a decimal exponent beyond ±150, all take `Wide`, as designed.

**Speed** (ns per call, minimum, alternated with the old binary; runs `time-old-s3cmp-*`, `time-s3-*`; load1 1.14 to
1.41; checksums unchanged):

| function | before (e840487e) | after | speed-up | Float192 operations per call (counted from the code) | Wide operations before (counted) |
|---|---|---|---|---|---|
| sin | 46,972 | 472 | 99.5x | about 48 | 163.1 |
| cos | 44,028 | 459 | 95.8x | about 49 | 163.1 |
| tan | 46,868 | 945 | 49.6x | about 94 and 1 reciprocal | 165.1 |
| atan | 50,677 | 451 | 112x | about 38 and 1 or 2 reciprocals | (not counted) |

The README's estimate for a sound sin was 237 to 379 ns. The measured 472 ns is 1.2 to 2x above it.

**Full suite** (tree s3, `swift test`, debug, Starscream; `raw/suite-s3-extract.txt`, `raw/suite-s3.exit` = 1). 10,296 tests
in 1,040 suites ran in 1,472 s. There were 3 issues, 2 of them known issues. The one failure is `BondPricingTests`
"Long maturity bond (30 years)": `duration > 15.0` failed with duration 14.99609 (14.99883 on 2026-12-28: the value drifts with the date). That failure predates this work. It
fails the same way on trees A, C, D and E (`agent-work/starscream-bench/results/linux/rerun-bond-*.log`, 2026-12-28),
because `macaulayDuration` defaults `asOf` to `Date()`. It does not touch the decimal trigonometric functions.

## 11. In the suite since the review (2026-12-29)

**The table facts.** `Float192TrigConstantFactsTests` checks, without Python:

- Each rational coefficient (`sineSeries`, `cosineSeries`, `arctangentSeries`) is the nearest 192-bit value,
  checked in whole numbers, with the alternating sign.
- `halfPi` is nearest against the 111-digit π of `WideConstants`.
- Each `atan(i/64)` is nearest against the `Wide` inverse tangent, with that reference's error allowed.
- The truncation facts hold as whole-number inequalities, and one term fewer would not do.
- The Horner and slope figures, and `reducedArgumentLimit ≤ 0.8`, hold.
- Every check rejects a copy of its table with one unit changed (`checksCanFail`).

**Shown to fail.** Tree s4m is the same tree with one unit added to `halfPi`, `sineSeries[3]`, `cosineSeries[11]`,
`arctangentSeries[2]` and `arctangentTable[32]` (`raw/test-s4m-mutations.diff`). On s4m, all five table tests fail,
as does `checksCanFail`, whose one-unit copies then differ in two entries (`raw/test-s4m.log`). The Horner-figure
test still passes on s4m. That is expected: it bounds the error model, which a one-unit change does not move, and
the nearest-value tests are what pin each unit. On the clean tree all of them pass (`raw/test-s4b.log`: 41 tests in
6 suites).

**The fixtures.** `decimalFastPath.json` and `decimalFastPathBounds.json` were regenerated with
`check_fast_path.py --fixture` and `--bound-fixture`, adding 4,941 and 800 rows for sin, cos, tan and atan. The rows
of the five older functions, the ties, and the metadata are identical, in order (`raw/fixture-gen.txt`). So
`DecimalFastPathBoundTests` now holds every estimate of the four within its declared bound, and none past half of it.
