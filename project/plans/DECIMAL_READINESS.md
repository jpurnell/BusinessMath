# Decimal readiness: switching number types without refactoring

**Status:** in force · **Written:** 2026-12-07 · **Adoption recorded:** 2026-12-08 · **Owner:** BusinessMath

BusinessMath is generic over swift-numerics' `Real`, so any type that conforms should work
without changes to the package. That includes our own IEEEDecimal, or an official decimal type
if Apple or the Swift project ships one. This document records what "should" rests on, how it
is checked, and what happens if two implementations ever conflict.

## What a type must provide

`Real` is `FloatingPoint & RealFunctions & AlgebraicField`.

| Requirement | Where it comes from | Expectation for an official decimal type |
|---|---|---|
| `FloatingPoint`, `AlgebraicField` | the standard library | very likely conforms (Foundation's `Decimal` does **not**, so it cannot be used) |
| `RealFunctions` (exp, log, pow, erf, gamma…) | swift-numerics | probably not: an adapter has to supply it |
| `Sendable`, `Codable` | some APIs (vectors, drivers) | likely |

## Assumptions the type system does not check

Each of these is covered by `Tests/BusinessMathTests/Support/DecimalReadinessTests.swift`.
That file runs one battery, `check(_:)`, against `Double`, `NotBinary` (radix 2, not
`BinaryFloatingPoint`), and `DecimalLayoutProbe` (radix 10) in four printing styles.

1. **Reading a value as `Double`.** Reports, error payloads and the Double analytics read a
   value through `approximateDouble(of:)`. It used to parse `description` and return NaN when
   that failed, so a type printing `Decimal64(1.5)` silently became NaN. A type printing six
   digits silently lost the rest. It now cross-checks the parse against a reading built from
   the value's own digits, and uses the digits when the two disagree.
2. **Layout.** `exponent`, `significand`, `ulp` and `T(sign:exponent:significand:)` count
   powers of the type's radix. Code that wrote a power of two that way got a power of ten from
   a decimal type. Wrong answers came from four places: the rank-sum probability ratio (1/3 read
   as 0.0667), the Bessel K rescaling logarithm (K₁₅₀(1) off by 100%), the bisection step bounds
   used by the TVM, bond and inverse-gamma solvers (630 steps where about 2,093 are needed), and
   the exact critical-value counts. The tolerances of five special functions and the concordance
   clamp, written as 2⁻⁵⁰, 2⁻⁵² and 2⁻¹⁰⁰, became powers of ten too. The probe found no wrong
   value from those, because the loops still settle, but they now mean what they say.
   `powerOfTwo`, `scaledByPowerOfTwo`, `logOfRadix` and `bitsPerDigit` in
   `Extensions/radixSafe.swift` are the replacements, and reduce to the old code for binary types.
3. **Double summaries.** `DriverProjection` used to leave out its `Double` statistics for any
   non-binary type, so switching the number type emptied them without a word. They now exist
   for every `Real`.

`DecimalLayoutProbe` does its arithmetic in `Double`, so it shows layout and printing faults
but not decimal rounding. Accuracy in a real decimal type still has to be measured on that type.

### Checking a new type

Add one test to `DecimalReadinessTests`:

```
@Test("NewType passes")
func newType() throws {
    let problems: [String] = try Self.check(NewType.self)
    #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
}
```

`check(_:)` runs every assumption and returns all the problems it finds, so one failure lists
everything that type breaks. If it passes, the package's assumptions hold for that type. Then
measure its accuracy separately.

## If two implementations conflict

Measured 2026-12-07 with Swift 6.4.3, using three packages: one owns the protocol, one owns the
type, and an adapter adds the conformance. The experiment is in this session's scratchpad and
is not committed.

| Situation | Build | What runs |
|---|---|---|
| Only the adapter conforms the type (`@retroactive`) | clean | adapter |
| The owner later adds the same conformance; callers are generic | **clean** (the adapter's warning appears once, on the build that recompiles it, and is never seen again because the build is cached) | **owner's, silently** |
| As above, with a direct non-generic call | error: ambiguous use | n/a |

That warning ("conformance … was already stated in the type's module") belongs to no
diagnostic group, so it cannot be promoted to an error by itself. Promoting every warning
does not help either, because SwiftPM drops that setting for a package used as a dependency.
A retroactive conformance therefore swaps implementations without anyone seeing it, and
BusinessMath calls everything generically.

### The rule: wrap, never conform retroactively

An adapter for someone else's decimal type wraps it in a struct we own and conforms the
wrapper to `Real`:

```
public struct OfficialDecimal64: Real { public var raw: Swift.Decimal64 … }
```

This cannot clash, because nobody else can conform our wrapper. It also makes the official
conformance detectable: `(Swift.Decimal64.self as Any.Type) is any Real.Type` is false until
upstream adds the conformance and true from then on. The experiment confirmed both values.

The adapter's test suite carries:

```
@Test("The official type has no Real conformance of its own yet")
func officialConformanceAbsent() {
    let conforms = (Swift.Decimal64.self as Any.Type) is any Real.Type
    #expect(!conforms, "Upstream now conforms Decimal64 to Real: switch to it and retire the wrapper.")
}
```

When that test fails, we defer to the official implementation:
1. Run `DecimalReadinessTests.check(Swift.Decimal64.self)`.
2. Compare its accuracy with ours.
3. Move callers to the raw type.
4. Retire the wrapper.

The failure is the signal; nothing switches quietly.

IEEEDecimal's own types are not affected: it owns `Decimal64`, so its conformance is not
retroactive. The rule applies only to adapting a type we do not own.

## Adoption: `RealDecimal128` (2026-12-08)

The type adopted is `Decimal128` from xwu/DecimalAnnex 0.4.2, wrapped as `RealDecimal128` in the
`BusinessMathDecimal` target. What this document predicted, and what happened:

| Prediction | Outcome |
|---|---|
| `FloatingPoint`: very likely conforms | It does. |
| `RealFunctions`: an adapter has to supply it | True, and it was most of the work. DecimalAnnex has `sqrt` and nothing else. |
| `Sendable`, `Codable`: likely | Both. It encodes as its decimal text. |
| The battery passes, then accuracy is measured separately | The battery passed with one fault, and the fault was in the battery. |
| "Expect special functions and iterative solvers' stopping rules to show up first" (handoff) | Neither did. `irr` converges to 5 units in the 34th digit. The special functions agree with `Double` to 1e-12, which is all the battery asks; they were computed in `Double`, and four of them (`erf`, `erfc`, `gamma`, `logGamma`) are now computed in decimal, see below. |

### Three things the plan did not anticipate

1. **The dependency cannot be unconditional.** DecimalAnnex declares `swift-tools-version: 6.4`. A toolchain
   refuses to resolve a dependency whose manifest is newer than itself, even one no target uses, so adding it
   plainly would have broken the macOS CI job (Swift 6.3.3) before compiling anything. The manifest gates the
   dependency, target and product on `#if compiler(>=6.4)`. One manifest, so nothing to keep in step.
   `traits: []` disables DecimalAnnex's literal macro; with it on, swift-syntax would rise from 600 to 604 for
   every client. Measured: with the trait off the resolved swift-syntax stays 600.0.1.
2. **It needs Apple OS 26.** Every declaration is `@available(anyAppleOS 26.0, *)`. BusinessMath declares
   macOS 14, so `RealDecimal128` carries the same annotation and so does every test that touches it.
3. **The type's range is wider than `Double`'s.** The probe is `Double`-backed, so it shares `Double`'s range
   and could not show this. The battery's step-bound check read `T.greatestFiniteMagnitude` through
   `approximateDouble(of:)`, and 9.99e6144 reads as infinity. It now counts from exponents in the type's own
   radix, which gives the same figure for `Double`. `approximateDouble(of:)` is documented to return infinity
   or zero outside `Double`'s range, and any caller that divides by or takes a logarithm of its result for an
   extreme value is exposed to the same thing. That has not been swept.

### How the functions are computed

`Decimal128` holds 34 digits and there is no wider type to carry guard digits. The first version did the
series in `Decimal128` itself and measured 5 to 10 units in the last place for `exp` and `log`, 423 for `pow`
and 4,248 for a whole-number power, because an error in `log x` is multiplied by the exponent. The version
committed does the inner work in fixed point on the standard library's `UInt128` with 38 digits after the
point (`Fixed38`), whose full-width multiply and divide are exact, and rounds to 34 digits once.

Largest error over the committed sweep against mpmath at 120 digits, in units in the last place. The sweep
is `Scripts/reference-fixtures/sweep_decimal_functions.py` (seed 20261209, 10,000 arguments per function drawn by the
`decimal-sweep` executable from SwiftDeterminism's generator, across the regions in `Sources/DecimalSweep/SweepCases.swift`);
`python sweep_decimal_functions.py` with no arguments reproduces every figure here, and two runs were compared and
are byte-identical. The first version of this table came from throwaway scripts using Python's `random`, which
cannot be rerun; where its figures differ from these, these are the ones to trust (differences below).

| Functions | Largest error |
|---|---|
| `exp`, `exp10`, `sinh`, `cosh` | 0.500001, 0.500023, 0.499973, 0.499977 (`exp` 0.499999 from 2026-12-21: correctly rounded, see "The fast paths") |
| `log`, `log(onePlus:)`, `log2` | 0.63, 0.84, 0.74 (`log` 0.49996 from 2026-12-21: correctly rounded, see "The fast paths") |
| `log10` | 0.999 |
| whole-number `pow`, `pow`, `root`, `tanh` | 1.33, 1.51, 1.52, 1.51 |
| `acosh`, `atanh`, `asinh` | 3.04, 3.49, 4.54 |
| `expMinusOne` | 0.499999: correctly rounded in every argument sampled (was 4.43 before 2026-12-09, see below) |
| `erf`, `erfc`, `gamma`, `logGamma` | 0.499995, 0.499944, 0.499921, 0.499984: correctly rounded in every argument sampled (see below) |
| `exp2` | 0.5: correctly rounded in every argument sampled (was `pow(2, x)`, measured at 8.94 before 2026-12-09) |
| `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2` | 0.499984, 0.499953, 0.49996, 0.499994, 0.499883, 0.499916, 0.49996: correctly rounded in every argument sampled, over the whole range (see "The trigonometric functions") |

**What the committed sweep changed in what this document said before.** The sixteen older functions span 0.50 to
4.54 units (the document said 0.50 to 4.2). `log(onePlus:)` reaches 0.84 and `log2` 0.74 (it said 0.60 to 0.70);
the group of `pow`, whole-number `pow`, `root` and `tanh` reaches 1.52 (it said 1.23 to 1.29); the group of `acosh`,
`atanh` and `asinh` reaches 4.54. **`expMinusOne` was not within 1 unit, which it was documented as, and is now fixed:** `DecimalMath.expMinusOne`
used a series below 1.2 and formed `exp(x) - 1` from there up, and where `exp(x)` lies just above a power of ten the
difference falls in the decade below, so the 34-digit rounding of `exp(x)` is several units of the result. The worst
argument in the sweep is `x = 2.386017967762821600159322524245570` at 4.43 units, and 6 of 10,000 arguments exceed 1 unit.
The fix (2026-12-09) takes `e^x` in `Wide` from 0.5 up and subtracts there; the same sweep now gives worst 0.499999 and none above 0.5 (`sweep_decimal_functions.py --only expMinusOne`). Hand-over at 1.2 first left one argument (`-1.193213796`) at 0.500842, so it moved to 0.5. The fixture's ceiling is 0. `exp2` has no sweep of its
own (it is not one of the twenty functions); its documented bound of 2 is inherited from `pow` and not separately measured.

A whole-number power uses repeated squaring while every step is exact, which the decimal package reports
through its status flags, and the logarithm otherwise. So `1.03^10` is exact and `1.0025^360` is the
correctly rounded value. Repeated squaring alone doubles its first rounding error at every later squaring:
over the first sweep's whole-number powers (an earlier, unreproducible run) it was up to 4,248 units off.

The committed fixture (`Fixtures/decimalFunctions.json`, from
`Scripts/reference-fixtures/generate_decimal_functions.py`) holds 2,267 cases placed where the implementation
changes method, plus the worst arguments the sweeps found for each function. Its arguments are drawn by
`decimal-sweep draws` from a fixed seed, so a regeneration writes the same file. The test's ceilings are the errors
measured on that fixture, and a second test fails if a ceiling is looser than what is measured. Regenerating on
2026-12-09, when the generator moved off Python's `random`, raised them: `exp` and `exp10` 1 (were 0), `expMinusOne`
4 (was 1), `pow`, `root` and `tanh` 2 (were 1), `asinh` 5 (was 4).

### `erf`, `erfc`, `gamma` and `logGamma` in decimal (2026-12-09)

Twenty of the twenty-seven functions were computed in decimal here and seven (the trigonometric ones) were still
in `Double` (the next section moved those; no function is `Double`-routed now). The four above were done next because the normal, t, chi-squared and beta families are built on them.

**Why a second kernel.** `Fixed38` holds 38 digits after the point on `UInt128` and tops out near 3.4. `gamma`
needs a product of up to 80 factors that reaches 10^118, results as large as 10^6144, and a `log Γ` near zero at
1 and 2 whose absolute error has to be 10^-68 to give 34 digits of a value of 10^-34. So these four run in
`Wide` (`Wide.swift`): a decimal floating-point number of 100 digits with an unbounded exponent, on a small
base-10^9 integer type, `Natural`. Every operation drops the digits past the 100th; one rounding to 34 digits
(or to a multiple of 10^-6176 for a subnormal) ends each function. `Fixed38` is unchanged except for two new
series (below).

| Function | Method (library followed) | Range |
|---|---|---|
| `erf` | the positive-sum Taylor form `2x/√π·e^(−x²)·Σ(2x²)ⁿ/(2n+1)!!` (Abramowitz and Stegun 7.1.6; mpmath's `mpf_erf` sums the alternating form at raised precision) | `|x| < 6`; `±1` past 9 |
| `erf` | `1 − erfc` | 6 to 9 |
| `erfc` | `1 − erf`, at 100 digits | below 6 (positive), and `1 + erf` for a negative argument |
| `erfc` | the continued fraction `e^(−x²)/(√π·K)`, forward recurrence, stopped when two convergents agree to 102 digits (Abramowitz and Stegun 7.1.14; mpmath's `mpf_erfc` uses an asymptotic series here, which needs `x` near 15) | 6 to 120; zero from 119.23 (half the smallest subnormal) |
| `gamma`, `logGamma` | mpmath's `mpf_gamma` (libmp/gammazeta.py): multiply the factors `x(x+1)…` up to 80, then Stirling's series with 40 coefficients (truncation error 3.5e-101 at 80, measured) | positive `x` |
| `gamma` | the reflection formula `π / (sin(πx)·Γ(1−x))`, as `mpf_gamma` does, with `sin(πx)` reduced exactly modulo 2 and summed as a 100-digit Taylor series | negative `x`; zero for a non-integer below −5000 |
| `gamma` | the exact product `(n−1)!` | a whole `x` up to 200 |
| `logGamma` | Stirling alone (the series is dropped above 10^50, where it is below the last digit) | `x` up to 10^6140 |

The exponential and logarithm `Wide` needs are an argument reduction by multiples of ln 10, a Taylor series on
`r/1024` squared ten times, and Halley's iteration for the logarithm from `Double`'s. The constants (π, ln 10,
2/√π, ln(2π)/2 and the 40 Stirling coefficients) are mpmath's at 110 digits, generated by
`Scripts/reference-fixtures/generate_wide_constants.py`.

**Measured.** The committed sweep (seed 20261209, 10,000 arguments each, mpmath at 120 digits) covers the whole
domain: log-uniform and uniform magnitudes of both signs, within 9e-2 to 1e-33 of 1, 2 and the negative integers,
(for `logGamma`) the neighbourhoods of five negative zeros of `log|Γ|` that mpmath's root finder located, subnormal arguments, `gamma`
out to 2124.6 and `logGamma` out to 10^6140. Largest error, in units in the last place, as a decimal: **`erf` 0.499995,
`erfc` 0.499944, `gamma` 0.499921, `logGamma` 0.499984.** Each is below one half, so every result compared was the
correctly rounded one: no case was off by a unit. Results beyond the type's range were checked too: `gamma` overflows
to infinity in 289 sampled arguments and is NaN in 39 (the poles), `erfc` and `gamma` round to zero in 661 and 566,
`logGamma` is infinity at 25 poles and 8 results round to zero, and each of those matched mpmath. (The sweeps this
section was first written from, of 15,000 to 71,600 arguments with Python's `random`, found the same: no case above
one half; they cannot be rerun, so the figures above are the ones to cite.) The committed fixture has 140
`erf`, 184 `erfc`, 398 `gamma` and 445 `logGamma` cases, placed either side of 6 and 80, within 1e-30 of 1, 2 and
the negative integers, at the range ends, and at the arguments the sweeps found closest to a rounding boundary;
all four ceilings are 0 and a second test fails if one is looser than measured.

**Two measured mistakes on the way.** The first version took `sin(πx)` for the reflection from the 38-digit
`Fixed38` series; the sweep found `gamma(-1287.47…)` one unit off and `logGamma(-2.4259…)` 1.3e-4 of a unit past
correct rounding, which would grow without bound near a zero of `log|Γ|`. The reflection now sums the series in
`Wide`. And the fixture's own `_rounded` needed to round a subnormal to a multiple of 10^-6176 rather than to 34
digits, or `erfc` past 114 would have been judged against values with digits the type cannot hold.

**What went into `Fixed38`.** `sineSeries` (`sin t / t` for `t ≤ π/2`) and `cosineSeries` (`cos t` for `t ≤ 1`),
alternating series on `w = t²`, as general kernels like `hyperbolicSeries`; an internal `DecimalMath.sinPi` that
reduces modulo 2 exactly, multiplies by π and calls the series; and `DecimalKernelTests` against
`Fixtures/decimalKernels.json` (131 `sinPi`, 76 `sineSeries`, 75 `cosineSeries` cases; every one correctly rounded,
so ceilings of 0). Nothing public changed. They were the groundwork for moving `sin` and `cos`; the trigonometric
functions were then built on `Wide` instead (next section), so `sinPi` and the two series now have no production caller.

### The trigonometric functions in decimal (2026-12-09)

All seven (`sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`) and `exp2` are computed in `Wide` and rounded once
to 34 digits. No `Real` function of `RealDecimal128` goes through `Double` any more; the `throughDouble` helper and
the test that asserted a `Double`-routed `sin` printed at most 18 digits and differed from the true value are gone
(replaced by one that asserts `sin(1)` is mpmath's 34-digit value).

| Function | Method (library followed) | Range |
|---|---|---|
| `sin`, `cos`, `tan` | mpmath's `mpf_cos_sin` and `mod_pi2` (libmp/libelefun.py): reduce modulo π/2 with the constant carried to the argument's size, test the reduced value for lost digits, redo with more digits if it lost too many; then the Taylor series of the reduced value (the existing `sineTaylor`, and a new `cosineTaylor`) and the quadrant picks the signed sine or cosine. `tan` is one reduction and the quotient of the two in 100 digits | `|x| < 0.5` needs no reduction; the reduction is used from 0.5 to 9.99e6144 |
| `atan` | mpmath's `mpf_atan` (above 1, `π/2 − atan(1/x)`), the series by the half-angle reduction of MPFR's algorithms document: `atan t = 2·atan(t/(1+√(1+t²)))` until below 0.05, then `t − t³/3 + …` | all |
| `asin`, `acos` | mpmath's `mpf_asin`, `mpf_acos`: `asin x = 2·atan(x/(1+√(1−x²)))`, `acos x = 2·atan(√(1−x²)/(1+x))`; `1−x²` and `1+x` are exact in 100 digits for a 34-digit `x`, so nothing cancels near ±1 | `|x| ≤ 1`; NaN outside |
| `atan2` | mpmath's `mpf_atan2` (the arctangent of the quotient, plus π for a negative `x`) with the quotient formed in `Wide`, whose exponent cannot overflow; all special values of IEEE 754 and C99 by a table test | all |
| `exp2` | a whole `x` exactly (`2^n` by squaring, `2^-n` as `5^n·10^-n`, so the tie at `2^-50` rounds half to even); a fractional `x` as `e^(x·ln 2)` in 100 digits | `|x| ≤ 22000`; infinity and zero past it |

**The reduction, and how many digits of π.** `WideTrigConstants.swift` stores 6,900 digits of 2/π (generated by
`generate_wide_constants.py --trig`). The largest argument, 9.99e6144, has 6,145 digits before the point; the first
attempt carries 140 guard digits beyond that and each retry 128 more, five attempts in all (6,797 digits at the
top), and the rest is margin. An argument `a = M·10^e` is multiplied by the first `topExponent + guard` digits of 2/π
as an exact integer (`Natural`); the digits above the point give the quadrant (only the residue mod 4 is kept) and
the digits below are the fraction of a quarter turn, with absolute error under 10^-guard. A fraction of a half or
more is replaced by `f − 1`. If the fraction has `z` leading zeros the remainder keeps `guard − z` digits, so an attempt
is accepted only when `z ≤ guard − 106` (the 100 digits `Wide` carries, with 6 spare) and the reduction is otherwise
redone with 128 more. An argument of ordinary size uses 140 digits of the constant, not 6,900. It returns NaN, not a
guess, if five attempts are not enough, which no decimal128 reaches: the 6,145 exponents were scanned with exact
integer arithmetic (`hardest_exponents` in the generator) and the nearest a 34-digit mantissa gets to a multiple of π/2 is
1.3e-38 of a quarter turn, at e = 4639, which needs the second attempt.

**Measured.** The committed sweep (seed 20261209, 10,000 arguments each, mpmath at 120 digits plus the argument's
size) covers: tiny arguments down to 1e-6170; |x| < 0.5; 0.5 to 10; every decade up to 9.99e6144; short decimals;
beside 0.5, beside odd multiples of π/4 and beside multiples of π/2 (k up to 1000 and up to 1e8); for the inverses
the neighbourhoods of 0 and ±1 (as near as 1e-33) and of each point where the inverse tangent changes method; for
`atan2` all four quadrants and ratios from 1e-12000 to 1e12000. `python sweep_decimal_functions.py` (no arguments):

| Function | Cases | Worst error (ulp) | Above 0.5 | Above 1 | Worst argument |
|---|---|---|---|---|---|
| `sin` | 10,000 | 0.499984 | 0 | 0 | -2.878947510660085217441343649552762e+2438 |
| `cos` | 10,000 | 0.499953 | 0 | 0 | 5242.372814091605718604594821454769 |
| `tan` | 10,000 | 0.49996 | 0 | 0 | -17915335.80175178223076436634282610 |
| `asin` | 9,512 (488 outside the domain, NaN) | 0.499994 | 0 | 0 | 0.7048783341656381198776951010976756 |
| `acos` | 9,544 (451 NaN, 5 zero) | 0.499883 | 0 | 0 | -0.7071139441782409441272665426582371 |
| `atan` | 10,000 | 0.499916 | 0 | 0 | 0.100427979791 |
| `atan2` | 9,926 (74 underflow to zero) | 0.49996 | 0 | 0 | (-1.450696045295728458561290915548552, 3.416835049441061589942555381049760) |
| `exp2` | 9,227 (709 overflow, 64 underflow) | 0.5 (a tie, `2^-50`, rounded half to even) | 0 | 0 | -50 |

**The mpmath oracle at huge arguments.** It is right, if the argument is read exactly. The sweep script used to read
every argument at 120 digits, and `mpf("9.99e6144")` at 120 digits is the nearest binary number of about 400 bits, which is
off from the decimal by about 10^6024: every digit of its sine is the sine of a different number. The reference now
reads the argument at 120 plus its own digit count before the point. Measured, for seven arguments between 3.14e100
and 9.99e6144 (`sin`, `cos`, `tan`): the values at precision size+130, size+330 and size+700 agree to better than 10^-130
relative, and `sin² + cos² − 1` is below 10^-6800 where nonzero. So mpmath's reduction is sound; the argument's
conversion was the fault, and a fixed precision would have made every huge-argument case a false alarm.

**Fixture.** `decimalFunctions.json` has 3,885 function cases (was 2,269): `sin`, `cos`, `tan` 334 each, `asin` 128,
`acos` 125, `atan` 147, `atan2` 125, `exp2` 87. For `sin`, `cos` and `tan` it includes, at 19 chosen exponents from
1e-33 to 1e6111 and at the six exponents where a mantissa gets nearest to a multiple of π/2, the three decimal128
values nearest to a multiple of π/2, found from the continued fraction of `10^e·2/π` (no random draw). A test asserts the
fixture exercises the retry: at least four of its arguments need a second attempt and none needs more than three. All
ceilings are 0, and a second test fails if one is looser than measured.

### Speed: `Double` against `RealDecimal128` (2026-12-09)

`decimal-sweep bench` (`Sources/DecimalSweep/Benchmark.swift`) times the same operation on both types: the inputs are drawn
by the sweep's documented rules from a literal seed (20261210, 64 rows per operation, a 34-digit numeral uniform on the
range in `BenchOp.domains`), and each numeral is read as `RealDecimal128` and, once, outside the timed region, as `Double`
(a test checks the two rows agree bit for bit). Each case is sized by a pilot pass to take about 50 ms per repetition, timed
for 7 repetitions with `ContinuousClock`, and the minimum and median are reported in nanoseconds per call, with the
loop-and-checksum overhead (an `identity` row of the same loop) subtracted. Every result is folded into a checksum, which is
printed, so the work cannot be removed. It refuses to run in a debug build (exit 2) and prints its build configuration.
The whole-calculation rows call the package's own generic `payment`, `presentValue`, `npv`, `irr`, `normalCDF` and
`bondPrice` as a user does; all six accept `RealDecimal128`, so none was left out.

- **Command:** `swift run -c release decimal-sweep bench` (three runs, one after another on a quiet machine).
- **Machine:** Apple M1 Max, 10 logical cores, macOS 27.2.1 (26B131), `swift --version`: Apple Swift version 6.4.3
  (swift-6.4.3-RELEASE), target arm64-apple-macosx27.2.0. **Timings vary by machine and toolchain**: an earlier set of three
  runs under Xcode's 6.4.2 gave the same shape and ratios within a few percent for the decimal rows, but `Double`'s
  `payment` and `presentValue` were 20 to 25% slower (68.6 and 39.5 ns), so read the ratios as orders of magnitude, not
  constants. No test asserts a timing.
- **Spread across the three runs:** the median relative spread (largest minus smallest of the three per-operation
  minimums, over the smallest) is 1.5% for `RealDecimal128` and 1.6% for `Double` (rows over 1 ns); the largest is 3.9% for
  `RealDecimal128` and 25.6% for `Double` (`logGamma`, whose `Double` time moved between 9 and 11 ns). The last column below
  gives each ratio's range over the three runs. **The arithmetic ratios are not resolved:** a `Double` operation takes under
  half a nanosecond, which is the size of the loop's own overhead being subtracted, so `add` read 16x in an earlier set of
  three runs of the same code and 33x in these (the decimal time, 6 ns, did not move). Quote the decimal nanoseconds for
  arithmetic, and read its ratio as tens to a hundred.

**arithmetic**

| Operation | `Double` ns/call | `RealDecimal128` ns/call | Ratio (run 1) | Ratio over 3 runs |
|---|---:|---:|---:|---:|
| add | 0.19 | 6.16 | 33x | 32–34x |
| multiply | 0.17 | 15.8 | 94x | 86–94x |
| divide | 0.26 | 27.9 | 108x | 106–108x |
| sqrt | 0.19 | 22.3 | 115x | 111–128x |
| hypot | 1.59 | 157.2 | 99x | 99–102x |

**38-digit kernel functions**

| Operation | `Double` ns/call | `RealDecimal128` ns/call | Ratio (run 1) | Ratio over 3 runs |
|---|---:|---:|---:|---:|
| exp | 2.31 | 1,970 | 854x | 845–864x |
| expMinusOne | 2.66 | 1,558 | 586x | 574–588x |
| log | 2.73 | 2,268 | 831x | 831–844x |
| log(onePlus:) | 4.00 | 2,986 | 746x | 721–747x |
| log2 | 2.69 | 2,307 | 857x | 856–857x |
| log10 | 3.09 | 2,202 | 712x | 707–715x |
| exp10 | 2.25 | 1,962 | 871x | 857–871x |
| pow | 8.25 | 4,958 | 601x | 601–613x |
| pow(x, 7) | 8.80 | 5,103 | 580x | 564–580x |
| root(x, 3) | 2.36 | 5,113 | 2169x | 2113–2169x |
| sinh | 3.51 | 1,607 | 457x | 449–461x |
| cosh | 3.65 | 1,735 | 475x | 469–475x |
| tanh | 3.92 | 2,134 | 544x | 529–544x |
| asinh | 6.03 | 2,511 | 416x | 411–416x |
| acosh | 4.52 | 2,415 | 534x | 528–535x |
| atanh | 5.92 | 2,449 | 414x | 414–417x |

**100-digit functions**

| Operation | `Double` ns/call | `RealDecimal128` ns/call | Ratio (run 1) | Ratio over 3 runs |
|---|---:|---:|---:|---:|
| expMinusOne, x >= 0.5 | 2.71 | 39,224 | 14481x | 14265–14481x |
| exp2 | 2.21 | 39,649 | 17923x | 17525–17923x |
| erf | 10.9 | 166,137 | 15249x | 14998–15249x |
| erfc | 10.4 | 175,116 | 16906x | 16752–16906x |
| gamma | 25.4 | 223,889 | 8813x | 8635–8813x |
| logGamma | 11.2 | 264,934 | 23746x | 23746–28721x |

**trigonometric functions (100 digits)**

| Operation | `Double` ns/call | `RealDecimal128` ns/call | Ratio (run 1) | Ratio over 3 runs |
|---|---:|---:|---:|---:|
| sin | 2.90 | 87,696 | 30196x | 29481–30196x |
| cos | 2.87 | 87,649 | 30561x | 30356–30561x |
| tan | 4.44 | 93,791 | 21121x | 20809–21121x |
| sin, x about 1e20 | 6.02 | 87,564 | 14543x | 14322–14543x |
| asin | 3.71 | 100,380 | 27050x | 26348–27050x |
| acos | 3.49 | 121,285 | 34767x | 33280–34767x |
| atan | 3.92 | 95,152 | 24282x | 24123–24334x |
| atan2 | 5.81 | 103,948 | 17886x | 17886–18322x |

**whole calculations**

| Operation | `Double` ns/call | `RealDecimal128` ns/call | Ratio (run 1) | Ratio over 3 runs |
|---|---:|---:|---:|---:|
| payment, 360 periods | 56.9 | 3,589 | 63x | 63–64x |
| presentValue, 10 periods | 33.2 | 3,661 | 110x | 110–110x |
| npv, 20 cash flows | 3468 | 61,705 | 18x | 18–18x |
| irr, 20 cash flows | 32497 | 611,247 | 19x | 19–19x |
| normalCDF | 11.7 | 138,000 | 11798x | 11641–11868x |
| bondPrice, 10 years semiannual | 6432 | 62,879 | 9.8x | 9.7–9.8x |

**What it says.** Arithmetic (`+ − × ÷`, `sqrt`) takes 6 to 28 nanoseconds, tens to a hundred times `Double`'s: a 34-digit
decimal against a hardware instruction. The sixteen 38-digit kernel functions cost 400 to 800 times (one to five microseconds), `root` 2,000 times
because `Double`'s is a single libm call. The 100-digit functions are the expensive ones: 40 microseconds (`exp2`, and
`expMinusOne` from 0.5) to 260 microseconds (`logGamma`), 9,000 to 28,000 times `Double`, because `Wide` is arrays of
base-10^9 limbs on the heap with one allocation per operation. The seven trigonometric functions take 85 to 120
microseconds (about 30,000 times `sin` in `Double`); an argument near 1e20 costs the same as one near 1, because the
reduction uses only as many digits of 2/π as the exponent needs. Through the package's own functions the gap narrows,
because the arithmetic around a function is cheap: `npv` and `irr` (arithmetic and `pow`) are 18 and 19 times, `payment` and
`presentValue` (one `pow`) 63 and 110 times, `bondPrice` (twenty-one `pow`) 9.8 times, and `normalCDF`, which is one
`erf`, 11,800 times (138 microseconds a call). Nothing here is tuned: the `Wide` functions are the obvious place to gain.

### Solvers and special functions in decimal: measured before the fix (2026-12-09)

The generic algorithms under the t, F, chi-squared, beta and gamma CDFs, their inverses and both
yield-to-maturity solvers had tolerances and iteration caps written for `Double`. The survey that named
them was by reading; this section is the measurement. **Command:** `Scripts/reference-fixtures/sweep_decimal_solvers.py`
(no arguments; `mpmath==1.4.1` at 120 digits; a Swift 6.4 toolchain first on `PATH`). The arguments come from
`decimal-sweep sweep <solver> 20261211 <count>` (`Sources/DecimalSweep/SolverCases.swift`; each solver draws a stream
of its own, so the elementary functions' tables are unmoved), and the script draws nothing. Oracles: mpmath
`betainc(a, b, 0, x, regularized=True)` and `gammainc(a, 0, x, regularized=True)`; for the inverses the root of the
forward function by Newton's method at 120 digits, started from the answer and checked (residual under 1e-100 p, root
within 1e-3 of the answer); for a yield the root of the exact price equation on the cash flows and year fractions the
sweep printed, so the equation is the one the solver saw. Each case prices at a drawn yield and asks for it back, but the
oracle is the equation's root, not the drawn yield, so the 34-digit rounding of the price is not counted against the solver.

BEFORE, current code, `RealDecimal128` (worst over every region; relative error is `|got - exact| / |exact|`; "tail" is the
relative error of `1 - result` where the result exceeds one half and its complement exceeds 1e-20):

| Solver (cases) | Worst error, ulps of the result | Worst relative error | Digits right | Failed |
|---|---:|---:|---:|---:|
| `regularizedIncompleteBeta` (1,200) | 1.8e18 | 2.3e-16 | 15.65 | 0 |
| `regularizedLowerIncompleteGamma` (1,200) | 1.8e18 | 2.9e-16 | 15.53 | 0 |
| `inverseRegularizedIncompleteBeta` (400) | 8.1e16 | 1.1e-17 | 16.97 | 0 |
| `inverseRegularizedLowerIncompleteGamma` (400) | 2.9e17 | 1.5e-16 | 15.83 | 0 |
| `Bond.yieldToMaturity` (400) | 1.2e28 | 3.0e-6 | 5.52 | 0 |
| `AmortizingBond.yieldToMaturity` (400) | 5.6e28 | 5.0e-5 | 4.30 | 0 |

Region by region (digits right): beta 15.65 to 20.55 (the Student t shapes, `a = nu/2, b = 1/2`, are worst; the
small-result left tail is best); gamma 15.53 to 18.49; inverse beta 16.97 to 18.83; inverse gamma 15.83 to 17.43, and 30.5 for
the small-shape region, where the root is below 1e-80. Upper-tail complements: beta 1.7e-15, gamma 1.3e-15 relative.
A yield is right to 6.4 digits at best (2 to 30 years) and to 4.3 worst (a 5 to 30 year bond at a yield under 0.5%).
No call threw; **iterations are not reported**, because the solvers' loops are private and exposing a count would change
a public signature; the time is the price instead (below).

Speed, before (`swift run -c release decimal-sweep bench --only incompleteBeta,incompleteGamma,inverseBeta,inverseGamma,bondYield,amortizingYield`,
three runs; the minimum of the three runs' minimums, ns per call, loop overhead subtracted; the range over runs was under 1.5%):

| Operation | `Double` | `RealDecimal128` | Ratio |
|---|---:|---:|---:|
| `regularizedIncompleteBeta`, a, b in 1 to 20 | 2,179 | 785,403 | 360x |
| `regularizedLowerIncompleteGamma`, a in 1 to 50 | 2,028 | 263,333 | 130x |
| `inverseRegularizedIncompleteBeta` | 29,344 | 7,611,671 | 259x |
| `inverseRegularizedLowerIncompleteGamma` | 22,199 | 3,133,610 | 141x |
| `Bond.yieldToMaturity`, 10 years semiannual (price at a yield, then solve) | 1,011,768 | 1,725,571 | 1.7x |
| `AmortizingBond.yieldToMaturity`, 10 annual instalments | 2,619,841 | 3,589,828 | 1.4x |

#### `Double`, measured the same way (BEFORE any of these fixes)

The brief asked that `Double` keep or improve its accuracy, so the same draws are evaluated in `Double`
(`sweep_decimal_solvers.py --double`, which runs `decimal-sweep sweep <name>Double`: the identical arguments, each the nearest `Double` to the
drawn numeral, printed as exact bit patterns so the oracle reads what the function saw; error in ulps of a 53-bit significand). It was run
on the code of the first commit of this series (the unfixed library). "Skipped" cases are probabilities that round to 1 in `Double` (`1 - 1e-17`), which the
solver rightly refuses as invalid input.

| Solver, `Double`, BEFORE | Cases | Worst error, ulps | Worst relative error | Digits right |
|---|---:|---:|---:|---:|
| `regularizedIncompleteBeta` | 1,200 | 2.6e3 | 3.5e-13 | 12.46 |
| `regularizedLowerIncompleteGamma` | 1,200 | 1.9e3 | 2.4e-13 | 12.63 |
| `inverseRegularizedIncompleteBeta` | 380 (19 skipped) | 1.1e6 | 2.0e-10 | 9.70 |
| `inverseRegularizedLowerIncompleteGamma` | 367 (32 skipped) | 5.6e12 | 9.3e-4 | 3.03 |
| `Bond.yieldToMaturity` | 400 | 1.4e10 | 3.0e-6 | 5.52 |
| `AmortizingBond.yieldToMaturity` | 400 | 2.6e11 | 5.0e-5 | 4.30 |

Two things this shows that the decimal table did not. First, `Double`'s special functions are good to 12.5 to 12.6 digits here, not 16, in the regions with shapes in the hundreds
(the log-space prefactor again: a quantity of a few hundred formed to 16 digits). Second, the two inverses return **wrong values silently** in `Double`: one beta case (`p = 1 - 2.7e-14`, `a = 2.8`, `b = 0.61`) and one gamma case (`p = 4.0e-8`, `a = 0.020`) return a value
more than 1e-3 away from the root (the script prints them as anomalies, `no trustworthy oracle value`), and the gamma inverse's worst relative error among those it did resolve is 9.3e-4.

#### After: `regularizedIncompleteBeta` and `regularizedLowerIncompleteGamma` (commit 2)

**What was wrong.** Each expansion stopped at a tolerance of `powerOfTwo(-52)` (2.2e-16, `Double`'s epsilon, whatever `T` is)
and at the literal 200 terms. In decimal, 15.5 to 16.3 digits. The cap is also a silent hazard in `Double`: for `P(3000, 3000)`
the series needs 466 terms for 16 digits and the old code returned its 200-term sum, a probability wrong in the third
digit (the new test `IncompleteFunctionConvergenceTests` fails on the old code for this reason; the continued fraction for `I_x(a, b)` was less sensitive,
and the beta cases there pass before and after).

**What changed.** The tolerance is `T.ulpOfOne` (identical to `powerOfTwo(-52)` for `Double`, so `Double` stops where it did); the
tiny-denominator guard is `ulpOfOne²`; the cap is `(200 + 16 sqrt(shape)) × ceil(bits of T / 52)`
(`iterationBudget.swift`: 360 up to a shape of 100 in `Double`, 1,080 in `RealDecimal128`, and the square-root growth
beyond, clamped at ten million). The growth is the series' own: its terms fall like `exp(-n²/2a)`, so `10^-D` takes
`sqrt(2 a D ln 10)` terms, `8.6 sqrt(a)` at 16 digits and `12.5 sqrt(a)` at 34, against the budget's 16 and 48. Running into the cap
no longer returns the partial value: `regularizedIncompleteBeta` throws `BusinessMathError.calculationFailed` naming the function, and
`regularizedLowerIncompleteGamma` and `regularizedUpperIncompleteGamma` return NaN (their existing convention for an unanswerable call). Nothing
else changed: **no remedy was needed for slow convergence in decimal.** The beta's continued fraction already works on the smaller of the two
tails by the symmetry `I_x(a, b) = 1 - I_{1-x}(b, a)` at `x > (a+1)/(a+b+2)`, and the gamma already switches between series
and continued fraction at `x = a + 1`; both are the method of Numerical Recipes (§6.2 `gser`/`gcf`, §6.4 `betacf`/`betai`). Boost's `ibeta` and `gamma_p`
use more expansions (and a Lanczos approximation for the prefactor); they were not followed, and the table says why that was not needed.

AFTER, `RealDecimal128`, same seed and arguments as BEFORE (`sweep_decimal_solvers.py`; "ulps" are of the result):

| Solver (cases) | Worst error, ulps | Worst relative error | Digits right | Failed | Before |
|---|---:|---:|---:|---:|---:|
| `regularizedIncompleteBeta` (1,200) | 1.0e4 | 1.1e-30 | 29.95 | 0 | 15.65 |
| `regularizedLowerIncompleteGamma` (1,200) | 2.0e3 | 4.6e-31 | 30.34 | 0 | 15.53 |

By region, digits right (before in brackets): beta 31.7 for a, b under 10 (16.3), 30.1 for shapes of 10 to 200 near the mean (16.4), 30.8 in the
left tail (19.4), 33.6 in the right tail (20.6), 30.0 for Student t shapes (15.7), 31.0 for shapes under 0.5 (16.3); gamma 31.9 (16.3), 30.3 (15.5), 30.9 (16.3), 34.2 (18.5), 30.9 for
chi-squared shapes (15.7), 30.8 at the hand-over (15.6). **Nothing reaches 34 digits, and the reason is measured, not guessed:** the worst regions are the ones with the largest shapes and
the smallest `x`, where the log-space prefactor `a log x + b log(1-x) - log B(a, b)` (or `a log x - x - log Γ(a)`) is a quantity of a few hundred formed from
correctly rounded 34-digit logarithms, and an error of one unit in the last place of a quantity of size `M` is `M × 1e-34` relative in the result: 1e-31 at `M` of 1,000. The fixture adds shapes of 100,000, where that is 9.5e-28. A fix would form the prefactor with
guard digits (as `erf` and `gamma` here do in `Wide`) or by Boost's Lanczos-based power terms; not done. The upper-tail complement of a result near one
(`1 - result`) is limited by the rounding of the result itself (`1e-34 / (1 - result)`: 1e-15 when `1 - result` is 1e-19), not by the algorithm; `regularizedUpperIncompleteGamma` is
the function to call for it, and the beta has no counterpart (call it with the arguments swapped).

#### After: the two inverse solvers (commit 4)

**What was wrong.** `inverseRegularizedIncompleteBeta` and `inverseRegularizedLowerIncompleteGamma` accepted a step of four units in the last
place (`4 × ulpOfOne`) and otherwise kept going, up to `bisectionStepsToFullPrecision`, which for a decimal type is about 49,000. The forward function
under them was good to 16 digits in decimal, so the step never fell below `4e-33` and the loop's only exit was the bracket collapsing; they returned the
last iterate silently when the cap came first. (BEFORE, the answers were 15.8 to 17.0 digits, the forward function's accuracy, and no call hit the cap
in the sweep. The stall is the *consequence* of the forward fix, so the stopping rule had to move with it: with the forward functions at 30 digits and the old rule,
the step noise is 1e-31 against a tolerance of 4e-33, and the loop would have run to its cap.)

**What changed.** The strict test is kept. Added: once a step is under `1024 × ulpOfOne` of `x` and is not less than half the previous step, the iteration is at the noise floor of
the forward function and the candidate is returned. (A quadratically convergent step shrinks far faster than by half.) After a bisection the previous step is reset to infinity,
so a bisection never counts as noise. Running into the cap, or finding no upper bracket, throws `BusinessMathError.calculationFailed` naming the function; before, it returned the last iterate. The cap is unchanged: it is what
bisection needs to close a bracket that spans the exponent range, and a root of 1e-3000 (small shape, tiny `p`) genuinely needs it; no case swept reached it (none threw). (Superseded 2026-12-20: a root below `ulpOfOne` no longer bisects from the mean; see "Tiny normal roots" below.) The rule
is this code's own. Boost's `ibeta_inv` and `gamma_p_inv` stop Halley by a digit count and raise an evaluation error past an iteration limit, which is the
failure policy followed; Numerical Recipes (`invbetai`, `invgammp`) iterate to a fixed tolerance near 1e-8, which is not an option at 34 digits.

AFTER, `RealDecimal128`, same seed and arguments (`sweep_decimal_solvers.py`):

| Solver (cases) | Worst error, ulps of `x` | Worst relative error | Digits right | Failed | Before |
|---|---:|---:|---:|---:|---:|
| `inverseRegularizedIncompleteBeta` (400) | 170 | 4.8e-32 | 31.32 | 0 | 16.97 |
| `inverseRegularizedLowerIncompleteGamma` (400) | 2.9e3 | 3.5e-31 | 30.46 | 0 | 15.83 |

By region (before in brackets): inverse beta 31.5 central (17.0), 32.0 lower tail (18.8), 33.3 upper tail (18.8), 32.4 Student t shapes (17.2), 31.3 for shapes 20 to 100 (17.6); inverse gamma
32.3 central (15.8), 31.7 lower tail (17.4), 32.8 upper tail (17.2), 31.4 for shapes 20 to 200 (16.6), 30.5 for shapes under 0.2 (30.5 before: unchanged, the one region the old rule already resolved). The inverse is as good as, or a little better than, the forward function it calls (30 digits); its error was not decomposed further, so no reason is claimed for the difference.


**, AFTER** (same draws, `--double`; before in brackets): inverse gamma 13.19 digits worst (3.03), the lower-tail region 14.15 (13.66), and **3 of the 80 small-shape cases now throw `calculationFailed` instead of returning a value** (one of them was more than 1e-3 from the root before, and the worst before, 9.3e-4, is gone); inverse beta **unchanged**: 9.70 worst (the lower tail, `p` down to 1e-25: 2.0e-10 relative) and the same one case more than 1e-3 from the root as before. The beta inverse's Double lower-tail error and its one wrong case are **not fixed by this work and not explained**; the stopping rule does not touch them (the digits are identical before and after), so the cause is elsewhere in the function or in the forward function at extreme `x`, and should be a separate task.


**`Double`, AFTER** (same draws, `--double`; before in brackets): inverse gamma 13.19 digits worst (3.03), the lower-tail region 14.15 (13.66), and **3 of the 80 small-shape cases now throw `calculationFailed` instead of returning a value** (one of them was more than 1e-3 from the root before, and the worst before, 9.3e-4, is gone); inverse beta **unchanged**: 9.70 worst (the lower tail, `p` down to 1e-25: 2.0e-10 relative) and the same one case more than 1e-3 from the root as before. The beta inverse's `Double` lower-tail error and its one wrong case are **not fixed by this work and not explained**; the stopping rule does not touch them (the digits are identical before and after), so the cause is elsewhere in the function or in the forward function at extreme `x`, and should be a separate task.

#### After: `Bond.yieldToMaturity` and `AmortizingBond.yieldToMaturity` (commit 5 of 5)

**What was wrong.** Newton's method stopped when `|price(y) - target| < 1/10000`, an absolute residual in currency units for a function that returns a
rate. For a price near 1,000 that is a relative price error of 1e-7 and, through the duration, a yield right to 5 to 7 digits in `Double` and in decimal
alike (BEFORE: 5.5 and 4.3 digits worst, in both types). It is also not scale-invariant: with a face value of 1e12 the test cannot be met and the function
**throws `failedToConverge`**, which `YieldToMaturityPrecisionTests.scaleInvariance` shows on the old code. `irr` had the same defect and the same cure (commit `c6c28ba2`).

**What changed.** `solveYieldToMaturity` (one function, replacing two copies) stops when the Newton correction `(price(y) - target) / (-price(y) × modifiedDuration)` is at most
`sqrt(T.ulpOfOne) × max(|y|, sqrt(T.ulpOfOne))`, tested after the step, so the corrected value is returned. The correction has the price's units in numerator and denominator, so it
does not care whether the face value is 1,000 or 1e12; it is relative to the yield; and because Newton squares its error, a correction under the square root of the precision leaves the corrected
yield at the precision itself. An exact price match returns immediately; a non-finite correction (a NaN price, a zero derivative) throws `failedToConverge`; 100 iterations without convergence still throws it. A step that would make the
yield negative is still moved to 0.001, as before, and convergence is not declared on a moved step (new: otherwise a yield within 1e-16 of zero could return 0.001). Negative yields remain unsupported.

AFTER, `RealDecimal128` (400 cases each; before in brackets):

| Solver | Worst error, ulps | Worst relative error | Digits right |
|---|---:|---:|---:|
| `Bond.yieldToMaturity` | 5.4e4 (1.2e28) | 1.2e-29 (3.0e-6) | 28.91 (5.52) |
| `AmortizingBond.yieldToMaturity` | 7.9e3 (5.6e28) | 4.8e-30 (5.0e-5) | 29.32 (4.30) |

By region, digits right: bond 30.1 (2 to 30 years, yield 0.5% to 12%), 30.4 (1 to 3 years), 31.5 (yield 12% to 60%), 28.9 (yield 0.01% to 0.5%, 5 to 30 years); amortizing 31.4, 31.4, 32.3, 29.3. In `Double`: bond 11.81 worst (13.05, 13.26, 14.12, 11.81), amortizing
12.32 (13.92, 13.77, 14.74, 12.32), from 5.52 and 4.30. **Neither reaches the type's digits.** The relative error grows as the yield falls, and the worst relative error times the largest yield in the region (0.005) bounds the absolute error of the yield at 6e-32 in decimal and 8e-15 in `Double`. That is consistent with the price function, not the stopping rule, being the limit: `price(yield:)` is a sum of up to 360 `pow` calls each rounded, and the duration divides that error into the yield. This was not separately demonstrated (the price's own error was not swept). The oracle solves the exact equation on the cash flows and year fractions
the bond printed, so the 34-digit rounding of the price is not charged to the solver. If the price is the limit, tightening the rule would not help; the price would have to be computed with guard digits.

**What this costs.** More Newton steps (the old rule stopped at 1e-7; the new one runs to 1e-16 or 1e-33), and each step is a price and a duration, each a full pass over the cash flows. Measured by `decimal-sweep bench` (the
bond is priced at a drawn yield and the yield asked back; 10 years, semiannual, or ten annual instalments):

| Operation (ns per call, minimum of three runs) | `Double` before | `Double` after | `RealDecimal128` before | `RealDecimal128` after |
|---|---:|---:|---:|---:|
| `Bond.yieldToMaturity` | 1,011,768 | 1,253,162 (+24%) | 1,725,571 | 2,598,817 (+51%) |
| `AmortizingBond.yieldToMaturity` | 2,619,841 | 3,322,682 (+27%) | 3,585,578 | 5,611,420 (+56%) |

A `Double` call is a millisecond and a decimal call only 1.7 times that, which says most of the time is not in the arithmetic of the type (the schedule is rebuilt from `Date`s at every price); that was not profiled.

### Speed of the solver rows, before and after (`decimal-sweep bench --only incompleteBeta,incompleteGamma,inverseBeta,inverseGamma,bondYield,amortizingYield`; ns per call, minimum of three runs, run-to-run spread under 2% except where noted)

| Operation | `Double` before | `Double` after | `RealDecimal128` before | `RealDecimal128` after |
|---|---:|---:|---:|---:|
| `regularizedIncompleteBeta` | 2,179 | 2,344 (+7.6%) | 785,403 | 818,082 (+4.2%) |
| `regularizedLowerIncompleteGamma` | 2,028 | 2,141 (+5.6%) | 263,333 | 274,173 (+4.1%) |
| `inverseRegularizedIncompleteBeta` | 29,344 | 31,305 (+6.7%) | 7,611,671 | 8,933,470 (+17%) |
| `inverseRegularizedLowerIncompleteGamma` | 22,199 | 22,698 (+2.2%) | 3,133,610 | 2,994,061 (-4.5%) |

The +4 to +8% on the kernels is not the tolerance (the same loop, the same count in `Double`) but the per-call work of the new cap; a first version computed the cap with logarithms and a search and cost 17%, so the cap is a comparison for shapes up to 100. The beta inverse's forward function is itself 4% slower in decimal, and the rest of its +17% is not decomposed; the gamma inverse is faster in decimal and the reason was not looked into. No iteration counts are reported: the solvers' loops are private, and exposing a count would change a signature.

### Algorithms that are limited whatever the type: measured before the fix (2026-12-09)

A second survey by reading found seven algorithms whose accuracy is set by something other than the type: the inverse
normal CDF (Acklam plus one Halley step), the non-central t (a 2,000-point rectangle rule, and a normal approximation above 200
degrees of freedom), the non-central chi-squared (a normal approximation above `lambda = 100`), `hypergeometric` (computed in
`Double` whatever `T` is), `binomialPMF` (an `Int` coefficient), `inverseRegularizedIncompleteBeta` in `Double`, and the 0.001 clamp
in yield to maturity. This section is the measurement, **before any of them is changed**. **Command:**
`Scripts/reference-fixtures/sweep_decimal_distributions.py` (no arguments; `--double` for `Double`; `mpmath==1.4.1`; a Swift 6.4 toolchain
first on `PATH`). The arguments come from `decimal-sweep sweep <name> 20261212 <count>` (`Sources/DecimalSweep/DistributionCases.swift`;
every function draws a stream of its own, so no earlier table moves), and the script draws nothing.

Oracles. `inverseNormal`: the root of `ln Phi(z) - ln q` by Newton's method at 120 digits (`q` the smaller tail; the `1 - p` of an upper
tail is exact), started from the answer and checked (`Phi/q - 1` under 1e-100). `nonCentralChi2`: the defining Poisson mixture of
central CDFs, `P` anchored by mpmath's `gammainc` at the top of the window and recurred down by the exact (all-positive) step; the first
case of each large-`lambda` region is also summed by direct `gammainc` at every `j` and must agree to 1e-100. `nonCentralT`: the AS 243 series
(Lenth 1989; the series Boost and R use) at 250 digits, `I` anchored by `betainc`. Because neither non-central function is in mpmath,
`crosscheck_noncentral.py` (draws nothing; the sweep's own first cases of each region) compares the oracle with **a second source**: for
chi-squared the integral of the non-central density (a Bessel function) by quadrature at 30 digits, for t the defining expectation
`E[Phi(t sqrt(2w/nu) - delta)]` over the Gamma(nu/2) density by quadrature at 30 digits, and with scipy 1.18.1's `ncx2.cdf` and `nct.cdf` (`pip install
scipy`; 25 comparisons, 11 chi-squared and 14 t). The quadrature agrees to 1e-32 (1e-80 for a tiny value; it is a 30-digit
computation) and scipy to 1e-14 absolute, 0 comparisons failing their bound. `hypergeometric`: `C(r, x) C(N - r, n - x) / C(N, n)` in exact integers. `binomial`: the exact
`C(n, k)` times `p^k (1-p)^(n-k)` at 160 digits. The bond yields: the root of the exact price equation, as in the solver sweeps.

BEFORE, `RealDecimal128`, worst over each region (relative error `|got - exact| / |exact|`; "abs" is the worst absolute error;
"failed" counts a throw, a NaN or a process that died):

```
decimal-sweep seed 20261212; reference mpmath 1.4.1 at 120+ digits

inverseNormal (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
central, p in [0.001, 0.999)                                               100      0     0    2.42e+6   1.48e-27   26.83   2.42e-27       0.0
beside the median, p = 1/2 +- d e-k, k 3 to 30                             100      0     0  8.485e+24    1.13e-9   8.948   2.61e-33       0.0
lower tail, p = d e-k, k 3 to 30                                           100      0     0   2.812e+9   1.98e-24    23.7   2.24e-23       0.0
upper tail, p = 1 - d e-k, k 3 to 30                                       100      0     0   3.018e+9    2.0e-24    23.7   2.27e-23       0.0
deep lower tail, p = d e-k, k 31 to 300                                    100      0     0  5.378e+11   1.56e-22   21.81   5.38e-21       0.0
past Double's range, p = d e-k, k 301 to 3000                              100      0     0  1.942e+23   1.38e-10    9.86    1.62e-8       0.0
all regions                                                                600      0     0  8.485e+24    1.13e-9   8.948    1.62e-8       0.0

nonCentralChi2 (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
lambda in [0.1, 100), df 1 to 50, x within 3 sd of the mean                100      0     0  3.714e+18    3.8e-16   15.42   3.71e-16  5.79e-14
lambda in [100, 1000) (was a normal approximation), df 1 to 100, +-4 sd    100      0     0  8.094e+34       19.5  -1.291     0.0148     0.644
lambda in [1000, 10000), df 1 to 100, +-4 sd                               100      0     0  3.868e+33       1.16 -0.0655     0.0038     0.386
left tail: lambda in [1, 200), df 1 to 30, x = 0.02 to 0.3 of the mean     100      0     0  2.791e+52   1.74e+19  -19.24    1.73e-5       0.0
right tail: lambda in [1, 200), df 1 to 30, x = 2 to 6 means               100      0     0  1.614e+27    1.61e-7   6.792    1.61e-7   1.58e+4
df in [200, 2000), lambda in [1, 500), +-4 sd                              100      0     0  1.082e+34       2.33 -0.3673     0.0082      0.66
all regions                                                                600      0     0  2.791e+52   1.74e+19  -19.24     0.0148   1.58e+4

nonCentralT (700 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
df 1 to 30, delta in [-3, 3), t in [-8, 8)                                 100      0     0  4.659e+33       0.66  0.1804     0.0507     521.0
df 30 to 200, delta in [-10, 10), t in [-12, 12)                           100      0     0  9.996e+23   1.39e-10   9.856    1.0e-10   5.76e+6
df 201 to 2000 (was a normal approximation), delta in [-10, 10), t in [-   100      0     0  3.409e+34       5.96 -0.7755    0.00365      9.36
large delta in [10, 40), df 5 to 100, t = 0.5 to 1.5 delta                 100      0     0  7.665e+33      0.767  0.1153    7.16e-7   1.73e-6
left tail, same sign: delta in [-5, 0), df 2 to 100, t in [-12, -2)        100      0     0  6.342e+31      0.034   1.469    0.00275  9.87e-11
left tail, opposite sign: delta in [0.5, 5), df 2 to 100, t in [-8, -1)    100      0     0  5.471e+32      0.417    0.38   0.000172       0.0
df 2000 to 20000, delta in [-5, 5), t in [-8, 8)                           100      0     0  1.339e+33      0.221  0.6557   0.000374     0.114
all regions                                                                700      0     0  3.409e+34       5.96 -0.7755     0.0507   5.76e+6

hypergeometric (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
population 5 to 60                                                         100      0     0  1.961e+20   4.46e-14   13.35   1.73e-14       0.0
population 100 to 2000                                                     100      0     0  1.914e+22   2.61e-12   11.58   5.55e-13       0.0
population 10^4 to 10^5, x within 4 sd of the mean                         100      0     0  1.218e+24   2.98e-10   9.526    4.3e-12       0.0
end of the support (tiny probabilities), population 100 to 3000            100      0     0  7.736e+33        1.0     0.0   1.06e-17       0.0
population 10^5 to 10^6, x within 4 sd of the mean                         100      0     0   1.64e+25    3.78e-9   8.423   8.05e-12       0.0
all regions                                                                500      0     0  7.736e+33        1.0     0.0   8.05e-12       0.0

binomial (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
n 1 to 60, p uniform (the Int coefficient fits)                            100      0     0      4.832   6.08e-34   33.22   1.39e-34       0.0
n 61 to 1000, p uniform (the Int coefficient overflows)                      6     94     0      5.038   6.26e-34    33.2   1.01e-37       0.0
    94 cases TRAPPED (the process died evaluating them)
n 1000 to 10^5, k within 4 sd of n p                                         0    100     0        0.0        0.0   exact        0.0       0.0
    100 cases TRAPPED (the process died evaluating them)
tail: n 100 to 10^5, k 0 to 20, p in [0.001, 0.5)                           11     81     8      277.5   6.91e-32   31.16   6.48e-49       0.0
    81 cases TRAPPED (the process died evaluating them)
small p = d e-k, k 3 to 15, n 100 to 10^5, k near n p                       83     17     0     0.7027   3.95e-34    33.4   5.31e-35       0.0
    17 cases TRAPPED (the process died evaluating them)
all regions                                                                200    292     8      277.5   6.91e-32   31.16   1.39e-34       0.0

bondYieldNegative (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                     0    100     0        0.0        0.0   exact        0.0       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                    49     51     0   3.642e+4   6.09e-30   29.22   5.86e-33       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                       0    100     0        0.0        0.0   exact        0.0       0.0
all regions                                                                 49    251     0   3.642e+4   6.09e-30   29.22   5.86e-33       0.0

amortizingYieldNegative (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                     0    100     0        0.0        0.0   exact        0.0       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                    55     45     0     4420.0   3.35e-30   29.48    5.9e-34       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                       0    100     0        0.0        0.0   exact        0.0       0.0
all regions                                                                 55    245     0     4420.0   3.35e-30   29.48    5.9e-34       0.0

anomalies: 0
```

**What this says, and where the survey was wrong.** (The survey was by reading; every claim below is measured.)

- `inverseNormalCDF` is **worse than "about 27 digits at best"**: 26.8 digits in the middle of the range, 23.7 in the tails, 21.8 down to p = 1e-300, 9.9 beyond
  Double's range (p = 1e-301 to 1e-3000, where the seed's 1e-9 is all that is left), and **8.9 digits next to the median**
  (p = 1/2 +- 1e-k): the residual `erfc(-z/sqrt 2)/2 - p` subtracts two numbers near 1/2 and keeps the absolute error of one, which is a large fraction of a `z` of 1e-15.
- `nonCentralChiSquaredCDF` is 15.4 digits for `lambda < 100` (a `2^-50` tolerance and 500 terms whatever the type), and **wrong in the first digit** above it:
  the normal approximation's relative error is 19.5 (an absolute error of 0.015) for `lambda` in 100 to 1,000, 1.2 for 1,000 to 10,000, and in the left tail,
  where the exact value is far below the normal's, 1e19. The right tail's complement `1 - P` is out by a factor of 1.6e4.
- `nonCentralTCDF` is **0.18 digits worst** (a relative error of 0.66) for 1 to 30 degrees of freedom, where the rectangle rule's fixed
  interval and 2,000 points mean nothing to a 34-digit type; 9.9 digits for 30 to 200; and wrong in the first digit above 200 degrees of freedom (the normal approximation,
  relative error 6.0, absolute 0.004). The survey's description was right; the severity was larger than a fixed tolerance suggests.
- `hypergeometric` in decimal is 13.4 digits for a population of 5 to 60 and falls to 8.4 for 1e5 to 1e6, because the log-factorials are formed in `Double`; and where the
  true probability is below 1e-308 (population 100 to 3,000, `x` at the end of the support) it returns **exactly 0**, a relative error of 1 (the survey said "computed in `Double`"; it did not say the result flushes to zero).
- `binomialPMF` **does not overflow silently: it traps.** `combination` multiplies an `Int` unchecked, and Swift traps on `Int` overflow in release as well as debug,
  so the process dies (signal 5, exit status 133). 292 of the 500 cases (`n` from 61) killed the process, in both types; the oracle script isolates them one at a time (`decimal-sweep sweep ... <index>`). Where it does return, it is exact (33.2 digits). The brief's wording ("overflow silently") was wrong; the defect is a crash, which is better than a wrong number and worse than an answer.
- `bondYield` and `amortizingYield` at a **negative yield fail on 251 and 245 of 300** cases (both types): the Newton step is moved to +0.001 and the iteration
  cannot reach a root below zero, so it throws `failedToConverge`. None of the 200 cases in the two wholly negative regions passes; the 49 and 55 that do are all in the region that straddles zero (presumably those priced at a positive yield; not checked case by case) and are 29.2 and 29.5 digits there, the figure of the previous task. In `Double`, 11.9 and 12.4.

BEFORE, `Double`, the same draws (`sweep_decimal_distributions.py --double`; each argument the nearest `Double`; "skipped" is a probability
that rounds to 0, to 1/2 or to 1 in `Double`):

```
decimal-sweep seed 20261212; reference mpmath 1.4.1 at 120+ digits
(Double: ulps are of the result's binary exponent, 2^-52 relative; arguments are the nearest Doubles)

inverseNormalDouble (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
central, p in [0.001, 0.999)                                               100      0     0      4.114   8.62e-16   15.06   3.73e-16       0.0
beside the median, p = 1/2 +- d e-k, k 3 to 30                              46      0     0   1.009e+7    1.13e-9   8.948   6.38e-17       0.0
lower tail, p = d e-k, k 3 to 30                                           100      0     0      1.569   2.03e-16   15.69   1.86e-15       0.0
upper tail, p = 1 - d e-k, k 3 to 30                                        54      0     0      1.519   1.97e-16   15.71   1.25e-15       0.0
    46 cases skipped: the probability is outside (0, 1) in Double
deep lower tail, p = d e-k, k 31 to 300                                    100      0     0      1.472   2.41e-16   15.62   7.91e-15       0.0
past Double's range, p = d e-k, k 301 to 3000                                1      0     0     0.2262   4.33e-17   16.36   1.61e-15       0.0
    99 cases skipped: the probability is outside (0, 1) in Double
all regions                                                                401      0     0   1.009e+7    1.13e-9   8.948   7.91e-15       0.0

nonCentralChi2Double (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
lambda in [0.1, 100), df 1 to 50, x within 3 sd of the mean                100      0     0      129.8   1.94e-14   13.71   1.06e-14  2.48e-12
lambda in [100, 1000) (was a normal approximation), df 1 to 100, +-4 sd    100      0     0  9.556e+16       19.5  -1.291     0.0148     0.644
lambda in [1000, 10000), df 1 to 100, +-4 sd                               100      0     0  8.802e+15       1.16 -0.0655     0.0038     0.386
left tail: lambda in [1, 200), df 1 to 30, x = 0.02 to 0.3 of the mean     100      0     0  1.275e+35   1.74e+19  -19.24    1.73e-5       0.0
right tail: lambda in [1, 200), df 1 to 30, x = 2 to 6 means               100      0     0   1.454e+9    1.61e-7   6.792    1.61e-7       1.0
df in [200, 2000), lambda in [1, 500), +-4 sd                              100      0     0  1.597e+16       2.33 -0.3673     0.0082      0.66
all regions                                                                600      0     0  1.275e+35   1.74e+19  -19.24     0.0148       1.0

nonCentralTDouble (700 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
df 1 to 30, delta in [-3, 3), t in [-8, 8)                                 100      0     0  5.372e+15       0.66  0.1804     0.0507     469.0
df 30 to 200, delta in [-10, 10), t in [-12, 12)                           100      0     0   9.004e+5   1.39e-10   9.856    1.0e-10   4.83e-5
df 201 to 2000 (was a normal approximation), delta in [-10, 10), t in [-   100      0     0  5.225e+16       5.96 -0.7755    0.00365     0.658
large delta in [10, 40), df 5 to 100, t = 0.5 to 1.5 delta                 100      0     0  4.975e+15      0.767  0.1153    7.16e-7   1.73e-6
left tail, same sign: delta in [-5, 0), df 2 to 100, t in [-12, -2)        100      0     0  2.925e+14      0.034   1.469    0.00275  9.87e-11
left tail, opposite sign: delta in [0.5, 5), df 2 to 100, t in [-8, -1)    100      0     0  2.067e+15      0.417    0.38   0.000172       0.0
df 2000 to 20000, delta in [-5, 5), t in [-8, 8)                           100      0     0  1.175e+15      0.221  0.6557   0.000374    0.0348
all regions                                                                700      0     0  5.225e+16       5.96 -0.7755     0.0507     469.0

hypergeometricDouble (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
population 5 to 60                                                         100      0     0      311.3   4.46e-14   13.35   1.73e-14       0.0
population 100 to 2000                                                     100      0     0   1.831e+4   2.61e-12   11.58   5.55e-13       0.0
population 10^4 to 10^5, x within 4 sd of the mean                         100      0     0    2.48e+6   2.98e-10   9.526    4.3e-12       0.0
end of the support (tiny probabilities), population 100 to 3000             88      0    12   4.175e+4   5.18e-12   11.29   1.06e-17       0.0
population 10^5 to 10^6, x within 4 sd of the mean                         100      0     0   3.159e+7    3.78e-9   8.423   8.05e-12       0.0
all regions                                                                488      0    12   3.159e+7    3.78e-9   8.423   8.05e-12       0.0

binomialDouble (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
n 1 to 60, p uniform (the Int coefficient fits)                            100      0     0      24.59   3.22e-15   14.49   3.41e-16       0.0
n 61 to 1000, p uniform (the Int coefficient overflows)                      6     94     0      397.5   5.36e-14   13.27   7.49e-20       0.0
    94 cases TRAPPED (the process died evaluating them)
n 1000 to 10^5, k within 4 sd of n p                                         0    100     0        0.0        0.0   exact        0.0       0.0
    100 cases TRAPPED (the process died evaluating them)
tail: n 100 to 10^5, k 0 to 20, p in [0.001, 0.5)                            2     81    17      484.4   8.06e-14   13.09   4.14e-34       0.0
    81 cases TRAPPED (the process died evaluating them)
small p = d e-k, k 3 to 15, n 100 to 10^5, k near n p                       83     17     0   3.851e+4   4.28e-12   11.37   4.28e-12       0.0
    17 cases TRAPPED (the process died evaluating them)
all regions                                                                191    292    17   3.851e+4   4.28e-12   11.37   4.28e-12       0.0

bondYieldNegativeDouble (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                     0    100     0        0.0        0.0   exact        0.0       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                    49     51     0    1.06e+4   1.21e-12   11.92   1.15e-15       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                       0    100     0        0.0        0.0   exact        0.0       0.0
all regions                                                                 49    251     0    1.06e+4   1.21e-12   11.92   1.15e-15       0.0

amortizingYieldNegativeDouble (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                     0    100     0        0.0        0.0   exact        0.0       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                    55     45     0     2087.0   4.29e-13   12.37   1.52e-16       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                       0    100     0        0.0        0.0   exact        0.0       0.0
all regions                                                                 55    245     0     2087.0   4.29e-13   12.37   1.52e-16       0.0

anomalies: 0
```

Speed, before (`decimal-sweep bench --only inverseNormal,nonCentralChi2,nonCentralT,hypergeometric,binomial`, release build, three runs; the minimum of the three runs' minimums, ns per call,
loop overhead subtracted; the range over runs was under 2% for every row except `Double` hypergeometric (114.8 to 116.2)):

| Operation | `Double` | `RealDecimal128` | Ratio |
|---|---:|---:|---:|
| `inverseNormalCDF`, p in 0.001 to 0.999 | 31.7 | 115,314 | 3,600x |
| `nonCentralChiSquaredCDF`, df 10, x in 5 to 60, lambda in 1 to 40 | 55,430 | 8,524,478 | 154x |
| `nonCentralTCDF`, df 20, t in -3 to 5, delta in 0 to 3 | 295,473 | 350,641,280 | 1,190x |
| `hypergeometric`, N 1000, r 300, n 200, x 60 | 114.8 | 306.0 | 2.7x |
| `binomialPMF`, n 60, k 25 (the largest size the old code can run) | 122.9 | 10,687 | 87x |

(`binomialPMF` at n = 1000 has no BEFORE figure: the unfixed code traps.) The non-central t costs 0.35 s a call in decimal, which is also why the BEFORE sweep takes minutes.

**Correction to "Solvers and special functions in decimal" above (the `Double` inverse beta).** That section reported one case (`p = 1 - 2.7e-14`, `a = 2.8`, `b = 0.61`) as "more than 1e-3 away from the root, silently". It was not. The root of `I_x(a, b) = p` there is `x = 1 - 4.0e-25`; the nearest `Double` is `1.0`, which is what the function returned, and the next `Double` below is `1 - 1.1e-16`. The previous oracle required the answer to lie strictly inside (0, 1) to start Newton's method and
called anything else "no trustworthy oracle value", and a wrong answer and an oracle that could not start looked the same. `sweep_decimal_solvers.py` now solves for the complement `1 - x` when `p > 1/2` and no longer requires the root to lie near the answer (a root of a monotone function with a residual under 1e-100 `p` is the root, wherever the iteration started); the same draws now give 381 cases and no anomaly, and `--double` exits 0. The decimal tables are byte-identical to the previous task's (checked by running the script and comparing). **What was real** is the lower tail: 2.0e-10 relative error (9.70 digits) for `p` from 1e-3 down to 1e-25, which the fix commit for that item explains.

### After: `inverseRegularizedIncompleteBeta` in `Double` and yield to maturity below zero (items 6 and 7)

**Item 6, the lower tail.** *Cause, found by listing the sweep's own cases by error:* one case set the worst figure (`p = 9.0e-21, a = 0.73, b = 5.089`: root `6.2e-29`, relative error 2.0e-10) and the next worst was 6.2e-15. The convergence test is `|step| < 4 ulpOfOne × scale` with `scale = max(x, ulpOfOne)`: for a root below `ulpOfOne` (2.2e-16 in `Double`) the floor made the tolerance
**absolute**, 9e-16, against a root of 6e-29, so the first Newton step under 9e-16 was accepted; the iteration returned after a step whose own size was 1e-10 of the root. The floor was meant to keep `scale` positive; `T.leastNormalMagnitude` does that. (The same floor in `RealDecimal128` is 1e-33; the decimal table did not move, and why was not examined. The inverse gamma has no such floor.) **Fix:** `scale = max(x, T.leastNormalMagnitude)`. Method: this code's own stopping rule, as in the previous section. AFTER, `Double` (`sweep_decimal_solvers.py --double`, same draws): lower tail
**14.08 digits (was 9.70), 8.3e-15 relative worst**; every other row of the table is identical to the digit; the all-regions figure is 13.84 digits (was 9.70). `RealDecimal128`: the whole table is unchanged. Speed: no change beyond noise (`Double` 30,897 to 30,819 ns, `RealDecimal128` 8,802,361 to 8,751,096 ns, minimum of three runs).

**Item 7, negative yields.** The brief asked to investigate and fix if contained; it is contained. The price function `Σ cf / (1 + y/m)^(t m)` is defined, decreasing and convex for every `y > -m` (`-1` for `AmortizingBond`), so the root is unique and Newton's method approaches it monotonically from the left. `solveYieldToMaturity` takes the bound
as a parameter and replaces a step that would leave the domain by half the distance to the bound; the clamp to 0.001 is gone. The first version of this change still failed on 2 of 300 `Bond` cases in each type (a quarterly bond at a yield of -0.2 and -0.28, priced at 150 times face value): from the left of the root the price is exponential in the yield and a plain Newton step covers about `1 / duration` of its logarithm,
so 100 steps were not enough (`-2.39, -2.36, -2.34, ...` a step of 0.03). Far from the root (a price more than twice or less than half the target) the step is now taken on `ln price - ln target`, which for a sum of exponentials is also convex and decreasing and converges the same way in a few steps; near the root the ordinary step is unchanged.

AFTER, negative-yield bonds (`sweep_decimal_distributions.py --only bondYieldNegative,amortizingYieldNegative`, 300 cases each; **before: 251 and 245 failed**):

```
bondYieldNegative (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                   100      0     0      658.1   2.06e-31   30.69   5.84e-34       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                   100      0     0   5.832e+4   6.16e-30   29.21   5.83e-33       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                     100      0     0      44.19   6.98e-33   32.16   6.07e-34       0.0
all regions                                                                300      0     0   5.832e+4   6.16e-30   29.21   5.83e-33       0.0

amortizingYieldNegative (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                   100      0     0     1553.0   2.53e-31    30.6   2.84e-34       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                   100      0     0     5658.0   1.78e-30   29.75   6.82e-34       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                     100      0     0      34.26   4.44e-33   32.35   3.43e-34       0.0
all regions                                                                300      0     0     5658.0   1.78e-30   29.75   6.82e-34       0.0
```

`Double`:

```
bondYieldNegativeDouble (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                   100      0     0     2191.0   2.76e-13   12.56   6.55e-16       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                   100      0     0   2.997e+4   3.56e-12   11.45   1.26e-15       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                     100      0     0       51.3    8.9e-15   14.05    6.8e-16       0.0
all regions                                                                300      0     0   2.997e+4   3.56e-12   11.45   1.26e-15       0.0

amortizingYieldNegativeDouble (300 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
yield in [-0.02, -0.0005), 2 to 30 years                                   100      0     0      565.8    1.0e-13    13.0   1.62e-16       0.0
straddling zero: yield in [-0.005, 0.005), 5 to 30 years                   100      0     0     4247.0   5.04e-13    12.3   1.57e-16       0.0
deeply negative: yield in [-0.3, -0.02), 2 to 15 years                     100      0     0       41.5   4.94e-15   14.31   1.47e-16       0.0
all regions                                                                300      0     0     4247.0   5.04e-13    12.3   1.62e-16       0.0
```

Positive yields: the same draws as the solver sweep (400 cases each) move in their last digits, because a Newton path that used to be clamped to 0.001 or to be far from the root now takes a different (shorter) route and stops at a different iterate. Digits right, before to after (worst row): `Bond` decimal 28.91 to 28.96, `AmortizingBond` decimal 29.32 to 29.70, `Bond` `Double` 11.81 to 11.54 (low-yield region), `AmortizingBond` `Double` 12.32 to 11.98 (the same region); in the high-yield region the decimal bond goes from 31.53 to 31.38 and `Double` amortizing from 14.74 to 14.98. The two `Double` worst rows are **slightly worse** (0.3 digits); the cause is the one the previous section named, the price function's rounding limiting the yield at low yields, and it was not investigated further. Speed (`decimal-sweep bench`, positive yields; minimum of three runs, ns per call):

| Operation | `Double` before | `Double` after | `RealDecimal128` before | `RealDecimal128` after |
|---|---:|---:|---:|---:|
| `inverseRegularizedIncompleteBeta` | 30,897 | 30,819 (-0.3%) | 8,802,361 | 8,751,096 (-0.6%) |
| `Bond.yieldToMaturity` | 1,231,186 | 1,242,413 (+0.9%) | 2,557,334 | 2,569,994 (+0.5%) |
| `AmortizingBond.yieldToMaturity` | 3,279,523 | 3,296,371 (+0.5%) | 5,505,135 | 5,517,865 (+0.2%) |

### After: `hypergeometric` and `binomialPMF` (items 4 and 5)

**`hypergeometric` (item 4).** *Followed:* the definition `C(r, x) C(N - r, n - x) / C(N, n)` in the logarithm of `T`, from `T.logGamma` (so
`ln k! = logGamma(k + 1)`), with each log-coefficient bound to a name and zero for `k = 0` or `n`, so a certain draw is exactly 1. R's `dhyper` (Loader's saddle-point `bd0`/`stirlerr` through `dbinom_raw`) and
Boost's `hypergeometric_pdf` (a product of ratios) were **not** followed; the brief allowed log-gamma or exact products, and log-gamma is one call per factorial in any type. The old code formed `logCombination` in `Double`, exponentiated in `Double` and converted back, so the type
of `T` changed nothing. **`binomialPMF` (item 5).** The coefficient is an exact `Int` product with `multipliedReportingOverflow` while it fits, and the
answer is then the old product of the coefficient and the two integer powers (**bit-identical** to the old result for every `n` the old code could run, `n` up to 66, which the 100 cases of the first region show: 33.22 digits before and after); when the coefficient does not fit, or a power is below the smallest normal number (where the old product lost the
low bits of a subnormal), the answer is `exp(ln C(n, k) + k ln p + (n - k) ln(1 - p))` in `T`, with `ln(1 - p)` from `log(onePlus:)`. The unfixed code **trapped**, not "overflowed silently" as the brief and survey said.

AFTER, `RealDecimal128`, same draws (before: hypergeometric 13.35, 11.58, 9.53, 0.0 (zero), 8.42; binomial 33.22 and 292 of 500 trapped):

```
hypergeometric (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
population 5 to 60                                                         100      0     0      433.7    9.6e-32   31.02   4.34e-32       0.0
population 100 to 2000                                                     100      0     0    5.66e+4   8.37e-30   29.08   4.26e-31       0.0
population 10^4 to 10^5, x within 4 sd of the mean                         100      0     0   4.402e+6   4.82e-28   27.32   1.61e-30       0.0
end of the support (tiny probabilities), population 100 to 3000            100      0     0   5.283e+4    1.0e-29    29.0   2.79e-35       0.0
population 10^5 to 10^6, x within 4 sd of the mean                         100      0     0   5.342e+7   9.61e-27   26.02   5.34e-28       0.0
all regions                                                                500      0     0   5.342e+7   9.61e-27   26.02   5.34e-28       0.0

binomial (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
n 1 to 60, p uniform (the Int coefficient fits)                            100      0     0      4.832   6.08e-34   33.22   1.39e-34       0.0
n 61 to 1000, p uniform (the Int coefficient overflows)                    100      0     0     8114.0   1.12e-30   29.95   2.95e-32       0.0
n 1000 to 10^5, k within 4 sd of n p                                       100      0     0    1.43e+6   4.67e-28   27.33   1.32e-30       0.0
tail: n 100 to 10^5, k 0 to 20, p in [0.001, 0.5)                           62      0    38   9.169e+5   1.25e-28    27.9   6.48e-49       0.0
small p = d e-k, k 3 to 15, n 100 to 10^5, k near n p                      100      0     0   3.413e+5   8.83e-29   28.05   8.08e-30       0.0
all regions                                                                462      0    38    1.43e+6   4.67e-28   27.33   8.08e-30       0.0
```

`Double`:

```
hypergeometricDouble (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
population 5 to 60                                                         100      0     0      311.3   4.46e-14   13.35   1.73e-14       0.0
population 100 to 2000                                                     100      0     0   1.831e+4   2.61e-12   11.58   5.55e-13       0.0
population 10^4 to 10^5, x within 4 sd of the mean                         100      0     0    2.48e+6   2.98e-10   9.526    4.3e-12       0.0
end of the support (tiny probabilities), population 100 to 3000             88      0    12   4.175e+4   5.18e-12   11.29   1.06e-17       0.0
population 10^5 to 10^6, x within 4 sd of the mean                         100      0     0   3.159e+7    3.78e-9   8.423   8.05e-12       0.0
all regions                                                                488      0    12   3.159e+7    3.78e-9   8.423   8.05e-12       0.0

binomialDouble (500 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
n 1 to 60, p uniform (the Int coefficient fits)                            100      0     0      24.59   3.22e-15   14.49   3.41e-16       0.0
n 61 to 1000, p uniform (the Int coefficient overflows)                     85      0    15     6686.0   1.25e-12    11.9   7.34e-15       0.0
n 1000 to 10^5, k within 4 sd of n p                                       100      0     0   1.312e+6   1.72e-10   9.765   1.02e-12       0.0
tail: n 100 to 10^5, k 0 to 20, p in [0.001, 0.5)                            6      0    94   1.345e+5   1.71e-11   10.77   4.14e-34       0.0
small p = d e-k, k 3 to 15, n 100 to 10^5, k near n p                      100      0     0   2.624e+5    5.5e-11   10.26   4.28e-12       0.0
all regions                                                                391      0   109   1.312e+6   1.72e-10   9.765   4.28e-12       0.0
```

**Short of 30 digits, and why (measured, not guessed).** The log-factorials are of size `N ln N` and are formed to the precision of the type: one unit in the last place of `ln 1e6! = 1.3e7` is 1e-27 in decimal and 2e-9 in `Double`, which is what the table shows (26.0 digits for a population of 1e5 to 1e6, 27.3 for `n` of 1e3 to 1e5; 8.4 and 9.8 digits in `Double`). The `Double` hypergeometric figures are **identical to the digit to the old code's**
(the old code made the same rounding in `Double`); only the decimal ones moved. Getting past this needs the saddle-point form (Loader 2000; the `bd0` and `stirlerr` of R and Boost) or guard digits, which was not done. `hypergeometric` below 1e-308 no longer flushes to zero in decimal (the `end of the support` rows: relative error 1.0 before, 1e-29 after);
in `Double` it still underflows, correctly: the 12 and 15 to 94 "underflow" cases are exact values below `Double`'s range.

### After: `inverseNormalCDF` (item 1)

*Followed:* Acklam's rational seed (2000) kept, with **Halley iteration run to convergence** (Wichura's AS 241, a single rational approximation good to about 16 digits, was not followed: it stops at the precision of `Double`. No other library's method was consulted for this function.) Stopping rule and cap as the inverse beta's and the previous task's: `|step| <= 4 ulpOfOne |z|`, or a step under `1024 ulpOfOne |z|` that has not halved; the cap is derived
(`quantileIterationCap`: the seed is good to `2^-29`, each step triples the bits, so ceil(log3(bits / 29)) steps plus four: 5 for `Double`, 6 for `RealDecimal128`) and reaching it returns NaN. The survey's remedy ("use the complementary form so nothing cancels") was necessary but not
sufficient: **the residual `erfc(-z/sqrt 2)/2 - p` also cancels near the median**, which the BEFORE table found (8.9 digits at `p = 1/2 +- 1e-k`; the survey did not mention it). From `p = 1/4` to `1/2` the residual is `erf(z/sqrt 2)/2 + (1/2 - p)`, with `1/2 - p` exact.
A subnormal `p` (in `Double`, below 2.2e-308) returns the seed unrefined: its few significant bits make `Phi(z)` a staircase and the refinement would chase noise (the existing test "Smallest and largest representable probabilities stay finite" caught that in the first version, which returned NaN there).

AFTER, `RealDecimal128`, same draws as BEFORE (26.8, 8.9, 23.7, 23.7, 21.8, 9.9 digits by region):

```
inverseNormal (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
central, p in [0.001, 0.999)                                               100      0     0      3.172   7.32e-34   33.14    9.3e-34       0.0
beside the median, p = 1/2 +- d e-k, k 3 to 30                             100      0     0      2.014    7.5e-34   33.13   7.32e-36       0.0
lower tail, p = d e-k, k 3 to 30                                           100      0     0      1.494    4.9e-34   33.31   5.55e-33       0.0
upper tail, p = 1 - d e-k, k 3 to 30                                       100      0     0       1.37   5.71e-34   33.24   5.74e-33       0.0
deep lower tail, p = d e-k, k 31 to 300                                    100      0     0      1.299    5.8e-34   33.24    1.3e-32       0.0
past Double's range, p = d e-k, k 301 to 3000                              100      0     0      1.421   5.34e-34   33.27   5.87e-32       0.0
all regions                                                                600      0     0      3.172    7.5e-34   33.13   5.87e-32       0.0
```

`Double` (BEFORE 15.1, 8.9, 15.7, 15.7, 15.6, 16.4):

```
inverseNormalDouble (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
central, p in [0.001, 0.999)                                               100      0     0      2.426   3.76e-16   15.42   3.73e-16       0.0
beside the median, p = 1/2 +- d e-k, k 3 to 30                              46      0     0      1.143   2.16e-16   15.67   2.51e-18       0.0
lower tail, p = d e-k, k 3 to 30                                           100      0     0      1.432   2.03e-16   15.69   1.85e-15       0.0
upper tail, p = 1 - d e-k, k 3 to 30                                        54      0     0      1.519   1.99e-16    15.7   1.35e-15       0.0
    46 cases skipped: the probability is outside (0, 1) in Double
deep lower tail, p = d e-k, k 31 to 300                                    100      0     0      1.716   2.13e-16   15.67   7.56e-15       0.0
past Double's range, p = d e-k, k 301 to 3000                                1      0     0     0.7738   1.48e-16   15.83    5.5e-15       0.0
    99 cases skipped: the probability is outside (0, 1) in Double
all regions                                                                401      0     0      2.426   3.76e-16   15.42   7.56e-15       0.0
```

Short of the type's digits: none in decimal (33.1 of 34; the ceiling in `DistributionAccuracyTests` is 1e-33 on the fixture). **`Double` results that changed:** every region moved within one or two units in the last place, improved except two worst figures: the lower tail's 2.03e-16 is unchanged, the upper tail's 1.97e-16 became 1.99e-16 (equal in practice), and the single swept case beyond 1e-300 went from 0.23 to 0.77 ulp (both under one ulp); near the median 8.9 digits became 15.7, and the middle of the range 15.06 became 15.42. The existing fixtures and tests (`InverseNormalCDFTests` and the distributions built on it) pass unchanged.
Not measured: the subnormal range of `Double`.

### After: `nonCentralTCDF` and `nonCentralChiSquaredCDF` (items 2 and 3)

*Followed:* **Lenth's AS 243** (Applied Statistics 38, 1989) for the t, the series Boost's `non_central_t_distribution` and R's `pnt` implement: `P = Phi(-delta) + 1/2 sum_j [p_j I_x(j + 1/2, nu/2) + q_j I_x(j + 1, nu/2)]` for `t >= 0` and the reflection for `t < 0`. Differences from AS 243, taken from Boost's treatment: the sum **starts at the mode of the
Poisson weights** (`j = floor(delta^2/2)`) and runs outward, so it is never asked to cross thousands of negligible terms or to start from a weight that has underflowed; the window is cut where the geometric tail of the weights is under `ulpOfOne/16` of the sum so far (AS 243 uses 100 terms and 1e-12); and the incomplete beta is evaluated directly
at one end of the window and recurred by `I_x(a, b) = I_x(a + 1, b) + x^a (1-x)^b Gamma(a + b) / (Gamma(a + 1) Gamma(b))`, in the direction in which every term added is positive. For `t < 0` the complementary form is summed (the upper tail as `1/2 sum [p_j I_{1-x}(nu/2, j + 1/2) + q_j I_{1-x}(nu/2, j + 1)]`, which follows from `sum (p_j + q_j) / 2 = Phi(delta)`), anchored at the bottom of the window and recurred upward.
**Non-central chi-squared:** the Poisson mixture of central CDFs (Ding 1992; as in R's `pnchisq` and Boost's `non_central_chi_squared_cdf`), the same mode-first window, `P(a, y)` direct at the top and `P(a, y) = P(a + 1, y) + y^a e^{-y} / Gamma(a + 1)` downward. **No normal approximation survives** in either: the `lambda > 100` and `df > 200` branches, the 2,000-point rectangle rule and the 500-term cap are gone. The budget on the number of terms is the incomplete gamma's own (`200 + 16 sqrt(shape)` times the precision ratio, shape `lambda/2`); reaching it throws `calculationFailed`. A term
within `2^60` of the subnormal range is formed afresh instead of by recurrence (the first version carried a subnormal term's lost bits into every term above it: a left-tail probability of 4e-58 was 1.3% wrong in `Double`, found by the fixture).
The first version of the t also failed to stop when cancellation made its running sum non-positive (a result of 2.7e-38 threw "more than 720 terms"); the scale the tail is compared with is now the larger of the sum and the rounding of the largest term.

AFTER, `RealDecimal128`, same draws as BEFORE (`sweep_decimal_distributions.py --only nonCentralChi2,nonCentralT`). BEFORE (relative error): ncx2 15.4 digits below `lambda = 100`, 19.5 / 1.2 / 1e19 / 6.8 / 2.3 above or in the tails; t 0.18, 9.9, -0.8 (relative error 6.0), 0.12, 1.5, 0.38, 0.66.

```
nonCentralChi2 (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
lambda in [0.1, 100), df 1 to 50, x within 3 sd of the mean                100      0     0     2261.0   2.38e-31   30.62   2.26e-31  2.28e-29
lambda in [100, 1000) (was a normal approximation), df 1 to 100, +-4 sd    100      0     0   1.323e+4   1.49e-30   29.83   1.32e-30  3.71e-27
lambda in [1000, 10000), df 1 to 100, +-4 sd                               100      0     0   1.644e+5   1.72e-29   28.76   1.64e-29  1.19e-25
left tail: lambda in [1, 200), df 1 to 30, x = 0.02 to 0.3 of the mean     100      0     0     2285.0   4.26e-31   30.37   1.62e-34       0.0
right tail: lambda in [1, 200), df 1 to 30, x = 2 to 6 means               100      0     0     5504.0    5.5e-31   30.26    5.5e-31  1.05e-12
df in [200, 2000), lambda in [1, 500), +-4 sd                              100      0     0   1.214e+4   1.68e-30   29.78   1.21e-30  2.04e-27
all regions                                                                600      0     0   1.644e+5   1.72e-29   28.76   1.64e-29  1.05e-12

nonCentralT (700 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
df 1 to 30, delta in [-3, 3), t in [-8, 8)                                 100      0     0  2.053e+10   2.88e-24   23.54   4.73e-32  1.33e-20
df 30 to 200, delta in [-10, 10), t in [-12, 12)                           100      0     0  2.595e+43    7.98e+9  -9.902   1.44e-31  7.97e-13
df 201 to 2000 (was a normal approximation), delta in [-10, 10), t in [-   100      0     0  2.126e+43    9.18e+9  -9.963   1.42e-30   4.4e-13
large delta in [10, 40), df 5 to 100, t = 0.5 to 1.5 delta                 100      0     0   1.351e+4   1.35e-30   29.87   1.35e-30  1.99e-26
left tail, same sign: delta in [-5, 0), df 2 to 100, t in [-12, -2)        100      0     0      498.3   7.97e-32    31.1   4.98e-32  2.74e-30
left tail, opposite sign: delta in [0.5, 5), df 2 to 100, t in [-8, -1)    100      0     0  5.044e+23   3.23e-10    9.49   6.52e-32       0.0
df 2000 to 20000, delta in [-5, 5), t in [-8, 8)                           100      0     0  9.392e+21   9.67e-13   12.01   8.01e-30  6.02e-12
all regions                                                                700      0     0  2.595e+43    9.18e+9  -9.963   8.01e-30  6.02e-12
```

`Double`:

```
nonCentralChi2Double (600 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
lambda in [0.1, 100), df 1 to 50, x within 3 sd of the mean                100      0     0     1160.0   1.35e-13   12.87   1.29e-13  2.27e-11
lambda in [100, 1000) (was a normal approximation), df 1 to 100, +-4 sd    100      0     0     8990.0   1.18e-12   11.93   9.98e-13   1.49e-9
lambda in [1000, 10000), df 1 to 100, +-4 sd                               100      0     0   1.907e+5   2.13e-11   10.67   2.12e-11   2.13e-7
left tail: lambda in [1, 200), df 1 to 30, x = 0.02 to 0.3 of the mean     100      0     0     1436.0   1.82e-13   12.74    1.1e-17       0.0
right tail: lambda in [1, 200), df 1 to 30, x = 2 to 6 means               100      0     0     1082.0    1.2e-13   12.92    1.2e-13   3.44e-5
df in [200, 2000), lambda in [1, 500), +-4 sd                              100      0     0   1.298e+4    1.9e-12   11.72    1.3e-12   4.63e-9
all regions                                                                600      0     0   1.907e+5   2.13e-11   10.67   2.12e-11   3.44e-5

nonCentralTDouble (700 cases)
region                                                                   cases failed uflow  worst ulp  worst rel  digits  worst abs  tail rel
df 1 to 30, delta in [-3, 3), t in [-8, 8)                                 100      0     0  1.376e+10    1.56e-6   5.807   1.51e-14   7.34e-6
df 30 to 200, delta in [-10, 10), t in [-12, 12)                           100      0     0   1.83e+50   2.42e+34  -34.38   9.53e-14    6.2e-6
df 201 to 2000 (was a normal approximation), delta in [-10, 10), t in [-   100      0     0  2.167e+78   2.87e+62  -62.46   7.47e-13   2.64e-5
large delta in [10, 40), df 5 to 100, t = 0.5 to 1.5 delta                 100      0     0     8138.0   1.25e-12    11.9   9.03e-13   2.55e-8
left tail, same sign: delta in [-5, 0), df 2 to 100, t in [-12, -2)        100      0     0      162.9   2.95e-14   13.53   1.51e-14  2.09e-12
left tail, opposite sign: delta in [0.5, 5), df 2 to 100, t in [-8, -1)    100      0     0  3.805e+23    7.17e+7  -7.855   1.69e-14       0.0
df 2000 to 20000, delta in [-5, 5), t in [-8, 8)                           100      0     0  9.379e+18    1.75e+3  -3.244   7.25e-12  0.000198
all regions                                                                700      0     0  2.167e+78   2.87e+62  -62.46   7.25e-12  0.000198
```

**How to read the non-central t table.** The `worst rel` of `7.98e+9` and `9.18e+9` is not a bug in the worst case's digits: it is a result that is exactly 1e-40 or smaller (a left tail with a statistic and a non-centrality of opposite signs, which the region 6 label names and which regions 2, 3 and 7 contain a share of) against an absolute error of 1e-31. **For `t < 0` and `delta > 0` the series alternates in sign** (`q_j` is negative after the reflection) and the
result keeps the absolute accuracy of the type, `worst abs` 1.4e-31 to 8e-30 in decimal and 1.7e-14 to 7e-12 in `Double`, not its relative accuracy: the fixture holds those cases to an absolute error (`"scale": 1`). Everywhere else the relative error is as good as the table's: 31.1 digits (same-sign left tail), 29.9 (large `delta`), and, where results are not tiny, 23.5 (`df` to 30, which contains a few opposite-sign cases too).
That is a limit of the series, not of the stopping rule, and it was not removed: a relative-accuracy left tail for opposite signs would need a different representation (the integral over the Gamma density, which is a positive integrand but not a series). The non-central chi-squared has no such region: 28.8 to 30.6 digits in decimal (the incomplete gamma's prefactor limit the previous task measured, worst for `lambda` of 1,000 to 10,000, where `ln w_mode` is a quantity of 4e4 formed to 34 digits), 10.7 to 12.9 in `Double`. **Short of 30 digits:** the ncx2 rows for `lambda >= 100` (29.8 and 28.8) and the t's df 2,000 to 20,000 row (12 digits relative, 8e-30 absolute), whose shapes of 1e4 put the beta's own prefactor limit under it.

**Speed, before and after** (`decimal-sweep bench`, release, three runs, minimum of the three minimums, ns per call; bench arguments: ncx2 `x` 5 to 60, `lambda` 1 to 40, df 10; t `t` -3 to 5, `delta` 0 to 3, df 20; hypergeometric N 1000, r 300, n 200, x 60; binomial n 60 k 25 and n 1000 k 480; the inverse normal p 0.001 to 0.999):

| Operation | `Double` before | `Double` after | `RealDecimal128` before | `RealDecimal128` after |
|---|---:|---:|---:|---:|
| `inverseNormalCDF` | 31.7 | 58.2 (1.8x slower) | 115,314 | 339,922 (2.9x slower) |
| `nonCentralChiSquaredCDF` | 55,430 | 6,520 (8.5x faster) | 8,524,478 | 685,157 (12x faster) |
| `nonCentralTCDF` | 295,473 | 11,033 (27x faster) | 350,641,280 | 3,104,271 (113x faster) |
| `hypergeometric` | 114.8 | 257.8 (2.2x slower) | 306.0 | 1,271,103 (4,150x slower) |
| `binomialPMF`, n 60 | 122.9 | 124.6 (+1%) | 10,687 | 10,779 (+1%) |
| `binomialPMF`, n 1000 | traps | 237 | traps | 410,756 |

The slowdowns are what the accuracy costs: three `erf` evaluations for the quantile, and nine `logGamma` calls in the type where the old hypergeometric made `Double` ones (a 100-digit function costs 40 to 260 microseconds, see "Speed"). The two non-central functions are faster by 8 to 113 times because the old code evaluated 2,000 normal CDFs (t) or a central CDF at every term from zero (chi-squared).

### What is not done

- **Not all correctly rounded.** IEEE 754 recommends correct rounding. `erf`, `erfc`, `gamma`, `logGamma`, `exp2`, `expMinusOne`
  (from 0.5) and the seven trigonometric functions are correctly rounded in every sampled argument (a sample is not a proof); the sixteen older functions are within
  1 to 5 units in the last place. IEEEDecimal's requirement of full conformance is not met by this module.
- **Accuracy elsewhere in the package** (statistics, simulation, optimisation, solvers other than `irr`) is
  unmeasured in decimal.


### Inventory: which distributions and related models are generic over `Real` (2026-12-10)

The owner's order of work (2026-12-09) is conformance first: make every `Double`-only distribution struct generic over `Real`,
a source-breaking change for 3.0.0 with no compatibility aliases, and then measure the families in decimal. This is the
inventory that task starts from. It replaces the survey (by reading) that named the first set of types.

**How the list was made, and why it is complete.** Four independent enumerations, none from memory:

1. Every declaration in `Sources/` whose conformance list names `ContinuousDistribution`, `DiscreteDistribution`,
   `SeedableDistribution` or `DistributionRandom`, directly or through an `extension` (`grep -rnE` over the declaration and
   extension lines): 78 lines, 55 distinct structs: the 16 generic distributions, `CompoundLossModel` and 38 `Double`-only distributions, which are the rows below.
2. Every `struct`, `class`, `enum` or `actor` whose name contains `Distribution`, `Metalog`, `Johnson`, `Burr`, `Cauchy`,
   `Laplace`, `Levy`, `NelsonSiegel`, `Curve` or `Model` (the survey's own words, widened). That found the multivariate
   normals and log-normal (which sample but do not conform), the Johnson moment fit, and the yield and discount curves, none
   of which the first enumeration sees.
3. `grep -rn "typealias T = Double" Sources/`: a conformer pinned to `Double` by a typealias. 25 files; each is in the table
   below. **This is also the exit check**: it must be empty, or every remaining line must be a row here with a stated reason.
4. A scan of every free function each `Double`-only file calls, against the `func` definitions in the package
   (`<T` in the signature or not). The result is the "Tie" column: the free helpers are **already generic** in every file but
   the ones named, so what ties a type to `Double` is almost always its own stored properties and its own signatures.

The protocols are not `Double`-bound. `DistributionRandom`, `SeedableDistribution`, `ContinuousDistribution`,
`DiscreteDistribution` and `PercentileParameterisable` all have an associated type `T: Real`; the `Double` conformers only
fix it with `typealias T = Double`. Generalising a conformer therefore touches the conformer, its call sites and, if it has
one, its `PercentileParameterisable` conformance (which becomes `where T == Double`, as it did for the sixteen in PR #30: the
percentile fitter's solver is `Double`). `CompoundLossModel` is generic over a frequency and a severity but constrains both to
`T == Double`; that constraint is untouched until the types it accepts are generic.

The sampling seam: a `ContinuousDistribution` or `DiscreteDistribution` draws one word from the generator, maps it with the
package's own `Double.openUnitRandom(using:)` to a `Double` in (0, 1) and gives `realValue(of:)` of it to `quantile`. A type with
its own stream (rejection samplers, sums of normals) draws from a `RandomNumberGenerator` through `DistributionNormal<T>`,
`gammaVariate` and `openUnitUniform(T.self, using:)`, all of which are generic already. No type here needs a new seam.

**Already generic over `Real` (16 distributions, PR #30 and earlier):** `DistributionNormal`, `DistributionLogNormal`,
`DistributionUniform`, `DistributionTriangular`, `DistributionExponential`, `DistributionPareto`, `DistributionWeibull`,
`DistributionGamma`, `DistributionBeta`, `DistributionPert`, `DistributionRayleigh`, `DistributionLogistic`,
`DistributionKumaraswamy`, `DistributionHypSecant`, `DistributionDoubleTriangular`, `DistributionGeometric`. Also already
generic: `BlackScholesModel`, `BinomialTreeModel`, `MertonModel`, `CreditSpreadModel`, `HazardRateCurve`, `SurvivalCurve`,
`HoltWintersModel`, `GordonGrowthModel` and the other `<T: Real>` valuation, forecasting and operations models.

**`Double`-only, with what ties each to `Double`** ("signatures" means every `pdf`, `cdf`, `quantile`, `next` and initialiser
is written in `Double`; "typealias" means `typealias T = Double`; every row below has both unless it says otherwise):

| Type | File | What else ties it to `Double` |
|---|---|---|
| `DistributionCauchy`, `DistributionLaplace`, `DistributionLevy` | `distributionHeavyTailed.swift` | `Foundation.atan`, `exp`, `log`, `log1p`, `tan`; a file-level `private let inversePi: Double` |
| `DistributionBurr12`, `DistributionDagum` | `distributionBurr.swift` | `Foundation.pow`, `log`, `exp`, `log1p` |
| `DistributionLogLogistic`, `DistributionReciprocal` | `distributionLogLogisticAndReciprocal.swift` | `Foundation.pow`, `log`, `exp` |
| `DistributionPareto2` | `distributionPareto2.swift` | `Foundation.log1p`, `expm1`, `Double.log`, `Double.exp` |
| `DistributionMaxExtreme`, `DistributionMinExtreme`, `DistributionFrechet` | `distributionExtremeValue.swift` | `Foundation.exp`, `log`, `pow` |
| `DistributionInverseGaussian` | `distributionInverseGaussian.swift` | `Foundation.exp`; its quantile is a bisection with a `Double` step count (`bisectionStepsToFullPrecision`, already generic) |
| `DistributionJohnsonSB`, `DistributionJohnsonSU`, `DistributionFatigueLife` | `distributionJohnson.swift` | `Foundation.exp`, `log`, `sinh`, `asinh`, `Double.pi`; helpers `normalCDF` and `inverseNormalCDF` are generic |
| `DistributionErf` | `distributionErf.swift` | holds a `DistributionNormal<Double>` internally |
| `DistributionErlang`, `DistributionPearson5`, `DistributionPearson6` | `distributionGammaFamily.swift` | `Foundation.log`; helpers (`regularizedLowerIncompleteGamma`, `inverseRegularizedIncompleteBeta`) are generic |
| `DistributionBetaGeneralised`, `DistributionBetaSubjective` | `distributionBetaGeneralised.swift` | written in terms of `Double` signatures only |
| `DistributionChiSquared` | `distributionChiSquared.swift` | `degreesOfFreedom: Double`; `asGamma: DistributionGamma<Double>`; the sum-of-squares sampler built on `DistributionNormal(0.0, 1.0)`; `Double` initialisers (`init(degreesOfFreedom: Int)`, failable `Double`) |
| `DistributionF` | `distributionF.swift` | `Double` degrees of freedom; its sampler divides two chi-squared draws; no `Foundation` call |
| `DistributionT` | `distributionT.swift` | `Double` degrees of freedom; its own sampler built on `distributionNormal` and `gammaVariate`; one `Foundation` call |
| `DistributionStudentT` | `distributionStudentT.swift` | `Double` degrees of freedom; a drawn-variate sampler; a local `uniform` helper |
| `DistributionPoisson` | `Statistics/Probability Distribution/Poisson Distribution/DistributionPoisson.swift` | `Double` mean and mass; `firstCountWithRepresentableMass` (a `Double` underflow search) |
| `DistributionHyperGeometric` | `Statistics/Probability Distribution/DistributionHyperGeometric.swift` | `Double` mass only; `hypergeometric` is generic |
| `DistributionNegativeBinomial`, `DistributionLogarithmic` | `distributionDiscreteCounts.swift` | `Foundation.log`, `log1p`; `logCombination` helper; a `Double` search limit |
| `DistributionDiscrete`, `DistributionDiscreteUniform`, `DistributionCumulativeDiscrete` | `distributionDiscrete.swift`, `distributionDiscreteUniform.swift`, `distributionCumulativeDiscrete.swift` | `[Double]` values and probabilities; `AliasTable` (`[Double]` thresholds) for the first |
| `DistributionCumul`, `DistributionGeneral`, `DistributionHistogram` | `distributionCumul.swift`, `distributionGeneral.swift`, `distributionHistogram.swift` | `[Double]` knots, densities and cumulative sums |
| `DistributionMyerson` (and the `normalSkew` constructors in `distributionNormalSkew.swift`) | `distributionMyerson.swift` | a dozen derived `Double` stored properties; `Foundation.log1p`, `exp`; `inverseNormalCDF` is generic |
| `DistributionMetalog`, `MetalogBoundedness` and the shape analysis | `distributionMetalog.swift`, `distributionMetalogShape.swift` | `[Double]` coefficients; the fit solves the normal equations with `DenseMatrix.choleskySolve` (`DenseMatrix` is generic, so this is a `[Double]` right-hand side and not a tie); `Foundation` logs and exponentials |
| `DistributionMomentFit`, `JohnsonFamily` | `distributionMomentFit.swift` | a Newton solve in `Double` for the shape; a `(gamma: Double, delta: Double)` tuple; numerical raw moments |
| `DistributionMVNormal`, `DistributionMVLogNormal` | `distributionMVNormal.swift`, `distributionMVLogNormal.swift` | do not conform to a protocol; they hold `[[Double]]` matrices and `CorrelatedNormals`, which is a `Double` Cholesky factor with a Box-Muller draw (`CorrelatedNormals.swift`) |
| `NelsonSiegelParameters`, `NelsonSiegelYieldCurve`, `NelsonSiegelCalibrationResult` | `Valuation/Debt/NelsonSiegel.swift` | `Double` fields and signatures throughout; the calibration runs `MultivariateLBFGS<VectorN<Double>>` (that optimiser is generic over `VectorSpace`) |
| `DiscountCurve`, `ForwardCurve`, `MultiCurveEnvironment` | `Valuation/Curves/` | `Double` rates and times; not distributions, listed because the survey called the curves "related model types". **Not in this task** (see the disposition) |
| `AliasTable` | `AliasTable.swift` | `[Double]` thresholds; internal to the discrete sampler |
| `CompoundLossModel` | `CompoundLossModel.swift` | `where Frequency.T == Double, Severity.T == Double`; follows the distributions |

**Not tied to `Double` by anything but a typealias, so nothing stops them:** every row above except the three groups named in
the last four rows. **Real reasons to stay `Double`, found by the scan:** none yet for the closed-form and special-function
families. The candidates are the multivariate normals (their `CorrelatedNormals` and Cholesky factor), `DistributionMetalog`
(no tie that stops it is known yet) and `DistributionMomentFit` (the Newton shape solve); each is decided when it is reached
and the reason, or the conversion, is recorded in the "Disposition" table that follows the work.

### Disposition and measurement: group 1, the closed-form families and Myerson (2026-12-10)

Converted to `<T: Real & Sendable>` in this group, with no alias: `DistributionCauchy`, `DistributionLaplace`, `DistributionLevy`, `DistributionBurr12`,
`DistributionDagum`, `DistributionLogLogistic`, `DistributionReciprocal`, `DistributionPareto2`, `DistributionMaxExtreme`, `DistributionMinExtreme`,
`DistributionFrechet`, `DistributionInverseGaussian`, `DistributionJohnsonSB`, `DistributionJohnsonSU`, `DistributionFatigueLife`, `DistributionErf`,
`DistributionErlang`, `DistributionPearson5`, `DistributionPearson6`, `DistributionBetaGeneralised`, `DistributionBetaSubjective`, `DistributionMyerson`.
What changed besides the type: float literals are not available for a `Real` (`0.5`, `1.5`, `1e-12` do not compile in a generic context), so each is `T(1) / T(2)` and so on, which is
the same `Double` bit pattern; a tolerance that was `1e-12` or `1e-15` is `T(1) / T(10^12)` or `T(1) / T(10^15)`, again the same `Double`; no expression has more than three operators
(longer ones are bound to typed `let`s in the original evaluation order, so no `Double` bit moves). Helpers that an `@inlinable` body calls are `@usableFromInline`
(`bisectionStepsToFullPrecision`). `PercentileConformances.swift` conforms fourteen of them `where T == Double`.

**Measured in `RealDecimal128`** by `DistributionFamilyDecimalTests` against `Fixtures/decimalDistributionFamilies.json`
(`generate_decimal_distribution_families.py`, mpmath 1.4.1 at 120 digits, values at 40 significant digits; nothing is drawn: the arguments are the quantiles at
0.02, 0.1, 0.3, 0.5, 0.75 and 0.95 of two parameter sets per family, rounded to eight digits, and eight probabilities for the quantile). Worst relative error over the 880 cases of this group,
`pdf` / `cdf` / `quantile`; ceilings in the test are the power of ten above:

| Family | pdf | cdf | quantile |
|---|---|---|---|
| Cauchy | 2.6e-34 | 9.0e-33 | 1.3e-32 |
| Laplace | 7.5e-34 | 5.0e-34 | 5.2e-34 |
| Levy | 9.6e-34 | 1.5e-33 | 3.1e-33 |
| Burr12 | 1.6e-33 | 1.5e-33 | 8.5e-34 |
| Dagum | 1.5e-33 | 2.0e-33 | 5.3e-34 |
| LogLogistic | 1.1e-33 | 4.0e-34 | 1.8e-33 |
| Reciprocal | 5.6e-34 | 1.5e-33 | 1.0e-33 |
| Pareto2 | 1.0e-33 | 3.3e-34 | 3.0e-33 |
| MaxExtreme | 8.2e-34 | 1.0e-33 | 1.1e-33 |
| MinExtreme | 8.0e-34 | 8.0e-34 | 9.4e-34 |
| Frechet | 8.7e-34 | 3.0e-34 | 1.2e-33 |
| InverseGaussian | 1.8e-33 | 5.0e-33 | 2.1e-30 |
| JohnsonSB | 3.2e-33 | 2.5e-33 | 2.9e-33 |
| JohnsonSU | 1.0e-33 | 2.5e-33 | 1.1e-32 |
| FatigueLife | 1.8e-33 | 2.0e-33 | 3.4e-33 |
| Erf | 8.1e-34 | 3.3e-34 | 6.4e-34 |
| Erlang | 7.1e-33 | 4.7e-33 | 1.9e-33 |
| Pearson5 | 1.3e-33 | 8.0e-33 | 1.0e-32 |
| Pearson6 | 2.1e-33 | 3.0e-33 | 1.1e-32 |
| BetaGeneralised | 1.6e-33 | 4.3e-33 | 5.1e-33 |
| BetaSubjective | 5.1e-33 | 6.7e-33 | 4.5e-33 |
| Myerson | 2.5e-33 | 4.0e-33 | 2.1e-32 |

Every one is under 1.4e-32 except the inverse Gaussian quantile (2.1e-30: a bisection on a `cdf` that is itself two `erfc`s and an `exp`); 1e-33 is about one unit in the 34th digit, so the typical case is within ten units and the quantiles of the families that go through `inverseNormalCDF`, `erfinv`-like or incomplete-beta inversions are the largest. `DistributionErf`'s median is exactly zero and is held to an absolute
error. The fixture-level check is all this is: the seeded sweep of the families (regions, tails, extreme parameters) is the next task and is not done.

### Disposition and measurement: group 2, the sampled and counting families (2026-12-10)

Converted to `<T: Real & Sendable>`: `DistributionChiSquared`, `DistributionF`, `DistributionT`, `DistributionStudentT`, `DistributionPoisson`, `DistributionHyperGeometric`,
`DistributionNegativeBinomial`, `DistributionLogarithmic`. Their samplers were already generic free functions, so nothing about the sampling seam changed: the structs call `distributionT`,
`distributionF`, `distributionChiSquared`, `gammaVariate` and `DistributionNormal<T>.next(using:)`, and `DistributionStudentT` draws `openUnitUniform(T.self, using:)`, which is a `Double` uniform
mapped by `realValue(of:)` (the identity for `Double`). Integer-valued degrees of freedom stay `Int` (`DistributionT`, `DistributionF`); `DistributionChiSquared` and `DistributionStudentT` hold
`T`, and `DistributionChiSquared.integerDegreesOfFreedom` recovers a whole `ν` through `approximateDouble(of:)` as `DistributionGamma.integerShape` does. New helper `truncatedInteger(of:)`
(`Extensions/realValue.swift`) is `Int(_:)` made total for any `Real`. `totalizedResult` and `logBinomialCoefficient` are `@usableFromInline`.

Worst relative error in `RealDecimal128` over the 356 cases of this group (`pdf`/`pmf`, `cdf`, `quantile`; discrete quantiles are integers and exact):

| Family | pdf or pmf | cdf | quantile |
|---|---|---|---|
| ChiSquared | 1.6e-33 | 1.3e-33 | 4.0e-33 |
| F | 1.4e-32 | 1.2e-32 | 7.4e-33 |
| T | 2.1e-33 | 1.7e-32 | 5.9e-33 |
| StudentT | 2.3e-33 | 9.0e-33 | 4.4e-33 |
| Poisson | 5.2e-32 | 7.3e-33 | exact |
| HyperGeometric | 1.2e-31 | 8.3e-32 | exact |
| NegativeBinomial | 7.6e-33 | 1.1e-32 | exact |
| Logarithmic | 5.9e-34 | 4.6e-34 | exact |

The oracle for the symmetric `t` families returns exactly zero at the median (a bisection would return 1e-122 and a relative error of one against it); the first measurement tripped on exactly that, and the generator was fixed, not the ceiling.
`DistributionHyperGeometric` is the least accurate (1.2e-31): it is `hypergeometric(total:r:n:x:)` in `T`, which `DECIMAL_READINESS.md` measures at 26 to 31 digits (limited by `ln N!`).

### Disposition and measurement: group 3, the tabulated and discrete tables (2026-12-10)

Converted to `<T: Real & Sendable>`: `DistributionCumul`, `DistributionGeneral`, `DistributionHistogram`, `DistributionDiscrete`, `DistributionDiscreteUniform`, `DistributionCumulativeDiscrete` and `AliasTable`
(generic so that `DistributionDiscrete<T>` can hold `T` thresholds; its one uniform is still the package's `Double` open-interval draw, mapped by `realValue(of:)`). Where a `Real` has no `Int(_:)`, `truncatedInteger(of:)` stands in.

Worst relative error in `RealDecimal128` over the 260 cases of this group (a blank is exact; a discrete quantile is an integer):

| Family | pdf or pmf | cdf | quantile |
|---|---|---|---|
| Cumul | 6.0e-34 | exact | 1.0e-34 |
| General | 5.7e-34 | 5.9e-34 | 2.0e-28 |
| Histogram | 6.9e-34 | 3.3e-34 | exact |
| Discrete | exact | exact | exact |
| DiscreteUniform | exact | 3.5e-34 | exact |
| CumulativeDiscrete | exact | exact | exact |

The one that is not within ten units of the type is `DistributionGeneral.quantile` (2.0e-28): the quadratic `(root - startDensity) / rise` cancels when the density is nearly flat across a segment, and a segment whose density changes by under
1e-15 is a rectangle by a fixed tolerance. Both are older than this work; the `Double` answers are pinned, so neither was touched. An evaluation point exactly on a knot or a bin edge is ambiguous for a piecewise-linear density (which side the argument rounds to), and
the first measurement tripped on one (a relative error of 0.67 in `DistributionHistogram.pdf`); the generator now keeps its points off the knots.

#### What is not converted, and why (updated at the end of the follow-up, 2026-12-10)

The first version of this table (at the end of the conversion pass) listed the metalog, the moment fit, the multivariate normals and Nelson-Siegel as not converted, each "needs the tolerances derived from `T` first". All four now are (sections below); what remains:

| Type | State | Reason |
|---|---|---|
| `DistributionMetalog`, `MetalogBoundedness`, shape analysis | **generic** (2026-12-10) | Tolerances derived; analytic density. See "Disposition and measurement: `DistributionMetalog`". |
| `DistributionMomentFit`, `JohnsonFamily` | **generic** (`JohnsonFamily` is a plain enum) | See "Disposition and measurement: `DistributionMomentFit`". `MomentFitError.impossibleMoments` keeps `Double` payloads (a message, not a result). |
| `DistributionMVNormal`, `DistributionMVLogNormal`, `CorrelatedNormals`, and the matrix functions | **generic** | See "Disposition and measurement: `DistributionMVNormal`...". The uniforms are still `Double` words mapped by `openUnitUniform` (the package's one sampling seam). |
| `NelsonSiegelParameters`, `NelsonSiegelYieldCurve`, `BondMarketData`, `NelsonSiegelCalibrationResult` | **generic** (curve, pricing, errors); **`calibrate` and `calibrateWithDiagnostics` stay `Double`** | The fit runs `MultivariateLBFGS<VectorN<Double>>` with a gradient tolerance, memory size and line-search constants written for `Double`; its accuracy in another type is unmeasured, and `VectorN` requires `Codable`. A decimal curve is priced and measured; its parameters come from a `Double` fit or from the caller. |
| `DiscountCurve`, `ForwardCurve`, `MultiCurveEnvironment` | `Double` | Not distributions; out of this task. |
| `CompoundLossModel` | `where Frequency.T == Double, Severity.T == Double` | Accepts any converted distribution as `<Double>`; a generic model needs its own aggregation code in `T`. |
| `PercentileParameterisable` fitting for all 51 conformers | `where T == Double` | The fitter's solver and the Monte Carlo engine's `SimulationInput` are `Double` (HANDOFF, "Decisions in force"). |

After the follow-up `grep -rn "typealias T = Double" Sources/` finds three documentation examples (`ContinuousDistribution.swift`, `DistributionRandom.swift`, `AsyncOptimization.swift`) that show how to write a conformer.


### Defects the conversion left, fixed (2026-12-10)

Three defects noticed (and not changed, because `Double` answers were pinned) while the structs were made generic. Each is fixed; each moves `Double` answers, and the figures are measured by committed tools (`generate_decimal_distribution_families.py` and `generate_decimal_distributions.py` against mpmath at 120 digits; `general_quantile_pin_change.py` for the pin).

| Defect | Cause | Before | After |
|---|---|---|---|
| `DistributionInverseGaussian.cdf` for `2λ/μ >= 700` | returned the first term only (a guard against `exp` overflow), dropping `exp(2λ/μ)·Φ(−z)`, which is `exp(−λ(x−μ)²/(2μ²x)) · Φ(−z)e^{z²/2}` and not negligible | worst relative error 5.7e-2 (`Double` and decimal; the "1%" estimate was the value near the median only); quantile 1.3e-3 in `Double` | cdf 6.2e-15 `Double`, 5.0e-33 decimal; quantile 5.4e-13 `Double`, 2.1e-30 decimal (the quantile is a bisection on the cdf, as before) |
| `DistributionGeneral.quantile` | a fixed `1e-15` flatness threshold, and `(√(s² + 2·rise·target) − s) / rise`, which cancels when the density is nearly flat | `Double` 6.3e-11, decimal 2.0e-28 on near-flat segments | `Double` 1.7e-14, decimal 6.7e-32; the stable form `2·target / (s + √(…))` needs no threshold (at `rise = 0` it is `target / s`) |
| `nonCentralFCDF` | summed from `j = 0` with `2^-50` and a 500-term cap that ended silently; for `lambda` above about 1,400 the first weight underflows and the answer was 0 | relative error 1.0 | `Double` 6.8e-13, decimal 1.0e-29 over 12 cases (fixture-level; the seeded sweep of the non-central F is not done): mode-first Poisson series, `ulpOfOne / 16`, derived cap, cap reached throws. **2026-12-22:** `Double` 8.9e-14, decimal 3.5e-31 on the same 12 (Loader mode weight, Stirling `lnΓ(a) - lnΓ(a + b)`; see "Non-central F at large non-centralities") |

The Mills-ratio continued fraction that supplies `Φ(−z)e^{z²/2}` for `z >= 3` had its depth set from the asymptotic error `exp(−2z√(2n))` alone; the first measurement left 1e-29 at `z = 40` in decimal, because at large `z` with few terms the error is `n!/z^(2n)`; the depth now takes both (`L/2` more terms, `L = ln(1/ulpOfOne)`).

**The pinned `Double` values that moved** (`DoubleSamplingPinTests`, `General`): the fifth seeded draw, `0x401b2940db7ffbbd` to `0x401b2940db7ffbbe` (0.43 unit in the last place from the oracle before, 0.57 after: **one unit apart with the oracle between them, and the new value is not the nearer**) and `quantile(0.5)` (0.94 before, 0.07 after). The pin's other quantiles did not move; two of them are far from the oracle for a reason this change does not touch (`needed = p − cumulative[i−1]` subtracts a rounded running sum: 13.9 units at `p = 0.01`, 855 units at `p = 1 − 1e-9`). No inverse Gaussian pin moved (its pinned parameters have `2λ/μ = 3`).

**Two overloads, one label, in other converted types** (the `DistributionChiSquared` shape, found by listing every `init` of the converted distributions): `DistributionStudentT.init?(degreesOfFreedom: T)` and `init?(degreesOfFreedom: Int)`, and `DistributionCumulativeDiscrete.init?(values: [Int], cumulative:)` and `init?(values: [T], cumulative:)`. Unlike the chi-squared, both overloads of each are failable, so the optionality of the result cannot change; what changes is only that an integer literal needs `<Double>` (or a typed array) to pick `T`. `DistributionGamma(r: Int, λ:)` and `DistributionErlang(stages: Int, …)` differ in label from their `T` initialisers.

### Disposition and measurement: `DistributionMetalog` and `MetalogBoundedness` (2026-12-10)

Converted to `<T: Real & Sendable>`, no alias, after the tolerances were derived from the type (what the earlier "not converted" row said had to come first): the density is the closed-form `1 / q'(p)` (the analytic slope the shape analysis already had) and not a central difference with a `1e-6` step; the `cdf` bisects to adjacent probabilities inside `[tail, 1 − tail]`; `isFeasible` and the shape grid refine by decades down to `tail`; `tail` is 4,096 units in the last place (`9.1e-13` for `Double`, `4e-30` in decimal). `Fixtures/decimalDistributionFamilies.json` gained a `Metalog` family (7 parameter sets: unbounded, bounded below, above and both, two to six terms; oracle by 420 bisections on the probability and mpmath's own derivative, `generate_decimal_distribution_families.py`).

| | pdf | cdf | quantile |
|---|---|---|---|
| `Double`, before (`1e-6` central difference) | 2.7e-7 | 1.4e-12 | 1.4e-11 |
| `Double`, after | 1.6e-11 | 1.4e-12 | 1.4e-11 |
| `RealDecimal128`, after | 2.5e-29 | 2.1e-30 | 3.7e-33 |

The `Double` `cdf` and `quantile` rows are at the conditioning of the 8-digit arguments (`0.000001` is not a `Double`), not at the method. The decimal `cdf` and `pdf` are 1e-30 and 1e-29, three or four digits short of the quantile: the inverse of a function evaluated to 33 digits is conditioned by `x / (p q'(p))`, and the density inherits it through `p`. A Newton polish of `p` after the bisection would not change that. Bug found on the way: swift-numerics' `pow(x, y)` with a `T` exponent returns NaN for a negative base (the basis powers `c^k`), where `Foundation.pow(Double, Double)` does not; `T.pow(x, Int)` is right.

### Disposition and measurement: `DistributionMomentFit` (2026-12-10)

Converted to `<T: Real & Sendable>`, `shape: (gamma: T, delta: T)`, after the tolerances were derived from the type: residual tolerance 16,384 ulp, finite-difference step `sqrt(ulpOfOne)`, family-selection tolerances in ulp, a closed-form density (`φ(z)·|dz/dw|/scale`), and the bounded member's moments by the trapezoid rule (geometric convergence for an analytic, Gaussian-decaying integrand; step `2πd / (1.5 (L + d²/2 + 2))` with `d = min(0.9πδ, 2)` and `L = ln(1/ulpOfOne)`, range `±(√(2(L+1)) + 1)`), centred in two passes. Two things the first draft got wrong. (1) The raw-moment route (`m₄ − 4m₁m₃ + …`) loses about `log10(m₁⁴ / μ₄)` digits for a narrow bounded member (estimated at five or six for a large `δ`, **not measured**), which would keep a residual tolerance of 3.6e-12 out of reach and run every start to its 200 iterations; the first run of the suite did not finish, and I removed that cancellation (two-pass centring) on that suspicion. **Whether the cancellation was the cause was not isolated:** several `swift test` processes had queued behind SwiftPM's lock at the time (see `HANDOFF.md`), and the run that finished afterwards already had the two-pass form. (2) A very narrow `δ` asks the quadrature for millions of nodes (`fatal error: failed to allocate 1.5e18 bytes`, seen), so a member needing more than 100,003 nodes returns `nan` and the solve abandons that start, as it does for overflow. The oracle (`moment_fit` in `generate_decimal_distribution_families.py`) is an independent solve in mpmath: `mpmath.findroot` on `(gamma, log delta)` at 120 digits, `mp.quad` for the bounded moments, the derivative of the cdf by `mp.diff`.

| | pdf | cdf | quantile |
|---|---|---|---|
| `Double`, before | 7.4e-10 | 2.6e-11 | 5.4e-11 |
| `Double`, after | 1.9e-14 | 6.7e-14 | 3.5e-12 |
| `RealDecimal128`, after | 3.0e-30 | 8.0e-30 | 1.3e-29 |

Cost: a decimal fit takes 0.1 s (unbounded) to 2 s (bounded) in a debug build, where the `Double` fit takes under a millisecond; a fixture test builds each fit once and asks it twenty questions.

### `DistributionChiSquared`'s real-valued initialiser renamed (2026-12-10, owner's decision)

`init?(degreesOfFreedom: T)` is `init?(realDegreesOfFreedom: T)`; `init(degreesOfFreedom: Int)` keeps its label. The reason is in the conversion's own record ("`DistributionChiSquared(degreesOfFreedom: 5)` silently becomes an optional"): after the rename it fails to compile with `generic parameter 'T' could not be inferred` (confirmed with a throwaway snippet). `DistributionStudentT` and `DistributionCumulativeDiscrete` were examined and left (both overloads failable, so no silent change of result type).

### Disposition and measurement: `DistributionMVNormal`, `DistributionMVLogNormal`, `CorrelatedNormals` (2026-12-10)

Converted to `<T: Real & Sendable>`, with the four matrix functions (`isValidCorrelationMatrix`, `isSymmetric`, `isPositiveSemiDefinite`, `choleskyDecomposition`) generic. What the brief asked to check first: the package has a generic `DenseMatrix.cholesky()` and a generic normal sampler (`distributionNormal<T>`, `boxMuller`); the sampler is used as it is (its uniform arguments are `Double`, the package's one seam, so a decimal draw has 52 bits of uniform and a full-precision transform), and the Cholesky is the existing free function made generic and not `DenseMatrix.cholesky()`, because the free function's pivot floor (`1e-10`, now 524,288 ulp) is part of what it means for `CorrelatedNormals` to refuse a near-singular matrix, and it is pinned. The `Double` samplers are bit-identical (`DoubleSamplingPinTests`, `MVNormal` and `MVLogNormal`, unchanged).

Measured in `RealDecimal128` against mpmath (`DecimalModelsTests`; the oracle applies the package's `openUnitUniform` mapping to scripted generator words and the Box-Muller sine branch, then the Cholesky factor; 48 cases):

| Model | function | worst relative error |
|---|---|---|
| MVNormal | sample | 1.9e-33 |
| MVNormal | correlation, standardDeviations | exact |
| MVLogNormal | sample | 8.7e-34 |
| MVLogNormal | expectedValues | exact |
| MVLogNormal | variances, covariance | 7.3e-34 |
| MVLogNormal | impliedValueCorrelation | 5.1e-34 |

### Disposition and measurement: Nelson-Siegel (2026-12-10)

`NelsonSiegelParameters`, `NelsonSiegelYieldCurve`, `BondMarketData` and `NelsonSiegelCalibrationResult` are `<T: Real & Sendable>` (`Codable` where `T` is); `price(bond:)` and `sumSquaredErrors(bonds:)` are generic; `calibrate(to:)` and `calibrateWithDiagnostics(to:)` are in an `extension where T == Double` (reason in the table above). Two fixed numbers went: `yield` returned `β₀ + β₁` for any maturity under `1e-6` (an error of about `7.5e-9` relative at `τ = 1e-7` for the fixture's first parameter set, estimated, and no better in a type with more digits) and used `(1 − e^{−x})/x`, which cancels for a small `x`; it is now `−expm1(−x)/x`, exact down to the smallest `τ`, with the limit taken only at `τ/λ == 0`. A zero `λ` returns `nan` where it returned a plausible-looking number built from an infinity. Measured in `RealDecimal128` against mpmath (`DecimalModelsTests`; maturities from `1e-7` to 100, 36 cases): `yield` 2.5e-34, `forwardRate` 2.7e-34, `price` 1.0e-34 relative, i.e. within one unit in the last place.


### Seeded accuracy sweep of the distribution families, decimal and `Double` (2026-12-10)

The last step of the conversion: every `DistributionX<T>` that is generic over `Real`, the non-central F distribution function and the Nelson-Siegel curve (`yield`, `forwardRate`, `price`), measured against mpmath at 120 digits on arguments a fixture cannot reach. 56 families (54 distributions, `NonCentralF` and `NelsonSiegel`), 500 cases each, one seed (20261212). The multivariate normal and log-normal and `CorrelatedNormals` are not swept: their functions are vector-valued and a case would need a covariance matrix; their fixture-level measurement is above.

**Reproduce** (a Swift 6.4 toolchain first on `PATH`, `mpmath==1.4.1`):

```
PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python Scripts/reference-fixtures/sweep_decimal_families.py            # decimal
PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python Scripts/reference-fixtures/sweep_decimal_families.py --double   # Double
```

The tool is `decimal-sweep family <Name>[Double] <seed> <per-region> [from-case]` (`FamilyCases.swift`, `FamilySpecs*.swift`, `FamilyEvaluation.swift`; tests `DecimalSweepFamilyCasesTests`). Full output of both runs: `project/plans/decimal_family_sweep_decimal.txt` and `project/plans/decimal_family_sweep_double.txt` (per region, per family and function: cases, failed, refused, excluded, underflow, worst ulp, worst relative error, digits, worst absolute error, and the worst case's parameters). A run takes about 50 minutes (decimal; the moment fit's oracle and the library's negative-binomial quantile dominate).

**Regions.** Five per family, 100 cases each: central parameters with `p` in `[0.001, 0.999)`; central parameters, lower tail `p = d e-k`, `k` 3 to 25; central parameters, upper tail `p = 1 - d e-k`; extreme small shape or scale parameters (named in the region's label), `p` central or either tail; extreme large ones. The argument of the density (or mass) and the distribution function is the family's own quantile of `p`, so it sits where the family puts mass, and near a support boundary in the tails. The oracle evaluates at the exact numeral printed, so a wrong quantile moves where the others are measured and is itself measured. Round-trip is never an oracle. `Double` skips a probability that rounds to 1.

**Oracles.** The formulas of `generate_decimal_distribution_families.py` (imported, not copied), plus textbook formulas for the families it lacks (normal, log-normal, exponential, gamma, beta, Weibull, uniform, triangular, Pareto, PERT, Rayleigh, logistic, hyperbolic secant, Kumaraswamy, double triangular, geometric), the Poisson mixture for the non-central F, and the textbook Nelson-Siegel formulas. A quantile oracle is the closed form where the family has one (each checked by its residual `|F(q) - p| < 1e-60 min(p, 1-p)`), else Newton's method on `F` with the same check; a discrete one is the smallest `k` with `F(k) >= p`. mpmath's `betainc` takes minutes at `a = b = 5e4`, so the script replaces the generator's `beta_cdf` with Lentz's continued fraction, checked against `betainc` at seven moderate points at every start. Every case whose relative error exceeds 1e-25 (1e-13 in `Double`) is recomputed with the oracle at 240 digits: **the oracle never moved** (0 of the cases rechecked).

**Result per family and function** (worst relative error as digits, `-log10`; "failed" is NaN, infinity, trap, hang, or a refused initialiser). `MomentFit` was refused in 10 cases and its `Double` run did not finish when this table was first written; both are fixed and re-measured ("Fixes of 2026-12-10, third set").

| Family | Function | Decimal cases | failed | digits | Double cases | failed | digits |
|---|---|---:|---:|---:|---:|---:|---:|
| Cauchy | pdf | 500 | 0 | 32.78 | 437 | 0 | 15.3 |
| Cauchy | cdf | 500 | 0 | 33.03 | 437 | 0 | 15.37 |
| Cauchy | quantile | 500 | 0 | 32.17 | 437 | 0 | 14.56 |
| Laplace | pdf | 500 | 0 | 31.59 | 430 | 0 | 14.04 |
| Laplace | cdf | 500 | 0 | 31.59 | 430 | 0 | 14.03 |
| Laplace | quantile | 500 | 0 | 32.78 | 430 | 0 | 15.2 |
| Levy | pdf | 500 | 0 | 31.01 | 355 | 0 | 13.74 |
| Levy | cdf | 500 | 0 | 31.66 | 355 | 0 | 14.23 |
| Levy | quantile | 500 | 0 | 30.69 | 425 | 0 | 12.93 |
| Burr12 | pdf | 469 | 0 | 29.97 | 393 | 0 | 12.58 |
| Burr12 | cdf | 500 | 0 | 31.74 | 426 | 0 | 14.01 |
| Burr12 | quantile | 500 | 0 | 29.79 | 426 | 13 | 13.12 |
| Dagum | pdf | 466 | 0 | 29.96 | 395 | 0 | 12.29 |
| Dagum | cdf | 500 | 0 | 29.94 | 436 | 0 | 12.29 |
| Dagum | quantile | 500 | 0 | 31.08 | 436 | 0 | 13.63 |
| LogLogistic | pdf | 471 | 0 | 31.11 | 403 | 0 | 13.28 |
| LogLogistic | cdf | 500 | 0 | 31.7 | 435 | 0 | 13.97 |
| LogLogistic | quantile | 500 | 0 | 30.92 | 435 | 0 | 13.54 |
| Reciprocal | pdf | 500 | 0 | 28.09 | 453 | 0 | 0.0 |
| Reciprocal | cdf | 500 | 0 | 28.09 | 453 | 0 | 10.35 |
| Reciprocal | quantile | 500 | 0 | 32.04 | 453 | 0 | 14.34 |
| Pareto2 | pdf | 500 | 0 | 30.41 | 426 | 0 | 13.43 |
| Pareto2 | cdf | 500 | 0 | 33.01 | 426 | 0 | 15.56 |
| Pareto2 | quantile | 500 | 0 | 30.63 | 426 | 0 | 13.85 |
| MaxExtreme | pdf | 500 | 0 | 31.02 | 435 | 0 | 13.44 |
| MaxExtreme | cdf | 500 | 0 | 31.0 | 435 | 0 | 13.46 |
| MaxExtreme | quantile | 500 | 0 | 31.77 | 435 | 0 | 14.37 |
| MinExtreme | pdf | 500 | 0 | 30.97 | 439 | 0 | 13.69 |
| MinExtreme | cdf | 500 | 0 | 31.66 | 439 | 0 | 14.13 |
| MinExtreme | quantile | 500 | 0 | 30.71 | 439 | 0 | 14.82 |
| Frechet | pdf | 500 | 0 | 30.38 | 428 | 0 | 12.59 |
| Frechet | cdf | 500 | 0 | 30.36 | 434 | 0 | 12.58 |
| Frechet | quantile | 500 | 0 | 30.59 | 434 | 0 | 13.25 |
| InverseGaussian | pdf | 500 | 0 | 31.19 | 441 | 0 | 13.77 |
| InverseGaussian | cdf | 500 | 0 | 28.71 | 441 | 0 | 10.89 |
| InverseGaussian | quantile | 500 | 0 | 27.43 | 441 | 0 | 9.693 |
| JohnsonSB | pdf | 477 | 0 | 30.69 | 391 | 0 | 12.94 |
| JohnsonSB | cdf | 492 | 0 | 31.05 | 420 | 0 | 12.9 |
| JohnsonSB | quantile | 500 | 0 | 31.24 | 434 | 0 | 12.96 |
| JohnsonSU | pdf | 500 | 0 | 31.08 | 437 | 0 | 13.62 |
| JohnsonSU | cdf | 500 | 0 | 31.01 | 437 | 0 | 13.54 |
| JohnsonSU | quantile | 500 | 0 | 30.99 | 437 | 0 | 13.58 |
| FatigueLife | pdf | 500 | 0 | 30.28 | 437 | 0 | 13.21 |
| FatigueLife | cdf | 500 | 0 | 30.27 | 437 | 0 | 13.23 |
| FatigueLife | quantile | 500 | 0 | 30.12 | 437 | 0 | 13.33 |
| Erf | pdf | 500 | 0 | 31.23 | 435 | 0 | 13.77 |
| Erf | cdf | 500 | 0 | 31.26 | 435 | 0 | 13.72 |
| Erf | quantile | 500 | 0 | 32.92 | 435 | 0 | 15.27 |
| Erlang | pdf | 500 | 0 | 29.02 | 439 | 0 | 11.53 |
| Erlang | cdf | 500 | 0 | 28.99 | 439 | 0 | 11.67 |
| Erlang | quantile | 500 | 0 | 30.8 | 439 | 0 | 13.2 |
| Pearson5 | pdf | 500 | 0 | 29.97 | 360 | 0 | 12.5 |
| Pearson5 | cdf | 500 | 0 | 29.96 | 360 | 0 | 12.45 |
| Pearson5 | quantile | 500 | 0 | 31.01 | 360 | 0 | 13.33 |
| Pearson6 | pdf | 500 | 0 | 29.92 | 437 | 0 | 12.15 |
| Pearson6 | cdf | 500 | 0 | 29.93 | 437 | 0 | 12.19 |
| Pearson6 | quantile | 500 | 0 | 31.0 | 436 | 0 | 13.21 |
| BetaGeneralised | pdf | 442 | 0 | 29.95 | 390 | 0 | 12.11 |
| BetaGeneralised | cdf | 500 | 0 | 30.13 | 437 | 0 | 12.19 |
| BetaGeneralised | quantile | 442 | 0 | 28.84 | 384 | 0 | 11.15 |
| BetaSubjective | pdf | 500 | 0 | 29.86 | 427 | 0 | 12.61 |
| BetaSubjective | cdf | 500 | 0 | 29.59 | 427 | 0 | 12.62 |
| BetaSubjective | quantile | 500 | 0 | 30.15 | 416 | 0 | 13.32 |
| Myerson | pdf | 500 | 0 | 23.55 | 422 | 0 | 7.578 |
| Myerson | cdf | 500 | 0 | 23.42 | 422 | 0 | 7.45 |
| Myerson | quantile | 500 | 0 | 31.19 | 422 | 0 | 11.18 |
| ChiSquared | pdf | 500 | 0 | 27.51 | 429 | 0 | 10.09 |
| ChiSquared | cdf | 500 | 0 | 27.58 | 429 | 0 | 3.412 |
| ChiSquared | quantile | 500 | 0 | 29.91 | 429 | 0 | 2.645 |
| F | pdf | 500 | 0 | 27.15 | 443 | 0 | 9.67 |
| F | cdf | 500 | 0 | 27.94 | 443 | 0 | 9.943 |
| F | quantile | 500 | 0 | 29.57 | 443 | 0 | 11.79 |
| T | pdf | 500 | 0 | 27.04 | 434 | 0 | 8.961 |
| T | cdf | 500 | 0 | 26.64 | 434 | 0 | 8.797 |
| T | quantile | 500 | 0 | 26.93 | 434 | 0 | 8.726 |
| StudentT | pdf | 500 | 0 | 27.03 | 435 | 0 | 8.951 |
| StudentT | cdf | 500 | 0 | 26.43 | 435 | 0 | 8.986 |
| StudentT | quantile | 500 | 0 | 26.73 | 435 | 0 | 8.858 |
| Normal | pdf | 500 | 0 | 31.33 | 438 | 0 | 13.82 |
| Normal | cdf | 500 | 0 | 31.38 | 438 | 0 | 13.59 |
| Normal | quantile | 500 | 0 | 31.8 | 438 | 0 | 13.9 |
| LogNormal | pdf | 500 | 0 | 27.12 | 444 | 0 | 9.683 |
| LogNormal | cdf | 500 | 0 | 27.09 | 444 | 0 | 9.687 |
| LogNormal | quantile | 500 | 0 | 31.68 | 444 | 0 | 13.94 |
| Exponential | pdf | 500 | 0 | 32.31 | 446 | 0 | 14.46 |
| Exponential | cdf | 500 | 0 | 33.38 | 446 | 0 | 15.84 |
| Exponential | quantile | 500 | 0 | 33.14 | 446 | 0 | 15.74 |
| Gamma | pdf | 500 | 0 | 28.94 | 449 | 0 | 10.87 |
| Gamma | cdf | 500 | 0 | 28.92 | 449 | 0 | 10.88 |
| Gamma | quantile | 500 | 0 | 30.64 | 449 | 0 | 13.09 |
| Beta | pdf | 477 | 0 | 28.91 | 417 | 0 | 11.35 |
| Beta | cdf | 500 | 0 | 28.93 | 436 | 0 | 11.36 |
| Beta | quantile | 477 | 0 | 30.37 | 417 | 0 | 12.41 |
| Weibull | pdf | 500 | 0 | 30.13 | 446 | 0 | 12.68 |
| Weibull | cdf | 500 | 0 | 32.19 | 446 | 0 | 14.36 |
| Weibull | quantile | 500 | 0 | 31.59 | 446 | 0 | 13.46 |
| Uniform | pdf | 500 | 0 | 33.32 | 433 | 0 | 15.79 |
| Uniform | cdf | 500 | 0 | 33.29 | 433 | 0 | 15.72 |
| Uniform | quantile | 500 | 0 | 31.02 | 433 | 0 | 13.66 |
| Triangular | pdf | 500 | 0 | 33.05 | 423 | 0 | 15.56 |
| Triangular | cdf | 500 | 0 | 33.01 | 423 | 0 | 15.43 |
| Triangular | quantile | 500 | 0 | 31.01 | 423 | 0 | 14.2 |
| Pareto | pdf | 500 | 0 | 30.7 | 440 | 0 | 13.47 |
| Pareto | cdf | 500 | 0 | 32.94 | 440 | 0 | 15.53 |
| Pareto | quantile | 500 | 0 | 31.14 | 440 | 0 | 13.62 |
| Pert | pdf | 500 | 0 | 30.54 | 452 | 0 | 12.62 |
| Pert | cdf | 500 | 0 | 30.59 | 452 | 0 | 12.65 |
| Pert | quantile | 500 | 0 | 30.26 | 441 | 0 | 13.12 |
| Rayleigh | pdf | 500 | 0 | 31.46 | 440 | 0 | 14.04 |
| Rayleigh | cdf | 500 | 0 | 32.95 | 440 | 0 | 15.57 |
| Rayleigh | quantile | 500 | 0 | 33.15 | 440 | 0 | 15.75 |
| Logistic | pdf | 500 | 0 | 31.4 | 434 | 0 | 13.95 |
| Logistic | cdf | 500 | 0 | 31.57 | 434 | 0 | 13.95 |
| Logistic | quantile | 500 | 0 | 32.09 | 434 | 0 | 14.02 |
| HypSecant | pdf | 500 | 0 | 31.53 | 442 | 0 | 13.92 |
| HypSecant | cdf | 500 | 0 | 31.53 | 442 | 0 | 13.91 |
| HypSecant | quantile | 500 | 0 | 31.77 | 442 | 0 | 14.25 |
| Kumaraswamy | pdf | 450 | 0 | 31.56 | 378 | 0 | 13.87 |
| Kumaraswamy | cdf | 500 | 0 | 31.48 | 433 | 0 | 14.13 |
| Kumaraswamy | quantile | 500 | 0 | 31.51 | 435 | 0 | 14.62 |
| DoubleTriangular | pdf | 500 | 0 | 32.85 | 448 | 0 | 15.29 |
| DoubleTriangular | cdf | 500 | 0 | 31.63 | 448 | 0 | 13.75 |
| DoubleTriangular | quantile | 500 | 0 | 31.95 | 448 | 0 | 13.7 |
| Cumul | pdf | 500 | 0 | 33.12 | 431 | 0 | 15.66 |
| Cumul | cdf | 500 | 0 | 32.99 | 431 | 0 | 15.59 |
| Cumul | quantile | 500 | 0 | 31.69 | 431 | 0 | 14.93 |
| General | pdf | 500 | 0 | 32.94 | 443 | 0 | 15.41 |
| General | cdf | 500 | 0 | 32.8 | 443 | 0 | 15.25 |
| General | quantile | 500 | 0 | 31.43 | 432 | 0 | 13.97 |
| Histogram | pdf | 500 | 0 | 30.4 | 434 | 0 | 13.01 |
| Histogram | cdf | 500 | 0 | 32.38 | 434 | 0 | 7.918 |
| Histogram | quantile | 500 | 0 | 31.58 | 434 | 0 | 14.03 |
| Metalog | pdf | 420 | 0 | 27.61 | 354 | 0 | 9.49 |
| Metalog | cdf | 420 | 0 | 27.67 | 355 | 0 | 9.63 |
| Metalog | quantile | 500 | 0 | 30.23 | 430 | 9 | 12.91 |
| MomentFit | pdf | 490 | 0 | 29.31 | 430 | 0 | 10.74 |
| MomentFit | cdf | 490 | 0 | 29.29 | 433 | 0 | 10.72 |
| MomentFit | quantile | 490 | 0 | 31.03 | 433 | 0 | 12.67 |
| Poisson | pmf | 500 | 0 | 27.98 | 451 | 0 | 10.46 |
| Poisson | cdf | 500 | 0 | 28.34 | 451 | 0 | 10.63 |
| Poisson | quantile | 500 | 0 | exact | 451 | 0 | exact |
| HyperGeometric | pmf | 500 | 0 | 28.6 | 435 | 0 | 10.66 |
| HyperGeometric | cdf | 500 | 0 | 28.77 | 435 | 0 | 10.74 |
| HyperGeometric | quantile | 500 | 0 | exact | 435 | 0 | 2.008 |
| NegativeBinomial | pmf | 500 | 0 | 27.12 | 439 | 0 | 9.988 |
| NegativeBinomial | cdf | 500 | 0 | 28.31 | 439 | 0 | 10.44 |
| NegativeBinomial | quantile | 500 | 0 | exact | 439 | 0 | exact |
| Logarithmic | pmf | 500 | 0 | 33.11 | 445 | 0 | 15.55 |
| Logarithmic | cdf | 500 | 0 | 31.86 | 445 | 0 | 13.7 |
| Logarithmic | quantile | 500 | 0 | exact | 445 | 0 | exact |
| Geometric | pmf | 500 | 0 | 31.74 | 431 | 0 | 14.36 |
| Geometric | cdf | 500 | 0 | 33.38 | 431 | 0 | 15.82 |
| Geometric | quantile | 500 | 0 | exact | 431 | 0 | exact |
| Discrete | pmf | 500 | 0 | 32.87 | 444 | 0 | 15.17 |
| Discrete | cdf | 500 | 0 | 32.88 | 444 | 0 | 15.19 |
| Discrete | quantile | 500 | 0 | exact | 444 | 0 | exact |
| DiscreteUniform | pmf | 500 | 0 | 33.48 | 424 | 0 | 16.01 |
| DiscreteUniform | cdf | 500 | 0 | 33.48 | 424 | 0 | 15.83 |
| DiscreteUniform | quantile | 500 | 0 | exact | 424 | 0 | exact |
| CumulativeDiscrete | pmf | 500 | 0 | 34.06 | 441 | 0 | 15.99 |
| CumulativeDiscrete | cdf | 500 | 0 | exact | 441 | 0 | exact |
| CumulativeDiscrete | quantile | 500 | 0 | exact | 441 | 0 | exact |
| NonCentralF | cdf | 500 | 0 | 28.73 | 425 | 0 | 10.76 |
| NelsonSiegel | yield | 500 | 0 | 32.34 | 432 | 0 | 14.89 |
| NelsonSiegel | forwardRate | 500 | 0 | 32.84 | 432 | 0 | 15.09 |
| NelsonSiegel | price | 500 | 0 | 32.33 | 432 | 0 | 14.83 |


How to read it: a figure near 33 to 34 in decimal (15 to 16 in `Double`) is correctly rounded work. Most of the worst rows are the same few causes, listed next.

#### Defects found (decimal first, by severity)

Each reproduces with `decimal-sweep family <Name> 20261212 100 <case>` (prints from that case on) and appears with its parameters in the output files above. Every relative error over 1e-25 was rechecked at 240 digits (the oracle did not move); a quantile has a second formula (closed form and residual) where the family has one. **Nothing in `Sources/` was changed.**

*Wrong answers.*

1. ~~`DistributionNegativeBinomial.quantile`, upper tail: `successes=1 p=0.00295500`, probability `0.9999999999999999999999992` returns 7195; the answer is 18748 (`F(7195) = 1 - 5.6e-10`, by the closed form `1 - (1-p)^(k+1)`). Region 3 is wrong by up to 83,600 places, region 2 by up to 4. Case 393.~~ **Fixed 2026-12-10** (see "Fixes of 2026-12-10" below): bracketing and bisection on the tail; the case now returns 18748, and the quantile is exact in every region in decimal and `Double`.
2. ~~`DistributionPearson6.quantile`, upper tail, `alpha` near 1: `beta=4.727185121937204679054700088836757 alpha1=0.8977727163537364140963524057601752 alpha2=0.8909423739103552096392626638956416`, probability `0.999999999999999999999993` returns `4.121139604293859379839e26`, the answer is `4.121139596351131845839e26` (1.9e-9 relative). Case 219.~~ **Fixed 2026-12-10** (second set, below): from the median up the quantile inverts the complementary beta; the case now returns the exact value (31.0 digits worst in the family, 0 failed).
3. ~~A bounded argument within about 1e-30 of the support's upper bound loses most digits in `DistributionKumaraswamy.pdf` (0.25 relative), `DistributionJohnsonSB.pdf` (0.04), the bounded `DistributionMetalog` pdf (0.12) and cdf (1.4e-4), `DistributionBetaGeneralised` pdf (1.5e-4) and cdf (1.3e-12), `DistributionBetaSubjective` and `DistributionPert` pdf (1e-13, 2e-12): the library forms `(x - min)/width` and then `1 - z`, so the distance to the bound, known to a full 34 digits, is rounded away. Computing `(max - x)/width` would keep it. Example: Kumaraswamy, `min=3.912524869876918865573553451501914 max=18.35949216098767805035464742905684 shape1=0.1921753073502919829583628846090335 shape2=0.2125377954816403010962782682196594`, `x=18.35949216098767805035464742905683`: the density is `1.34118596182830246647e24`, the library returns `1.679082441065900872388e24` (case 387). The same near the lower bound: the bounded metalog cdf (case 172).~~ **Fixed 2026-12-10 for every family named except the bounded metalog**, which is a different mechanism and is diagnosed, not changed (below).
4. ~~Small distribution functions from a difference near 1, lower tail: `DistributionCauchy.cdf` (`1/2 + atan(z)/pi`; 1e-9 relative, case 483: `location=358.568298884432316958211469245072 scale=30611.9`, `x=-9.744070404869581658046985716109314e+28`, the answer is `1.0e-25`, the library returns `1.000000001e-25`), `DistributionBurr12.cdf` (2.2e-8, case 124), `DistributionReciprocal.cdf` (5.4e-8, `log(x/min)` for `x/min` within 1e-24 of 1, case 369), `DistributionKumaraswamy.cdf` (3.7e-9), `DistributionJohnsonSB.cdf` (4.9e-7), `DistributionMinExtreme.cdf` (1.3e-27). `expMinusOne`, `onePlus`-style functions already in the library are the fix.~~ **Fixed 2026-12-10** (all six): `atan(1/|z|)`, `-expm1`, `log1p` forms.
5. ~~`DistributionF.cdf` upper tail, `df1=2 df2=1`, probability `0.999999999999999994`: the answer is `0.999999999999999994`, the library returns `1.0` (6e-18; case 311).~~ **Fixed 2026-12-10**: the incomplete beta takes `d2/(d1 f + d2)` beside its argument.

*Throws, NaN, infinity, refusal.*

6. ~~`DistributionPearson6.quantile` returns infinity where the answer is finite: `alpha1, alpha2` in `[0.05, 0.3)`, 27 of 100 cases, e.g. `beta=3.317141163301433190140868160101852 alpha1=0.1935780754665667793190669930609593 alpha2=0.05151083130548765222401481286829040` at probability `0.9999999992` (the answer is of the order of 1e176, inside the type's range). Case 301.~~ **Fixed 2026-12-10** (second set, below): it was the group 2 mistake, `1 - z` with `z` within rounding of one; the quantile now holds `w = 1 - z` directly.
7. ~~`DistributionMomentFit.init` throws for valid moments close to the normal: `mean=13.92781216360058120612506398598256 standardDeviation=6.814178614753476426630769425370137 skewness=0.03301144851092196690306407959846821 kurtosis=3.001969694599281223460762451914977` (10 of the 100 cases of region 3, which draws skewness within 0.05 and kurtosis within 0.05 of 3). Cases 340 to 349.~~ **Fixed 2026-12-10** (third set): the starting grid stopped at `delta = 4`, and the set's solution is a Johnson SU member at `delta = 87.999`, `gamma = -181.58`; starts from the expansions about the normal and the lognormal line are tried after the grid fails, and in `Double` the central moments no longer cancel. Cases 340 to 349 now fit in both types.
8. ~~`DistributionNegativeBinomial.quantile` is slow rather than wrong in the same tails (a linear search): the 500 cases take about 25 minutes, and case 320 (`successes=3 p=0.000194916`, probability `0.99999999991`) ran past 300 seconds in a loaded run, which the sweep records as HUNG and skips.~~ **Fixed 2026-12-10**: logarithmic in the answer; the family's 500 cases, sweep and oracle together, take about a minute, where the old scan took about 25.

*Lost accuracy (digits, decimal; the best a 34-digit type can do is 33 to 34).*

9. ~~Upper-tail quantiles of `DistributionHypSecant` (6.0e-11: `tan(pi p / 2)` with `p` near 1), `DistributionInverseGaussian` (2.1e-11) and `DistributionKumaraswamy` (3.5e-11) at probability `1 - 1e-25`.~~ **Fixed 2026-12-10**: the hyperbolic secant mirrors at `1 - p`; the inverse Gaussian bisects its survival function; the Kumaraswamy 3.5e-11 was its lower tail (`1 - root` for `root` within rounding of one), fixed with `log1p`/`expm1`.
10. ~~`DistributionGeneral` pdf 2.3e-22 and quantile 9.4e-22 in the upper tail;~~ ~~`DistributionStudentT` and `DistributionT` quantile 1.1e-25 and 9.2e-26 at 1e5 or more degrees of freedom;~~ `DistributionMyerson` 2.8e-24 and 3.8e-24; ~~`nonCentralFCDF` 4.2e-24;~~ (the struck ones **fixed 2026-12-10**, second set, below; Myerson stays, see the open list) and 1e-27 to 1e-29 for the chi-squared, F, T, Student t, log-normal, gamma, beta, Erlang, Poisson, hypergeometric and negative binomial at extreme shapes (the incomplete beta and gamma prefactor, known).
11. In `Double` the same families lose far more, because a `Double` cannot hold `1 - 1e-15`'s complement and because the same cancellations have 16 digits to lose: see the `Double` columns (a distribution function of 1.0 where the answer is 0.99999999999999 shows as relative error 1, e.g. Cauchy, Burr XII, Min extreme, Metalog). Beta's `Double` quantile in the region of shapes near 0.02 is a denormal where the answer, 1e-390, is below `Double`'s range. Corrected 2026-12-20: that is not "a range limit, not a defect". The quantile is the generalised inverse, the smallest representable `x` with `cdf(x) >= p`; a positive root that rounds to zero is not answered by zero (`cdf(0) = 0 < p`) but by the smallest positive number, and a root beyond `greatestFiniteMagnitude` has an empty set and is answered by an infinity. `quantile` now returns exactly that, and `quantileResult(_:)` names the case (see "Range cases, resolved" below).

#### Fixes of 2026-12-10 (groups 1 to 3 of the defect list)

Each function below has a committed oracle case that failed on the old code (`TailAccuracyTests` over `decimalTailAccuracy.json`, generated by `generate_decimal_tail_accuracy.py`; `DiscreteQuantileTailTests` over `discreteQuantileTails.json`, generated by `generate_discrete_quantile_tails.py`; both mpmath, nothing drawn) and is asserted, in decimal and `Double`, to a ceiling a decade above what the fixed code achieves (the measured figure is beside each ceiling in `TailAccuracyTests`). Then the affected families were rerun through the sweep, same seed and arguments: `sweep_decimal_families.py --only <15 families> [--double]` (outputs `decimal_family_sweep_tails_{decimal,double}.txt`; the Logarithmic rows are from a later run after the last change to it, `..._tails_logarithmic_{decimal,double}.txt`). The table gives worst digits, before then after, from the sweep:

| Function | Mechanism | decimal | `Double` |
|---|---|---|---|
| NegativeBinomial.quantile | capped linear scan returned its ceiling; now bracket and bisect on the tail | 0.21 to exact | -0.64 to exact |
| Logarithmic.quantile | scan stopped at 100,000; a running total near one cannot resolve `1 - 1e-16` | exact (unchanged) | -4.40 to exact |
| Poisson.quantile | scan stopped at 10 deviations (tail 1e-23 above `1 - 1e-25`); summed total near one | exact (unchanged; see below) | 0.14 to exact |
| Cauchy.cdf | `1/2 + atan(z)/pi` below -1 is `atan(1/abs z)/pi` | 9.0 to 33.03 | 0.0 to 15.37 |
| Burr12.cdf | `1 - (1+r)^-d` is `-expm1(-d log1p r)` | 7.66 to 31.74 | 0.0 to 14.01 |
| Reciprocal.cdf | `log(x/min)` is `log1p((x-min)/min)` below `2 min` | 7.27 to 28.09 | 0.39 to 10.35 |
| MinExtreme.cdf | `1 - exp(-exp z)` is `-expm1(-exp z)` | 26.9 to 31.66 | 0.0 to 14.13 |
| Kumaraswamy.pdf | `1 - z` for `z` beside the bound is `(max-x)/width`; `1 - z^a` is `-expm1(a ln z)` | 0.60 to 31.56 | 1.63 to 13.87 |
| Kumaraswamy.cdf | `-expm1(b ln(1 - z^a))` with the same distance | 8.43 to 31.48 | 1.09 to 14.13 |
| Kumaraswamy.quantile | `1 - root` as `-expm1(ln(1-p)/b)` | 10.45 to 31.51 | -0.93 to 14.62 |
| JohnsonSB.pdf, cdf | odds from `(x-min)/(max-x)` | 1.40 to 30.69; 6.31 to 31.05 | 0.0 to 12.94; 4.28 to 12.90 |
| BetaGeneralised.pdf, cdf | beta pdf and cdf take `1 - x` beside `x` | 3.84 to 29.95; 11.88 to 30.13 | 5.65 to 12.11; 0.90 to 12.19 |
| BetaSubjective.pdf | the same, through BetaGeneralised | 12.62 to 29.86 | 3.41 to 12.61 |
| Pert.pdf | the same | 11.74 to 30.54 | 6.21 to 12.62 |
| F.cdf | `regularizedIncompleteBeta(x:complement:)` with `d2/(d1 f + d2)` above the median | 17.22 to 27.94 | 8.89 to 9.94 |
| HypSecant.quantile | mirror at `1 - p` above the median | 10.22 to 31.77 | 1.84 to 14.25 |
| InverseGaussian.quantile | bisect `exp(-z1^2/2)(S(z1) - S(z2))` against `1 - p` above the median | 10.67 to 27.43 | 1.71 to 9.69 |

A function not in the table keeps its row; a few `pdf` and `pmf` rows moved by under 0.5 of a digit (InverseGaussian.pdf 31.25 to 31.19, NegativeBinomial.pmf 27.55 to 27.12) because the sweep evaluates them at the family's own quantile, which moved. What stays low: the inverse Gaussian quantile loses `log10(x/mu)` digits to the difference of two scaled normal tails (27.43), the F cdf is limited by the beta's log prefactor at the extreme shapes (known, section above), and the Double inverse Gaussian quantile (9.69) is the same difference at 53 bits.

**Poisson was not on the defect list and is not safe.** `DistributionPoisson.quantile` scanned to the mean plus ten deviations plus 40 and returned that stop; the normal tail there is about 1e-23 (arithmetic, not measured), so any `p` above `1 - 1e-23` at a large rate was a ceiling, and a summed total near one cannot resolve `1 - 1e-15` in `Double`: the new fixture's `Double` cases at `lambda = 100` (`1 - 1e-15`; 183 where the answer is 189), 1e4 and 1e6 failed against the summed code (observed; the decimal `lambda = 1e6`, `1 - 1e-25` case was never run against the old code, which did not finish on it). The sweep's Poisson quantile rows were `exact` in decimal and 0.14 in `Double` before. The fix puts the upper half on `P(k + 1, lambda)` against `1 - p`.

**The other discrete quantiles** (survey requested with group 1):

| Type | Shape | Verdict |
|---|---|---|
| `DistributionNegativeBinomial`, `DistributionLogarithmic`, `DistributionPoisson` | capped linear scans | fixed above |
| `DistributionHyperGeometric.quantile` | scans `supportLowerBound...supportUpperBound` and returns the support's upper bound at the end | safe for correctness: the support is finite and the last count is the true answer at probability one, and exact in the sweep; the cost is linear in the support (`min(n, K)`, up to the population), not logarithmic, so a population of 1e9 is slow, not wrong. Not changed. |
| `DistributionGeometric.quantile` | closed form `ln(1 - q)/ln(1 - p)`, `Int.max` for certainty | safe: no scan; exact in the sweep |
| `DistributionDiscrete`, `DistributionCumulativeDiscrete` | scan of a finite table, last entry if the sum falls short of `p` | safe: the table is the support, and falling short is rounding in the weights, answered by the last value |
| `DistributionDiscreteUniform` | `ceil(p n) - 1`, clamped | safe: closed form |

**What the new Poisson, negative binomial and logarithmic quantiles cannot do.** They answer `Int.max` for a count the type cannot enumerate (above 2^53 in `Double`, where `k + 1 == k` and the incomplete function's shape is not the count), and for the logarithmic and the negative binomial for a probability of one or more. A logarithmic shape `p` very near one makes the tail's fraction unusable for counts under `1/(1 - p)`, where the distribution function is summed: correct, but linear in the count and not timed beyond the fixture, whose largest logarithmic answer is 1.5e6.

**The bounded metalog (`DistributionMetalog` pdf and cdf, 0.12 and 1.4e-4 relative error at 1e-30 from a bound) is not a group 3 case and is not changed.** Its distribution function is not a formula in `x - min` but a bisection on the probability that compares `quantile(p)` with `x`, and the quantile is `lower + range * expit(z)` (and `upper - ...` above). Near a bound that sum rounds to the type's grid at the bound (spacing 1e-33 near 2.2), which is 4e-4 of a distance of 2.4e-27: the bisection cannot resolve `x - lower` better than the grid, whatever `x` says (case 172). The density is `1/q'(p)` at the `p` found, and `p` itself near one has an absolute resolution of 1e-34 against a tail of 1e-26, so the slope at that `p` is wrong by 8 digits (case 289). The fix is a different design, not a rearranged formula: bisect on the offset from the nearer bound (`range * expit(z)` or `range * expit(-z)`, which keep their relative precision) against `x - lower` or `upper - x`, which are exact, and carry the probability's complement through `quantileSlope` (the basis terms `(y - 1/2)` and `ln(y/(1-y))` can take `1 - y` directly). The risk is every caller of the basis (`isFeasible`, `modes`, the fit); `DistributionMetalogAccuracyTests` and the fixture would hold it. Not measured beyond the two sweep cases.

**Other findings, not changed.** `DistributionBetaSubjective.init?` refuses a mean within `1e-12` of the mode (a `Double`-sized literal in generic code). The sweep's `Reciprocal` pdf `Double` row (0.0 digits) is an argument one ulp beyond the support (the quantile of `1 - 1.1e-16` rounds past `max`), not a defect.

#### Fixes of 2026-12-10, second set (Pearson VI, General, T and Student t, Levy, non-central F)

The first five items were written in a separate clone by an agent that could not edit the shared docs (cherry-picked as `ce494f51` and `f9caa4cd`); the Pearson VI cdf is this session's. Figures are worst digits, decimal / `Double`, re-measured on the combined tree with the same seed and arguments (`sweep_decimal_families.py --only <family> [--double]`); "before" is the table above before this edit.

| Function | Mechanism | decimal | `Double` |
|---|---|---|---|
| Pearson6.quantile | `1 - z` with `z` within rounding of one gave infinity (27 of 100 cases at shapes 0.05 to 0.3) and 1.9e-9 at shapes near one; from the median up it inverts the complementary beta, `w = I⁻¹(1 - p; α₂, α₁)`; draws above one half move by 1 to 2 ulp | 8.715 (27 failed) to 31.0 (0 failed) | 5.578 (19 failed) to 13.21 (0 failed) |
| Pearson6.cdf | `y/(1 + y)` rounds to one for `y > 1/epsilon`, so the cdf was 1 where the survival is `y^-α₂`; above the median the distance `1/(1 + y)` goes to the incomplete beta beside the argument | 5.398 to 29.93 | 1.582 to 1.582 (a range limit: the worst case has a subnormal `x`; the rest of the family is 12 to 14) |
| General.quantile, pdf | upper-tail quantile up to 855 ulp off at `p = 1 - 1e-9` in `Double` (9.4e-22 in decimal); pdf near the upper bound lost 12 digits; draws above one half move by 1 ulp | pdf 21.63 to 32.94; quantile 21.03 to 31.43 | pdf 8.255 to 15.41; quantile 7.196 to 13.97 |
| T.quantile, StudentT.quantile | no `1 - x` near the median (at 1e5 degrees of freedom `Double` returned 0 for `p = 0.5000000010`); StudentT draws move | T 25.03 to 26.79; StudentT 24.96 (unchanged) | T 6.862 to 8.726; StudentT 7.635 (unchanged, 5 failed) |
| Levy.quantile | the normal quantile is taken at `p/2`, not `1 - p/2` (wrong below `p = 2.2e-16`, lost digits above); draws move | 30.69 (unchanged) | -0.002611 (2 failed) to 12.93 (0 failed) |
| nonCentralFCDF | no longer rounds `x` onto the beta density for large `f`; a `Double` lower tail that underflows is 0, where it threw "More than N terms are needed below the mode" | 23.38 to 28.73 | 10.76 (10 failed to 0) |

**The Pearson VI cdf test.** `Pearson6TailTests` (`pearson6Tails.json`, `generate_pearson6_tails.py`, mpmath, nothing drawn) now holds 18 cdf cases per type with `x` from 1e3 to 1e170 (kept only where the survival is at least 1e-15, so it is representable in `Double`: the long arguments belong to the smallest shapes) and asserts the cdf by relative error and the survival `1 - cdf` in epsilons, since a number near one cannot give a survival better than an epsilon. It failed on the unfixed code (cdf relative error 7.5e-3 at `x = 1e40`, 6.0e-6 at 1e100, 1.5e-9 at 1e170, and a survival of zero in decimal; 8.6e-2 at `x = 1e20` in `Double`) and passes with ceilings a little above the fixed code's worst (decimal 6.8e-34 and 1.25 epsilon; `Double` 9.6e-16 and 1.5). **The sweep's own oracle was wrong here:** the generator's Pearson VI cdf rounded `z = y/(1 + y)` to one at 120 digits for `x` beyond 1e120 ("rechecked 23, moved 9"), so a correct library result read as 3e-27 worse than it was. `sweep_decimal_families.py` now overrides the cdf for this family (`pearson6_upper_tail_cdf`): the survival at `w = 1/(1 + y)`, and `1 - survival` at a precision raised by `α₂·log10(y)` digits; the generator itself is unchanged. Other same-shape sites in `distributionGammaFamily.swift`: the Pearson VI `pdf` uses `log1p(y)` and has no `1 - mapped` (fine); the Pearson V cdf is the upper incomplete gamma at `β/x`, which has no mapping near one (fine); the Pearson V quantile calls the lower inverse at `1 - p` and is open below.

**Still open (diagnosed by the agent that found them, read from the code and not isolated by experiment).**

- ~~`DistributionMyerson` pdf and cdf near its bounded end (23.5 digits): conditioning; `inner = 1 + displacement` is about 2e-10 there and the derived bound is not stored better than the type's epsilon~~ **Fixed 2026-12-22** (`agent/myerson-dw`). It was not conditioning of the problem (the inputs are exact numerals) but of an intermediate: `1 + d` formed from a rounded `d`.
  - **Measured 2026-12-21 (`agent/myerson`):** condition number of the cdf at the worst row (case 382) 1.9e11 summed over `x, low, mode, high, probability`, pdf 1.4e11; observed 3.8e-24 against `kappa * 5e-35` = 9.4e-24. That is what any evaluation that rounds `1 + d` (or the inputs) to one word must lose.
  - **Fix:** below `1 + d = 1/2` the cdf and pdf form `1 + d = 1 + ((x - mode)/(high - mode)) ((high - mode) - (mode - low))/(mode - low)` in two words from the exact differences of the inputs (`myersonBoundedEndInner`, `DoubleWord`), and `ln(1 + d)` from both words; above it the one-word `log1p(d)` stands (its condition number there is under 1.5). Also: `b - 1` in the initialiser from the exact arm difference instead of `ratio - 1` (relative error `ε` instead of `ε b/(b - 1)`), and `z = -Φ⁻¹((1 - p)/2)` instead of `Φ⁻¹(1 - (1 - p)/2)`, which rounded the argument near one (it is what limited the `Double` quantile at `p` = 1 - 1e-6 to 11.18 digits).
  - **Sweep, seed 20261212, region by region, before to after** (decimal; `Double` in brackets). pdf: central 32.3 to 32.26 (14.45 to 14.75), lower tail 27.33 to 30.96 (9.94 to 13.41), upper tail 29.39 to 30.93 (12.93 to 13.69), probability in [0.5, 0.6) 23.55 to 31.04 (7.58 to 13.35), probability near one 30.64 to 31.01 (9.93 to 13.43). cdf: 32.42 unchanged (14.49 to 14.83), 27.26 to 31.06 (9.87 to 13.31), 34.34 unchanged (16.29 to 17.08), 23.42 to 31.0 (7.45 to 13.23), 30.59 to 31.01 (10.22 to 13.37). Quantile: decimal identical in every region; `Double` 11.18 to 13.58 in the probability-near-one region (the `z` change), others within 0.4 digit up. `compare_sweep_outputs.py`: 0 rows lost more than 0.5 digit.
  - **The floor that remains, and its derivation.** The normal cdf is taken at `s = z ln(1 + d)/ln b`, and its condition number there is `|s φ(s)/Φ(s)|`, about `1 + s²`. `s` is a product of three computed numbers (`z`, `ln(1 + d)`, `1/ln b`), each good to one to three units of rounding, so the cdf carries `(1 + s²)` times a few `u`. Measured over the eight fixture cases (`s` from 0.29 to 53, `1 + d` from 1e-10 to 0.5): every error is 0.5 to 9 times `(1 + s²) u` with `u` = 1e-34 (decimal) and 0.5 to 3.1 times with `u` = 2⁻⁵³, **independent of `1 + d`**; the single-word `1 + d` was up to 4e8 times it. The sweep's worst rows agree: decimal cdf case 341 (`s` = -9.52, `1 + d` = 1.6e-6) 1.01e-31, which is `s` wrong by 1.1e-33 relative; `Double` cdf case 363 (`s` = -9.81, `1 + d` = 120, not near the bound) 5.95e-14, `s` wrong by 5.5 `u`. Going further needs `s` itself in two words: a two-word `Φ⁻¹` for `z` and two-word logarithms, then `Φ(s_hi) + φ(s_hi) s_lo`. Not done.
  - **Speed** (`decimal-sweep bench --only myersonInit,myersonCDF,myersonCDFBoundedEnd,myersonPDFBoundedEnd`, release, each row builds the distribution and makes one call; minimum of the per-run minimums over six runs of each binary, interleaved, at a machine load of 200 to 270, so only differences of a factor are meaningful). `Double`: construction 86 to 79 ns, cdf in the middle 364 to 435 ns, cdf near the bound 152 to 547 ns, pdf near the bound 142 to 218 ns. `RealDecimal128`: construction 367 to 365 µs, cdf in the middle 475 to 486 µs, near the bound 537 to 550 µs, pdf near the bound 368 to 375 µs (no change beyond the noise: the decimal calls are dominated by `Φ⁻¹` and the logarithms). Before `DoubleWord` was made inlinable, the unspecialised generic words cost the `Double` bounded-end cdf 4 to 9 µs. Debug tests: suite "Myerson distribution" 1.78 s before, 1.28 s after; "Myerson conditioning" 0.32 s and 0.19 s.
  - `MyersonConditioningTests` holds both: the `kappa` ceilings unchanged, and new ceilings of `8 (1 + s²) u` (decimal `u` = 5e-34, worst measured 1.8; `Double` `u` = 2⁻⁵³, worst 3.1, cases at the nearest `Double` of each numeral with the oracle at those exact values) that the single-word code fails at every `1 + d` of 1e-4 or less in decimal (60 to 2e7 times over) and 1e-2 or less in `Double`.
- ~~`DistributionPearson5.quantile` in `Double` (2.0 digits, 78 failed): it calls `inverseRegularizedLowerIncompleteGamma(p: 1 - p)`; needs an upper-tail entry point on the shared inverse.~~ **Fixed 2026-12-16** (fourth set).
- ~~`DistributionStudentT.quantile` at small real degrees of freedom (24.96 digits) and 5 `Double` cases returning plus or minus infinity for finite answers (1e161 to 1e235): the shared beta inverse returns `1 - mirrored` for `q > 1/2` and an intermediate underflows; needs a log-scale or complement-returning inverse.~~ **Fixed 2026-12-16** (fourth set).
- ~~`DistributionChiSquared` (8) and `DistributionGamma` (2) quantile "failed" in `Double`: the true answers are below the smallest `Double`; the library returns NaN where 0 is the rounded value. A decision, not a defect.~~ **Decided and fixed 2026-12-16:** the correctly rounded value (zero or a subnormal) is returned, never NaN.
- ~~The bounded `DistributionMetalog` pdf and cdf near a bound: its cdf bisects on probability; needs a redesign that bisects on the offset from the nearer bound (see above).~~ **Fixed 2026-12-16** (fourth set).
- `DistributionMomentFit`: fixed in the third set (below); what it left open is listed there (two bounded sets within 7e-7 and 3.5e-6 of the lognormal line, moments just above `skewness^2 + 1`, slow decimal bounded fits near the line, the decimal band ceilings at probabilities 1e-20 and 1e-40).

#### Fixes of 2026-12-10, third set (`DistributionMomentFit`)

Written in a separate clone (`fix/moment-fit`, four commits on top of the second set) by an agent that could not edit the shared docs; the shared docs, the unit-test costs and the figures below were measured on the combined tree (`sweep_decimal_families.py --only MomentFit [--double]`, seed 20261212, release build).

**Cause 1, all types: the starting grid stopped at `delta = 4`** (`gamma` in `[-3, 3]`). The ten refused near-normal cases (defect 7) are one Johnson SU set whose solution is at `delta = 87.999`, `gamma = -181.58`. Starts derived from the expansions about the normal (`delta = 2/sqrt(k - 3)` for SU, `sqrt(2/(3 - k))` for SB, with `gamma` at 0 and at `+-delta`, `+-delta/2`) and about the lognormal line (`gamma = -+ m delta` for `m` from 1 to 20 in a ladder of 11 rungs, the unbounded and bounded members on opposite signs) are tried after the grid fails, so a set the grid solved is solved as before.

**Cause 2, `Double`: raw moments centred afterwards left noise near 1e-12**, the size of the stop tolerance (3.6e-12), so the finite-difference Jacobian was noise. The unbounded and lognormal members now use Johnson's closed-form central moments (with `expm1`) and the bounded member's variate is centred through sinh/cosh differences of the logistic.

**A separate defect: with negative skewness the quantile formed `1 - p` and the cdf `1 - probability`.** For `p` below epsilon (1e-16 in `Double`, 1e-34 in `RealDecimal128`) the quantile was infinite, and one ulp from 1 it was wrong by a large factor (case 335: -337 for -114; 23 `Double` quantiles in the sweep). The fit now uses the reflections `Phi^-1(1 - p) = -Phi^-1(p)` and `1 - Phi(z) = Phi(-z)`.

**The `Double` sweep "never finishing" was the Python oracle, not the library.** 9 of 50 parameter sets took over 120 s in the oracle (`time_moment_fit_oracle.py`); 500 `Double` cases take under 3 s in the library (`time_moment_fit_cases.py`).

**Pin:** the `MomentFit` row of `DoubleSamplingPinTests` moved (first draw `0x3fcd1b2e45fa0408` to `0x3fcd1b2e45fa05c0`, 440 ulp: a different path to the same root). Worst cdf error against mpmath on the family fixture 6.7e-14 to 3.1e-15.

| MomentFit | decimal cases | failed | digits (worst relative error) | `Double` cases | failed | digits |
|---|---:|---:|---:|---:|---:|---:|
| pdf | 470 (10 refused) to 490 | 0 | 27.17 to 27.95 | none to 433 | 0 | 8.77 |
| cdf | 470 (10 refused) to 490 | 0 | 27.21 to 29.02 | none to 433 | 0 | 8.753 |
| quantile | 470 (10 refused) to 490 | 0 | 29.01 to 29.17 | none to 433 | 0 | 10.56 |

Run on this tree: decimal 490 compared, 0 refused, 0 failed, 0 anomalies, 10 skipped (oracle time limit), wall 875 s; `Double` 433 compared, 0 refused, 0 failed, 0 anomalies, 8 skipped, 59 excluded, wall 709 s. Both agree with the fix agent's figures. The `Double` figures of 8.77 and 8.75 digits are the worst case of the sweep and were not isolated (the family fixture, where the oracle is the same solve, holds 1.5e-11 relative; the sweep's draws include probabilities far in the tails and the fit of moments close to the boundaries of the feasible region).

**Cost of the tests, measured alone in a debug build (2026-12-10).** The commit that fixed the fit added three tests; the suite went from about 300 s to 537 s. Per test: `Every drawn moment set fits ...` (`Double`, 72 seeded sets) 304 s; `Every band's moments fit in RealDecimal128` 45 s (three builds of each of eight fits, 15 s of fitting); `... in Double` 0.03 s. The 304 s were eight sets: draws of the near-boundary band within 1e-3 of `skewness^2 + 1` (margins 1.5e-6 to 2.6e-4), each refused with `didNotConverge` after 22 to 57 s (traced for three of the sets, four grid starts each: the starts that fail stop after 15 to 46 iterations, most at `logDelta` about -7.4, `delta` 6e-4, where the quadrature reaches its node limit of 50,000 a side, so each evaluation there costs up to 100,000 nodes; the other 64 sets cost 1.5 s together; the remaining starts were not traced). Measured by `time_moment_fit_unit_sets.py` (new, no arguments, debug build; `--release`): 80 sets (72 draws and the eight fixture sets) fitted in each type, one process per fit, with the termination test's assertions. Debug: `Double` median 0.008 s, 90th percentile 22.7 s, total 312 s; the ten slowest are the eight boundary draws (59.1, 57.6, 48.2, 46.8, 26.4, 25.8, 23.1, 22.7 s) and then 0.44 s and 0.36 s. Decimal, debug: median 0.106 s, 18 of 80 fits did not finish in 120 s (draws 12, 15, 17 within 1e-3 of the lognormal line, 24, 26, 27 at 1e-5 to 3e-5 from it, 47 in the feasible region, and boundary draws 48, 50, 51; which member each selects was not recorded), 2,294 s in all with the timeouts counted at 120 s. Release, 30 s per fit: `Double` median 0.007 s, the same eight boundary draws at 21.2 to 24.8 s or past 30 s (a release build is not faster there than a debug one, so the cost is not interpretive overhead; the cause was not isolated), decimal median 0.011 s and 13 of 80 fits past 30 s (nine boundary draws among them, including the 1.4e-3 one that `Double` fits in 0.4 s). The debug run, at 120 s per fit, finished all 80 `Double` fits with 0 violations (the eight boundary draws refused with `didNotConverge`, as the test allows); the decimal boundary draws did not finish in either run, so **the decimal behaviour within 1e-3 of the boundary is unverified** (a timeout is counted, not a pass). **Changed:** the unit termination test fits 64 of the 72 draws (2.2 s alone); the eight within 1e-3 of the boundary are fitted by `decimal-sweep moment-fit-time` (driven by the script, any build, `Double` and decimal, same assertions: reproduces the moments to 1e-8, or `impossibleMoments` at or below the boundary, or `didNotConverge` only where a fit is not required), and `MomentFitDrawsAgreementTests` holds the tool's copy of the draws equal to the test's. The decimal band test builds each fit once for its three functions (45 s to 15 s). The decimal fixture's eight sets (near the normal and the line, 1e-3 and 1e-6 off it) are unchanged. The termination test never ran decimal; the decimal near-the-line coverage in unit tests is the fixture's eight sets and nothing else; the seeded decimal draws near the line (12 to 27) are exercised only by the sweep (`--only MomentFit`, which includes the 3e-5 case 340) and the script, and in debug they time out at 120 s. **No library change** to cut the cost was made: the cost is the node count of the bounded member's quadrature at small `delta`; whether the slow decimal fits are the same members was not isolated, and every rule that stops a start earlier (an iteration cap, a stall test on the residual, a ceiling on `logDelta`) is a threshold chosen by looking at these sets; a derived one would need the margin of a member at the node limit, which is itself a solve.

**Still open (items 1 to 3 were stale or are resolved: see "Fixes of 2026-12-21, moment fit next to the lognormal line").** (1) Two bounded sets within 7e-7 and 3.5e-6 of the lognormal line return `didNotConverge` (a finite-difference Jacobian limited by noise). (2) Moments just above `skewness^2 + 1` fit only partly: termination is tested there, fitting is not (8 of 12 draws in that band, those within 3e-4, are refused with `didNotConverge` in `Double`). (3) A decimal bounded fit near the line is slow: bounded members at 1e-5 to 3e-5 from the line exceed 120 s in a debug build (910 s was reported for one 2e-5 below the line; 500 fits took 328 s in a release build against 99 s before the change). (4) The decimal band ceilings at probabilities 1e-20 and 1e-40 (cdf 1e-21, quantile 1e-23) probably reflect the shared `normalCDF` and `inverseNormalCDF` at `z = -9` and `-13`, not isolated.

#### Fixes of 2026-12-16, fourth set (shared inverses, bounded Metalog, moment-fit residuals)

Written in three separate clones by Sonnet agents and cherry-picked onto `main` (`d62e9bdd` to `7278cf34`); the combined tree passed each commit's pre-commit hook. The owner's rule behind it: never return a sentinel that looks like an answer (`Int.max`, NaN standing in for a number, a rounded 0 standing in for "failed"); return the real number, and where the type cannot hold it, say so.

| Function | Before | After |
|---|---|---|
| `Pearson5.quantile` | 2.03 digits, 78 failed (`Double`) | 13.33, 0 failed |
| `StudentT.quantile` | 24.96 (decimal); 7.64, 5 failed (`Double`) | 26.73; 8.86, 0 failed |
| `T.quantile` | 26.79 (decimal) | 26.93 |
| `Beta.quantile` (`Double`) | -66.56 | 12.41 |
| `Metalog` pdf / cdf | 0.94 / 3.85 (decimal); 0.0 / 0.0 (`Double`) | 27.61 / 27.67; 9.49 / 9.63 |
| `MomentFit` pdf / cdf / quantile | 27.95 / 29.02 / 29.17 (decimal); 8.77 / 8.75 / 10.56 (`Double`) | 29.31 / 29.29 / 31.03; 10.74 / 10.72 / 12.67 |

- **Pearson V** inverts the upper incomplete gamma at `p` (new public `inverseRegularizedUpperIncompleteGamma(q:a:)`) instead of the lower at `1 - p`.
- **Student t, the beta inverse:** `inverseRegularizedIncompleteBeta` carries the root and its complement and iterates on whichever is at most a half; a root below the smallest normal is read from the leading series term. `t = sqrt(nu * odds)` comes from the pair. Five `Double` quantiles that were infinity (true t 1e161 to 1e235) are finite. A failed inversion in `DistributionStudentT.quantile` is now NaN, not plus or minus infinity.
- **Student t pdf and cdf** are exact where `t*t` overflows (beyond 1.3e154); found only because the quantile became finite there. `DistributionT` and `tCDF` were not checked for the same overflow.
- **Chi-squared and gamma quantiles below the smallest `Double`** return the correctly rounded value: `log x = (log P + logGamma(a+1))/a` is compared with `log(leastNormal)` first. Ten sweep cases now read 0 or 3.8e-322. The `Double` ChiSquared quantile and cdf rows (12.39 to 2.645 and 10.03 to 3.412) fall because the formerly failed cases are now compared and their answers are subnormal, so the relative error is quantization, not a loss. This is a separate commit (`757d1f46`) and reverses on its own.
- **Bounded Metalog:** the cdf maps `x` onto the unbounded scale from the exact distances to the bounds and bisects on the smaller of `p` and `1 - p`, the bracket reaching the smallest normal number. The fault was also in the unbounded and one-bound forms. The remaining loss is attributed to conditioning (small second coefficient, about 5e-6), argued and not isolated by experiment. The modes and anti-modes search still forms `1 - p` (unmeasured).
- **Moment fit:** the bounded member's Jacobian is analytic (a forward difference was off by 34 times the derivative at the oracle's solution), the quadrature runs in `z = gamma + delta sinh t` so its cost grows as ln(1/delta), and starts are read off the moments. The two bounded sets near the lognormal line fit, 40 seeded sets just above `skewness^2 + 1` all fit, and the eight boundary draws take about 0.05 s in release decimal (22 to 59 s in `Double`, never in decimal, before). The line-search halving bound and the iteration bound are derivations (doc comments `halvingLimit()`, `iterationBound()`), not proofs.
- **Still open:** decimal moment fits next to the line take up to 18 s in debug (failing starts before the right one); the decimal band ceilings at probabilities 1e-20 and 1e-40; the unbounded member's finite-difference Jacobian; `StudentT.quantile` near the median (`p = 0.50006`) is 1e-12 relative off in old and new code (oracle or forward beta limiting, not isolated); ~~`Myerson` near its bounded end (23.5 digits)~~ (fixed 2026-12-22, two-word `1 + d`: 31.0 digits; see the open list above).
- **Pins moved** (`DoubleSamplingPinTests`): `Pearson5`, `Pearson6`, `BetaGeneralised`, `BetaSubjective`, `F`, `T`, `StudentT`, `Metalog`, `MomentFit`; old and new bit patterns and the distance to mpmath for each are in `pearson5_pin_change.py`, `beta_inverse_pin_change.py`, `metalog_pin_change.py` and `moment_fit_pin_change.py`. Roughly half of each row's values moved nearer the oracle and half farther, within a few ulp, except where the old value was off by millions.
- **Not verified:** Linux/glibc pins and sweeps (macOS only); CI type-check timeouts; timings of the moment-fit work were taken at load average 230 to 500.

#### Fixes of 2026-12-19 and 20, fifth set (subnormal and large-shape arguments, support clamps) and the triage of every sweep anomaly

**The final sweep of `main` (`e449676c`, seed 20261212) before this set:** decimal on Linux (Starscream), 56 families, 0 failed cases, worst Myerson cdf 23.42 digits (3.8e-24, unchanged, conditioning) then Student t cdf 26.43; `Double` on Darwin, 0 failed apart from the 13 Burr12 and 9 metalog far-tail cases already recorded. Row by row against the committed first run (`compare_sweep_outputs.py`), the six rows that lost more than 0.5 digit were: three count quantiles that became exact (the script reads `exact` as NaN); `NegativeBinomial` pmf decimal (27.55 to 27.12: different draws, `exp(lnGamma)` of terms of 1e6); `ChiSquared` quantile (correct rounding to the subnormal grid, not a loss); and **`ChiSquared` cdf in `Double` (10.03 to 3.41), which was a defect, not quantization**: `x/2` rounds when `x` is subnormal. That row is what started this set.

Written by two Sonnet agents in separate clones and merged; the agents' commits and every number below come from their reports and from the committed generators, not from this note.

| Function | Before | After |
|---|---|---|
| `ChiSquared` cdf (`Double`, df 0.06, x = 77 subnormal units) | 3.9e-4 relative | 0 (correctly rounded) |
| `ChiSquared` cdf (`Double`, all regions) | 3.412 digits | 13.11 |
| `ChiSquared` / `StudentT` / `T` / `F` pdf (`Double`) | 9.95 / 8.95 / 8.96 / 9.60 | 13.09 / 13.0 / 13.76 / 12.54 |
| `F` / `StudentT` / `T` cdf (`Double`) | 9.95 / 8.99 / 8.82 | 12.5 / 10.74 / 10.75 |
| `StudentT` / `T` quantile (`Double`; decimal) | 8.86 / 8.73 (26.73 / 26.93) | 11.4 / 11.9 (29.56 / 29.05) |
| incomplete beta, `a = 50,000` (`Double`) | 8.8e-11 | 2.5e-13 |
| Student t cdf, df 1e6 (`Double`) | 1.5e-9 | 8.0e-12 |
| gamma pdf at shape 1e6 (decimal) | 6.0e-27 | 3.7e-33 |

- **Subnormal and near-overflow arguments** (fixture `subnormalArguments.json`, 2,219 cases, mpmath at 800 digits): 20 families audited, 17 more defects of the same class fixed (Gamma, Erlang, Weibull, Burr XII, Dagum, log-logistic, Pearson VI, F, log-normal, fatigue-life, Pearson V, Rayleigh, inverse Gaussian; see the CHANGELOG). Shared helper `regularizedLowerIncompleteGamma(a:x:scaled:inverseScale:)`: below the smallest normal number the lower incomplete gamma is its leading term (the dropped terms differ from 1 by under 2.2e-308, against `ulpOfOne`). Measured fine and unchanged: Rayleigh cdf, Exponential, Pareto2, Beta, Kumaraswamy, Student t, Frechet, Levy, Pearson V pdf, inverse Gaussian cdf. Not reachable: Pareto and Reciprocal.
- **Non-central cdfs** (fixture `subnormalNonCentral.json`, 504 cases): first Poisson term below the smallest normal number; overflow branch for `f`. Oracle cross-checked against `ncf_oracle` (2.0e-129 over 126 points) and, for chi-squared, against a quadrature of its Bessel density (1.3e-22, the quadrature's limit). There is no non-central chi-squared family in the sweep and no non-central pdf in `Sources`.
- **Large shapes** (fixtures `largeShapeGamma`, `largeShapePdf`, `largeShapeBeta`, `largeShapeQuantiles`): the prefix `exp(a ln x - x - lnGamma(a))` and its beta analogue sum terms of size `a ln a` to an answer of order one (error grows as `a ln(a) eps`, measured per function before any change). Fix: Loader's saddle-point form (`stirlerr`, `bd0`) above a shape of 1.2 (1/eps)^(1/11), which is 32 in `Double` and about 1,200 in `RealDecimal128` (truncation bound 691/(360360 a^11) below eps); bit-identical below. Decimal rows measured on both sides of the threshold. Quantiles at large shape were measured against an independent bisection oracle (not a round trip): none degraded, Student t at df 1e6 1.3e-9 to 3.7e-12.
- **Quantiles in the support** (`QuantileStaysInSupportTests`, `BoundedSupportPropertyTests`, 14 bounded families, adversarial `p` in both types): 7 exact reproducers of one defect (`min + width * unit` one ulp, four for the bounded metalog, above `max`); clamped. `Beta.quantile(0)` and `(1)` were NaN.
- **Triage of every anomaly** (`triage_sweep_anomalies.py`, no arguments; the oracle solves in the log of the distance to the bound, checked by `mpmath.quad`, or a 2,000-digit closed form). The sweep's table prints three anomalies per region and function; its own count is the number of rows (a case can appear as pdf, cdf and quantile). `Double`: 130 anomalies, 99 oracle limits with the library right (worst 7.2e-16 relative), 10 the support defect above (fixed), 21 true values beyond `Double`'s range. Decimal: 81, all `Beta` (23) and `BetaGeneralised` (58) quantiles at shapes 0.05 to 0.3, all oracle limits with the library right (within 0.0128 ulp or the nearest value to a root indistinguishable from a bound); none is class c, because the decimal range reaches 1e-6176. The cases the old note at line 1626 called "six Beta and BetaGeneralised near `1 - 1e-10`" were in fact three-per-group prints; only Beta 302 is near `1 - 1e-10`.
- **Sweep tooling:** negative infinity prints as `-INF` (it printed `INF`, hiding the sign); a quantile outside the support is an anomaly; the oracle no longer raises (`mpc < int`) for an argument beyond a bounded support.
- **Range cases, resolved 2026-12-20 (owner decision: the generalised inverse).** The quantile is the smallest representable `x` with `cdf(x) >= p`. **Overflow** (true root beyond `+/-greatestFiniteMagnitude`, or infinite): the set is empty, the answer is an infinity of that sign; Burr XII and metalog already did this, and now say so. **Underflow** (true root positive, rounds to zero): zero is wrong since `cdf(0) = 0 < p`, so `quantile` returns `T.leastNonzeroMagnitude` (`4.9e-324` in `Double`, `1e-6176` in `RealDecimal128`) in Gamma, ChiSquared, Erlang, Beta, Pearson VI, Burr XII and the metalog; the rule applies only where the lower support bound is exactly zero (a nonzero bound is resolution, not range). **Additive API:** `ContinuousDistribution.quantileResult(_:) -> QuantileResult<T>` (`.value`, `.overflow(sign:)`, `.underflow`), with a default that wraps `quantile` (finite is a value, an infinity an overflow, a NaN a NaN value) and overrides in those seven families. Fixture `quantileRange.json` (86 cases, `generate_quantile_range.py`, mpmath at 50 digits, in-range neighbours included). F, Pearson V and Dagum can underflow the same way and have no mpmath-checked case, so they keep the default.
- **Still open, measured:** the continued fraction's argument rounding (`a/x` times half an ulp) bounds Student t cdf at 8e-12 (df 1e6) and F (1e6, 1e5) at 5e-13; decimal F pdf below the threshold (1.1e-29 at df (1000, 2000)); `Beta.quantile` in `RealDecimal128` at `p` of 1e-6176 takes minutes inside `inverseIncompleteBetaRoot` (not profiled; the property test uses 1e-66 for decimal); large-shape rows for non-central F, BetaSubjective, Pert, Kumaraswamy do not exist; ~~Myerson 23.42 digits (conditioning, unverified by experiment)~~ (measured 2026-12-21, fixed 2026-12-22: 31.0 digits).
- **Final combined sweep of the merged tree (`911b7721`, seed 20261212, all 56 families):** decimal on Linux and `Double` on Darwin, each compared row by row with the sweep of `main` before this set (`compare_sweep_outputs.py`): **0 rows lost more than 0.5 digit** in either type. Decimal: 0 failed cases, 20 rows gained 0.3 to 4.1 digits (T pdf 27.04 to 31.09, StudentT pdf 27.02 to 30.55, ChiSquared cdf 27.58 to 30.11, F cdf 27.94 to 29.29), 81 anomalies (the classified oracle limits), worst row Myerson 23.4. `Double`: 34 rows gained (ChiSquared cdf 3.41 to 13.11, Reciprocal pdf 0.0 to 10.35, T pdf 8.96 to 13.76, StudentT quantile 8.86 to 11.4, F cdf 9.95 to 12.5), failed counts unchanged at Burr12 quantile 13 and Metalog quantile 9 (both are the far-tail range cases above), 121 anomalies (100 oracle limits with the library right, 21 range). The `Reciprocal` pdf row was the documented "one ulp beyond the support" case and is now exact because the quantile is clamped to `max`.
- **Not verified:** Linux 6.4.2 and Xcode 26.6 (CI type-check timeouts); timing of the new branches; pins in `DoubleSamplingPinTests` did not move.

#### Excluded, skipped and unresolved (every one counted in the output)

- **Arguments that round onto a support boundary** (the quantile of a tail probability, printed to 34 digits, is the boundary itself): where the value there is infinite or undefined (a beta density at 1 with a shape below 1), the case is excluded and counted under "excl": 416 function-cases in the decimal run. For the bounded metalog the argument is excluded when it equals the bound exactly.
- **Quantiles within 1e-120 of a boundary or location** (Burr XII, Dagum, log-logistic, Kumaraswamy, JohnsonSB and others at shapes near 0.05 in the far tail) cannot have their residual resolved at 120 digits; if the closed form agrees with the executable to 40 digits it is accepted and counted (165 in the decimal run), otherwise the quantile is solved again at 600 digits. Six cases (Beta and BetaGeneralised, shapes near 0.2, probability `1 - 1e-10`) are still unresolved and are anomalies.
- ~~**MomentFit's independent shape solve** exceeded 900 seconds for one parameter set (six cases of each function, decimal); those are anomalies, not defects.~~ **Replaced 2026-12-10:** the sweep's oracle is the staged, certified solve of `generate_moment_fit_bands.py` (30 then 60 digits, accepted only if its member reproduces the moments to 1e-45) with a 240 s bound per parameter set; an oracle that passes it is a counted skip (10 of 500 cases per function in decimal, 8 to 11 in `Double`), not an anomaly. The 10 cases that were refused are compared now.
- **A probability that rounds to 1 in `Double`** is skipped; **an exact value below the type's smallest normal number** is counted as underflow.
- ~~**`Double` for `MomentFit`** was not completed: the oracle's solve outran the session.~~ **Done 2026-12-10:** the run never finished because of the Python oracle (9 of 50 parameter sets over 120 s each; the library takes under 3 s for all 500 `Double` cases, `time_moment_fit_cases.py`, `time_moment_fit_oracle.py`). With the bounded oracle it takes 709 s and compares 433 cases per function (8 skipped, 59 excluded as arguments that round onto a bounded member's edge).
- The multivariate types are not swept.

#### What was not verified

The oracle for the families new to the sweep (normal through geometric) is textbook formulas written for this sweep, checked only by the 240-digit recompute and, for quantiles, the residual; no second implementation (scipy, Boost) was run against them. The 240-digit recompute changes precision, not formula. The continued fraction for the incomplete beta is checked against mpmath at seven points, not everywhere. The Nelson-Siegel price discounts each coupon at its exact `i/m`, where the library rounds `i/m` to the type; the difference is about one ulp and is inside the figures. Nothing here says whether a given loss is worth fixing.


## Tiny normal roots in the inverse incomplete gamma and beta (2026-12-20)

**Cause, profiled.** `inverseIncompleteGammaRoot` and `inverseIncompleteBetaRoot` bracketed from the mean (`[0, a]`, `[0, 1/2]`) and fell back to bisection whenever a Halley or Newton step left the bracket. For a root of 1e-3000 each bisection halves a bracket whose upper end is O(1), so reaching it takes about 10,000 halvings (20,000 counting the Newton steps wasted between them), each a forward evaluation. Only roots below the smallest normal number had a shortcut (the leading-term read-off); a decimal root of 1e-3000 is normal, so it was in neither regime. Before: a Gamma case at root 1e-3000 did not finish in 300 s; `Beta(2, 3).quantile(1e-6176)` took about 90 s.

**Fix.** The leading term, `P(a, x) = x^a / Gamma(a + 1) (1 + O(x))` (beta: `x^a / (a B(a, b))`; on the complement side the same with `b`), gives `log x` to rounding. Where that estimate is below `ulpOfOne` the neglected factor is within `x` of one, so the estimate is the root to the type's precision; the iteration starts there with the bracket `[x/2, 2x]` (two residuals confirm it, otherwise the search from the mean runs as before). A target below the smallest normal number holds one digit at the least subnormal, so the residual cannot tell `x` from `1.12 x` (the first attempt returned 1.58e-3088 for 1.41e-3088 at p = 1e-6176); the estimate is returned without refinement there. Roots above `ulpOfOne` take the old path unchanged, so ordinary results are bit-identical.

**Measured** (`decimal-sweep` release build, same draws, before and after): `incompleteBeta` 29.95 and `incompleteGamma` 30.34 digits, rows identical (the forward functions are untouched). `inverseGamma` all regions 30.46 to 30.39 digits (lower tail 31.74 to 31.83); Gamma quantile family row 30.91 to 30.70, ChiSquared 30.66 to 30.52, Beta 30.37 to 30.33; 0 failed cases, anomalies 23 before and after (the family sweep's pre-existing set). The rows that moved are the roots below 1e-33, whose estimate carries the absolute error of `log x` (1e-34 times the logarithm, so about 1e-31 relative at 1e-522) where the old iteration carried the forward function's noise instead; both are near 1e-31, and the changes run both ways (the Beta small-shape region's worst error fell from 1375 to 878 ulps while its worst relative error went from 4.31e-31 to 4.72e-31 at a different case).

**Tests.** `TinyNormalRootTests` (`Fixtures/tinyNormalRoots.json`, `generate_tiny_normal_roots.py`): Gamma, ChiSquared and Beta at roots 1e-300, 1e-3000, 1e-6000 and at p = 1e-600, 1e-6000, 1e-6176; 25 digits asserted, the suite hang guard bounds the clock (1.9 s measured; no wall-clock assertion, which the gate rejects). `quantileRange.json` has decimal in-range cases at 1e-3000 and 1e-6000 beside the subnormal decades, and `BoundedSupportPropertyTests` uses `leastNonzeroMagnitude` for the decimal tiny probabilities.

#### Fixes of 2026-12-21 (Student t, F, large-shape families), branch `agent/t-f-accuracy`

**Cause of the 8e-12 (measured in Python at `Double`, then in the suite).** Not only the rounded argument. At `a` = 5e5, `x` = 1 - 4e-6 the continued fraction's coefficients differ from the recurrence's fixed point by `1/a`, so one rounding in one coefficient moves the value by `a ε`: the forward and the backward evaluation each lose 2.8e-11 against the exact fraction at the same rounded `x`, and rounding only the coefficients (exact recurrence) loses 5e-12. Passing `x` and `1 - x` separately, which was done, cannot reach it.

**Fix.** `DoubleWord` / `DoubleWordArithmetic` (Knuth `TwoSum`, Dekker `TwoProduct`; the splitter `radix^ceil(p/2) + 1` is derived from `ulpOfOne`, valid for `Double` and the 34-digit decimal). Above `twoWordShapeFloor()` = (1/eps)^0.075 (15, about 320) the incomplete beta carries its argument and complement as words, evaluates the Lentz recurrence in words (stopping at eps/1024), and forms the prefactor from Loader's density with the deviance means `n x` as exact products and the deviance series taken to `|a - x| < (a + x)/2`. Below the floor the old code runs, bit for bit. `tCDF`, `fCDF`, `nonCentralFCDF`, `Pert`, `DistributionBetaGeneralised` (so `BetaSubjective`) and `Kumaraswamy` form their `x` and `1 - x` (or `ln u`) from exact differences and one quotient.

**Decimal F pdf.** `logFisherDensityExact` and `logBetaDensityExact` use Loader's form from `a - 1` of 3 in a wide type (`stirlingRemainderShifted`: `stirlerr(z) = stirlerr(z + k) + sum g`, `g(w) = atanh(u)/u - 1`, `u = 1/(2w + 1)`, to 40, then 13 Bernoulli terms, 2e-39).

Measured by the fixtures (largeShapeBeta, largeShapeQuantiles, largeShapeFamilies), worst relative error before to after:

| Row | Before | After |
|---|---|---|
| Student t cdf df 1e6 (`Double`) | 8.0e-12 | 1.6e-15 |
| Student t cdf df 1e5 / 1e4 (`Double`) | 2.1e-12 / 2.2e-13 | 8e-16 / 2.6e-15 |
| Student t cdf df 1e5 (decimal) | 4.5e-30 | 5.7e-33 |
| F cdf (1e6, 1e5) / (1e5, 5e4) (`Double`) | 5.1e-13 / 1.7e-13 | 4.9e-15 / 1.8e-14 |
| Student t quantile df 1e6 / 1e5 (`Double`) | 3.6e-12 / 4.2e-13 | 1.7e-15 / 1.4e-15 |
| Beta cdf a = 5e4 (`Double`) | 2.5e-13 | 1.3e-14 |
| F pdf (1000, 2000) / (1e6, 1e6) (decimal) | 1.1e-29 / 4.8e-27 | 3.7e-33 / 1.8e-32 |
| non-central F (1e5, 5e4, 500) (`Double` / decimal) | 1.2e-10 / 4.4e-28 | 5.8e-14 / 3e-31 |
| Pert lambda 1e6 (`Double`) | 4.5e-13 | 7.6e-15 |

Family sweep (seed 20261212, the six families; digits before to after): decimal Student t cdf 28.37 to 29.95, F pdf 27.51 to 30.86, F cdf 29.29 to 31.1, Pert pdf 30.52 to 31.25, quantile rows no change or up; `Double` Student t cdf 10.74 to 12.54, quantile 11.4 to 13.16, F pdf 12.5 to 13.26, F cdf 12.5 to 13.67, Pert cdf 12.83 to 13.57, Kumaraswamy cdf 14.13 to 13.99 (inside the 0.5-digit allowance). No row lost more than 0.5 digit. Non-central F (10.76 `Double`, 28.72 decimal), `BetaSubjective` and Kumaraswamy pdf are unchanged in the sweep: its draws reach the large-shape region only rarely.

**Not fixed, measured.** The `Double` deep tails stay at `|ln I| eps` (the `exp` of a sum of order 30 to 55; 1e-14 at eight deviations). `BetaSubjective` 6e-13 (`Double`) and 3e-31 (decimal) is the rounding of its own shapes. The generalised beta and Pearson VI cdfs take an argument their callers already rounded (2e-13). Student t cdf at 320 to 1200 half-shape in decimal is 1.7e-30: the prefactor's `lnGamma` sum at `b` = 1/2 has no density form. Decimal F pdf is 31.7 to 32.5 digits at four deviations, not 33: the same `exp`-of-a-sum floor.

- **Discrete range cases, resolved 2026-12-21 (same design, `agent/discrete-quantile`).** The count quantile is the smallest `k` with `cdf(k) >= p`. Where that `k` is beyond `Int.max`, or does not exist (`p = 1` over an unbounded support), no representable count qualifies: `DiscreteDistribution.quantileResult(_:)` answers `.overflow`, and `quantile` (unchanged signature) returns `Int.max` as the documented saturation. Negative binomial, logarithmic, geometric and Poisson override; the bounded families keep the default. Fixture `discreteQuantileRange.json` (71 cases, mpmath at 60 digits). In `Double` a count in `[2^53, Int.max]` is `.overflow` too (the type cannot count there); `RealDecimal128` returns it.

## The fast paths: `exp`, `log`, `logGamma`, `erf`, `erfc` from a 192-bit computation, correctly rounded (2026-12-21, branch `agent/fast-path`)

Phase 2 of `project/plans/proposals/PROPOSAL_decimal_speed.md`, for five functions. **Owner's decision (2026-12-21): a fast
result must be the correctly rounded 34-digit value, not a copy of today's digits**, so `exp` and `log`, which were
38-digit fixed point within one unit, change their last digit wherever the old one was not the nearest value. Every such
change found is recorded (below, and `project/plans/decimal_fast_path_changes.tsv`).

**What was built.** `Float192` (`Sources/BusinessMathDecimal/Float192.swift`): three 64-bit words and a binary exponent, 57.8
digits, on the stack. Every operation returns its exact result rounded toward zero, so each loses less than `u = 2^-191` of
the result; `Float192Tests` checks that against `Natural`, exactly, not to a tolerance. `Fixed191` is a fixed-point
accumulator for the two power series. `Float192Functions.swift` holds `exp`, `ln`, Stirling's series and the series for
`erf`, **each with its error bound derived in its doc comment**: argument reduction, table constants, series truncation and
every rounding counted. `ZivRounding` converts a value and its bound to `Decimal128` only if every number within the bound
rounds to the same 34 digits, and says `nil` otherwise; then the function is computed in `Wide`, 100 digits, as before. A
wrong result needs a wrong bound; a loose bound only costs speed. `DecimalFastPath` puts the five behind the existing
public functions. No public signature changed.

**The declared bounds** (what the rounding test uses; the derived figure rounded up to a power of two):

| Function | Range of the fast path | Declared bound | Derived |
|---|---|---|---|
| `exp` | `1e-40 <= |x| < 128` | relative `2^-181` | `620.3u = 2^-181.7` |
| `exp` | `128 <= |x| < 16384` (the type's whole range) | relative `2^-175` | `57519.5u = 2^-175.2` |
| `log` | `|x - 1| <= 2^-8` (series on `x - 1`, exact in decimal) | relative `2^-188` | `4.6u = 2^-188.8` |
| `log` | other `x` in `(1/sqrt 10, sqrt 10]` | absolute `2^-187` | `10.01u = 2^-187.7` |
| `log` | every other positive `x` | absolute `2^-175` (result at least 1.15 in size) | `36281u = 2^-175.9` |
| `logGamma` | `48 <= x < 2^96` | relative `2^-186` | `19.1u = 2^-186.7` |
| `logGamma` | `2^-400 <= x < 48` (shifted up to 49) | absolute `2^-178` | `3729u = 2^-179.1` (was quoted as 4204u with `|k_p| <= 400`; the product's exponent is at most 210) |
| `erf` | `0 < |x| < 6` | relative `2^-179` | `3204.6u = 2^-179.4` (was quoted as "under 3204u": the sum's count was one short) |
| `erfc` | `0 < |x| < 6` (as `1 - erf`) | absolute `2^-178` | `2^-179 + 2u` |

Outside those ranges, at a result that is subnormal, overflows, or lies outside `1e-117` to `1e150` (the table of powers of
ten), and at the exact cases (`exp(0)`, `log(1)`, `logGamma(1)`, `logGamma(2)`), the fast path declines and the existing
code answers. **Not on a fast path, and unchanged:** `logGamma` of a negative argument (the reflection), `erf` and `erfc` from
6 up (the continued fraction), `gamma`, and every other function of the 28.

**An absolute bound is what handles cancellation.** `logGamma` near 1 and 2 and `erfc` toward 6 are differences that cancel.
Their bounds are absolute, the window of undecided results widens by itself as the result shrinks, and those arguments go
to `Wide`: no region list to get wrong.

### Evidence that the bounds are true, and the results correctly rounded

`Scripts/reference-fixtures/check_fast_path.py` (mpmath 1.4.1 at 120 digits; `decimal-sweep ziv <function> 20261221 200000`
supplies the arguments: a fixed list of structured points, then 200,000 draws per function from SwiftDeterminism over the
accuracy sweep's regions, which cover the whole domain, and dense regions over the fast path's range). For every argument
it compares the raw 192-bit estimate with the exact value, as a fraction of the bound the estimate claims; every result the
fast path decided; and every result of the public function.

| Function | Arguments | Estimated | Decided | Out of range | Undecided | Predicted | Bound | Fast wrong | Public wrong | Previous wrong |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `exp` | 200,050 | 200,042 | 194,847 | 4,930 | 265 (0.14%) | 1.7e-19 | 0.229 | 0 | 0 of 195,117 | 126 |
| `log` | 200,036 | 200,006 | 199,759 | 0 | 247 (0.12%) | 1.1e-19 | 0.348 | 0 | 0 of 200,006 | 1,993 |
| `logGamma` | 200,046 | 124,244 | 118,121 | 0 | 6,123 (4.9%) | 4.9% | 0.216 | 0 | 0 of 146,691 | 0 |
| `erf` | 200,028 | 133,992 | 133,990 | 2 | 0 | 1.1e-19 | 0.057 | 0 | 0 of 199,888 | 0 |
| `erfc` | 200,028 | 107,322 | 107,312 | 0 | 10 (0.009%) | 0.0095% | 0.027 | 0 | 0 of 189,165 | 0 |

"Estimated" is less than "arguments" where the sweep's regions leave the fast path's range (negative `logGamma`, `erf` and
`erfc` from 6 up, tiny arguments): those are the existing code, and are in "public wrong" too. "Out of range" is an
estimate whose result is subnormal or overflows. "Undecided" is the fallback: see the regions below for where it comes
from. "Predicted" is the mean, over the estimated arguments, of the share of a last place the undecided window covers.

- **bound** is the largest observed error as a fraction of the claimed bound. Every one is below 1: over a million
  arguments no estimate was outside its bound. The claims are 1.5 to 5.2 bits above the worst error seen, so they are
  not idle either. **The check can fail:** `--tighten 3` (judging each estimate against a bound 8 times tighter) reports
  `BOUND FALSE` and exits 1 for `exp` (largest ratio 1.83), `log` (2.64) and `logGamma` (1.60) on 20,000
  draws; `erf` and `erfc` reach 0.43 and 0.20 of the tightened bound, because their claims carry four and five bits of slack.
- **fast wrong: 0 of 754,029 decided results.** Each is the correctly rounded value by mpmath, and each equals
  the `Wide` result (0 differences).
- **public wrong: 0.** Including the arguments the fast path left to `Wide`.
- **previous wrong** is the count of last digits that changed: the old `exp` and `log` were not the nearest value there.

**Fallback rate, measured.** The share of in-range estimates the bound did not decide, by region
(`check_fast_path.py --regions`, the executable's own counts):

| Function | Region with undecided results | Undecided there | Every other region |
|---|---|---:|---:|
| `exp` | `|x|` from 1e-36 to 1e-32 with 1 to 6 digits, where `1 + x` is a 34-digit number or a tie | 261 of 18,181 | 0 undecided, 176,897 decided |
| `log` | `1 +- d e-k`, k from 2 to 33 | 247 of 14,286 | 0 undecided, 185,685 decided |
| `logGamma` | `1 +- d e-k` and `2 +- d e-k`, k from 2 to 33 | 3,014 and 3,105 of 6,897 each | 0 undecided, 110,415 decided |
| `erf` | none | | 0 undecided, 133,971 decided |
| `erfc` | 5.9 to 6.1 (9 of 8,318) and 3 to 6 (1 of 16,666) | 10 | 0 undecided, 82,318 decided |

(The structured points add 4 undecided for `exp` and 4 for `logGamma`: the ties and the neighbours of 1 and 2 planted there.)

On arguments drawn without design (every uniform and log-uniform region) the fallback rate is **0 in 689,286**,
consistent with the predicted `1.1e-19` to `1.7e-19` for `exp`, `log` and `erf` (the mean of the window widths; the
proposal estimated `3.5e-20`, and the difference is the slack bits in the rounding test's own analysis, which is counted
rather than assumed). Every fallback observed is on a region built to produce one: `exp` at `|x|` near `1e-33` with a few
digits, where `1 + x` is a 34-digit number or a tie to within `x^2/2`; `log` at `1 +- d e-k`, likewise; `logGamma` within
about `1e-18` of 1 or 2, where its bound is absolute and the result is tiny; `erfc` approaching 6, where `1 - erf` has
cancelled 17 digits (10 of 107,322, against 9.5e-5 predicted from the windows). Those are answered by
`Wide`, correctly (public wrong 0).

**The undecided branch itself** is exercised by weakening every bound by 60 bits (`check_fast_path.py --widen 60 --count
20000`). The share left undecided then follows the window, function by function, and nothing decided is wrong:

| Function | Decided | Undecided, measured | Predicted from the window | Fast wrong |
|---|---:|---:|---:|---:|
| `exp` | 17,043 | 13.8% | 13.0% | 0 |
| `log` | 19,637 | 1.97% | 1.71% | 0 |
| `logGamma` | 10,279 | 17.6% | 17.8% | 0 |
| `erf` | 13,112 | 2.45% | 2.46% | 0 |
| `erfc` | 5,531 | 48.2% | 47.2% | 0 |

That agreement is what licenses reading the unweakened prediction (about `1e-19`) as the fallback rate on arguments drawn
without design, which no sweep of this size can observe. `DecimalFastPathTests.weakenedBounds` does the same on the
committed fixture.

**The reference had to be repaired for `log`.** `Wide.ln` is accurate to `1e-100` absolute, which is `1e-67` of a result
near `1e-33`. At `x = 1 - 1e-33` the exact value is `-(1e-33 + 5e-67 + 3.3e-100)`: a tie but for the third term, `3e-67` of
the result. `Wide.ln` rounded it the wrong way. The reference for `log` within `1e-3` of one is now the Taylor series of
`log(1 + d)` in `Wide`, which keeps its relative accuracy (`DecimalMath.logOnePlusSeries`). Found by this check; the old
fixed-point `log` was wrong there too.

**Committed tests** (Swift Testing, `Tests/BusinessMathTests/Support/`): `Float192Tests` (the contract of each operation,
against `Natural`: 64 carry patterns squared and tens of thousands of seeded pairs per operation, cancellation at every
alignment), `ZivRoundingTests` (the window's width to the unit, ties, the ends of a decade, the exponent range, all by
hand), `DecimalFastPathTests` (`Fixtures/decimalFastPath.json`: 5,757 cases from mpmath, the structured points and the first
1,200 draws per function of the sweep above; every fast result and every public result must equal mpmath's).
**Red first:** with `exp` and `log` on their old paths the fixture test fails at 20 arguments (3 of `exp`, 17 of `log`) and at
`exp(5e-34)` and `log(1 - 1e-33)` (`swift test --filter DecimalFastPathTests`, 3 issues); with the fast paths it passes.

### Speed

`decimal-sweep ziv-bench` (release build; 64 arguments per row from seed 20261221; each of `before`, `Wide` and `now` timed
in the same process, 31 repetitions of about 10 ms, minimum reported). `before` is what the public function did before:
`Fixed38` for `exp` and `log`, `Wide` for the others.

**The machine was not quiet** (load average 100 to 220 on 10 cores throughout, other sessions building). Minima survive
that far better than medians; the `before` minima here match the quiet-machine figures committed on 2026-12-09 (`exp`
1,970 ns, `log` 2,268, `logGamma` 264,934, `erf` 166,137, `erfc` 175,116), which is the evidence that they are usable.
Three runs:

| Row | Before, ns | `Wide`, ns | Now, ns | Speed-up |
|---|---:|---:|---:|---:|
| `exp`, `|x| < 20` | 2,080 to 2,085 | 41,200 to 41,800 | 342 to 343 | 6.1x |
| `exp`, `100 <= x < 1000` | 2,040 to 2,044 | 40,700 to 40,900 | 340 | 6.0x |
| `log`, `0.01 <= x < 100` | 2,498 to 2,509 | 94,800 to 95,300 | 333 to 334 | 7.5x |
| `log`, `0.999 <= x < 1.001` | 764 to 766 | 38,500 to 38,600 | 287 | 2.7x |
| `logGamma`, `1 <= x < 48` | 263,300 to 264,900 | the same | 1,824 to 1,843 | 143x to 145x |
| `logGamma`, `48 <= x < 1000` | 142,700 to 143,300 | the same | 1,103 to 1,110 | 129x |
| `erf`, `0.1 <= x < 3` | 154,900 to 155,900 | the same | 3,464 to 3,501 | 44.5x to 44.8x |
| `erf`, `3 <= x < 6` | 294,600 to 297,100 | the same | 8,205 to 8,240 | 36x |
| `erfc`, `0.1 <= x < 3` | 164,100 to 164,800 | the same | 3,731 to 3,744 | 44x |
| `erfc`, `3 <= x < 6` | 299,300 to 299,700 | the same | 8,362 to 8,377 | 36x |

The range in each cell is the three runs' minima. The medians of the same runs moved by up to 10x with the load and are
not quoted. All 64 arguments of every row were decided by the fast path.

Against the proposal's estimates: `exp` 0.25 to 0.4 us and 5x to 8x predicted, 0.34 us and 6.1x measured; `log`
0.3 to 0.5 us and 6x to 8x predicted, 0.33 us and 7.5x measured (2.7x within 0.001 of one, where the fixed-point `log` was
already 0.77 us); `erf` and `erfc` 3 to 5 us and 35x to 55x predicted, 3.5 to 8.4 us and 36x to 45x measured; `logGamma` 2.5
to 4 us and 60x to 100x predicted, 1.1 to 1.8 us and 129x to 145x measured. The first version of `exp`, with its series in
`Float192`, took 1.6 us, no faster than `Fixed38`: a floating add cost more than a multiply. Summing the two power series
in fixed point (`Fixed191`) and forming the multiply's nine word products independently, summed by column, brought it to
0.34 us.

**The family sweep's Swift CPU** (`/usr/bin/time -p decimal-sweep family <Name> 20261212 100`, user seconds, before and
after in the same loaded minutes; the proposal measured 173, 143.5, 27 and 12.2 before):

| Family | Before, s | After, s | |
|---|---:|---:|---|
| Poisson | 182.5 | 2.5 | 73x: it was 97% `logGamma` |
| HyperGeometric | 236.4 | 2.0 | 120x |
| InverseGaussian | 30.1 | 17.5 | 1.7x: its `erfc` arguments from 6 up are still `Wide` |
| Beta | 19.7 | 8.3 | 2.4x: the inverse still recomputes `logBeta` every iteration (option H, not done) |

### Accuracy sweeps, before and after (`compare_sweep_outputs.py BEFORE AFTER`)

- **Functions** (`sweep_decimal_functions.py`, seed 20261209, 10,000 arguments each): 26 rows byte-identical. `exp`: worst
  0.500001 to 0.499999 ulp, arguments above half a unit 1 to 0. `log`: worst 0.62848 to 0.49996, above half a unit 128 to 0.
- **Solvers** (`sweep_decimal_solvers.py`): no row moved by more than 0.04 digit (`incompleteGamma` lower tail 30.91 to 30.95,
  `inverseGamma` upper tail 32.78 to 32.74; the others identical to two decimals), which is the last digit of `exp` and
  `log` passing through.
- **Families** (`sweep_decimal_families.py`, 56 families, decimal): 0 rows lost more than 0.5 digit, and
  the failure counts and the 81 anomalies are the same before and after. Of 163 rows, 7 moved in the second decimal:
  Kumaraswamy quantile 31.51 to 31.25 (the largest loss), HypSecant quantile 31.77 to 31.88, BetaGeneralised cdf 30.13 to
  30.07, Pearson5 pdf 29.97 to 30.02, Pert cdf 30.54 to 30.59, Poisson cdf 28.34 to 28.31, Erlang pdf 29.86 to 29.87. Each is a
  formula that composes `exp` or `log` with other roundings, so a last digit that is now right moves the worst case of the
  composition either way; none is a row of a function this branch computes.
- The `Double` sweeps were not rerun: no `Double` code changed.
- **Existing tests whose pinned figure moved** (full suite, 10,231 tests): two. `RealDecimal128FunctionTests`' ceilings for
  `exp` and `log` went from 1 unit to 0 (its fixture, `decimalFunctions.json`, is unchanged: the values were mpmath's all
  along, and a companion test requires each ceiling to be reached). `SubnormalArgumentTests`' measured ceiling for the decimal
  `Gamma pdf` went from 7.3e-31 to 7.9e-31 (measured 7.84e-31 at shape 2.5, scale 0.7, x = 4e-324, where the density is the
  exponential of a sum near 1117 formed in 34-digit arithmetic). Nothing else in the suite noticed.

**Functions whose last digit changed:** `exp` and `log` only, and only toward the correctly rounded value. On the
200,000-draw sweep: `exp` 126 of 195,117 compared results, `log` 1,993 of 200,006; all of them are listed, with the old and the new value,
in `project/plans/decimal_fast_path_changes.tsv`. `logGamma`, `erf` and `erfc`: 0 changes in 600,000 arguments, because the
fast result and the `Wide` result are both the correctly rounded value. Callers of `RealDecimal128.exp` and `.log` (every
generic function in BusinessMath that takes them) inherit those last-digit changes; the 26 other functions of the type do
not call the public `exp` or `log` and are unchanged, as their byte-identical sweep rows show.

### What is not done

- **Option H** (hoisting the loop-invariant `logGamma` out of the inverse incomplete beta and gamma, the proposal's phase
  1) is not in this branch.
- `gamma`, `erfc` from 6 up, `logGamma` below zero, the trigonometric functions, `exp2`, `expMinusOne` and the other 14
  `Fixed38` functions have no fast path.
- **Linux was not run.** The decision path is whole-number arithmetic (a `Double` only picks which multiple of ln 2 or
  ln 10 to subtract, and the analysis covers either neighbour), so the results should be identical on x86_64; that is a
  claim until CI or `decimal-sweep ziv` on Linux says so.
- The contract tests use tens of thousands of operand pairs, not the proposal's 10^7 (a debug build), and there is no
  tracked-bound instantiation of the algorithms (`Float192Tracking`): the bounds are checked against mpmath instead.
- A subnormal result always takes the reference path.

## Review of the fast paths, and what it changed (2026-12-22, branch `agent/fast-path`)

An independent review of `b304172f` (`project/plans/REVIEW_fast_path.md` on `review/fast-path`, commit `9bde3b1c`) re-derived
every bound and swept about a million fresh arguments per function against mpmath. **It found no wrong result and no
false bound**, and one serious gap in the tests, which this section closes. The reviewer's harness (`ReviewProbe.swift`, the
`decimal-sweep review*` commands) is not merged; the tests and tools below are this branch's own.

### F1, the gap: no committed test could see a false bound

`DecimalFastPathTests` compares rounded results. A bound that is wrong by a factor of 100,000 still rounds correctly unless
the exact value lies within the violation of a tie, about one argument in 2^50. The raw-bound check existed only in
`check_fast_path.py`, which CI does not run. The reviewer proved the point with two mutations that every committed test
passed. Now:

- **`DecimalFastPathBoundTests`** with `Fixtures/decimalFastPathBounds.json` (`check_fast_path.py --bound-fixture`, mpmath
  1.4.1): for each of the five functions, the 120 arguments of 12,000 seeded draws whose estimate came closest to its bound
  and 80 spread through the rest: 1,000 cases, each with the exact value as a 192-bit significand and the bound the estimate
  declared. The test asserts `|estimate - exact| <= bound` in `Float192` arithmetic, that the declared bound is the recorded
  one, that every function has at least 190 cases checked, and that no estimate is past half its bound (the largest measured
  is 0.39). Also 1,072 near ties of `exp` and `log` built by formula (746 of them within `2^-65` of a last place of the tie,
  where the fast path must decline), and `log(4e-324)`.
- **The mutations, run against these tests** (`swift test --filter` on the seven suites; 36 tests; before and after: all
  green). "Rounding suite" is `DecimalFastPathTests`, the suite that existed before.

| Mutation | Functions hit | Bound suite | Rounding suite |
|---|---|---|---|
| M1: `exp` declares `2^-190` / `2^-184` in place of `2^-181` / `2^-175` (the reviewer's) | `exp` | **red**: 200 estimates fail | green (cannot see it) |
| M2: one bit of `ln 10` flipped, `2^-170` relative (the reviewer's) | `exp`, `log` | **red**: 199 fail (172 `exp`, 27 `log`) | green (cannot see it) |
| M4: one bit of `ln(2 pi)/2` flipped at the same place | `logGamma` | **red**: 179 fail | red: 4 results misrounded |
| M5: one bit of `2/sqrt(pi)` flipped | `erf`, `erfc` | **red**: 385 fail | red: 3 misrounded |
| M6: one bit of `ln 2` flipped | `exp`, `log`, `erf`, `erfc` | **red**: 690 fail | red: 64 misrounded |

  Every function is turned red by at least one mutation. `FastPathPlatformTests` (below) also fails under each of them,
  because its digest covers every raw estimate and its declared bound. The harness is `mutate.sh` in the session scratchpad;
  the mutations are one `sed` each and are quoted above in full.

### The acceptance test, probed at its edges in Swift

`ZivDecisionProbeTests`: 24,000 seeded synthetic values with fractions one to three units either side of the undecided
window's edges, at one half, at zero and just under one; coefficients at `10^33`, `10^33 + 1`, `10^34 - 2`, `10^34 - 1` and
anywhere; both kinds of bound, 70 to 199 bits; a third moved to another decade through the table of powers of ten; decimal
shifts to 100 either way; both signs. **Every acceptance is verified exactly**: the two ends of the interval the bound allows
are rationals, and "rounds to this coefficient at this exponent" is a pair of whole-number inequalities, done in `Natural`
with no Python and none of the arithmetic under test. Also asserted: an unmoved value clear of the window by the
derivation's own count is always decided (the window is no wider than documented), and an exact tie never is. A second test
shows the exact check can itself fail (a neighbouring coefficient, a wrong decade, an interval that reaches a tie).

### The table facts, asserted where the tests run

The generator asserted weaker figures than the doc comments quoted (F5). `generate_float192_constants.py --check` now
asserts the quoted ones (`exp` tail below `2^-212`, measured `2^-212.47`; `log` tail below `2^-210` at `2^-7.9`, measured
`2^-210.15`; Stirling's first omitted term at 48 below `2^-212`, measured `2^-212.60`). Since that script does not run in
CI, **`Float192ConstantFactsTests`** re-derives the same facts from the committed constants in whole-number arithmetic: each
series coefficient is the nearest unit to `1/k!` or `1/(j + 1)`; the two tails as inequalities between whole numbers;
Stirling's coefficients alternate and grow by under 63 a step, and the first omitted term at 48 (from `B_54/(54*53)`, which
the generator prints) is below `2^-212` while the last kept one is not; `10^0` to `10^57` are exact and every
`10^n * 10^-n` is within `2^-190` of one.

### Statements corrected (the bounds were true; the text was not)

- **F3.** "An exactly representable result is never accepted" was false, in `ZivRounding`'s documentation and in a test's
  name. Only an exact tie is never accepted; an exactly representable result has fraction zero and is decided like any other,
  except at the bottom of a decade. The test is now `tiesDeclinedExactValuesDecided`.
- **F5.** `logGamma`'s shifted product lies between `2^-198` and `2^209`, so its logarithm's term is `528u`, not the `1003u`
  quoted with `|k_p| <= 400`; the total is `3729u = 2^-179.1` (declared `2^-178`). The subtraction in the logarithm's reduction
  is exact, not a rounding. `exp`'s upper bound has 0.19 bit of slack on paper (2.3 bits measured), now said where it is derived.
- **F6.** `erf`'s sum is `(7N + 1)u = 2801u` and the total `3204.6u`, not "under 3204u"; declared `2^-179 = 4096u`.

### `Wide.ln` is an absolute-accuracy primitive (F8)

Documented on `Wide.ln`: accurate to about `1e-97` in absolute terms, so a result near `1e-33` keeps about 64 digits. `log`
no longer relies on it near one. Its remaining callers are in `logGamma` (the shifted product, `pi`, `|sin pi x|`), where the
smallest result a 34-digit argument can give is about `4e-34` (one last place from 1 or 2): at least 60 correct digits against
the 34 kept, and the expansions of `log Gamma` about 1 and 2 have no term that makes a tie by construction.
`DecimalFastPathBoundTests.logGammaBesideItsZeros` checks the four neighbours of 1 and 2 against mpmath and that they do
take the reference path.

### Where the fast path always falls back (F4, speed only, left as it is)

- `logGamma` within about `1e-17` of 1 or 2: the absolute `2^-178` leaves too few bits of a result below `6e-18`. Fixing it
  needs a series in `x - 1` and `x - 2` with its own proof; not attempted.
- `erf` below about `1.1e-116`: the result needs a power of ten past the table. (`ZivRounding.decide` also declines when its
  first guess of the decimal exponent is one decade outside the table though the corrected one would be inside; that edge is
  a single decade and is left.)
Both are noted in the doc comments of the functions.

### Platforms

`decimal-sweep ziv-hash <function> <seed> <count>` prints four FNV-1a digests of a `ziv` run: the numerals drawn, every raw
estimate with its bound, every decision, every public result. macOS arm64, Swift 6.4.3, 100,000 draws per function:

| Function | Arguments | Numerals | Estimates | Decisions | Public results |
|---|---:|---|---|---|---|
| `exp` | 100,050 | `a447c66913c39ae2` | `f57eb9332cbc6c75` | `a546f80914c4c4ae` | `c0df2e5e18bf877c` |
| `log` | 100,036 | `40c81ac443759fa8` | `e8b8681d52b64a3b` | `e44ac8da95169f15` | `39856c46d88f8579` |
| `logGamma` | 100,046 | `28b1b096174a8954` | `f1de889445a2780d` | `56bc8284f75e7290` | `616a2c39058a3783` |
| `erf` | 100,028 | `fff0be2864d90467` | `def3912798e1dc76` | `103869f4b8da09a6` | `7b53c8904559ec3a` |
| `erfc` | 100,028 | `8af36d2fe28e5666` | `7c4e7853570493ca` | `3129944347a1c161` | `f4cd4a3ea1289df7` |

The debug and the release build give the same digests (checked at 2,000 draws against the test's literals).

**Linux was not run.** Starscream was reachable and has Swift 6.4.3 (`uname`, `swift --version` over ssh), but copying the
branch there and building was refused by the session's permission system, and that is the owner's to grant, so nothing was
written to that host. In its place **`FastPathPlatformTests`** pins the digests of 2,000 draws per function, recorded on
macOS arm64: the Linux CI job runs the same test and so compares itself with macOS on its first run. To compare by hand:
build `decimal-sweep` in release on Linux and run the five `ziv-hash` commands with seed 20261221 and count 100000; the
lines must equal the ones above.

### What remains

- Linux and the macOS 6.3.3 CI job (which does not build the decimal target) are still unrun; the first Linux CI run is the
  oracle for the type checker and for the digests.
- No tracked-bound instantiation of the algorithms. The bounds are derived by hand, re-derived by the reviewer, measured on
  about six million arguments in all, and now asserted on 1,000 committed cases; that is evidence from four directions and
  still not a machine-checked proof.
- Option H, `gamma`, `erfc` from 6 up, `logGamma` below zero and the other functions of the proposal are unchanged.


### Nelson-Siegel calibration in `RealDecimal128` (2026-12-21, `agent/edge-audits`)

Supersedes the disposition above that kept `calibrate` and `calibrateWithDiagnostics` in `Double`. Both are now generic over `Codable` number types. Measured on eight bonds priced exactly (mpmath, 60 digits) from two generating parameter sets, the worst error of a fitted beta against its generating value: `Double` L-BFGS alone 7.8e-10; `MultivariateLBFGS<VectorN<RealDecimal128>>` did not finish one fit in more than ten minutes (finite-difference gradient, every coupon priced in decimal per evaluation), so it is not run for decimal; the Levenberg-Marquardt refinement added here (analytic Jacobian, three-by-three solve) gives **1.1e-16 in `Double` and 4.0e-34 in `RealDecimal128`** (34 s for both cases in decimal). Fixture `nelsonSiegelCalibration.json`, test `NelsonSiegelCalibrationAccuracyTests`.


#### Fixes of 2026-12-21, moment fit next to the lognormal line (`DistributionMomentFit`), branch `agent/moment-fit-2`

**The three open items of the third and fourth sets, re-measured on this tree before any change (release, `decimal-sweep`).** (1) The two bounded sets within 7e-7 and 3.5e-6 of the line **already fitted** (the fourth set's analytic bounded Jacobian fixed them; the "still open" paragraph above was stale): all 124 sets of `time_moment_fit_unit_sets.py` fit in both types, 0 violations. (2) Moments just above `skewness^2 + 1` **already fit**: skewness 0, 0.5, 1, 2, 3 by margins 1e-2 to 1e-12, 100 sets in both types, all fitted (the "8 of 12 refused" was the third set's, fixed in the fourth). (3) Decimal bounded fits near the line: release 1.8 s for the slowest, debug minutes.

**But a denser grid next to the line found two real defects in `Double`** (skewness 0.037, 0.2, 0.75, 2, 5 by gaps 1e-2 to 1e-14, both sides, 240 fits; `mf_line_before`): **20 of 100 `Double` fits at gaps 3e-9 to 1e-6 were refused with `didNotConverge`**, 15 of them above the line (unbounded) and 5 at skewness 5 below it (bounded). `RealDecimal128` fitted every one. Both causes by experiment:

- **Unbounded, above the line: a forward-difference Jacobian.** The solution of skewness 0.2, 1e-7 above, is `gamma = -101.33`, `delta = 15.0387`; the moments depend on `gamma` through `cosh(2 gamma/delta)` whose slope is of the order of the gap (1e-9), and a forward difference at `sqrt(eps)` = 1.5e-8 changes a residual of size 3 by 1.5e-17, less than half an ulp of it. The trace from a start at the solution shows the residual stalling at 1e-10 against a tolerance of 3.6e-12 and the step walking away; all 51 starts were abandoned. The fix is the analytic Jacobian of Johnson's closed forms (`unboundedJacobian`, the partials in `(omega, Omega)` with the quotient rule; tested against a fourth-order central difference to 1e-6).
- **Bounded, skewness 5 below the line: the quadrature ended short of the integrand's peak.** At the oracle's own shape (`gamma = 26.6232`, `delta = 1.08672`) the `Double` kurtosis was 68.2637169066 for a requested 68.2637170821 (2.5e-9 relative). The quadrature's range was the density's reach (9.6) but the fourth power of `W = sigma((z - gamma)/delta)` grows like `e^{4z/delta}` up to `z = gamma`, so the integrand's peak is at `min(4/delta, gamma)` = 3.7 and the tail cut at 9.6 is 2e-8 of the peak; with `gamma` larger than the cut the truncated moments no longer depend on `gamma` at all, which is the lognormal's. Newton's second step moved `gamma` from 28.7 to 35.6 with the residual unchanged to 2e-8. The range is now carried a Gaussian reach beyond the peak (`upperCentre = min(4/delta, max(gamma, 0))`, and the mirror image below). The same truncation is in the decimal path at 1e-21 (a reach of 13.6 against the peak at 3.7 and 78 digits), which no fixture could see; the line fixture's decimal shapes agree with mpmath to 1e-16 (the fixture is read as `Double`).

**Two cost defects, found by counting Newton iterations (`moment-fit-work`).**

- **The substitution `z = gamma + delta sinh t` has a strip of width `2/|gamma|`** (the density's growth across it, `sin^2 d (3 gamma^2 + delta^2)/2 <= 2`), so at `gamma = 30` the step is 0.002 and a decimal evaluation takes ten thousand nodes. Where `delta` is not small the trapezoid rule in `z` itself has the logistic's strip (poles at `Im z = pi delta`, `d = min(3 pi delta/5, 2)`) and a few hundred nodes. `boundedQuadratureNodes` computes both counts and takes the smaller (a comparison of two derived counts, not a threshold); the margin sets (small `delta`) still use the substitution.
- **The first start tried was the normal expansion's** (`delta = 2/sqrt(K - 3)`, `gamma = 0`), which for a skewed set far from the normal has a kurtosis 1e27 times the request's: 97 iterations before the lognormal ladder's start, 14 from the solution (skewness 5, 1e-5 above, decimal). The unbounded family's outside-grid starts are now taken in decades of their initial residual (stable; a closed-form residual costs nothing). Ranking by the residual itself was tried and was worse (9 iterations became 16 at skewness 1, kurtosis 3.5, a smaller residual not being a nearer root); the bounded family keeps the generation order because ranking costs a quadrature per start (measured: 2x on the margin sets).

**What the math says about the log-normal limit (decided, stated in the DocC).** As the gap to the line goes to zero the member does not disappear and the fit does not fail: `gamma` runs to infinity (as `delta ln(1/gap)`) and `delta` tends to the lognormal's. At every gap the type can resolve, the member is a different distribution from the lognormal and is what is returned (family `.unbounded` or `.bounded`), reproducing the moments to the solve's tolerance. Within 4,194,304 ulp of the line (9.3e-10 in the kurtosis in `Double`, 4e-27 in decimal; this is `selectFamily`'s existing tolerance) the answer is the lognormal, whose kurtosis is the line's: the one place the fitted moment differs from the request, by at most that, stated in the DocC and tested (`withinTheToleranceTheLognormalIsReturned`). Nothing returns `didNotConverge` in the 340 sets measured, and no sentinel is returned where the solve fails.

**Measured (release, `time_moment_fit_unit_sets.py`, then `mf_cpu_rel.py` for the line fixture).** All 174 sets fit in both types, 0 violations, 0 timeouts. Line fixture (50 sets), `Double`: before 20 refused at gaps 3e-9 to 1e-6 (the 124-set run had none because it holds none of them), after 0. Decimal CPU for the 50: bounded 16.8 s to 6.8 s, slowest 1.81 s to 0.70 s, unbounded 0.27 s to 0.18 s; iterations for skewness 5, 1e-5 above: 98 to 7. Debug, decimal, the line fixture's eight corner sets (CPU per fit): unbounded 0.1 s, bounded 7.2 s to 14.9 s (before, in wall-clock under a load of 150 and so only an upper estimate: 45, 73, 158 s and a 170 s timeout for the four slowest). A debug decimal bounded fit is bounded below by about 300 nodes of decimal `sinh`/`cosh`/`exp` per evaluation and 6 to 18 evaluations. **The slowest decimal fit in the unit tests is a bounded one, 7 to 15 s of CPU in debug**; the new test fits five sets (the four unbounded and the skewness 5, 1e-5 bounded one) and the rest are fitted by the script.

**Pin moved (`DoubleSamplingPinTests`, `MomentFit`):** the first draw `0x3fcd1b2e45fa05b8` to `0x3fcd1b2e45fa05c0`, the others by 1 or 2 ulp; `moment_fit_pin_change_line.py`: draws 1, 2 and 4 nearer the mpmath quantile (4.73 to 3.27, 1.73 to 0.27, 0.98 to 0.02 ulp), 3 farther (0.55 to 1.45), 5 level, 6 unchanged. The forward difference of the bounded Jacobian test went from 34 times the derivative to 0.92 of it (the noise was the quadrature's) and the test's bound with it.

**Not changed, and what was not verified.** The decimal band ceilings at probabilities 1e-20 and 1e-40 (item 4 above) were not touched. The unbounded member's Jacobian is analytic but the lognormal and normal members have none to take. The quadrature's range extension was verified against mpmath only at the 25 bounded line sets and the existing fixtures; a set with small `delta` (the margin sets) is on the substituted grid, where the range extension is at most `gamma`, and was checked by the 40 margin sets (unchanged iteration counts, all fitted). Wall-clock figures were taken at a load average of 150 to 330 and are only ratios; CPU times are `ru_utime` of one process per fit.

#### Non-central F at large non-centralities (2026-12-22, branch `agent/platform-fixes`)

`DistributionAccuracyTests` failed on Linux (Starscream, glibc, Swift 6.4.3) with a `Double` non-central F error of 2.517e-12 at `(f, df1, df2, lambda) = (6, 3, 9, 3000)` against a ceiling of 1e-12; macOS measured 6.99e-13 on the same case, and it was failing on `main` b6ac2b20 there too. Not an oracle problem: the new fixture's oracle (mpmath's defining mixture at 120 digits, checked at 80) reproduces the existing 40-digit value. Two inputs to the walk were formed from numbers of size `a ln a`, so the rounding of the exponent and the last bit of the platform's `lgamma` became a relative error in every term:

| Quantity | Before | Error before (traced against mpmath, `(500, 6, 40, 4000)`) | After |
|---|---|---|---|
| Poisson weight at the mode | `exp(m ln h - h - lnΓ(m + 1))`, terms of size 1.6e4 | about 1e-12 (dominant at `(6, 3, 9, 3000)`) | Loader: `exp(-stirlerr(m) - bd0(m, h)) / sqrt(2 pi m)` |
| `lnB(a, b)` of the directly formed term, `b = df2/2` at or below 33 in `Double` | `lnΓ(a) + lnΓ(b) - lnΓ(a + b)` | -2.79e-12 in every term from the first (top beta 1.7e-15, weights 3e-15) | `lnΓ(b) + lnΓ(a) - lnΓ(a + b)` with the difference by Stirling, terms of size `b ln a` |

`NonCentralLargeLambdaTests` (12 cases, lambda 600 to 4,000; `generate_noncentral_large_lambda.py`), worst relative error:

| | macOS before | Linux before | macOS after | Linux after |
|---|---|---|---|---|
| `Double` | 1.62e-12 | 2.52e-12 | 3.6e-14 | 3.6e-14 (identical bits) |
| `RealDecimal128` | 1.03e-29 | (not run) | 5.8e-31 | 5.8e-31 |

GitHub's Linux job (Swift 6.4.2, Ubuntu 24.04) passed the old code by the luck of its `lgamma`'s last bits; after the change no quantity of size `h ln h` is left in these paths, so a one-unit difference in a C library function moves the answer by a few `ε`, which is why macOS and Linux now agree to the bit on all 12 cases.


#### Non-central chi-squared and t at large non-centralities (2026-12-22, branch `agent/noncentral-measure`)

The non-central F's defect (above) was in both of the other mixtures, unmeasured because their `Double` ceilings were 1e-10 and 1e-9. Fixture `nonCentralChi2TLarge.json` (`generate_noncentral_chi2_t_large.py`): the 80 cases of `decimalDistributions.json` for these two functions, recomputed at their decimal and `Double` arguments and agreeing with its 40 digits, plus a grid (chi-squared at lambda 100 to 5,000, df 1 to 100, `x` from 10 sd below the mean to 5 above; t at delta 5 to 60, nu 3 to 300, `t` from 0.4 to 2.5 delta and its mirror image), 529 cases, mpmath's own incomplete gamma and beta at 120 digits checked at 80; five t cases also against the integral over the chi density. Rerunning the generator reproduces the file byte for byte (sha256 `4dc237cc…`).

**Mechanism, traced:** a copy of each walk with hooks replaced one component at a time with mpmath's value (the mode weight; the window-end incomplete function; the first directly formed step term; `Phi(-delta)`), on every case over 100 units, both types. Before: the mode weight and the step term account for nearly all of it (substituting both leaves at most 60 units in chi-squared `Double`); the window-end value mattered in one decimal chi-squared case and the `nu` = 3 decimal t cases. The 1e6-degrees-of-freedom t case (2.1e6 units `Double`, 4.7e6 decimal) was the step term's `b ln y` with `y` rounded. Two numbers in the old text here disagree with the trace: "the incomplete gamma's prefactor limit ... `ln w_mode`" (the incomplete gamma at the window's top had no part in any chi-squared `Double` case), and "the beta's own prefactor limit" for the t at df 2,000 to 20,000 (it was the step term's `b ln y`; fixed, 46 units decimal and 139 `Double` now).

Worst relative error, units in the last place in brackets (macOS / Linux; decimal identical on both platforms, before and after):

| | lambda or delta band | `Double` before | `Double` after | decimal before | decimal after |
|---|---|---|---|---|---|
| chi-squared | lambda < 100 | 2.1e-13 / 2.1e-13 (1.6e3) | 2.5e-15 (19) | 9.2e-31 (7.0e3) | 1.45e-31 (1.4e3) |
| | 100 to 500 | 3.2e-13 / 8.7e-13 (5.3e3) | 2.8e-15 (18) | 1.3e-30 (1.1e4) | 1.1e-32 (91) |
| | 500 to 2,000 | 7.4e-13 (3.4e3) | 4.9e-15 (33) | 1.2e-30 (1.1e4) | 1.2e-32 (114) |
| | 2,000 to 5,000 | 5.1e-12 / 2.4e-12 (4.3e4) | 7.2e-15 (36) | 1.3e-29 (2.1e4) | 9.5e-32 (515) |
| | 5,000 and above | 7.7e-12 (6.6e4) | 4.6e-15 (27) | 1.4e-29 (1.6e4) | 1.9e-32 (25) |
| t | abs delta < 5 | 8.0e-12 / 4.3e-12 (7.2e4) | 2.2e-14 (139) | 5.0e-30 (1.8e4) | 1.1e-32 (46) |
| | 5 to 15 | 2.7e-10 / 6.6e-10 (5.0e6) | 2.7e-14 / 2.0e-14 (161) | 5.6e-28 (4.7e6) | 8.8e-32 (884) |
| | 15 to 30 | 3.2e-13 / 1.7e-13 (2.4e3) | 2.6e-14 / 3.0e-14 (234) | 8.6e-31 (8.6e3) | 8.0e-31 (4.2e3) |
| | 30 to 45 | 1.3e-12 / 5.7e-13 (5.8e3) | 4.2e-14 / 2.5e-14 (249) | 7.7e-31 (3.9e3) | 3.7e-31 (1.5e3) |
| | 45 and above | 1.4e-12 / 2.1e-12 (1.8e4) | 6.8e-14 (402) | 4.4e-30 (2.1e4) | 2.8e-31 (2.5e3) |

**Remaining, and why:** chi-squared `Double`, the recurrences' rounding (tens of units). t `Double`, mostly `x = t² / (t² + nu)` held in one word: mpmath's mixture at the rounded `x` agrees with the answer to 7 to 57 units on four of the six worst cases (291 of 298 units at `(24, 300, 60)`); `(42, 50, 60)` and `(-90, 300, -60)` keep 260 and 300 units not attributed. Decimal chi-squared: the central incomplete gamma at the window's top below its saddle-point threshold (1,447 units at `(1384.03…, 1157, 54.56…)`, removed by substituting that value alone), and the rounding of `x / 2` and `lambda / 2` for 34-digit arguments (441 of 515 units at `(2370.16…, 53, 2708.12…)`, measured by evaluating mpmath at the rounded halves). Decimal t: the central incomplete beta at the window's end for `nu` = 3 (4,169 units at `(23, 3, 20)`, removed by substituting it). None of these is the mode weight or a log-gamma term. The seeded decimal sweeps of both functions were not rerun.

**Corrected 2026-12-23** (the section below has the experiments). "t `Double`, mostly `x` held in one word" overstated it: the rounding of `x` explains 16 of the 49 `Double` t cases over 100 units to within 60 units, and 14 of them have under 30 units of it. The two cases left unattributed here were the step term's exponent at a second shape under `Double`'s threshold for Loader's form (`(42, 50, 60)`), and `x` and `y` not summing to one inside Loader's form (`(-90, 300, -60)`). The three decimal attributions stand. All five residuals are removed, and the sweeps are rerun, below.

#### Non-central chi-squared and t: the residuals of 2026-12-22, attributed and removed (2026-12-23, branch `agent/noncentral-residuals`)

The section above left five residuals. Each was re-measured on its code (`c60e2285`, unchanged on `main` at `0b239e16`) and reproduced; each attribution was checked by an experiment before anything was changed; all five are gone. On both fixtures together (857 cases) `nonCentralChiSquaredCDF` and `nonCentralTCDF` are within 4 units in the last place of mpmath in `Double`, on macOS and on Linux, and within 11 in `RealDecimal128`, outside the t's alternating region, which keeps only its absolute accuracy (below). The `RealDecimal128` results are bit-identical on macOS and Linux in all 857 cases; the `Double` results differ in 5 of 837.

**The attributions, re-measured.** "Units" are units in the last place of the exact value; a signed number is `computed - exact`.

| | claim of 2026-12-22 | experiment of 2026-12-23, on the old code | result |
|---|---|---|---|
| (a) | t, `Double`: `x = t² / (t² + nu)` held in one word | mpmath's mixture at the rounded `x`, for all 79 `Double` t cases over 60 units | Confirmed where it was claimed: -440 of -456 units at `(24, 10, 60)`, -291 of -298 at `(24, 300, 60)`, +324 of +333 at `(18, 3, 45)`, -345 of -402 at `(24, 50, 60)`. **But "mostly" was wrong:** of the 49 cases over 100 units it explains 16 to within 60 units, 24 keep 100 or more after it, and 14 have under 30 units of it (`(7.5, 50, 5)`: 195 units, none of them from `x`) |
| (b) | `(42, 50, 60)` keeps 260 units and `(-90, 300, -60)` 300, not attributed | the old step term at its anchor, recomputed in IEEE doubles operation for operation, against mpmath; and mpmath's mixture with `x` and `y` each at its own rounding | `(42, 50, 60)`: **the step term.** 50 degrees of freedom is a second shape of 25, under `Double`'s threshold of 32 for Loader's form, so the term was the exponential of numbers of size 169 (`lnΓ(a) - lnΓ(a + b)`) and 90 (`b ln y`): +167 and +125 units of the term on the two lattices of shapes, which is 243 units of the answer against the 259 observed. `(-90, 300, -60)`: **`x` and `y` are two roundings that do not sum to one** (`x + y - 1 = 2^-56` there), and Loader's form takes `n x` and `n y` as the two means of a binomial, so every term carries a factor `exp(-n (x + y - 1))`, with `n` = 4,170 at the anchor: -249 of the -336 units (and -129 of the -131 at `(-67.5, 300, -45)`). 87 units at `(-90, 300, -60)` were not attributed |
| (c) | chi-squared, decimal: the central incomplete gamma at the top of the window, 1,447 units at `(1384.03…, 1157, 54.56…)` | that function alone against mpmath; and the new walk with and without its own value at the top | Confirmed. `regularizedLowerIncompleteGamma` in `RealDecimal128` at `x / 2` of that case is off by +1,418 units at a shape of 693.5 (+3,111 at 692.5, +722 at 670.5, +10 at 640.5). With the walk in two words and the top's value still that function's the case kept 1,427 units; with the top's value a multiple of the step term, 10 |
| (d) | t, decimal: the central incomplete beta at the window's end for `nu` = 3, 4,169 units at `(23, 3, 20)` | that function alone against mpmath | Confirmed. `regularizedIncompleteBeta` in `RealDecimal128` at `x` = 529/532 and a second shape of 1.5 is off by 1,700 to 9,000 units for first shapes from 330.5 to 450.5 (+2,669 at 400.5) |
| (e) | chi-squared, decimal: the rounding of `x / 2` and `lambda / 2`, 441 of 515 units at `(2370.16…, 53, 2708.12…)` | mpmath's mixture at the halves rounded to 34 digits | Confirmed: -441 of -515. Also +177 of +134 at `(2495.02…, 94, 2738.97…)` and -123 of -91 at `(151.11…, 59, 207.80…)` |

The arguments are not the limit in (e): the fixture's values are at the exact 34-digit numerals, half of one is exact in 35 digits, and the function now holds it in two words. The scripts of these experiments were scratch work and are not committed; their outputs are quoted here in full.

**What the five have in common, and what changed.** Both walks were in the working type's one word. A recurrence of `k` steps in one word raises its factor to the `k`th power, so the factor's rounding arrives `k` times over ((a), (e)), and adds `k` roundings of its own (the 36 units of the chi-squared in `Double`). A term or a window-end value formed from a logarithm has the error of the logarithm's largest number ((b), (c), (d)).

- **Arguments in two words** (`DoubleWord`): `x` and `y` of the t from the exact square of `t` (`studentTArgumentWords`, now without its shape floor), so they sum to one; `d = delta² / 2` from the exact square; `x / 2` and `lambda / 2` with the 35th digit as the second word (`exactHalf(of:rounded:arithmetic:)`, zero in a binary type).
- **The walks in two words**: weights, step terms, the incomplete functions they build, and the sum (`RecurrenceFactor`, `DoubleWordArithmetic.scale`). A factor too large or too small to split is used in one word, as before.
- **The step term without the exponential of a large number.** Chi-squared: formed at the shape nearest `y`, or at the bottom of the shapes' lattice (`e^-y`, or `2 sqrt(y / π) e^-y`) when `y` is under 3, and carried by exact multiplications; beyond the walk's own length, Loader's form with its deviance summed in two words (`binomialDevianceWord`). t: powers by multiplication in two words (`powerOfWord`) and exact gamma functions at whole numbers of halves (`gammaOfHalfInteger`, `gammaHalfStepRatio`, `gammaRatioAtSmallStep`) where a shape is 4 or less; Loader's form with two-word deviances otherwise, at any distance from the peak of the terms.
- **The window-end value as a multiple of the step term.** `x^a y^b / (a B(a, b))`, the incomplete beta's prefactor, is the step term `t(a)` itself, and `y^a e^-y / Γ(a)` is `a t(a)`: the value is the term times a continued fraction or series summed in two words (`betaWindowEnd`, `incompleteGammaOverStepTerm(a:x:arithmetic:)`). The central functions are not called, and **are not changed: the errors measured in (c) and (d) are still theirs** (see "Not done").
- **The square root outside the exponential** in the weight at the mode and the chi-squared's step term (`poissonDensity(shape:mean:)`): `ln sqrt(2π a)` inside the exponent cost a decimal type up to 27 units at a non-centrality of 10,000 (measured: that was the worst decimal case with the logarithm inside, and is under one unit with it outside).

**Result on `nonCentralChi2TLarge.json`** (the 529 cases of the section above). Worst case of each band, relative error with units in the last place in brackets; `macOS / Linux` where they differ; decimal identical on both. "Before" is `c60e2285` re-measured on 2026-12-23, and agrees with the table above.

| | band | `Double` before | `Double` after | decimal before | decimal after |
|---|---|---|---|---|---|
| chi-squared | lambda < 100 | 2.6e-15 (20) | 3.2e-16 (2) | 1.4e-31 (1447) | 6.4e-34 (6) |
|  | 100 to 500 | 2.1e-15 (18) | 3.0e-16 (3) | 1.1e-32 (91) | 6.1e-34 (6) |
|  | 500 to 2,000 | 4.9e-15 (33) | 1.4e-16 (1) | 1.2e-32 (114) | 5.7e-34 (6) |
|  | 2,000 to 5,000 | 7.2e-15 (36) | 3.5e-16 (3) | 9.5e-32 (515) | 9.7e-34 (10) |
|  | 5,000 and above | 3.7e-15 (34) | 2.6e-16 (1) | 1.2e-32 (117) | 7.9e-34 (8) |
| t | abs delta < 5 | 2.2e-14 (139) | 2.7e-16 (2) / 3.7e-16 (2) | 5.8e-33 (58) | 8.1e-34 (7) |
|  | 5 to 15 | 2.2e-14 (196) / 2.0e-14 (121) | 3.8e-16 (3) | 8.8e-32 (883) | 9.4e-34 (9) |
|  | 15 to 30 | 1.7e-14 (137) / 3.0e-14 (234) | 2.5e-16 (2) | 8.0e-31 (4169) | 1.3e-33 (11) |
|  | 30 to 45 | 3.3e-14 (269) / 2.5e-14 (149) | 3.8e-16 (3) | 3.7e-31 (1461) | 7.1e-34 (7) |
|  | 45 and above | 5.2e-14 (456) | 4.4e-16 (3) | 2.8e-31 (2473) | 9.6e-34 (5) |

**A second fixture, `nonCentralChi2TResiduals.json`** (`generate_noncentral_chi2_t_residuals.py`, the oracles of the first, imported; 328 cases, nothing drawn; generated on Linux with Python 3.14 and reproduced byte for byte on macOS with Python 3.10, sha256 `f64884d0…`), where the first does not reach: chi-squared at non-centralities from 2^-10 to 20 and three whose half is subnormal or zero in `Double`, `x` from 2^-10 to 1, 1,157 and 20,000 degrees of freedom, the far lower tail (results down to 1e-4900 in decimal), and five pairs of 34-digit arguments with odd last digits; t at 1, 2, 4, 8 and 9 degrees of freedom, `|t|` of 1,000, 2^20 and 1e150, non-centralities down to 1e-200, `|t|` down to 1e-160, the far lower tail and the far upper tail at 4,000 degrees of freedom. A case whose value is under 1e-290 has no `Double` half (19 cases).

| | band | `Double` before | `Double` after | decimal before | decimal after |
|---|---|---|---|---|---|
| chi-squared | lambda < 100 | 6.1e-15 (29); 1 threw | 2.9e-16 (3) | 3.2e-30 (23286) | 7.0e-34 (7) |
|  | 100 to 500 | 2.0e-15 (15) | 1.6e-16 (1) | 8.1e-33 (77) | 6.6e-34 (3) |
|  | 500 to 2,000 | 2.7e-15 (12) | 2.4e-16 (2) | 9.8e-33 (49) | 3.1e-34 (2) |
|  | 2,000 to 5,000 | 5.5e-15 (29) | 1.9e-16 (1) | 1.2e-32 (107) | 4.1e-34 (4) |
|  | 5,000 and above | 2.4e-15 (21) | 8.1e-17 (1) | 1.5e-32 (35) | 6.5e-34 (2) |
| t | abs delta < 5 | 4.7e-14 (339); 9 threw | 3.9e-16 (3) | 9.1e-32 (313) | 5.5e-34 (5) |
|  | 5 to 15 | 3.2e-15 (27) | 2.3e-16 (1) | 3.2e-32 (220) | 3.5e-34 (3) |
|  | 15 to 30 | 3.5e-14 (220) | 2.1e-16 (2) | 1.8e-30 (5595) | 1.0e-33 (3) |
|  | 30 to 45 | 1.2e-14 (77) | 1.7e-16 (1) | 5.8e-33 (26) | 3.6e-34 (2) |
|  | 45 and above | 5.4e-14 (405) | 3.0e-16 (2) | 6.4e-31 (4367) | 8.8e-34 (3) |

Before, in `Double`: the chi-squared threw at a non-centrality of 5e-324, whose half is zero, and the t threw at all nine cases with a non-centrality of 1e-200, where `delta² / 2` underflows to zero (the weight at the mode was `exp(0 · ln 0)`); both now answer, within 3 units. The worst decimal cases before were far tails: 23,286 units at `(3000, 20000, 50)`, a result of 7e-4560, and 5,595 at `(20, 1, 20)`, one degree of freedom.

**The alternating region is not fixed.** For `t < 0 < delta` the upper-tail series alternates and a small result is a difference of nearly equal sums. The walk's own arithmetic no longer loses anything there (it is in two words), but the two weights at the mode are each rounded on their own in one word, and the cancellation multiplies that: `(-0.00001, 3, 2)`, where the terms cancel by a factor of 22, measured 23 units in `RealDecimal128` on both platforms, and 31 units (macOS) and 1 (Linux) in `Double`, the difference being the last bit of the platforms' elementary functions in those two weights. Both fixtures hold these cases to absolute error (`scale` of 1; three such cases in the new one). Making the region relatively accurate needs the two weights to share their rounding, or a second word of each.

**The seeded sweeps, rerun** (`sweep_decimal_distributions.py --only nonCentralChi2,nonCentralT`, seed 20261212, on Linux, with the release binaries of both trees; the section above had not rerun them). Worst units in the last place per region, before and after:

| | region (100 draws each) | decimal before | decimal after | `Double` before | `Double` after |
|---|---|---|---|---|---|
| chi-squared | lambda in [0.1, 100), df 1 to 50, `x` within 3 sd of the mean | 110 | 7.2 | 19 | 2.7 |
| | lambda in [100, 1000), df 1 to 100, ±4 sd | 127 | 6.5 | 41 | 2.1 |
| | lambda in [1000, 10000), df 1 to 100, ±4 sd | 515 | 6.5 | 74 | 2.4 |
| | left tail: lambda in [1, 200), df 1 to 30, `x` = 0.02 to 0.3 of the mean | 72 | 5.5 | 27 | 2.4 |
| | right tail: lambda in [1, 200), df 1 to 30, `x` = 2 to 6 means | 1,648 | 6.0 | 26 | 1.8 |
| | df in [200, 2000), lambda in [1, 500), ±4 sd | 2,463 | 8.6 | 34 | 2.5 |
| t | large delta in [10, 40), df 5 to 100, `t` = 0.5 to 1.5 delta | 1,031 | 9.1 | 216 | 2.0 |
| | left tail, same sign: delta in [-5, 0), df 2 to 100, `t` in [-12, -2) | 84 | 6.0 | 188 | 1.9 |

The t's other five regions contain draws from the alternating region, whose relative error is the cancellation's and is no measure of the function; their worst **absolute** error:

| | region (100 draws each) | decimal before | decimal after | `Double` before | `Double` after |
|---|---|---|---|---|---|
| t | df 1 to 30, delta in [-3, 3), `t` in [-8, 8) | 7.5e-33 | 6.5e-34 | 3.6e-15 | 3.6e-16 |
| | df 30 to 200, delta in [-10, 10), `t` in [-12, 12) | 3.6e-32 | 7.8e-34 | 1.2e-14 | 2.1e-16 |
| | df 201 to 2000, delta in [-10, 10), `t` in [-12, 12) | 2.0e-31 | 8.6e-34 | 8.0e-15 | 2.6e-16 |
| | left tail, opposite sign: delta in [0.5, 5), df 2 to 100, `t` in [-8, -1) | 2.7e-32 | 3.8e-34 | 3.3e-15 | 2.0e-16 |
| | df 2000 to 20000, delta in [-5, 5), `t` in [-8, 8) | 2.5e-31 | 7.1e-34 | 3.5e-14 | 2.0e-16 |

So the statement that the alternating region keeps its absolute accuracy "at the precision of the type" was not true of the decimal type before (2.5e-31 is 250 times its `ulpOfOne`) and is now (under one). No case failed, underflowed or lacked an oracle in any of the four runs.

**Cost.** The two-word walk does about ten times the arithmetic of a one-word walk (Dekker's exact product alone is 17 operations of the type). `decimal-sweep bench --only nonCentralChi2,nonCentralT` (release, Linux x86_64, minimum of 7, ns per call, at the benchmark's ordinary arguments: lambda 1 to 40 and 10 degrees of freedom; delta 0 to 3 and 20 degrees of freedom):

| | `Double` before | `Double` after, not specialized | `Double` after | decimal before | decimal after |
|---|---|---|---|---|---|
| `nonCentralChiSquaredCDF`, 10 degrees of freedom | 15,518 | 120,811 | 3,611 | 84,438 | 407,780 |
| `nonCentralTCDF`, 20 degrees of freedom | 98,189 | 270,537 | 7,917 | 294,344 | 990,604 |

The middle column is the two-word walk before both public functions were given `@_specialize(exported: true, where T == Double)`, as the grouped-ranking code has: unspecialized, every operation of a generic `T` is a call through a witness table, and ten times the operations is most of ten times the time. Specialized, `Double` is faster than it was before the change; `RealDecimal128` lives in another module and cannot be named here, so it pays the whole cost, 4.8 and 3.4 times. The specialized and the generic code return the same bits: `decimal-sweep sweep` on 400 seeded draws of each function in each type, debug binary against release, no line differs. In a debug build (what the test suite runs) the two fixtures together took 37 seconds before and 144 after on Linux, one evaluation of every case in both types. The incomplete gamma's two-word series or continued fraction at the top of the chi-squared's window takes a number of terms that grows with the square root of the degrees of freedom, each about thirty times the one-word term's cost.

**Not done.**

- **The central incomplete gamma and beta below the saddle-point threshold in `RealDecimal128` are as wrong as (c) and (d) measured them** (hundreds to thousands of units at shapes in the hundreds), and that reaches every caller that is not one of these two mixtures: the central chi-squared, gamma, beta, t and F cdfs and their quantiles. The prefactor `exp(a ln x - x - lnΓ(a))` and its beta analogue are the cause. The step-term forms used here would replace them, but they change the last digits of every such result in both types (a shape from 3 to 32 in `Double` as well), so that is a change with its own fold tables and ceilings, not a rider on this one.
- **The non-central F** still walks in one word with `x` in one word in its recurrence (3.6e-14 in `Double` and 5.8e-31 in decimal on its own fixture, by its own documentation; not re-measured here).
- The alternating region, above.
- 87 units of the old code's error at `(-90, 300, -60)` were not attributed; the case is now within one unit.
- Terms within 2^60 of the smallest normal number are still formed in one word from a logarithm (the walk re-forms them at every step until they rise above that floor), so a result that small has the error of its own logarithm times `ε`; the fixtures stop at 1e-290 in `Double`.
- Shapes of 2^41 or more (degrees of freedom above 4e12) take the one-word forms throughout; not measured.

### The incomplete gamma and beta, the non-central F and the non-central t's left tail (2026-12-24 and 2026-12-25, `agent/noncentral-residuals`)

Measured on arm64 macOS only; the Linux host was down for both days, so nothing in this section is confirmed on Linux.

**What changed.** The prefactor of both incomplete functions is their recurrence's step term, formed without the exponential of a
large number (`incompleteFunctionStepTerms.swift`); the series and continued fractions are two-word, with their tails and inner
levels in one word only under bounds proved in the doc comments of `incompleteGammaOverStepTerm`, `gammaContinuedFractionMixed`
and `continuedFractionBetaMixed`; the non-central F walks in two words; and the non-central t for `t < 0 < delta` is an integral
of positive numbers (`nonCentralTLeftTail.swift`) where the alternating series lost digits to its own cancellation.

**Accuracy, `RealDecimal128`, worst distance from mpmath in units in the last place.**

| Fixture (cases) | Before | After |
|---|---|---|
| `centralIncomplete.json` (1,155): `P`, `Q`, incomplete beta | 60,767, 21,922, 61,877 | 0.5, 0.5, 1.0 |
| `nonCentralFWalk.json` (285) | 9,908 | 1.7 |
| `nonCentralChi2TLarge.json`, `nonCentralChi2TResiduals.json`: chi-squared, t | 9.7, 10.6 | 1.0, 2.2 |
| `nonCentralTLeftTail.json` (175, deep tail) | relative error up to 1e283 | 1.6 |
| `nonCentralTLeftTailOrdinary.json` (600) | up to 187,944 (the series, by its cancellation) | 2.9 |
| `nonCentralTSeriesOrdinary.json` (600, the series where nothing cancels) | not measured before | 8.7 |
| `nonCentralHugeDF.json` (48): t, F | wrong in the first digit at 1e15 degrees of freedom | 1.1, 0.8 |
| `nonCentralNearUnderflow.json` (38): chi-squared, t, F | three threw; t without bound; F 4,103 | 0.4, 1.7, 0.5 |
| the 6,120 inverses behind `HoistedConstantBitIdentityTests`' decimal folds | not measured before | every one within `4 + 4 |P / (x P')|` units; 39.8 at worst, where the distribution is flat |

Two things the fixtures did not show and a checker did. `centralIncomplete.json` has shapes that are all whole sixteenths. At drawn
shapes (`hoistedConstantDraws.json`) a complement, `Q = 1 - P` or the incomplete beta's `1 - I`, was up to 21.6 and 33.7 units
off in `Double` on 2026-12-24, because a fractional power, the series' divisors, Stirling's remainder and the subtraction itself
were one word; all four are two words now (`Scripts/reference-fixtures/check_rerecorded_values.py`, which compares every value
behind a recorded fold or pinned row with mpmath). And the series of the non-central t where nothing cancels is 8.7 units off at
a small non-centrality and 1,000 degrees of freedom, which is not yet traced.

**Cost, `RealDecimal128`, release, ns per call (old tree to `f2ef926d`, load average 21 to 30).** `incompleteBeta` 25,041 to
346,182; `incompleteGamma` 14,643 to 253,978; `inverseBeta` 236,155 to 3,009,431; `inverseGamma` 129,773 to 1,576,204;
`nonCentralChiSquaredCDF` 444,967 to 688,203; `nonCentralTCDF` 1,414,214 to 1,069,713 for `t` from 0 to 5, 1,010,524 to 2,611,767
for `t` from -3 to 0 and 1,515,618 to 15,017,049 for `t` from -30 to -5. The incomplete functions and their inverses are 12 to 17
times slower. What that is made of, from a profile of the decimal inverse gamma: two-word arithmetic in the expansions and the
step term, and Swift's generic-metadata lookups in code that cannot be specialized inside this package for a type defined
downstream of it. `HoistedConstantBitIdentityTests`' decimal fold (6,120 inverses) takes 1,058 seconds alone in a debug build.

**The discrete probabilities (2026-12-25).** Measured against mpmath on six new fixtures (`discrete<Family>.json`, 1,185 cases,
`DiscreteProbabilityFixtureTests`); eight of eleven functions were the exponential of log factorials or a one-word sum of such
terms. Worst relative error in `RealDecimal128`, before to after: `binomialPMF` 7.2e-29 to 2.6e-34; `poisson` 7.2e-29,
`poissonCDF` 4.2e-31 and `poissonSurvival` 3.2e-30 to 0 (every case the reference's own 34 digits); `hypergeometric` 8.0e-28 to
0 and its distribution function 7.0e-30 to 2.9e-34; `DistributionGeometric.pmf` 4.9e-31 to 0;
`DistributionNegativeBinomial.pmf` 3.7e-28 to 9.7e-34. Past 2^52 trials or counts the logarithm forms remain and are not
measured.

**The decimal fold in debug and in release.** The 6,120 inverses of `HoistedConstantBitIdentityTests` take 1,058 seconds alone in
a debug build (1,102 under load: the beta inverse 576, the two gamma inverses 210 and 198, the 120 large-shape rows 119) and
19.7 seconds under `swift test -c release -Xswiftc -enable-testing`, with the same six folds. The solves are all distinct and
the hashing is under a millisecond. A profile of the release build puts 47 to 58% of the time in the decimal arithmetic itself
and 25 to 37% in what specializing the call tree for the type could remove, so making that tree `@inlinable` (55 functions, 17
other declarations, 11 of them private today) is worth at most about 1.3 to 1.6 times, and nothing in a debug build.

**Open.** The decimal cost above, and with it the decimal fold's place in a 30-minute CI job; the series' 8.7 units; the
non-central chi-squared near its centre above about 3e12 degrees of freedom, which spends its whole budget before refusing;
`DistributionNegativeBinomial.pmf`, up to 12.9 units off in `Double` (found by the checker; it does not go through the functions
changed here and was not changed); and every Linux measurement.
