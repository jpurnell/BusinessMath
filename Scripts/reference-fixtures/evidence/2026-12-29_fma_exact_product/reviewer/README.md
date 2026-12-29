# The independent reviewer's scripts and outputs

These files were written and run by the independent reviewer of `DERIVATION.md` (an Opus review of commit `040c9bf9`,
2026-12-29), not by the author of the change or of the derivation. They are copied unchanged from
`/Users/jpurnell/agent-work/res/review-fma-exact-product/`.

- `check_exact_product.py` and `full.txt`: Dekker's product transcribed from the Swift into Python binary64 floats, the fused
  error term from exact `Fraction`s (cross-checked with `math.fma`), compared inside the guard: 0 disagreements in 3.77 million
  pairs.
- `subnormal_e_check.py` and `sub.txt`: 539,467 more pairs whose second word is subnormal, 0 disagreements.
- `mutation_check.py` and `mut.txt`: the same comparison run outside the domain on purpose, where it does report
  disagreements (12,178 and 50,000), which shows the check can fail.

They draw with Python's `random`; they are evidence of the review, not fixtures of the test suite.
