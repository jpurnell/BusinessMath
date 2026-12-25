# Measurements behind the non-central work of 2026-12-24

Kept in the repository because the session's scratch directory was swept at 20:59 that day and every earlier output was lost.
All of it is macOS (arm64, Swift 6.4.3). The Linux host was down: nothing here has been measured on Linux.

| File | What it is |
|---|---|
| `an_r5.txt` | Worst error per fixture, function and type, in units in the last place of the 40-digit value and as a relative error. Tree at `6b9ffac5`, except that the decimal normal tail then used a continued fraction cut too short (the 21,341 units on `nonCentralTLeftTail` and 2,753 on `nonCentralNearUnderflow`). |
| `an_r8_decimal_deep.txt` | The same for `RealDecimal128` on the three fixtures that reach the continued fraction, after it was lengthened (`9449b848`). |
| `bench_r8_a.txt` | `decimal-sweep bench`, release, the old tree (`d51e8434` plus the three region rows) against the new (`e31be8ff`), alternated twice. The load average is printed before each run. Columns: `Double` minimum and median, decimal minimum and median, ns per call, then the ratios. |
| `bench_r9_a.txt` | The new tree again after the solvers' entry points were specialized for `Double` (`98b4355a`). |
| `analyze2.py`, `maxrel.py`, `analyze_central.py`, `analyze_left.py` | The scripts that score a dump against a fixture with mpmath at 60 digits. The dumps come from a scratch test that is not in the repository. |

The three rows `nonCentralTCDF, t 0 to 5`, `t -3 to 0` and `t -30 to -5` split the non-central t's row by region: terms of one sign,
`t < 0 < delta` at ordinary arguments, and the deep left tail. All are at twenty degrees of freedom.

## 2026-12-25

| File | What it is |
|---|---|
| `profile_decimal_inverseGamma_98b4355a.txt` | Inclusive share of samples per function under the decimal `inverseGamma` row (`sample`, 1 ms, 4,181 samples, release). The forward incomplete gamma is 99.6% of it, so it is that function's profile too. |
| `bench_2026-12-25_constants_fma.txt` | Old tree, the tree with the per-type constants kept and the fused exact product (`362cb3fe`), the tree before them (`98b4355a`), and the new tree again. The machine was not quiet; the load average is printed before each run, and the two runs of the new tree agree to 1%. |
| `calltree.py`, `incl.py` | The two scripts that read a `sample` call graph. |
| `bench_2026-12-25_final_dc1d060e.txt` | Old tree against `dc1d060e`, alternated twice, all nine rows; load average 13 to 22. |
| `profile_decimal_inverseGamma_after_cache_fma_tail.txt` | The decimal `inverseGamma` profile again after the kept constants, the fused product, the solver's fixed-point acceptance and the one-word series tail (721 samples). |
