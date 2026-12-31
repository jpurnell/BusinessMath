# How `Double` money results would move under stable forms and recurrences (2026-12-31)

Measurement for `project/plans/proposals/MoneyRecurrencesAndCaching.md`. **No library code was run or changed.** The
library's `Double` code at `db3b76c5` was transcribed into Python (IEEE binary64 floats) and checked against the
library's own recorded `Double` results before any variant was trusted.

## Inputs

The committed large-notional stress inputs, `../2026-12-29_decimal_measure/inputs/stress-20261231.tsv.gz` (drawn by
`MoneyStress` from SwiftDeterminism, seed 20261231; see `../2026-12-29_decimal_measure/STRESS.md`): 7,000 rows each of
`payment`, `interestPayment` and `npv` (notionals 1e6 to 1e30, per-period rates 1e-7 to 0.3, terms 12 to 1,200; npv
with 5, 10, 20 or 60 flows). Each row carries the exact decimal inputs and the library's `Double` result, computed on
Starscream (Linux, glibc).

## Method (`double_variants.py`; Python computes, draws nothing)

- `today`: a transcription of `Payment.swift:95-99`, `:241-261` and `NPV.swift:86-90` with the power from `**`.
- `stable`: `payment = pv·r·exp(L)/expm1(L)`, `L = n·log1p(r)`; interest `= r·pv·exp((k−1)ℓ)·expm1((n−k+1)ℓ)/expm1(nℓ)`.
- `horner` (npv): Horner's rule in `v = 1/(1 + r)`. `recurrence` (npv): `d_t = d_{t−1}·(1 + r)`, term `flow/d_t`.
- Exact value: mpmath 1.4.1, 120 digits, from the decimal inputs. Error in units in the last place **of the exact
  value**, `2^(⌊log2|exact|⌋ − 52)`. (STRESS.md measures in units of the result's own last place, so its figures for a
  result far from the exact value differ from these; the variants are compared on one definition here.)
- Run on the Mac: Python 3 in `~/agent-work/venv`, the host's libm for `**`, `log1p`, `expm1`, `exp`. 4.2 s, exit 0.

## Is the transcription the library? (MEASURED)

Bits of `today` equal to the library's recorded Linux `Double` result: **payment 6,998 of 7,000; interestPayment 6,992
of 7,000; npv 7,000 of 7,000.** The 2 and 8 differences are consistent with macOS libm `pow` differing from glibc's in
the last bit (not investigated). So `today` is the library's algorithm, and differences between variants below are
differences of algorithm, up to the libm caveat.

## Results (MEASURED; `summary.csv`, per-row data in `rows.csv.gz`)

| function | variant | max ulps | mean ulps | over 1 ulp | bits equal to today |
|---|---|---|---|---|---|
| payment | today | 6.574e6 | 1.379e5 | 5,342 | 7,000 |
| payment | stable | **3.391** | 0.598 | 1,344 | **1,271** (5,729 change) |
| interestPayment | today | 2.791e136 | 3.993e132 | 6,442 | 7,000 |
| interestPayment | stable | **288.9** | 4.30 | 3,073 | **281** (6,719 change) |
| npv | today | 91.1 | 1.548 | 2,903 | 7,000 |
| npv | horner | 89.1 | 0.992 | 1,084 | **2,416** (4,584 change) |
| npv | recurrence | 92.1 | 1.554 | 2,915 | **6,549** (451 change) |

Case by case against `today` (MEASURED, same rows):

- payment `stable` is worse than `today` in 241 of 7,000 cases, by at most 1.49 ulps.
- interestPayment `stable` is worse in 408 cases; in 9 by more than 50 ulps (largest 235 ulps, where `today` happened to
  be exact). The remaining error of `stable` is the amplification of `log1p`'s last-bit error by `L` (up to a few
  hundred at `n = 1,200, r = 0.3`) and of the `Double` input rounding of `r`, which `today` suffers in the same way
  through `1 + r`.
- npv `horner` is worse in 716 cases by at most 40 ulps; `recurrence` is worse in 243 by at most 9 ulps.

## What this does not establish

- Horizons beyond 60 flows for npv. A recurrence's error grows with the number of periods; 360 periods were not
  measured here.
- The arm64 and glibc libms: run on macOS only. The agreement check above bounds how far that matters for `today`.
- `bondPrice`, `cumulativeInterest`, `mirr`: not transcribed.
- Whether a two-word `ℓ = log1p(r)` would remove `stable`'s residual hundreds of ulps in `interestPayment`. It is the
  obvious next measurement.
