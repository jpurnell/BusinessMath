import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// Regression, classification, experiment-design and diagnostic statistics over a number type
/// other than `Double`.
///
/// `NotBinary` is `Real` but not `BinaryFloatingPoint` and forwards to `Double`, so every
/// answer must equal the `Double` answer bit for bit.
@Suite("Generic statistics")
struct NotBinaryStatisticsTests {

	private static func same(_ money: NotBinary, _ plain: Double) -> Bool {
		money.value.bitPattern == plain.bitPattern
	}

	/// Indices whose two arrays disagree bit for bit, or whose lengths differ.
	private static func differing(_ money: [NotBinary], _ plain: [Double]) -> [Int] {
		guard money.count == plain.count else { return [-1] }
		return (0..<plain.count).filter { !same(money[$0], plain[$0]) }
	}

	/// A deterministic, mildly noisy set. No random values.
	private static let xs: [Double] = (0..<40).map { Double($0) / 4.0 }
	private static let ys: [Double] = xs.enumerated().map { index, x in
		2.0 + 0.8 * x + Double((index * 7) % 5) - 2.0
	}
	private static let scores: [Double] = (0..<60).map { Double(($0 * 37) % 60) / 60.0 }
	private static let outcomes: [Bool] = (0..<60).map { ($0 * 37) % 60 > 25 && ($0 % 7 != 0) }

	@Test("Logistic regression agrees with Double")
	func logisticRegression() throws {
		let predictors: [[Double]] = Self.xs.map { [$0] }
		let labels: [Bool] = Self.xs.enumerated().map { index, x in x + Double((index * 3) % 7) - 3.0 > 5.0 }
		let money = try LogisticRegression<NotBinary>(
			predictors: predictors.map { $0.map { NotBinary($0) } }, outcomes: labels).fit()
		let plain = try LogisticRegression<Double>(predictors: predictors, outcomes: labels).fit()
		#expect(Self.differing(money.coefficients, plain.coefficients).isEmpty)
		#expect(Self.differing(money.standardErrors, plain.standardErrors).isEmpty)
		#expect(Self.same(money.logLikelihood, plain.logLikelihood))
		#expect(money.iterations == plain.iterations)
	}

	@Test("Reciprocal regression simulates and fits as Double does")
	func reciprocalRegression() throws {
		let moneyParams = ReciprocalRegressionModel<NotBinary>.Parameters(
			a: NotBinary(2), b: NotBinary(0.5), sigma: NotBinary(0.1))
		let plainParams = ReciprocalRegressionModel<Double>.Parameters(a: 2, b: 0.5, sigma: 0.1)
		let money: [ReciprocalRegressionModel<NotBinary>.DataPoint] = ReciprocalRegressionSimulator<NotBinary>(
			a: NotBinary(2), b: NotBinary(0.5), sigma: NotBinary(0.1))
			.simulate(n: 30, xRange: NotBinary(1)...NotBinary(5), seed: 7)
		let plain: [ReciprocalRegressionModel<Double>.DataPoint] = ReciprocalRegressionSimulator<Double>(
			a: 2, b: 0.5, sigma: 0.1)
			.simulate(n: 30, xRange: 1...5, seed: 7)
		#expect(Self.differing(money.map { $0.x }, plain.map { $0.x }).isEmpty)
		#expect(Self.differing(money.map { $0.y }, plain.map { $0.y }).isEmpty)
		let moneyLikelihood: NotBinary = ReciprocalRegressionModel<NotBinary>.logLikelihood(
			dataPoint: money[0], params: moneyParams)
		let plainLikelihood: Double = ReciprocalRegressionModel<Double>.logLikelihood(
			dataPoint: plain[0], params: plainParams)
		#expect(Self.same(moneyLikelihood, plainLikelihood))
	}

	@Test("Concentration top share agrees with Double")
	func concentration() throws {
		let amounts: [Double] = [120, 80, 55, 40, 33, 21, 13, 8, 5, 2]
		let money = try #require(Concentration<NotBinary>(values: amounts.map { NotBinary($0) }))
		let plain = try #require(Concentration<Double>(values: amounts))
		var differing: [Double] = []
		for fraction in [0.1, 0.2, 0.25, 0.5, 1.0] {
			let moneyShare = try #require(money.topShare(fraction: NotBinary(fraction)))
			let plainShare = try #require(plain.topShare(fraction: fraction))
			if !Self.same(moneyShare, plainShare) { differing.append(fraction) }
		}
		#expect(differing.isEmpty, "topShare differs at \(differing)")
	}

	@Test("Classifier evaluation agrees with Double")
	func classifier() throws {
		let money = try #require(ClassifierEvaluation<NotBinary>(
			scores: Self.scores.map { NotBinary($0) }, outcomes: Self.outcomes))
		let plain = try #require(ClassifierEvaluation<Double>(scores: Self.scores, outcomes: Self.outcomes))
		let moneyMatrix = money.confusionMatrix(threshold: NotBinary(0.5))
		let plainMatrix = plain.confusionMatrix(threshold: 0.5)
		#expect(moneyMatrix.truePositives == plainMatrix.truePositives)
		#expect(moneyMatrix.falsePositives == plainMatrix.falsePositives)
		#expect(moneyMatrix.trueNegatives == plainMatrix.trueNegatives)
		#expect(moneyMatrix.falseNegatives == plainMatrix.falseNegatives)
		let moneyCurve = money.calibration(buckets: 5)
		let plainCurve = plain.calibration(buckets: 5)
		#expect(moneyCurve.points.count == plainCurve.points.count)
		#expect(plainCurve.points.count > 1)
		#expect(Self.differing(moneyCurve.points.map { $0.predictedRate }, plainCurve.points.map { $0.predictedRate }).isEmpty)
		#expect(Self.differing(moneyCurve.points.map { $0.observedRate }, plainCurve.points.map { $0.observedRate }).isEmpty)
		#expect(moneyCurve.points.map { $0.count } == plainCurve.points.map { $0.count })
	}

	@Test("Sample size and power agree with Double")
	func experiment() throws {
		let money = Experiment<NotBinary>.twoProportion(baseline: NotBinary(0.1), minimumDetectableEffect: NotBinary(0.02))
		let plain = Experiment<Double>.twoProportion(baseline: 0.1, minimumDetectableEffect: 0.02)
		let moneySize = try money.sampleSizePerArm(power: NotBinary(0.8), alpha: NotBinary(0.05))
		let plainSize = try plain.sampleSizePerArm(power: 0.8, alpha: 0.05)
		#expect(moneySize == plainSize)
		#expect(plainSize > 3_000 && plainSize < 5_000)
		let moneyPower = try money.achievedPower(perArm: 2_000, alpha: NotBinary(0.05))
		let plainPower = try plain.achievedPower(perArm: 2_000, alpha: 0.05)
		#expect(Self.same(moneyPower, plainPower))
		let moneyEffect = try money.minimumDetectableEffect(perArm: 2_000, power: NotBinary(0.8), alpha: NotBinary(0.05))
		let plainEffect = try plain.minimumDetectableEffect(perArm: 2_000, power: 0.8, alpha: 0.05)
		#expect(Self.same(moneyEffect, plainEffect))
	}

	@Test("Effective sample size and Q-Q data agree with Double")
	func diagnostics() {
		let chain: [Double] = (0..<200).map { (index: Int) -> Double in
			let wave: Double = sin(Double(index) / 5.0)
			let residue: Int = (index * 13) % 11
			let jitter: Double = Double(residue) / 11.0
			return wave + jitter
		}
		let moneyEffective = effectiveSampleSize(chain.map { NotBinary($0) })
		let plainEffective = effectiveSampleSize(chain)
		#expect(moneyEffective == plainEffective)
		let moneyPoints = qqNormalData(chain.map { NotBinary($0) })
		let plainPoints = qqNormalData(chain)
		#expect(Self.differing(moneyPoints.map { $0.theoretical }, plainPoints.map { $0.theoretical }).isEmpty)
		#expect(Self.differing(moneyPoints.map { $0.observed }, plainPoints.map { $0.observed }).isEmpty)
	}

	@Test("Kernel-weighted CCC agrees with Double")
	func kernelCCC() throws {
		let money = try kernelWeightedCCC(
			Self.xs.map { NotBinary($0) }, Self.ys.map { NotBinary($0) },
			target: NotBinary(5), bandwidth: NotBinary(3))
		let plain = try kernelWeightedCCC(Self.xs, Self.ys, target: 5, bandwidth: 3)
		#expect(Self.same(money.ccc, plain.ccc))
		#expect(Self.same(money.lowerBound, plain.lowerBound))
		#expect(Self.same(money.upperBound, plain.upperBound))
	}

	@Test("Posterior summary and response model agree with Double")
	func posteriorAndResponse() throws {
		func chain(_ offset: Int) -> [Double] {
			(0..<120).map { 0.4 + 0.2 * sin(Double($0 + offset) / 7.0) }
		}
		let draws: [[Double]] = [chain(0), chain(31)]
		let money = try summarisePosterior(
			allChainSigmaS: draws.map { $0.map { NotBinary($0) } },
			allChainSigmaR: draws.map { $0.map { NotBinary($0) } },
			allChainSigmaE: draws.map { $0.map { NotBinary($0) } },
			allChainICC: draws.map { $0.map { NotBinary($0) } })
		let plain = try summarisePosterior(
			allChainSigmaS: draws, allChainSigmaR: draws, allChainSigmaE: draws, allChainICC: draws)
		#expect(Self.same(money.iccMean, plain.iccMean))
		#expect(Self.same(money.iccMedian, plain.iccMedian))
		#expect(Self.same(money.iccCredibleInterval.lower, plain.iccCredibleInterval.lower))
		#expect(Self.same(money.iccCredibleInterval.upper, plain.iccCredibleInterval.upper))

		let predictors: [[Double]] = Self.xs.map { [$0] }
		let responded: [Bool] = Self.xs.enumerated().map { index, x in x + Double((index * 3) % 7) - 3.0 > 5.0 }
		let moneyModel = try ResponseModel<NotBinary>(
			predictors: predictors.map { $0.map { NotBinary($0) } }, responded: responded)
		let plainModel = try ResponseModel<Double>(predictors: predictors, responded: responded)
		let moneyScores = try #require(moneyModel.score(predictors.map { $0.map { NotBinary($0) } }))
		let plainScores = try #require(plainModel.score(predictors))
		#expect(Self.differing(moneyScores, plainScores).isEmpty)
		let moneyBreakEven = try #require(moneyModel.breakEvenPropensity(contactCost: NotBinary(2), marginPerResponse: NotBinary(30)))
		let plainBreakEven = try #require(plainModel.breakEvenPropensity(contactCost: 2, marginPerResponse: 30))
		#expect(Self.same(moneyBreakEven, plainBreakEven))
	}

	@Test("Descriptive statistics text agrees with Double")
	func descriptiveText() {
		#expect(Self.ys.map { NotBinary($0) }.descriptiveStatistics == Self.ys.descriptiveStatistics)
	}
}
