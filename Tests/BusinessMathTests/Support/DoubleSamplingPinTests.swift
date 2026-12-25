import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// What a `Double` distribution returned before it was generic, pinned by bit pattern.
///
/// Seeded simulations are pinned by tests and by downstream users, so making a distribution generic over
/// `Real` must not move a single bit of its `Double` answers. Each row records, for one distribution built with
/// fixed parameters and a generator seeded with ``seed``:
///
/// - the bit patterns of the first six draws of `next(using:)`;
/// - an FNV-1a digest over the bit patterns of 200 draws;
/// - an FNV-1a digest over the bit patterns of `pdf` (or `pmf`), `cdf` and `quantile` on a fixed grid.
///
/// **The recorded values are arm64 macOS's.** Four of the five tests go through `exp`, `log`, `pow`, `sin`, `cos` and the
/// gamma function, and the C library that supplies those differs between platforms in the last bit (``CMathLibrary``): on
/// Linux (glibc) the same code, unconverted or converted, gives other bit patterns, which CI run 48517634614 showed on
/// 2026-12-10, and so does x86_64 macOS (Chromedome, 2026-12-23: 21 of the 35 rows, though Apple's library on both). So those
/// four run bit for bit only where their values were recorded. The tabulated test uses arithmetic alone and runs everywhere.
/// What this leaves unproven: that the conversion moved no bit *off arm64 macOS*; no pre-conversion recording exists there.
///
/// **Elsewhere the first six draws are held to the arm64 recording within a measured number of units in the last place**
/// (``firstDrawsNearTheRecording()``, on x86_64 macOS and x86_64 Linux). That is not the bit-for-bit claim, and the
/// recording is not the exact value: it is a check that a change which moves a draw by more than the platforms' libraries
/// do is seen on every platform. Measured 2026-12-24 over all 35 transcendental rows: x86_64 macOS at most 4 units (the
/// third `Pearson6` draw; 3 other draws moved by 1: `ChiSquaredWhole` 2 and 6, `T` 2), x86_64 Linux at most 48 (the first
/// `JohnsonSU` draw, 0.041, the difference of two numbers near 1; `Cauchy`'s first, 0.089, is 16 away for the same reason).
/// The digests over 200 draws and over the grid of function values are not comparable that way and run only on arm64 macOS.
///
/// **`General` changed on purpose** when its quantile stopped cancelling (see `DistributionGeneral.quantile` and
/// `Scripts/reference-fixtures/general_quantile_pin_change.py`): the fifth draw moved from `0x401b2940db7ffbbd` to
/// `...bbe` (0.43 to 0.57 of a unit in the last place from the oracle: one unit apart, the oracle between them) and
/// `quantile(0.5)` moved by one unit (0.935 to 0.065 of a unit from the oracle). No other pinned value moved.
///
/// **`Pearson6` changed on purpose** when its quantile stopped forming `1 - z` for an upper-tail probability: from the median up it
/// inverts the complementary beta (`DistributionPearson6.quantile`). Of the 200 draws, 24 (every one with a uniform above one half)
/// moved by 1 or 2 units in the last place (draws 2 and 5 of the six pinned are among them: `...49a3` to `...49a4` and `...afba` to
/// `...afb9`), and the quantile at `1 - 1e-9` moved by 40 (`0x4085c90193a0c765` to `...c73d`); no other value moved, so the `functions`
/// digest moved through that one grid point. Against mpmath (`Scripts/reference-fixtures/pearson6_pin_change.py`, which holds the
/// 25 old and new bit patterns): the new value is nearer for 15 of the 25 and the old for 10, every draw within 4 units in the last
/// place either way, and the grid point went from 43.6 units off to 3.6. The draws are not closer on the whole: the beta inverse
/// they both go through is good to a few units in the last place at these shapes.
///
/// **`Pearson5` changed on purpose** when its quantile stopped asking the lower gamma inverse for `1 - p` (2026-12-16): it asks the
/// upper inverse for `p` (`inverseRegularizedUpperIncompleteGamma`). `1 - p` keeps only `epsilon / p` of the answer, so 75 of the
/// 207 probed values moved (the first six draws did not: 73 of the 200 draws, and the quantile at `1e-9` and at `0.1`; the `draws`
/// and the `functions` digest moved). Against mpmath (`Scripts/reference-fixtures/pearson5_pin_change.py`, which holds the old and
/// new bit patterns): the new value is nearer for 43 of the 75 and the old for 32; the worst distance from the true value was
/// 6.2e6 units in the last place before (the quantile at `1e-9`) and 7.9 after. The grid point at `0.1` moved from 0.0 to 4.0
/// units from the true value (the old `1 - p` happened to be exact there): the iteration's noise floor, not a loss of a digit.
///
/// **Six rows moved on purpose** when the shared beta inverse stopped mirroring and began to carry the root and its complement
/// (2026-12-16; `Pearson6`, `BetaGeneralised`, `BetaSubjective`, `F`, `T` and `StudentT`). It iterates on whichever of `x` and
/// `1 - x` is at most a half, so a root near one is no longer formed as `1 - w`, and the residual and density take each
/// logarithm of the accurate variable (`log1p` for the large one). In the last bits of the middle of the distribution that is a
/// different rounding, not a better or worse one: of the values that moved (of 207 probed each: `Pearson6` 110, `BetaGeneralised`
/// 102, `BetaSubjective` 100, `F` 4, `T` 4, `StudentT` 152) the new value is nearer to mpmath for 52, 50, 52, 3, 3 and 75, the old for 58,
/// 52, 48, 1, 1 and 77, and the worst distance fell from 10.6, 49.0, 29.4, 3.6 and 4.7 units in the last place to 8.6, 23.7, 19.7,
/// 1.7 and 5.7 (`StudentT`: 10,732 and 10,741 at one probe, `p = 0.50006`, in both). Old and new bit patterns, and the
/// measurement: `Scripts/reference-fixtures/beta_inverse_pin_change.py`. Of the first six draws, 4 moved in `Pearson6`, 3 in `BetaGeneralised`, 1 in `BetaSubjective`, 4 in `StudentT` and none in `F` and `T`.
///
/// **`Metalog` changed on purpose** again when its distribution function stopped bisecting on the probability and comparing
/// `quantile(p)` with `x` (it now maps `x` onto the unbounded scale and bisects on the smaller of `p` and `1 - p`, with the
/// bracket reaching the smallest normal number instead of stopping at `tailProbability`). Only the `functions` digest moved: of
/// the 20 pinned density and distribution values, 6 moved (the density at 2, 3.5, 7 and 25 and the distribution function at 2
/// and 7), the quantile and the draws not at all. Against mpmath at the exact argument (`Scripts/reference-fixtures/metalog_pin_change.py`,
/// which replays both versions in IEEE arithmetic and reproduces both digests): the new value is nearer for 4 of the 6 and the old
/// for 2 (by 0.2 ulp for the distribution function at 2 and 0.4 ulp for the density at 2); the density at 7 went from 8,470 units
/// in the last place off to 11, and at 25 from 0 (the old bracket ended at `p = 9e-13`, and the density there is about 7e-18) to 31.
///
/// **`General`, `StudentT` and `Levy` changed on purpose** (the small accuracy losses of the 2026-12-10 family sweep; the tables
/// of every moved value, with old and new bit patterns, are in `Scripts/reference-fixtures/distribution_pin_changes.py`, which
/// measures each against mpmath at the exact `Double` argument). `General.quantile` measures an upper-tail probability from the
/// top (`1 - p`, and areas summed from the top) and its density interpolates from the nearer knot: 28 of the 200 draws (all with
/// a uniform above one half), the quantile at `1 - 1e-9` and the density at 7 moved (31 values); worst distance from the true value
/// 855.1 units in the last place before and 0.88 after, nearer after for 19 of the 31. `StudentT.quantile` holds `1 - x` for a
/// probability within a quarter of the median directly: 90 values moved (draws only; the grid has no such probability), worst
/// 3.4e7 units in the last place before and 7.5 after, nearer after for 78 of 90. `Levy.quantile` takes the normal quantile at
/// `p/2` and not at `1 - p/2`: 88 values moved, worst 1.1e9 before and 128 after (what remains is the sum `location + scale/z²`
/// near its cancellation, which `Double` cannot hold better), nearer after for 67 of 88. The first six draws moved: `General`
/// the third (`...4c43` to `...4c44`), `StudentT` the first and third, `Levy` the first and sixth.
///
/// **`Metalog` changed on purpose** when it became generic: its density is the closed-form `1 / q'(p)` and not a central
/// difference with a fixed `1e-6` step (worst error against mpmath 2.7e-7 before, 1.6e-11 after, on the family fixture that
/// has this row's coefficients), and its `cdf` bisects to adjacent values; the six draws and the digest of 200 are unchanged,
/// so only the `functions` digest moved.
///
/// **`MomentFit` changed on purpose** three times. (1) When it became generic: the shape solve stops at residuals of 16,384 units in the last
/// place (3.6e-12 for `Double`; it was 1e-10, so the fitted shape, and with it every draw, moved in the 12th digit: the first draw
/// by 504 units in the last place), the bounded member is integrated by the trapezoid rule and not Simpson's, and the density
/// is closed form. Worst relative error against mpmath on the family fixture, whose `(1, 2, 0.5, 4)` set is this row's:
/// pdf 7.4e-10 to 2.9e-14, cdf 2.6e-11 to 1.5e-13, quantile 5.4e-11 to 3.5e-12 (`DistributionMomentFitAccuracyTests`).
/// (2) When the unbounded and lognormal members' moments became Johnson's closed-form central moments (no raw-moment cancellation) and
/// the bounded member's variate was centred through `sinh/cosh` differences, for the near-normal fits that used to throw: this set
/// is unbounded, so the shape converges to the same root by a slightly different path and every draw moved in the 13th or 14th digit
/// (the first draw by 440 units in the last place of `0x...0408` to `0x...05c0`). On the same fixture the worst cdf error went from
/// 6.7e-14 to 3.1e-15; the worst pdf and quantile errors stayed inside their ceilings (1.9e-14, 3.5e-12 before).
/// (3) 2026-12-16, when the shape solve took one more Newton step after meeting its tolerance, tried starts read off the moments before
/// the grid, and gave the bounded member an analytic Jacobian: the first draw moved from `0x...05c0` to `0x...05b8` (8 units in the last
/// place), the second by 2, the fourth by 3 and the sixth by 3. `moment_fit_pin_change.py` measures each against the mpmath quantile at
/// the stream's uniform: draws 4 and 6 are nearer after (2.02 to 0.98 and 2.89 to 0.11 ulp), draws 1 and 2 farther (3.27 to 4.73 and 0.27 to
/// 1.73 ulp), all within 5. The decimal family fixture's worst errors fell from 1e-29 to 1.2e-32.
/// (4) 2026-12-21, when the unbounded member got an analytic Jacobian (it was a forward difference, which the solve for sets next to
/// the lognormal line could not steer by): this set is unbounded, so the same root is reached on a different path and the draws moved by
/// 8 units in the last place (the first, `0x...05b8` to `0x...05c0`) and 1 or 2 (the others). `moment_fit_pin_change_line.py`
/// measures each against the mpmath quantile at the stream's uniform: draws 1, 2 and 4 are nearer after (4.73 to 3.27, 1.73 to 0.27 and
/// 0.98 to 0.02 ulp), draw 3 farther (0.55 to 1.45), draw 5 level (0.49 to 0.51), draw 6 unchanged.
///
/// **Six `functions` digests moved on purpose** when the tails and the upper bound were computed without a difference near one
/// (2026-12-10): `Burr12` (cdf as `-expm1(-d log1p(r))`), `MinExtreme` (cdf as `-expm1(-exp z)`), `InverseGaussian`,
/// `JohnsonSB` (distance to the bound as `(max - x)/width`), `BetaGeneralised` and `BetaSubjective` (the same distance, into the
/// beta's pdf and cdf). Each differs in the last bits of some grid values, and each is closer to mpmath at the sweep's reproducing
/// inputs (`TailAccuracyTests`: for example Burr12 `cdf` at 1e-25 was off by 100% in `Double` and is now 3.4e-16). The draws and
/// their digests did not move, except for **`InverseGaussian`: draws 1, 3 and 4 of the first six and the digest of 200**. Above the
/// median the quantile bisects the survival function against the exact `1 - p` where it bisected the distribution function
/// against `p`; `inverse_gaussian_pin_change.py` replays the six uniforms against mpmath: old 1.0, 4.5 and 3.9 units in the last
/// place, new 3.0, 0.5 and 0.1, so two of the three moved draws are closer to the exact quantile and one (draw 1, `p = 0.93`)
/// is two units further, the cost of the difference of two scaled normal tails that the survival function forms.
///
/// **`Myerson` changed on purpose** when `z` was taken from the tail (2026-12-22): `-Φ⁻¹((1 - p)/2)` at the exact
/// tail, where it used to form `1 - (1 - p)/2` (0.95, rounded) and mirror it back to `0.050000000000000044`. `z` moved by about
/// 1.5 units in its last place and every value goes through it: 148 of the 227 probed values moved (draws 2, 4, 5 and 6 of the
/// first six; both digests). Against mpmath at the exact `Double` argument (`Scripts/reference-fixtures/myerson_pin_change.py`,
/// which holds every old and new bit pattern and reproduces all four digests): the new value is nearer for 147 of the 148 and
/// the old for one (draw 194, 0.63 to 1.37 units in the last place); the worst moved value went from 86.8 to 43.8 units (the cdf
/// at 0.3, just above the bound at 0.2, where the normal cdf's condition number is large), and the cdf at `low` is now exact.
/// The density and distribution function at 0.3, 0.5 and 1 (`1 + d` of 0.036, 0.11 and 0.29) also took the new two-word `1 + d`;
/// the draws and the quantiles cannot, since the quantile does not form it.
///
/// The values were captured from the code **before** each conversion (the commit that adds this row, with the
/// type still `Double`-only) and are unchanged by it. A NaN counts as one value, whatever its payload.
///
/// **Eleven rows changed on purpose** on 2026-12-25 (`Erlang`, `Pearson5`, `Pearson6`, `BetaGeneralised`, `BetaSubjective`,
/// `ChiSquaredWhole`, `ChiSquaredFractional`, `F`, `T`, `StudentT` and `NegativeBinomial`), when the incomplete gamma and beta
/// and their inverses changed in their last digits (step terms and expansions in two words; the inverses accept their
/// iteration's fixed point, where they used to bisect away from it). Every value that changed was compared with mpmath at 50
/// digits before the rows were recorded again (`Scripts/reference-fixtures/check_rerecorded_values.py`, on the values
/// `ReRecordDumpTests` writes for both trees; its output is `Scripts/reference-fixtures/evidence/2026-12-25_rerecord/check_all_final.txt`):
/// 988 values moved, each is within its bound, and the worst distance from the exact value fell in every row (in units in the
/// last place: `Erlang` 11.9 to 0.7, `Pearson5` 7.9 to 1.3, `Pearson6` 9.0 to 3.0, `BetaGeneralised` 142 to 14,
/// `BetaSubjective` 670 to 30, `StudentT` 7.8 to 1.2, `T` 7.5 to 1.9, `F` 4.2 to 1.8, the chi-squared rows 4.1 and 3.7 to 0.5
/// and 0.8, `NegativeBinomial`'s five distribution-function values 4.3 to 0.3).
///
/// `NegativeBinomial` was recorded once more the same day, when its probability mass function stopped being the exponential of
/// three logarithms: its ten changed values went from 12.9 units from exact to 0.4, by the same checker.
///
/// `Poisson`, `HyperGeometric` and `Logarithmic` were recorded the same day, after `DiscreteProbabilityFixtureTests` measured
/// every discrete probability against mpmath: the Poisson's and the hypergeometric's were the exponential of log factorials
/// (their changed values went from 16.8 and 102.7 units from exact to 0.5 and 0.7), and the logarithmic's distribution function
/// is now summed in two words (one value moved, 0.43 units to 0.57, both within one). No draw of any counting row moved.
///
/// The `StudentT` figure of 10,732 and 10,741 units "at one probe" in the paragraph on the beta inverse above is very likely not
/// an error of the quantile. The 2026-12-25 checker first reported the same 10,741 at the draw beside the median, and the cause
/// was the checker's: `DistributionStudentT` maps the generator's bits to its uniform by `openUnitUniform`, about one unit in the
/// last place from `Double.openUnitRandom`, and against its own uniform that draw is 0.14 units from exact
/// (`ReRecordDumpTests.studentQuantileAtItsDrawnUniforms`). The older script has not been re-run with the right uniform.
@Suite("Double draws and values of the converted distributions are pinned bit for bit")
struct DoubleSamplingPinTests {

	struct Pin: Equatable, CustomStringConvertible {
		let first: [UInt64]
		let draws: UInt64
		let functions: UInt64

		var description: String {
			let hex = first.map { "0x" + String($0, radix: 16) }.joined(separator: ", ")
			return "Pin(first: [\(hex)], draws: 0x\(String(draws, radix: 16)), functions: 0x\(String(functions, radix: 16)))"
		}
	}

	/// Whether this platform's C library is the one the transcendental rows were recorded with: arm64 macOS, not Darwin in
	/// general (x86_64 macOS differs, ``CMathLibrary``).
	static var recordedOnThisPlatform: Bool { CMathLibrary.current == .darwinArm64 }

	/// The largest distance, in units in the last place, of a first-six draw from the arm64 recording, measured on each
	/// platform where it differs (2026-12-24; see the type's documentation), and the ceiling held there: the measurement
	/// rounded up to a power of two. `nil` where nothing was measured.
	static var firstDrawCeiling: (measured: UInt64, ceiling: UInt64)? {
		switch CMathLibrary.current {
		case .darwinArm64: return (0, 0)
		case .darwinX86_64: return (4, 4)
		case .glibc: return (48, 64)
		case .unmeasured: return nil
		}
	}

	/// The distance between two finite `Double` values in units in the last place: how many representable values apart.
	static func ulpDistance(_ first: UInt64, _ second: UInt64) -> UInt64 {
		func ordered(_ bits: UInt64) -> Int64 {
			let signed = Int64(bitPattern: bits)
			return signed < 0 ? Int64.min &- signed : signed
		}
		let a: Int64 = ordered(first)
		let b: Int64 = ordered(second)
		return a > b ? UInt64(a &- b) : UInt64(b &- a)
	}

	static let seed: UInt64 = 20261210
	static let drawCount = 200
	static let points: [Double] = [-2, -0.5, 0, 0.3, 0.5, 1, 2, 3.5, 7, 25]
	static let probabilities: [Double] = [1e-9, 0.01, 0.1, 0.5, 0.9, 0.99, 1 - 1e-9]
	static let counts: [Int] = [-1, 0, 1, 2, 3, 5, 8, 20]

	static func digest(_ values: [Double]) -> UInt64 {
		var hash: UInt64 = 0xcbf29ce484222325
		for value in values {
			var bits: UInt64 = value.isNaN ? 0x7ff8000000000000 : value.bitPattern
			for _ in 0..<8 {
				hash ^= bits & 0xff
				hash = hash &* 0x100000001b3
				bits >>= 8
			}
		}
		return hash
	}

	static func draws<D: SeedableDistribution>(_ distribution: D) -> [Double] where D.T == Double {
		var generator = DeterministicRNG(seed: seed)
		var drawn: [Double] = []
		for _ in 0..<drawCount { drawn.append(distribution.next(using: &generator)) }
		return drawn
	}

	static func pin(draws drawn: [Double], functions values: [Double]) -> Pin {
		Pin(first: drawn.prefix(6).map { $0.bitPattern }, draws: digest(drawn), functions: digest(values))
	}

	static func continuous<D: ContinuousDistribution>(_ distribution: D) -> Pin where D.T == Double {
		var values: [Double] = []
		for x in points { values.append(distribution.pdf(x)) }
		for x in points { values.append(distribution.cdf(x)) }
		for p in probabilities { values.append(distribution.quantile(p)) }
		return pin(draws: draws(distribution), functions: values)
	}

	static func discrete<D: DiscreteDistribution>(_ distribution: D) -> Pin where D.T == Double {
		var values: [Double] = []
		for k in counts { values.append(distribution.pmf(k)) }
		for k in counts { values.append(distribution.cdf(k)) }
		for p in probabilities { values.append(Double(distribution.quantile(p))) }
		return pin(draws: draws(distribution), functions: values)
	}

	/// Every row that differs from its recorded value, with the value it produced.
	static func mismatches(_ rows: [(String, Pin)], recorded: [String: Pin]) -> [String] {
		rows.compactMap { name, actual in
			recorded[name] == actual ? nil : "\(name): \(actual)"
		}
	}

	@Test("Heavy-tailed, Burr, log-logistic, Pareto II, extreme value, inverse Gaussian, Johnson and gamma-family distributions", .enabled(if: recordedOnThisPlatform, "recorded on Darwin; these pass through the platform's exp, log and pow"))
	func closedForm() throws {
		#expect(Self.mismatches(try Self.closedFormRows(), recorded: Self.closedFormRecorded) == [])
	}

	static func closedFormRows() throws -> [(String, Pin)] {
		let rows: [(String, Pin)] = [
			("Cauchy", Self.continuous(try #require(DistributionCauchy(location: 1, scale: 2)))),
			("Laplace", Self.continuous(try #require(DistributionLaplace(location: 0.5, scale: 1.5)))),
			("Levy", Self.continuous(try #require(DistributionLevy(location: -1, scale: 2)))),
			("Burr12", Self.continuous(try #require(DistributionBurr12(location: -0.5, scale: 2, shape1: 3, shape2: 1.5)))),
			("Dagum", Self.continuous(try #require(DistributionDagum(location: -0.5, scale: 2, shape1: 3, shape2: 1.5)))),
			("LogLogistic", Self.continuous(try #require(DistributionLogLogistic(location: -1, scale: 2, shape: 3)))),
			("Reciprocal", Self.continuous(try #require(DistributionReciprocal(min: 0.5, max: 20)))),
			("Pareto2", Self.continuous(try #require(DistributionPareto2(scale: 2, shape: 3)))),
			("MaxExtreme", Self.continuous(try #require(DistributionMaxExtreme(location: 1, scale: 2)))),
			("MinExtreme", Self.continuous(try #require(DistributionMinExtreme(location: 1, scale: 2)))),
			("Frechet", Self.continuous(try #require(DistributionFrechet(location: -1, scale: 2, shape: 3)))),
			("InverseGaussian", Self.continuous(try #require(DistributionInverseGaussian(mu: 2, lambda: 3)))),
			("JohnsonSB", Self.continuous(try #require(DistributionJohnsonSB(shape1: 0.5, shape2: 1.2, min: -1, max: 10)))),
			("JohnsonSU", Self.continuous(try #require(DistributionJohnsonSU(shape1: 0.3, shape2: 1.4, location: 1, scale: 2)))),
			("FatigueLife", Self.continuous(try #require(DistributionFatigueLife(location: -1, scale: 2, shape: 0.7)))),
			("Erf", Self.continuous(try #require(DistributionErf(h: 0.5)))),
			("Erlang", Self.continuous(try #require(DistributionErlang(stages: 3, scale: 2)))),
			("Pearson5", Self.continuous(try #require(DistributionPearson5(alpha: 3, beta: 2)))),
			("Pearson6", Self.continuous(try #require(DistributionPearson6(alpha1: 3, alpha2: 4, beta: 2)))),
			("BetaGeneralised", Self.continuous(try #require(DistributionBetaGeneralised(shape1: 2, shape2: 3, min: -1, max: 9)))),
			("BetaSubjective", Self.continuous(try #require(DistributionBetaSubjective(min: -1, likely: 3, mean: 3.5, max: 9))))
		]
		return rows
	}

	@Test("Chi-squared, F, t, Student t, Poisson, hypergeometric, negative binomial and logarithmic", .enabled(if: recordedOnThisPlatform, "recorded on Darwin; these pass through the platform's exp, log and pow"))
	func sampledAndCounting() throws {
		#expect(Self.mismatches(try Self.sampledAndCountingRows(), recorded: Self.sampledAndCountingRecorded) == [])
	}

	static func sampledAndCountingRows() throws -> [(String, Pin)] {
		let rows: [(String, Pin)] = [
			("ChiSquaredWhole", Self.continuous(DistributionChiSquared<Double>(degreesOfFreedom: 5))),
			("ChiSquaredFractional", Self.continuous(try #require(DistributionChiSquared<Double>(realDegreesOfFreedom: 2.5)))),
			("F", Self.continuous(DistributionF<Double>(df1: 4, df2: 7))),
			("T", Self.continuous(DistributionT<Double>(degreesOfFreedom: 5))),
			("StudentT", Self.continuous(try #require(DistributionStudentT(degreesOfFreedom: 5.5)))),
			("Poisson", Self.discrete(try #require(DistributionPoisson(lambda: 4.2)))),
			("HyperGeometric", Self.discrete(try #require(DistributionHyperGeometric(draws: 10, successes: 12, population: 40)))),
			("NegativeBinomial", Self.discrete(try #require(DistributionNegativeBinomial(successes: 3, p: 0.4)))),
			("Logarithmic", Self.discrete(try #require(DistributionLogarithmic(p: 0.6))))
		]
		return rows
	}

	@Test("Tabulated and discrete distributions, and the alias table behind the discrete one")
	func tabulated() throws {
		let discrete = try #require(DistributionDiscrete(values: [1, 2, 5], weights: [0.2, 0.5, 0.3]))
		let uniform = try #require(DistributionDiscreteUniform(values: [1, 2, 3, 4]))
		let cumulativeDiscrete = try #require(DistributionCumulativeDiscrete(values: [1, 2, 3], cumulative: [0.2, 0.7, 1.0]))
		let rows: [(String, Pin)] = [
			("Cumul", Self.continuous(try #require(DistributionCumul(lower: -1, upper: 10, values: [2, 5], probabilities: [0.3, 0.8])))),
			("General", Self.continuous(try #require(DistributionGeneral(lower: -1, upper: 10, values: [2, 5, 8], weights: [1, 3, 2])))),
			("Histogram", Self.continuous(try #require(DistributionHistogram(min: -1, max: 10, weights: [1, 3, 2, 4])))),
			("Discrete", Self.discrete(discrete)),
			("DiscreteUniform", Self.discrete(uniform)),
			("CumulativeDiscrete", Self.discrete(cumulativeDiscrete))
		]
		#expect(Self.mismatches(rows, recorded: Self.tabulatedRecorded) == [])
		let table = try #require(AliasTable(weights: [0.2, 0.5, 0.3, 0.0, 1.5]))
		var generator = DeterministicRNG(seed: Self.seed)
		var columns: [Double] = []
		for _ in 0..<Self.drawCount { columns.append(Double(table.next(using: &generator))) }
		#expect(Self.digest(columns) == Self.aliasDigest)
	}

	@Test("Myerson, metalog and moment-fit distributions", .enabled(if: recordedOnThisPlatform, "recorded on Darwin; these pass through the platform's exp, log and pow"))
	func fitted() throws {
		#expect(Self.mismatches(try Self.fittedRows(), recorded: Self.fittedRecorded) == [])
	}

	static func fittedRows() throws -> [(String, Pin)] {
		let myerson = try #require(DistributionMyerson(low: 1, mode: 3, high: 10))
		let metalog = try DistributionMetalog(coefficients: [1, 0.5, 0.2, 0.05])
		let momentFit = try DistributionMomentFit(mean: 1, standardDeviation: 2, skewness: 0.5, kurtosis: 4)
		let rows: [(String, Pin)] = [
			("Myerson", Self.continuous(myerson)),
			("Metalog", Self.continuous(metalog)),
			("MomentFit", Self.continuous(momentFit))
		]
		return rows
	}

	@Test("The multivariate normal and log-normal", .enabled(if: recordedOnThisPlatform, "recorded on Darwin; these pass through the platform's exp, log and pow"))
	func multivariate() throws {
		#expect(Self.mismatches(try Self.multivariateRows(), recorded: Self.multivariateRecorded) == [])
	}

	static func multivariateRows() throws -> [(String, Pin)] {
		let normal = try DistributionMVNormal(means: [1, -2, 0.5],
			covarianceMatrix: [[4, 1.2, 0.3], [1.2, 2, -0.4], [0.3, -0.4, 1]])
		let logNormal = try DistributionMVLogNormal(logMeans: [0.1, -0.2], logStandardDeviations: [0.5, 0.3],
			correlationMatrix: [[1, 0.4], [0.4, 1]])
		var first = DeterministicRNG(seed: seed)
		var second = DeterministicRNG(seed: seed)
		var normalDraws: [Double] = []
		var logNormalDraws: [Double] = []
		for _ in 0..<100 {
			normalDraws.append(contentsOf: normal.sample(using: &first))
			logNormalDraws.append(contentsOf: logNormal.sample(using: &second))
		}
		let rows: [(String, Pin)] = [
			("MVNormal", Self.pin(draws: normalDraws, functions: [])),
			("MVLogNormal", Self.pin(draws: logNormalDraws, functions: []))
		]
		return rows
	}

	@Test("Off arm64 macOS: the first six draws of every transcendental row are within the measured distance of the arm64 recording", .enabled(if: !recordedOnThisPlatform && firstDrawCeiling != nil, "arm64 macOS holds every bit; elsewhere only a measured platform has a ceiling"))
	func firstDrawsNearTheRecording() throws {
		let bound = try #require(Self.firstDrawCeiling)
		var recorded: [String: Pin] = [:]
		for table in [Self.closedFormRecorded, Self.sampledAndCountingRecorded, Self.fittedRecorded, Self.multivariateRecorded] {
			recorded.merge(table) { kept, _ in kept }
		}
		let rows: [(String, Pin)] = try Self.closedFormRows() + Self.sampledAndCountingRows() + Self.fittedRows() + Self.multivariateRows()
		#expect(rows.count == 35)
		var worst: UInt64 = 0
		var worstAt = ""
		for (name, actual) in rows {
			let expected = try #require(recorded[name], "\(name) has no recording")
			#expect(actual.first.count == 6 && expected.first.count == 6, "\(name)")
			for (index, pair) in zip(actual.first, expected.first).enumerated() {
				let distance: UInt64 = Self.ulpDistance(pair.0, pair.1)
				if distance > worst {
					worst = distance
					worstAt = "\(name) draw \(index + 1): 0x\(String(pair.0, radix: 16)) against 0x\(String(pair.1, radix: 16))"
				}
			}
		}
		#expect(worst <= bound.ceiling, "worst \(worst) units in the last place (measured \(bound.measured) on \(CMathLibrary.current.rawValue)): \(worstAt)")
	}

	static let closedFormRecorded: [String: Pin] = [
		"Cauchy": Pin(first: [0x3fb6ee8d1dda5ca0, 0x40247f71273e9533, 0x3ff8823cee8ca647, 0x4033638b8f6b7cde, 0x4005b99f46f4cda8, 0xbff97f4441ee5212], draws: 0x8f2a9a7c71a7bbbe, functions: 0x27d0302465e5f2a6),
		"Laplace": Pin(first: [0x3f987e8d07cd52a0, 0x400bfa88f06fab95, 0x3fe8ae68554ed7dc, 0x40120b6c0b1565ac, 0x3ff6687816a4a17d, 0xbfe9d8e52951e0cc], draws: 0x906717320a194d51, functions: 0xbf85cf992dcf529a),
		"Levy": Pin(first: [0x3ff6d6386984efc4, 0x40713694df5b4a55, 0x401680c9fb932762, 0x4090b41e64504542, 0x402e7dd33d2761ee, 0x3fd121c11fabc78c], draws: 0x9bf5d281ef78ea75, functions: 0x47ee1a33e4aa1156),
		"Burr12": Pin(first: [0x3fed3265da031c56, 0x400763072ba6d8be, 0x3ff597910532f435, 0x400c93221bc8fdb6, 0x3ffb8764064c6c18, 0x3fe367489d3605b6], draws: 0xbcf6e7f117dea9e6, functions: 0x78509df3f66ec97),
		"Dagum": Pin(first: [0x3ff86c0707c09fb8, 0x401406da98022806, 0x4001249db3ba370d, 0x4019dcc0128f4542, 0x4005ce7f6fc59a7d, 0x3ff21ef1fdbb5039], draws: 0xb13f1558f6d1e421, functions: 0x5940793f8baeacc1),
		"LogLogistic": Pin(first: [0x3fe5237b9ad0046a, 0x400e55444ef11746, 0x3ff3c4a5293e683e, 0x40144ad60287e270, 0x3ffc41d83917e2bc, 0x3fd226d80a965f84], draws: 0x51ba368d4d624aff, functions: 0xd36b9c7dae40763),
		"Reciprocal": Pin(first: [0x3ffea3ab67e6059c, 0x402f266c773c909d, 0x401129ae90406a52, 0x40319c6a80e60f12, 0x401d14fa40bd141b, 0x3ff14d13d561a6cc], draws: 0x68655ed8e3501cdc, functions: 0x3a13337a02fbefa7),
		"Pareto2": Pin(first: [0x3fd4d7efae23b2b4, 0x40073d96bd4650ba, 0x3fe5a54b6717896a, 0x4010940246c422e1, 0x3ff13fd8c998fa2d, 0x3fc4d21aa5650763], draws: 0x6d27754e5bff997a, functions: 0xcab8baa0d5c70896),
		"MaxExtreme": Pin(first: [0x3fef5451a04f7620, 0x401940766fd9323f, 0x4001db94dbd16a1a, 0x401ecc4c4d4edc63, 0x400a32f9f83aa9a7, 0x3fbab1a7d8d43d58], draws: 0x38cc69724981ffa5, functions: 0x73b8d2f427d9ec45),
		"MinExtreme": Pin(first: [0xbfe2bc85ddcb48f8, 0x4007d73e55f7d31b, 0x3fe7619eec60ff3a, 0x400b6cf05b4b5ef4, 0x3ff83c1fa752f3f2, 0xbffe6622791d3a10], draws: 0xc4ed1bb990efefd7, functions: 0xd6490bdf436386),
		"Frechet": Pin(first: [0x3fefc6df6e5ac128, 0x400ec96d854bad0e, 0x3ff74b9a3ffa2d86, 0x40146f6c249dd2af, 0x3ffec0d6d807cd34, 0x3fe71fe2fba21dce], draws: 0x6b0a3e58347d46f5, functions: 0xaeec52eb50d28132),
		"InverseGaussian": Pin(first: [0x3ff2adfd017fe726, 0x4012945fa0d2c4a8, 0x3ffc572fbf1554dc, 0x401760f4e606a0ac, 0x400317c5d310274c, 0x3fead7a0f3e9cd42], draws: 0xa5fdd69f39337a94, functions: 0x18bd2af0947fa843),
		"JohnsonSB": Pin(first: [0x400512f61e3133f6, 0x401a9cbac2cfead2, 0x400eb0472578ed54, 0x401d0082bbd80eae, 0x4012ea1b6656df8f, 0x3ffc3ddba4488118], draws: 0x7d543c50ed31cc94, functions: 0xc8261ff8f7649552),
		"JohnsonSU": Pin(first: [0x3fa5278afe5d9f50, 0x4007564034ec3e83, 0x3febd4ba6b46d1c6, 0x400cf719d365ce0f, 0x3ff6e7cf80f4ffcb, 0xbfe833ca6c616056], draws: 0x426c7106b85a4082, functions: 0x4bc943f755938c8),
		"FatigueLife": Pin(first: [0x3fe233f82ab56ace, 0x4011cb94892720fe, 0x3ff5087adc0b665a, 0x40168e0d72c2ef9f, 0x400046572f7a2404, 0x3fc25237a10104c0], draws: 0x87a0992fb3df8aa, functions: 0x3578ed1dca0da619),
		"Erf": Pin(first: [0xbfdf78df9bb9c0fb, 0x4000e2a6d7d0788d, 0x3fd2e78b3217084e, 0x4004934ce7e6820f, 0x3feb250bc5bb1f89, 0xbff2517f0cefb7b7], draws: 0xd7bdecd7f41eb245, functions: 0x20f66d943538b548),
		"Erlang": Pin(first: [0x4011348597d44a5f, 0x40277fea3ad06ab4, 0x4018364d1f97b144, 0x402b315b0ce9c52f, 0x401e22414409339c, 0x4009218b2ae88888], draws: 0x32bb36062f612fb2, functions: 0xb9568c2a3c1aa8aa),
		"Pearson5": Pin(first: [0x3fe3876157464f75, 0x40013709541393bd, 0x3feb3ac745bfb132, 0x4006c408baecd237, 0x3ff1990981c10045, 0x3fde69da79956e01], draws: 0x7731edd03ad95d59, functions: 0x3a5bab675bb5c46c),
		"Pearson6": Pin(first: [0x3ff1a664a928d2fd, 0x4012f96496fb49a7, 0x3ffb7cc7b61f3c31, 0x4018cc02cf1623d5, 0x4002aebe9f39afbc, 0x3fe8269d157be7d6], draws: 0x4ec3bfba346d9f61, functions: 0x53981c0693627fd5),
		"BetaGeneralised": Pin(first: [0x4000b63671183348, 0x4018e4d9b2349cc4, 0x400ab9ddd6e9370a, 0x401b4bd7babeccce, 0x40110beebb2639da, 0x3ff2e2c16e3aed48], draws: 0x4be6ed92dfae5fd9, functions: 0xc139fcf998ffcf8a),
		"BetaSubjective": Pin(first: [0x40041ae413b4604a, 0x401c095b6501c808, 0x400fb5fe7cca45a2, 0x401e3bd78a53dcf6, 0x4013f8a2752488ac, 0x3ff70b04fa0b8338], draws: 0xf312844e320ca1d, functions: 0x6898439db4fb2b48)
	]
	static let sampledAndCountingRecorded: [String: Pin] = [
		"ChiSquaredWhole": Pin(first: [0x3fff7720dac3dbea, 0x402b38017434f027, 0x4020be1e4ceb414d, 0x40161d53bffb3c6e, 0x400634a96aff18cc, 0x400a9238b6200e58], draws: 0x1fc745586d155a7c, functions: 0x3e05e9803d4c7805),
		"ChiSquaredFractional": Pin(first: [0x3fed88a105ca9347, 0x3ff6052dcd9011c7, 0x4011c5a6c24e577b, 0x3ff4588732057512, 0x401585e35772b39b, 0x3ff1a3a11bb897e0], draws: 0x6278e542bd6c38ad, functions: 0x53f4b8b9d5ee6842),
		"F": Pin(first: [0x3fe4ecda4c838b73, 0x40019d8f63c88023, 0x3f72a653df505a55, 0x3ff3e0277d2a785c, 0x3fe546e599402809, 0x3ff23efd29f9c2e0], draws: 0xc01e455ccb559c4c, functions: 0x9dbe7ab4e71377d4),
		"T": Pin(first: [0xbfe5d343f1b6182e, 0x3fdd659320b7309a, 0xbfdcfee2639762e3, 0x40009c22d3db8491, 0xbff5bf92bd7d2611, 0xbfc3dad23193df8a], draws: 0x10daba07a720b07d, functions: 0x87f41b62629c021d),
		"StudentT": Pin(first: [0xbfd76c022b2da6d3, 0x3ffbf6f053d7f073, 0x3fcc0803349a51f7, 0x40020abaf2a34fbc, 0x3fe470d19a3d619c, 0xbfebff2afdbc155d], draws: 0x90e316d2e386c271, functions: 0xd0761c5182745139),
		"Poisson": Pin(first: [0x4008000000000000, 0x401c000000000000, 0x4010000000000000, 0x4020000000000000, 0x4014000000000000, 0x4000000000000000], draws: 0x4e3b0764a6f4bbba, functions: 0x440696eabcc6e402),
		"HyperGeometric": Pin(first: [0x4008000000000000, 0x4014000000000000, 0x4008000000000000, 0x4014000000000000, 0x4010000000000000, 0x4000000000000000], draws: 0x4aeb85e279f24fc1, functions: 0xd6d452e8b20b42ef),
		"NegativeBinomial": Pin(first: [0x4008000000000000, 0x4024000000000000, 0x4014000000000000, 0x4028000000000000, 0x4018000000000000, 0x4000000000000000], draws: 0xe4b75789fc034baa, functions: 0x49d7a6e7e0caf7b2),
		"Logarithmic": Pin(first: [0x3ff0000000000000, 0x4010000000000000, 0x3ff0000000000000, 0x4014000000000000, 0x4000000000000000, 0x3ff0000000000000], draws: 0x7d52ae1d47ab87b7, functions: 0x3a8211ec299666dd)
	]
	static let tabulatedRecorded: [String: Pin] = [
		"Cumul": Pin(first: [0x400312bc26e95e60, 0x40209c4fdb962bfa, 0x400d921c7e732c33, 0x40224699b9ef4cc4, 0x4012376b17afa57a, 0x3ff1748bdaebfa2a], draws: 0xff5d5dd6745fc091, functions: 0x26435cb23847dba2),
		"General": Pin(first: [0x40122827f6f70d7c, 0x4020f6b44f76e74e, 0x40175da178ac4c44, 0x4021d59a894e4c89, 0x401b2940db7ffbbe, 0x400b34906d6037be], draws: 0x6293b14ef7c6a7c7, functions: 0x1879925a49ae4975),
		"Histogram": Pin(first: [0x4010ae4fba2b2817, 0x40231162c2c94c18, 0x401c0cc0a6394d50, 0x4023869d7988351c, 0x40203a6ab03ca179, 0x400600156f017d52], draws: 0xd8ffba33a16e1d47, functions: 0xa7d51cba78bc1f48),
		"Discrete": Pin(first: [0x4000000000000000, 0x4014000000000000, 0x4000000000000000, 0x4014000000000000, 0x4014000000000000, 0x4000000000000000], draws: 0x1175002919a202a5, functions: 0xd09eea499e0f397f),
		"DiscreteUniform": Pin(first: [0x4000000000000000, 0x4010000000000000, 0x4008000000000000, 0x4010000000000000, 0x4008000000000000, 0x3ff0000000000000], draws: 0xfc53a07a3fca024d, functions: 0x989e694c383047a5),
		"CumulativeDiscrete": Pin(first: [0x4000000000000000, 0x4008000000000000, 0x4000000000000000, 0x4008000000000000, 0x4008000000000000, 0x4000000000000000], draws: 0x5b1ec9fb150a969d, functions: 0x807125197b30fed4)
	]
	static let fittedRecorded: [String: Pin] = [
		"Myerson": Pin(first: [0x4002c9cc26eb3592, 0x4021da2e0ac26f0a, 0x400bdcc816aacd58, 0x4026c605a14ca41c, 0x40127c51136abc68, 0x3ffb61e1fcaca159], draws: 0x382193a20e9c7c6e, functions: 0xfa153821c5ca3ea4),
		"Metalog": Pin(first: [0x3fe75749ca280b75, 0x4004786059a4a326, 0x3ff2d388f159e99e, 0x4007ff28501f49fb, 0x3ff8aa792be3efda, 0x3fd9735592b70031], draws: 0x879466d2a42ef924, functions: 0x211295cc835ed23a),
		"MomentFit": Pin(first: [0x3fcd1b2e45fa05c0, 0x40105555bc78d672, 0x3ff40d45af768144, 0x4013d7c37051ff92, 0x400040df97b1feb4, 0xbfe27ab804819701], draws: 0xb08d04321e5b0987, functions: 0xceb69b5a7175a741)
	]
	static let multivariateRecorded: [String: Pin] = [
		"MVNormal": Pin(first: [0xbfc65df25cda7258, 0xc0051bbc776af289, 0x3ff3414f242bf8a4, 0x4007c5e1269d2488, 0xbff68b60e41ac084, 0x3fe286a2baee318c], draws: 0xd19a4a877bd37247, functions: 0xcbf29ce484222325),
		"MVLogNormal": Pin(first: [0x3fea5d87246d2150, 0x3fe6f6270761064b, 0x3ffa0b952a87cc48, 0x3ff2d9eda16ad273, 0x3ff1addf11a127ae, 0x3fe9a869807b41e0], draws: 0x88a7a8e63837ccc4, functions: 0xcbf29ce484222325)
	]
	static let aliasDigest: UInt64 = 7240903885724325656
}
