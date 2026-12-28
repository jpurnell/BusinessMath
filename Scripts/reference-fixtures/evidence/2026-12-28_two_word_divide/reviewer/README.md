# The independent reviewer's scripts

These four files were written by the independent reviewer of `DERIVATION.md` (an Opus review of commit `115c76bf`, 2026-12-28),
not by the author of the divide or of the derivation. They are copied here unchanged from
`/Users/jpurnell/agent-work/res/review-two-word-divide/` so that the review's check is committed with what it checked.

- `dwdiv.py`: a bit-faithful reimplementation of `divideByTwoDigits` in Python binary64 floats, with its own check of 400,000
  pairs against exact rationals (`dwdiv.py N seed`).
- `climb.py`: the hill-climb that found the pair with the largest error known, `7.72 u²`.
- `edge.py`: subnormal second words inside the range hypothesis, and what the function returns outside it.
- `xcheck.py`: reproduces the Swift rows of `RESULT.txt` from the reimplementation.

Unlike the author's generator (`TwoWordDivideDumpTests`, which draws from `DeterministicRNG`), these draw with Python's
`random` at seeds given on the command line. They are evidence of the review, not fixtures of the test suite.
