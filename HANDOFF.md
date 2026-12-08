# Handoff — 2026-12-08 (BinaryFloatingPoint removal and decimal readiness merged; adoption next)

> **Update, 2026-12-08, later the same day.** Steps 1 to 3 below are done. #33 merged as
> `914d3d71` with all four CI jobs green. Every branch but `main` is deleted, locally and on
> GitHub, including three that carried superseded commits (`fix/flaky-batch-benchmark`,
> `nightly/conformance-2026-04-12`, `nightly/conformance-2026-04-13`), and the
> `BusinessMath-nandate` worktree is removed. Start at "Next substantive step".
> The macOS test job's limit is `timeout-minutes: 45` (`swift.yml:41`), not 30.

The previous handoff (2026-09-29, the contaminated-input campaign) is in git history at `49baee7a`.

## First thing to do on /recover

1. **PR #33 `feature/decimal-readiness`.** It was opened 2026-12-07 at `59baef68`; CI was pending at handoff.
   - `gh pr checks 33`. If it's all green, run `gh pr merge 33 --merge`.
   - If a job failed, read it with `gh run view <id> --log-failed`. For a type-check timeout, the real location is the line just before `in expansion of macro` (see `CLAUDE.md`).
   - A background watcher may already have merged it and deleted branches, if the machine stayed up. Check `gh pr view 33 --json state` before acting.
2. **Clear out branches**, on GitHub and locally, once #33 is merged:
   ```
   feature/generic-closed-form   (#30, merged)
   feature/generic-utilities     (#31, merged)
   fix/optimizer-setting-truncation (#32, merged)
   feature/decimal-readiness     (#33)
   ```
   - On GitHub: `git push origin --delete <branch>`. The pre-push hook runs on deletes too, and it checks the checked-out tree.
   - Locally: `git switch main && git pull --ff-only && git branch -d <branch>…`
   - Verify with `git ls-remote origin` (memory: verify a push by transfer, never by exit status).
3. **Commit this file on main.** It was written uncommitted on the `feature/decimal-readiness` checkout so as not to disturb #33. Stage only `HANDOFF.md`. Never stage the untracked `project/plans/proposals/RealEstateDevelopmentMath.md`.

## What merged 2026-12-07

| PR | Merge | What |
|---|---|---|
| #30 | `386e8622` | six closed-form distributions generic over `Real` |
| #32 | `7002e088` | heuristics: settings no longer truncated to 1e-6 multiples; stall exits relative (a millionth of progress since start), so runs are invariant to the objective's units |
| #31 | `f9e8ea1c` | utilities, forecasting, statistics drop `BinaryFloatingPoint`. CI's first run hit a type-check timeout in a test fixture closure (`NotBinaryStatisticsTests.swift:117`); fixed in `3ab43656` with typed intermediates. |

All three branches, merged together with decimal-readiness, passed the full local suite: **9,952 tests, 964 suites**.

## What #33 contains

- **Radix-2 assumptions removed:** `radixSafe.swift` (`powerOfTwo`, `scaledByPowerOfTwo`, `logOfRadix`, `bitsPerDigit`). Rank-sum ratios, Bessel K rescaling, bisection step bounds, critical-value counts and five special-function tolerances now work in a decimal radix. `Double` and `Float` results are unchanged.
- **`approximateDouble(of:)` reads digits, not `description`.** The cycle solver's change reports use it.
- **`DriverProjection` `Double` summaries exist for every `Real`.**
- **`DecimalReadinessTests.check(_:)`:** the battery any new number type must pass. `DecimalLayoutProbe` is a radix-10, Double-backed stand-in in four printing styles. The battery found 74 problems on the old code and 0 now.
- **`project/plans/DECIMAL_READINESS.md`:** assumptions, test template, the clash experiment and the switch procedure.

## Decisions in force

- **No more alphas.** 3.0.0 is released only once a real Decimal is adopted and its accuracy measured. Doc housekeeping (master plan, CHANGELOG links, README) happens before tagging.
- **The Decimal to adopt is the Swift Forums one** (xwu/DecimalAnnex, forums.swift.org/t/90827), **not** our own IEEEDecimal.
- **It gets `Real` through a wrapper type BusinessMath owns, never `@retroactive`.** Measured on Swift 6.4.3: when the owner later adds the conformance, a retroactive one is silently replaced, with a single warning that the build cache hides and that can't be made an error. The wrapper's test asserts `(Official.self as Any.Type) is any Real.Type == false`. When that flips, the official conformance exists and we switch to it immediately.
- **The heuristic optimizers keep `BinaryFloatingPoint` on purpose.** For a decimal type, decimal belongs in the objective or in rounding afterwards.

## Next substantive step (after cleanup)

1. Add DecimalAnnex as a dependency.
2. Write the wrapper type with its `Real` conformance, plus the detection test above.
3. Run `DecimalReadinessTests.check(Wrapper.self)`. These are the first numbers from real decimal rounding; the probe can't simulate it. Expect special functions and iterative solvers' stopping rules to show up first.
4. Measure accuracy. Then release 3.0.0.

## Things learned this session

- **The pre-push hook checks the checked-out working tree, not the branch being pushed.** Push a branch only while it is checked out.
- **The macOS test job passed at 32m25s** on #31. `CLAUDE.md` says that job runs under `timeout-minutes: 30`, so re-read `.github/workflows/swift.yml` before trusting the note.
- **A fixture closure** with four untyped operators passed locally (6.4.3) and timed out on the macOS runner. The generic-expression rule applies to test fixtures too.
