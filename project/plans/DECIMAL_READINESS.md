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
| `exp`, `exp10`, `sinh`, `cosh` | 0.500001, 0.500023, 0.499973, 0.499977 |
| `log`, `log(onePlus:)`, `log2` | 0.63, 0.84, 0.74 |
| `log10` | 0.999 |
| whole-number `pow`, `pow`, `root`, `tanh` | 1.33, 1.51, 1.52, 1.51 |
| `acosh`, `atanh`, `asinh` | 3.04, 3.49, 4.54 |
| `expMinusOne` | 0.499999: correctly rounded in every argument sampled (was 4.43 before 2026-12-09, see below) |
| `erf`, `erfc`, `gamma`, `logGamma` | 0.499995, 0.499944, 0.499921, 0.499984: correctly rounded in every argument sampled (see below) |
| `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2` | 10^17 to 10^18: computed in `Double` |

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

Twenty of the twenty-seven functions are now computed in decimal and seven (the trigonometric ones) are still
in `Double`. The four above were done next because the normal, t, chi-squared and beta families are built on them.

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
so ceilings of 0). Nothing public changed: `sin` and `cos` are still `Double`. This is the groundwork for moving them.

### What is not done

- **The seven trigonometric functions are still `Double`-routed.** A result from them is converted with
  `Decimal128(shortest:)`, so it prints at most 17 digits and cannot be mistaken for a 34-digit value by reading
  it. It can still be mistaken by using it. `sin` and `cos` are the next candidates: `Fixed38` now has the series
  and `DecimalMath.sinPi` the exact reduction.
- **Those functions also have `Double`'s range.** For the trigonometric functions that matters little. (`erf`,
  `erfc`, `gamma` and `logGamma` had the same defect and no longer do.)
- **Not all correctly rounded.** IEEE 754 recommends correct rounding. `erf`, `erfc`, `gamma` and `logGamma` were
  correctly rounded in every sampled argument (a sample is not a proof); the sixteen older functions are within
  1 to 5 units in the last place. IEEEDecimal's requirement of full conformance is not met by this module.
- **Accuracy elsewhere in the package** (statistics, simulation, optimisation, solvers other than `irr`) is
  unmeasured in decimal.

