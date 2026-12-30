# Wide without per-operation allocation: design note (step 4, 2026-12-29)

**Goal.** Make `Wide`'s arithmetic, the reference and fallback path of every decimal special function, cheaper.
Its results must stay **bit-identical** to `2d4c4792`: the same `negative`, the same `Natural` limbs and the same
`exponent` for every operation.

## Where the time goes today (measured in step 0, `raw/itime-3,4.csv`)

| operation | ns | allocations, counted from the code |
|---|---|---|
| `Wide *` | 297 | 4 |
| `Wide.divided(bySmall:)` | 248 | 3 |
| `Wide +` | 60 | 3 to 4 |

The four allocations in `Wide *`:

1. `Natural.multiplied(by:)` builds a `[UInt64]`.
2. It maps that to `[UInt32]`.
3. `rounded()` builds `Array(limbs[whole...])` in `shiftedRight`.
4. `rounded()` builds the quotient array in `divided(bySmall:)`.

The three to four in `Wide +`: each `shiftedLeft` builds a scaled array and a concatenation, and then come the
sum and `rounded()`.

## Representation

`Natural` keeps its `[UInt32]` limbs (base 10^9, least significant first, trimmed), and its API is unchanged. One
operation family at a time, the `Wide` operation is rewritten to do all its intermediate work in a fixed-size
`InlineArray` on the stack. The result's array is built once, so each operation allocates once instead of three to
five times. The last allocation, the result's own array, would take a change of `Natural`'s storage. That is a later
family, and only if the measured gain of the first ones justifies it.

**Bounds.** A rounded `Wide` has at most 100 digits, which is 12 limbs. The constants (`WideConstants`, about 110
digits) have 13. A fused operation takes its fast path only when its operands fit the scratch:

| operation | scratch | condition |
|---|---|---|
| `*` | `InlineArray<36, UInt64>` | `x.count + y.count ≤ 36` |
| `+` | `InlineArray<40, UInt32>` per aligned operand | the aligned length fits |

Anything larger, such as `reduceModuloHalfPi`'s product with up to 767 limbs of 2/π (which calls `Natural` directly
in any case), takes **the old code, unchanged, which stays in the file as the fallback**. The capacity check is a
plain comparison of limb counts, decided before any arithmetic.

## Why each fused result equals the old one

`Wide`'s arithmetic is integer arithmetic on `Natural`, and `Natural`'s representation is canonical: trimmed, with
no zero top limb. Two `Natural` values are equal as integers if and only if their limb arrays are equal. So it is
enough to show that each fused operation computes **the same integers**:

- **`*`.** The magnitude is `P = x·y`, exactly. The fused code uses the old schoolbook loop verbatim, with the same
  carry propagation, into a scratch of `UInt64` limbs, each below `10^9` at the end. Then `rounded()` gives
  `⌊P / 10^drop⌋` with `drop = digits(P) − 100` when `digits(P) > 100`: the whole limbs dropped, and a division of
  the rest by `10^(drop mod 9)`, high limb first. The fused code does the same floor division in place. The exponent
  is `a.exponent + b.exponent + drop`, and `Wide(negative:magnitude:exponent:)` normalises the sign of zero, as
  before.
- **`+` and `−`.** The two early returns are kept exactly: a zero operand, and an operand more than 102 digits below
  the other. Each magnitude is then scaled to the common exponent `low` (`× 10^(exponent − low)`). They are added, or
  compared and subtracted, and `rounded()` is applied. All of these are the same integer functions, so the fused code
  computes the same integers.

These are arguments that the integers are equal. The **checks** are separate:

1. **A frozen legacy copy.** `Tests/BusinessMathTests/Support/LegacyWide.swift` holds a verbatim copy of `Natural`
   and `Wide` as they are at `2d4c4792`, with the types renamed. The differential test compares, field for field, the
   new operation against the legacy one.
2. **Operands.** The test uses drawn operands (SwiftDeterminism, counts set by an environment variable: 200,000 per
   family in the suite, millions on Starscream) and every edge class:
   - limbs of 999,999,999 (carries across every limb), zero and one;
   - the maximal limb counts at the capacity edge, and one past it (the fallback);
   - operands of different lengths;
   - exact powers of ten;
   - operands with few digits (the short-coefficient cases);
   - exponent gaps of 100 to 104, either side of the early return.
3. **Mutants.** For each family, a copy of the tree with a single fault in the fused code shows that the test fails.
4. **The functions.** Every function that depends on `Wide` is compared bit for bit with `2d4c4792`: the references
   of the ten fast paths, and the public functions on drawn and constructed arguments.
5. **Speed.** ns per operation and per function, before and after, alternated, on Starscream at load ≤ 2.

## Families, in order

1. `Wide *` (fused product and rounding).
2. `Wide +` and `−` (fused alignment, sum or difference, and rounding).
3. If 1 and 2 pay: `divided(bySmall:)`, then `reciprocal` and `squareRoot` (made of 1 to 3), then perhaps
   `Natural`'s storage.

This round stops after families 1 and 2, as instructed.
