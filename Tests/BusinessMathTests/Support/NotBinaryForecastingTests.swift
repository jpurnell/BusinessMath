import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// Forecast evaluation, ETS fitting and stationarity tests over a number type other than `Double`.
///
/// `NotBinary` is `Real` but not `BinaryFloatingPoint` and forwards to `Double`, so every
/// answer must equal the `Double` answer bit for bit.
@Suite("Generic forecasting and time-series diagnostics")
struct NotBinaryForecastingTests {

	/// A trending, seasonal series with a deterministic wobble. No random values.
	private static let values: [Double] = (0..<36).map { (index: Int) -> Double in
		let step: Double = Double(index)
		let trend: Double = 100.0 + 1.5 * step
		let angle: Double = step * Double.pi / 2.0
		let season: Double = 8.0 * sin(angle)
		let residue: Int = (index * 7) % 5
		let wobble: Double = Double(residue) - 2.0
		let level: Double = trend + season
		return level + wobble
	}

	private static func series<T: Real & Sendable & Codable>(_ type: T.Type) -> TimeSeries<T> {
		let periods = (0..<values.count).map { Period.month(year: 2025 + $0 / 12, month: 1 + $0 % 12) }
		return TimeSeries(periods: periods, values: values.map { realValue(of: $0) })
	}

	private static func same(_ money: NotBinary, _ plain: Double) -> Bool {
		money.value.bitPattern == plain.bitPattern
	}

	@Test("Forecastability agrees with Double")
	func forecastability() throws {
		let money = try Self.series(NotBinary.self).forecastability()
		let plain = try Self.series(Double.self).forecastability()
		#expect(Self.same(money.spectralEntropy, plain.spectralEntropy))
		#expect(Self.same(money.forecastability, plain.forecastability))
		#expect(money.verdict == plain.verdict)
	}

	@Test("ADF and KPSS agree with Double")
	func stationarity() throws {
		let adfMoney = try Self.series(NotBinary.self).augmentedDickeyFuller(lag: 1)
		let adfPlain = try Self.series(Double.self).augmentedDickeyFuller(lag: 1)
		#expect(Self.same(adfMoney.statistic, adfPlain.statistic))
		#expect(Self.same(adfMoney.pValue, adfPlain.pValue))
		#expect(adfMoney.usedLag == adfPlain.usedLag)

		let kpssMoney = try Self.series(NotBinary.self).kpss()
		let kpssPlain = try Self.series(Double.self).kpss()
		#expect(Self.same(kpssMoney.statistic, kpssPlain.statistic))
		#expect(Self.same(kpssMoney.pValue, kpssPlain.pValue))
		#expect(kpssMoney.isStationary == kpssPlain.isStationary)
	}

	@Test("MASE agrees with Double")
	func scaledError() throws {
		func score<T: Real & Sendable & Codable>(_ type: T.Type) -> T? {
			let all = Self.series(type)
			let valuesArray = all.valuesArray
			let periods = all.periods
			let training = TimeSeries(periods: Array(periods[0..<30]), values: Array(valuesArray[0..<30]))
			let actual = TimeSeries(periods: Array(periods[30...]), values: Array(valuesArray[30...]))
			let forecast = TimeSeries(
				periods: Array(periods[30...]),
				values: Array(valuesArray[30...]).map { $0 + realValue(of: 1.5) })
			return actual.mase(against: forecast, training: training, seasonLength: 4)
		}
		guard let money = score(NotBinary.self), let plain = score(Double.self) else {
			Issue.record("MASE was nil: the training series should have a non-degenerate naive scale")
			return
		}
		#expect(Self.same(money, plain))
		// A constant 1.5 error against a four-step naive scale of about 6 (trend 1.5 a step).
		let lowest: Double = 0.1
		let highest: Double = 0.5
		#expect(plain > lowest && plain < highest, "MASE \(plain) outside the expected band")
	}

	@Test("Backtest and empirical intervals agree with Double")
	func backtest() throws {
		func run<T: Real & Sendable & Codable>(_ type: T.Type) throws -> (BacktestReport<T>, ForecastWithConfidence<T>) {
			let all = Self.series(type)
			let report = try all.backtest(
				NaiveForecaster<T>(),
				config: BacktestConfig(initialTrainSize: 24, horizon: 3, step: 2))
			let ahead = TimeSeries(
				periods: Array(all.periods[0..<3]),
				values: Array(all.valuesArray[0..<3]))
			let level: T = realValue(of: 0.9)
			return (report, try report.empiricalIntervals(around: ahead, confidenceLevel: level))
		}
		let (moneyReport, moneyBands) = try run(NotBinary.self)
		let (plainReport, plainBands) = try run(Double.self)
		#expect(moneyReport.foldCount == plainReport.foldCount)
		#expect(Self.same(moneyReport.rmse, plainReport.rmse))
		#expect(Self.same(moneyReport.mae, plainReport.mae))
		#expect(Self.same(moneyReport.mape, plainReport.mape))
		var differing: [Int] = []
		for index in 0..<plainBands.lowerBound.valuesArray.count {
			if !Self.same(moneyBands.lowerBound.valuesArray[index], plainBands.lowerBound.valuesArray[index])
				|| !Self.same(moneyBands.upperBound.valuesArray[index], plainBands.upperBound.valuesArray[index]) {
				differing.append(index)
			}
		}
		#expect(differing.isEmpty, "interval differs at \(differing)")
	}

	@Test("ETS fit agrees with Double")
	func etsFit() throws {
		let money = try Self.series(NotBinary.self).fitETS(seasonality: .periods(4))
		let plain = try Self.series(Double.self).fitETS(seasonality: .periods(4))
		#expect(Self.same(money.alpha, plain.alpha))
		#expect(Self.same(money.beta, plain.beta))
		#expect(Self.same(money.gamma, plain.gamma))
		#expect(money.convergence.objective.bitPattern == plain.convergence.objective.bitPattern)
		#expect(Self.same(money.errors.rmse, plain.errors.rmse))
	}
}
