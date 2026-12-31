#!/usr/bin/env python3
"""Apply one batch of deliberate faults to the library (mutation proof for TVMConditioningTests).

    python3 mutate.py BATCH        (run from the repository root; restore with `git checkout -- Sources`)

Each fault restores, in one place, the form the 2026-12-31 change replaced. The batches group faults that
reach disjoint tests, so one build shows which test each fault kills.
"""
import sys
from pathlib import Path

TVM = Path("Sources/BusinessMath/Time Series/TVM")


def edit(path, old, new):
    p = Path(path)
    s = p.read_text()
    if s.count(old) != 1:
        raise SystemExit(f"{path}: expected one occurrence of {old[:60]!r}, found {s.count(old)}")
    p.write_text(s.replace(old, new))


BATCHES = {
    # payment by the textbook formula; x^(1/n) − 1 by pow − 1; PDURATION by log(1 + r); credit by 1 − exp.
    "A": [
        (TVM / "Payment.swift", "\tlet ordinary: T = annuity.payment\n",
         "\tlet ordinary: T = textbookPayment(presentValue: presentValue, rate: rate, periods: periods, futureValue: futureValue, type: .ordinary)\n"),
        (TVM / "Compounding.swift", "\tguard root > half, root < T(2) else { return root - T(1) }",
         "\tguard root > half, root < T(2), half < T.zero else { return root - T(1) }"),
        (TVM / "SolvingTheAnnuity.swift", "\treturn T.log(ratio) / T.log(onePlus: rate)", "\treturn T.log(ratio) / T.log(T(1) + rate)"),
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
        (TVM / "SolvingTheAnnuity.swift", "\treturn T.log(onePlus: shift) / T.log(onePlus: rate)",
         "\treturn T.log(numerator / denominator) / T.log(onePlus: rate)"),
    ],
    # the balance fault of batch B alone, so the interest test's failure is attributed to it.
    "G": [
        (TVM / "Compounding.swift", "\t\tlet total: T = principalTerm + balloonTerm\n\t\treturn total / whole",
         "\t\t_ = principalTerm + balloonTerm\n\t\tlet g: T = T.pow(compounding.base, T(j))\n\t\tlet grown: T = presentValue * g\n\t\tlet paid: T = payment * (g - T(1)) / compounding.rate\n\t\treturn grown - paid"),
    ],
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

for path, old, new in BATCHES[sys.argv[1]]:
    edit(path, old, new)
print(f"batch {sys.argv[1]}: {len(BATCHES[sys.argv[1]])} faults applied")
