# Money core roadmap: how the five proposals fit together

**Status:** proposal, 2026-12-31. Documents only. Branch `agent/design-money`.

The five proposals:

| # | file | one line |
|---|---|---|
| 1 | `ClosedFormMoneyCore.md` | decimal money functions as one stable `Float192` expression with one Ziv rounding; a stable 100-digit reference behind it |
| 2 | `ExactAccumulators.md` | `ExactSum<T>`: exact until one rounding, order- and partition-independent |
| 3 | `ScaledIntegerMoney.md` | `FixedMoney` (Int128 minor units), explicit rounding rules, a `Settlement` namespace, a ledger schedule |
| 4 | `MoneyRecurrencesAndCaching.md` | bit-identical hoisting and caching; a schedule API; the policy for changes that move `Double` bits |
| 5 | `TradingAndSettlementModes.md` | the boundary between `Double` and decimal; reconciliation with measured tolerances |

Every number is **MEASURED** (file cited) or **ESTIMATE** (basis stated).

---

## 1. What the evidence says, in four lines

1. **The largest money defect is the formulas, in both types** (MEASURED, `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/STRESS.md`):
   payment up to 2.0e6 ulps in decimal and 6.6e6 in `Double` when `r·n` is small; the interest/principal balance loses
   every digit at large growth. Stable `expm1`/`log1p` forms fix it: in `Double` payment goes to 3.39 ulps and interest
   to 289 (MEASURED, `…/2026-12-31_money_recurrences/README.md`, Python transcription validated bit for bit against the
   library's recorded results).
2. **Decimal money is slow for two reasons** (MEASURED, `…/2026-12-29_decimal_measure/README.md` Q2, Q5): two-word
   Decimal128 arithmetic (payment 182x `Double`) and per-period recomputation (a 360-period schedule 4.44 ms).
3. **A seam across the module boundary is feasible and costs tens of ns** (MEASURED on stand-in types,
   `…/2026-12-31_money_seam/README.md`: about 80 ns per call when the kernel is taken, unspecialized). RealDecimal128's own
   figure is not measured.
4. **For decimal totals at cent resolution, summation is already nearly exact** (MEASURED, STRESS.md portfolio: the
   in-type sum added 2.9e-18 cents); `Double` added 0.885 cents over 10,000 payments. Exact accumulation is a
   determinism feature for decimal and an accuracy feature for `Double`.

## 2. Dependencies

```
                 ┌─────────────────────────────┐
                 │ BusinessMathKernels module   │  (new; seam protocol, ExactSum, FixedMoney core)
                 └──────────────┬──────────────┘
          ┌─────────────────────┼───────────────────────┬──────────────────┐
          ▼                     ▼                       ▼                  ▼
  1. closed-form core     2. ExactSum              3a. FixedMoney      (4A needs nothing)
  (kernels + reference)   (independent)            integer core
          │                                             │
          ├──────────────► 3b. Settlement namespace ◄────┘   (rounded kernels: roundedAtExponent)
          │
          ├─ identities checked ─► 4C. Double stable forms (branch off main; owner policy C1/C2/C3)
          │                              │
          └───────────────┬──────────────┘
                          ▼
                5. reconciliation (needs 1 for the certified value, 4C for defensible tolerances,
                                   3b for the settlement entry points; 2 for the `total` class)
```

| item | depends on | blocks |
|---|---|---|
| 4A: hoist `DoubleWordArithmetic`, gamma shape at `init` | nothing | nothing (bit-identical) |
| `BusinessMathKernels` module | owner decision on the seam (S1 or S2) | 1, 2, 3, 5 |
| exact-rational check of the stable identities (balance, cumulative principal) | nothing | 1, 4C |
| 1: closed-form core | module; derivation document reviewed | 3b, 5 |
| 2: `ExactSum` | module (placement only) | 5's `total` class |
| 3a: `FixedMoney` integer core | module; `Int128` availability decision | 3b |
| 3b: `Settlement` namespace | 1 (rounded kernels) and 3a | 5's entry points |
| 4C: `Double` stable forms | the identity check; owner policy | 5's defensible tolerances for payment and balance |
| 5: reconciliation | 1, 3b, 4C (and 2) | nothing |
| pending: correctly rounded `pow` (another agent; evidence folder not yet named) | nothing here | nothing here: `bondPrice`'s kernel takes its fractional power from `log1p` and `exp`, not from `pow` |

## 3. Recommended order

1. **Now, no owner decision needed:**
   - 4A, the bit-identical refactors, on their own branch, proved by the bit sweeps.
   - The exact-rational check of the two stable identities (`ClosedFormMoneyCore.md` 6.3) in Python `fractions`,
     committed as evidence.
   - Two small measurements: RealDecimal128's real seam cost on Starscream (a build of the package, load ≤ 2), and a
     two-word `ℓ` variant for `Double` interest in the existing Python transcription.
2. **After the owner's seam decision:** the `BusinessMathKernels` module (protocol only), then proposal 1 in the order
   payment / pv / fv / annuities, then the balance family, then `npv`, then `bondPrice`. Each step: derivation document,
   review, kernel, reference, audit table, gates. `irr` as a certified root later (phase 2 of 1).
3. **After the owner's `Double` policy (C3 recommended):** 4C on a branch from `main`, in parallel with step 2 (it touches
   the generic code, not the kernels).
4. **Any time after the module exists, in parallel:** 2 (`ExactSum`) and 3a (`FixedMoney` integer core). Both additive.
5. **After 1 and 3a:** 3b (`Settlement`, rounded kernels, ledger schedule).
6. **Last:** 5 (reconciliation), when the tolerances can be fitted on the stable forms.

Rationale: 4A and the identity check are cheap, certain, and de-risk everything after them. Proposal 1 is the largest
gain in both correctness and speed for decimal and is what the 3.0.0 gate ("waits for speed", owner 2026-12-21) is
about. 4C fixes the same defect for `Double` and is the owner's call on bit changes. 2 and 3 are additive and can wait.
5 is only meaningful once there is something defensible to reconcile against.

## 4. What each needs from the owner

| proposal | decision needed | recommended |
|---|---|---|
| 1 | fallback is a stable 100-digit reference, not today's two-word path (today's path is the defect) | yes |
| 1 | seam S1 (run-time lookup, new tiny module) or S2 (plus constrained overloads) | S1; S2 only if measured seam cost > 15% of the kernel |
| 1 | `principalPayment` own kernel or difference of certified parts | own kernel (cancellation late in a loan) |
| 1 | `npv` in decimal becomes the correctly rounded exact sum, not a sum of rounded terms | yes |
| 1, 4 | `periods <= 0` returning 0 in `payment`/`interestPayment`: keep, or fail-silent fix | raise separately |
| 2 | `Double` accumulator placement; decimal window cap; overflowing `Double` products | `BusinessMathKernels`; cap with refusal; refuse |
| 2 | correct `kahanSum`'s overflow claim now | yes (one Swift test first) |
| 3 | `Int128` with OS-15 availability, or a private 128-bit pair | `Int128` with availability (settlement already needs OS 26 for decimal) |
| 3 | rounding rule per call or per `Ledger` | per call first |
| 3 | exact ties at the minor unit: exact rational check or accept the 100-digit verdict | exact check |
| 4 | `Double` policy C1 / C2 / C3 | C3: fix accuracy defects in place, never trade `Double` accuracy for speed |
| 4 | wait for two-word `ℓ` before 4C, or ship the plain stable forms | measure first (small) |
| 5 | enforcement by types only, or also a quality-gate rule | types first |
| 5 | wait for 4C before shipping reconciliation | yes |
| all | which of these are 3.0.0 work and which 3.1 | 4A and 1 for 3.0.0 (decimal speed and correctness are the gate); 2, 3, 5 additive, 3.1; 4C as the owner rules on `Double` changes |

## 5. Estimated gains (summary; all ESTIMATE, bases in each proposal)

| target | today (MEASURED) | after | from |
|---|---|---|---|
| decimal `payment` | 2,464 ns | 0.55 to 0.75 µs, correctly rounded | 1 |
| decimal `npv`, 20 flows | 22.4 µs | 0.8 to 1.5 µs, correctly rounded | 1 |
| decimal `bondPrice` | 36.25 µs | 0.8 to 1.2 µs, correctly rounded | 1 |
| decimal `cumulativeInterest`, one range | about 206 µs | about 1 µs | 1 |
| decimal 360-period schedule | 4.44 ms (user loop) | 0.1 to 0.2 ms (schedule API) | 4 (with 1's kernels) |
| `Double` 360-period schedule | 68.5 µs (user loop) | 6 to 11 µs | 4 |
| decimal repeated-shape `P(a, x)` | 173 µs | about 3.4x less | 4A |
| `Double` payment worst error | 6.574e6 ulps | 3.391 ulps (MEASURED in transcription) | 4C |
| `Double` portfolio total error from summation | 0.885 cents per 10,000 (MEASURED) | at most half an ulp of the total | 2 |

## 6. Risk table

| risk | proposals | likelihood | effect | mitigation |
|---|---|---|---|---|
| A derived bound is wrong | 1, 3b | low with review | a certified wrong last digit | ratio gate, forced-fallback check, bound-tightening mutant, independent review (as trig and gamma had) |
| The stable identities are mis-derived | 1, 4C | low | every balance figure wrong | exact-rational check before any code; asymmetric fixtures |
| Seam cost on `RealDecimal128` too high | 1 | medium | halves payment's gain | measure first; S2 for three functions |
| Owner keeps `Double` unchanged (C1) | 4, 5 | open | `Double` keeps million-ulp payments; reconciliation has no defensible bar for payment and balance | documented plainly; decimal still fixed |
| `Double` bit churn breaks downstream snapshots | 4C | high if C3 | user test failures | change table, CHANGELOG with shares and direction |
| Excel parity tests fail where Excel cancels | 4C | medium | apparent regressions | each case documented against the exact value |
| Encoding (cohort) changes on exact decimal results | 1 | medium | printed output changes | exact-first rule; bit-pattern test |
| DecimalAnnex API changes before 1.0 | 1, 2, 3 | medium | breakage in conversion code | one place each (`ZivRounding.parts`) |
| Work overlaps the parallel `pow` agent | 1 | low | duplicated effort | `bondPrice` kernel does not use `pow`; no change to `pow` here |
| Estimates wrong by 2x | all | medium | smaller gains | every estimate states its basis; first kernel (payment) replaces them with measurements |
| Scope creep into `Double`-only types | 4, 5 | medium | delay | listed as out of scope; separate decision |

## 7. Honest uncertainty

- Every speed figure for a component that does not exist is an ESTIMATE built from measured unit costs; the
  reconstruction in the cost study explained 58% to 88% of measured time for existing functions
  (`…/2026-12-29_decimal_measure/README.md`, Q2, column "recon."), so unseen overhead of that order should be expected.
- The `Double` measurements are from a Python transcription on macOS libm. It matched the library's recorded Linux
  results in 20,990 of 21,000 cases; the 10 that differ are consistent with libm differences, not investigated.
- The seam cost is from stand-in types.
- The tolerances of proposal 5 are a method, not numbers, except for the root class.
- Nothing here was reviewed by a second agent or the owner. The derivations in proposal 1 are outlines; the error
  constants marked ESTIMATE are arithmetic on the published kernel bounds and must be re-derived and reviewed before any
  kernel is trusted.
