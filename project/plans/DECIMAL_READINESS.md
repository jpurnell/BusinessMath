# Decimal readiness: switching number types without refactoring

**Status:** in force · **Written:** 2026-12-07 · **Owner:** BusinessMath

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
