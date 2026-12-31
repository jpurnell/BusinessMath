#!/usr/bin/env python3
"""Apply one batch of deliberate faults to the library (mutation proof for TVMConditioningTests).

    python3 mutate.py BATCH        (run from the repository root; restore with `git checkout -- Sources`)

Each fault restores, in one place, the form the 2026-12-31 change replaced. The batches group faults that
reach disjoint tests, so one build shows which test each fault kills.
"""
import sys
from pathlib import Path

TVM = Path("Sources/BusinessMath/Time Series/TVM")
STO = Path("Sources/BusinessMath/Stochastic")


def edit(path, old, new, count=1):
    p = Path(path)
    s = p.read_text()
    if s.count(old) != count:
        raise SystemExit(f"{path}: expected {count} occurrence(s) of {old[:60]!r}, found {s.count(old)}")
    p.write_text(s.replace(old, new))


BATCHES = {
    # payment by the textbook formula; x^(1/n) − 1 by pow − 1; PDURATION by log(1 + r); credit by 1 − exp.
    "A": [
        (TVM / "Payment.swift", "\tlet ordinary: T = annuity.payment\n",
         "\tlet ordinary: T = textbookPayment(presentValue: presentValue, rate: rate, periods: periods, futureValue: futureValue, type: .ordinary)\n"),
        (TVM / "Compounding.swift", "\tguard root > half, root < T(2) else { return root - T(1) }",
         "\tguard root > half, root < T(2), half < T.zero else { return root - T(1) }"),
        (TVM / "SolvingTheAnnuity.swift", "\treturn T.log(ratio) / logGrowth", "\treturn T.log(ratio) / T.log(T(1) + rate) + logGrowth * T.zero"),
        ("Sources/BusinessMath/Valuation/CreditDerivatives/HazardRateModel.swift",
         "        let exponent: T = -hazardRate * time\n        return -T.expMinusOne(exponent)",
         "        return T(1) - survivalProbability(time: time)"),
        ("Sources/BusinessMath/Valuation/Debt/CreditSpreadModel.swift",
         "        let spread = -T.log(onePlus: -loss) / maturity", "        let spread = -T.log(argument) / maturity + loss * T.zero"),
        ("Sources/BusinessMath/Valuation/Debt/RecoveryModel.swift",
         "        let numerator = -T.expMinusOne(argument)", "        let numerator = T(1) - T.exp(argument)"),
    ],
    # the balance as pv·g_j − PMT·(g_j − 1)/r; (1+r)^m − 1 as power − 1 everywhere; NPER by log of the ratio.
    "B": [
        (TVM / "Compounding.swift", "\t\tlet total: T = principalTerm + balloonTerm\n\t\treturn total / whole",
         "\t\t_ = principalTerm + balloonTerm\n\t\tlet g: T = T.pow(compounding.base, T(j))\n\t\tlet grown: T = presentValue * g\n\t\tlet paid: T = payment * (g - T(1)) / compounding.rate\n\t\treturn grown - paid"),
        (TVM / "Compounding.swift", "\t\tif grown >= T(2) || grown <= half { return grown - T(1) }\n\t\treturn T.expMinusOne(exponent)",
         "\t\t_ = half\n\t\treturn grown - T(1)"),
        (TVM / "SolvingTheAnnuity.swift", "\t\tlogOfGrowth = T.log(onePlus: shift)",
         "\t\tlogOfGrowth = T.log(numerator / denominator) + shift * T.zero"),
    ],
    # the balance fault of batch B alone, so the interest test's failure is attributed to it.
    "G": [
        (TVM / "Compounding.swift", "\t\tlet total: T = principalTerm + balloonTerm\n\t\treturn total / whole",
         "\t\t_ = principalTerm + balloonTerm\n\t\tlet g: T = T.pow(compounding.base, T(j))\n\t\tlet grown: T = presentValue * g\n\t\tlet paid: T = payment * (g - T(1)) / compounding.rate\n\t\treturn grown - paid"),
    ],
    # 2026-12-31, after the review: one fault per gap fixed.
    # NPER: log of G even at or below 1/2 switched off (always log1p of the shift).
    "H": [(TVM / "SolvingTheAnnuity.swift", "\tif growth <= half {", "\tif growth <= half, half < T.zero {")],
    # payment: always F1 (the bullet-loan gate off).
    "I": [(TVM / "Compounding.swift", "\t\tif cancels, costSecond < costFirst {",
           "\t\tif cancels, costSecond < costFirst, costSecond < T.zero {")],
    # balance: always B1 (the early-loan gate off).
    "J": [(TVM / "Compounding.swift", "\t\tif costSecond < costFirst {\n\t\t\tlet paidDown",
           "\t\tif costSecond < costFirst, costSecond < T.zero {\n\t\t\tlet paidDown")],
    # NPER: the overflow of pmt/r not caught.
    "K": [(TVM / "SolvingTheAnnuity.swift", "\tif payment.isFinite, adjustment.isFinite, !paymentValue.isFinite {",
           "\tif payment.isFinite, adjustment.isFinite, !paymentValue.isFinite, rate < T.zero {")],
    # rootMinusOne: the non-finite / negative guard off.
    "L": [(TVM / "Compounding.swift", "\tguard x.isFinite, n.isFinite, x >= T.zero else",
           "\tguard x.isNaN || !x.isNaN else")],
    # the rounding correction of an infinite rate not suppressed.
    "M": [(TVM / "Compounding.swift", "\t\tguard rate.isFinite, base.isFinite else { return T.zero }",
           "\t\tguard rate.isFinite || !rate.isFinite else { return T.zero }")],
    # EFFECT with unlimited compounding not taken as continuous.
    "N": [(Path("Sources/BusinessMath/Valuation/Debt/ExcelBondFunctions.swift"),
           "\tif periodsPerYear.isInfinite { return T.expMinusOne(nominalRate) }",
           "\tif periodsPerYear.isInfinite, nominalRate.isNaN { return T.expMinusOne(nominalRate) }")],
    # the stochastic sites back to 1 − exp / 1 − φ².
    "O": [(STO / "OrnsteinUhlenbeck.swift", "let variancePart = -Double.expMinusOne(-2.0 * speed * dt) / (2.0 * speed)",
           "let variancePart = (1.0 - Double.exp(-2.0 * speed * dt)) / (2.0 * speed)"),
          (STO / "OrnsteinUhlenbeck.swift", "* -Double.expMinusOne(-2.0 * speed * time)",
           "* (1.0 - Double.exp(-2.0 * speed * time))"),
          (STO / "HullWhiteProcess.swift", "let variancePart = -Double.expMinusOne(-2.0 * meanReversionSpeed * dt)",
           "let variancePart = (1.0 - Double.exp(-2.0 * meanReversionSpeed * dt))"),
          (STO / "AutoregressiveOne.swift", "\t\tlet remaining: Double = -Double.expMinusOne(doubled * logMagnitude)",
           "\t\tlet remaining: Double = 1 - Foundation.pow(magnitude * magnitude, dt) + doubled * logMagnitude * 0"),
          (STO / "AutoregressiveOne.swift", "\t\tlet remaining: Double = below * above",
           "\t\tlet remaining: Double = 1 - persistence * persistence + below * above * 0")],
    # rates at or below −100% let into the stable forms (the textbook pin).
    "P": [(TVM / "Compounding.swift", "\t\tguard rate.isFinite, rate > T(-1), rate != T.zero, periods > 0 else { return nil }",
           "\t\tguard rate.isFinite, rate != T.zero, periods > 0 else { return nil }"),
          (TVM / "FutureValue.swift", "\tguard rate.isFinite, rate > T(-1) else {", "\tguard rate.isFinite || rate > T(-1) else {"),
          (TVM / "PresentValue.swift", "\tguard rate.isFinite, rate > T(-1) else {", "\tguard rate.isFinite || rate > T(-1) else {")],
    # a term that does not exist back to 0.
    "Q": [(TVM / "Payment.swift", "\tguard periods > 0 else { return T.nan }", "\tguard periods > 0 else { return T.zero }")],
    # kahanSum's overflow back to NaN.
    "R": [(Path("Sources/BusinessMath/Statistics/Descriptors/KahanSum.swift"), "        guard temp.isFinite else {",
           "        guard temp.isFinite || temp.isNaN || !temp.isNaN else {")],
    # 2026-12-31, after the re-review of ac8b50e6.
    # an empty cumulative range back to NaN.
    "S": [(TVM / "Payment.swift",
           "\tif totalPeriods > 0, startPeriod > 0, endPeriod == startPeriod - 1, endPeriod <= totalPeriods { return T.zero }",
           "\tif totalPeriods > 0, startPeriod > 0, endPeriod == startPeriod - 1, endPeriod < 0 { return T.zero }", 2)],
    # kahanSum's scaled path off (a partial overflow stays infinite).
    "T": [(Path("Sources/BusinessMath/Statistics/Descriptors/KahanSum.swift"),
           "    guard plain.isInfinite, values.allSatisfy({ $0.isFinite }) else { return plain }",
           "    guard plain.isNaN, values.allSatisfy({ $0.isFinite }) else { return plain }")],
    # below −100%, the real-valued power again.
    "U": [(TVM / "Compounding.swift", "\tguard onePlusRate <= T.zero else { return T.pow(onePlusRate, T(n)) }",
           "\tguard onePlusRate.isNaN else { return T.pow(onePlusRate, T(n)) }")],
    # a negative term back to the amount unchanged.
    "V": [(TVM / "FutureValue.swift", "\tguard periods != 0 else { return presentValue }", "\tguard periods > 0 else { return presentValue }"),
          (TVM / "PresentValue.swift", "\tguard periods != 0 else { return futureValue }", "\tguard periods > 0 else { return futureValue }")],
    # principal as payment minus interest.
    "C": [
        (TVM / "Compounding.swift", "\t\tlet portion: T = scaled * factor\n\t\treturn portion / whole",
         "\t\t_ = scaled * factor\n\t\tlet interest: T = balance(afterPayments: paid) * compounding.rate\n\t\treturn payment - interest"),
    ],
    # 1 − (1+r)^−m as one minus the power.
    "D": [
        (TVM / "Compounding.swift", "\t\tlet negated: T = -m\n\t\treturn -powerMinusOne(negated)",
         "\t\tlet negated: T = -m\n\t\treturn T(1) - power(negated)"),
    ],
    # no correction for the rounding of 1 + r.
    "E": [
        (TVM / "Compounding.swift", "\t\tself.baseCorrection = Self.roundingCorrection(rate: rate, base: base)",
         "\t\tself.baseCorrection = T.zero"),
    ],
    # left-to-right sums instead of pairwise.
    "F": [
        (TVM / "Compounding.swift", "\tguard let first = values.first else { return T.zero }",
         "\tguard let first = values.first else { return T.zero }\n\tif !values.isEmpty { return values.reduce(T.zero, +) }"),
    ],
}

for entry in BATCHES[sys.argv[1]]:
    edit(*entry)
print(f"batch {sys.argv[1]}: {len(BATCHES[sys.argv[1]])} faults applied")
