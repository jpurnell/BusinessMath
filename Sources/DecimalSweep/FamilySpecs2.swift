//
//  FamilySpecs2.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-12.
//

import BusinessMathDecimal

/// `lower + fraction (upper - lower)` as a numeral.
@available(anyAppleOS 26.0, *)
func pointWithin(_ lower: String, _ upper: String, fraction: String) -> String {
	let low: RealDecimal128 = RealDecimal128(lower) ?? 0
	let high: RealDecimal128 = RealDecimal128(upper) ?? 1
	let share: RealDecimal128 = RealDecimal128(fraction) ?? RealDecimal128(1) / RealDecimal128(2)
	let width: RealDecimal128 = high - low
	let offset: RealDecimal128 = share * width
	let point: RealDecimal128 = low + offset
	return point.description
}

@available(anyAppleOS 26.0, *)
extension FamilyCases {
	/// Closed-form families on a line, a half line or an interval.
	static let boundedSpecs: [FamilySpec] = [
		locationScaleSpec("Normal", location: "mean", scale: "stdDev"),
		familySpec(
			"LogNormal", small: "logStdDev in 1e-6 to 1e-3", large: "logStdDev in [3, 8)",
			central: { [famNum("logMean", $0.uniform("-2", "2")), famNum("logStdDev", $0.uniform("0.2", "1.5"))] },
			smallDraw: { [famNum("logMean", $0.uniform("-2", "2")), famNum("logStdDev", $0.magnitude(-6 ... -3))] },
			largeDraw: { [famNum("logMean", $0.uniform("-2", "2")), famNum("logStdDev", $0.uniform("3", "8"))] }),
		familySpec(
			"Exponential", small: "lambda in 1e-8 to 1e-4", large: "lambda in 1e4 to 1e8",
			central: { [famNum("lambda", $0.uniform("0.1", "10"))] },
			smallDraw: { [famNum("lambda", $0.magnitude(-8 ... -4))] },
			largeDraw: { [famNum("lambda", $0.magnitude(4 ... 8))] }),
		shapeSpec("Gamma", base: { [famNum("scale", $0.uniform("0.2", "5"))] }, shapes: ["shape"],
			central: ("0.5", "20"), small: ("0.02", "0.2"), large: ("100", "5000")),
		shapeSpec("Beta", base: { _ in [] }, shapes: ["alpha", "beta"],
			central: ("0.5", "10"), small: ("0.02", "0.2"), large: ("100", "2000")),
		shapeSpec("Weibull", base: { [famNum("scale", $0.uniform("0.5", "5"))] }, shapes: ["shape"],
			central: ("0.5", "5"), small: ("0.1", "0.3"), large: ("20", "100")),
		widthSpec("Uniform"),
		widthSpec("Triangular", minKey: "low", maxKey: "high", extra: { draws, lower, upper in
			[famNum("base", pointWithin(lower, upper, fraction: draws.uniform("0.05", "0.95")))]
		}),
		shapeSpec("Pareto", base: { [famNum("scale", $0.uniform("0.5", "5"))] }, shapes: ["shape"],
			central: ("0.5", "8"), small: ("0.05", "0.3"), large: ("30", "100")),
		pertSpec,
		familySpec(
			"Rayleigh", small: "scale 1e-8 to 1e-4", large: "scale 1e4 to 1e8",
			central: { [famNum("scale", $0.uniform("0.5", "5"))] },
			smallDraw: { [famNum("scale", $0.magnitude(-8 ... -4))] },
			largeDraw: { [famNum("scale", $0.magnitude(4 ... 8))] }),
		locationScaleSpec("Logistic", location: "mean", scale: "stdDev"),
		locationScaleSpec("HypSecant", location: "loc", scale: "scale"),
		shapeSpec("Kumaraswamy", base: { draws in
			let bounds = draws.interval(low: ("-5", "5"), span: ("1", "20"))
			return [famNum("min", bounds.0), famNum("max", bounds.1)]
		}, shapes: ["shape1", "shape2"], central: ("0.5", "6"), small: ("0.05", "0.3"), large: ("30", "100")),
		doubleTriangularSpec
	]

	/// PERT: the weight on the mode is the extreme.
	private static let pertSpec: FamilySpec = {
		func drawer(_ weight: (String, String)) -> FamilyDrawer {
			{ draws in
				let bounds = draws.interval(low: ("-5", "5"), span: ("2", "20"))
				let likely = pointWithin(bounds.0, bounds.1, fraction: draws.uniform("0.1", "0.9"))
				return [famNum("min", bounds.0), famNum("likely", likely), famNum("max", bounds.1),
						famNum("lambda", draws.uniform(weight.0, weight.1))]
			}
		}
		return familySpec(
			"Pert", small: "lambda in [0.01, 0.1)", large: "lambda in [50, 200)",
			central: drawer(("2", "6")), smallDraw: drawer(("0.01", "0.1")), largeDraw: drawer(("50", "200")))
	}()

	/// Double triangular: the mass below the mode is the extreme.
	private static let doubleTriangularSpec: FamilySpec = {
		func drawer(_ mass: @escaping @Sendable (inout SweepDraws) -> String) -> FamilyDrawer {
			{ draws in
				let bounds = draws.interval(low: ("-5", "5"), span: ("2", "20"))
				let likely = pointWithin(bounds.0, bounds.1, fraction: draws.uniform("0.1", "0.9"))
				return [famNum("min", bounds.0), famNum("likely", likely), famNum("max", bounds.1), famNum("p", mass(&draws))]
			}
		}
		return familySpec(
			"DoubleTriangular", small: "p in 1e-3 to 1e-2", large: "p = 1 - d e-k, k 3 to 6",
			central: drawer { $0.uniform("0.1", "0.9") },
			smallDraw: drawer { $0.uniform("0.001", "0.01") },
			largeDraw: drawer { $0.underOne(kLow: 3, kHigh: 6) })
	}()

	/// The tabulated continuous families and the two fits: a support width that is tiny or huge, and a fit's shape.
	static let tableSpecs: [FamilySpec] = [
		cumulSpec, generalSpec, histogramSpec, metalogSpec, momentFitSpec
	]

	/// The lower and upper bound of a table's support, with the width in `exponents` (`nil` for 5 to 30).
	private static func tableBounds(_ draws: inout SweepDraws, exponents: ClosedRange<Int>?) -> (String, String) {
		let lower = draws.uniform("-10", "0")
		let width = exponents.map { draws.magnitude($0) } ?? draws.uniform("5", "30")
		return (lower, decimalSum(lower, width))
	}

	/// `weights`, a list of `count` numerals uniform on [0.1, 10).
	private static func positiveList(_ draws: inout SweepDraws, _ count: Int) -> [String] {
		draws.uniformList(count: count, low: "0.1", high: "10")
	}

	private static let cumulSpec: FamilySpec = {
		func drawer(_ exponents: ClosedRange<Int>?) -> FamilyDrawer {
			{ draws in
				let bounds = tableBounds(&draws, exponents: exponents)
				let count = draws.integer(in: 1 ... 6)
				let values = draws.sortedUniform(count: count, low: bounds.0, high: bounds.1)
				let probabilities = draws.sortedUniform(count: count, low: "0.01", high: "0.99")
				return [famNum("lower", bounds.0), famNum("upper", bounds.1),
						FamilyParameter(name: "values", value: .numbers(values)),
						FamilyParameter(name: "probabilities", value: .numbers(probabilities))]
			}
		}
		return familySpec(
			"Cumul", small: "support width 1e-8 to 1e-5", large: "support width 1e5 to 1e8",
			central: drawer(nil), smallDraw: drawer(-8 ... -5), largeDraw: drawer(5 ... 8))
	}()

	private static let generalSpec: FamilySpec = {
		func drawer(_ exponents: ClosedRange<Int>?) -> FamilyDrawer {
			{ draws in
				let bounds = tableBounds(&draws, exponents: exponents)
				let count = draws.integer(in: 2 ... 6)
				let values = draws.sortedUniform(count: count, low: bounds.0, high: bounds.1)
				let weights = positiveList(&draws, count)
				return [famNum("lower", bounds.0), famNum("upper", bounds.1),
						FamilyParameter(name: "values", value: .numbers(values)),
						FamilyParameter(name: "weights", value: .numbers(weights))]
			}
		}
		return familySpec(
			"General", small: "support width 1e-8 to 1e-5", large: "support width 1e5 to 1e8",
			central: drawer(nil), smallDraw: drawer(-8 ... -5), largeDraw: drawer(5 ... 8))
	}()

	private static let histogramSpec: FamilySpec = {
		func drawer(_ exponents: ClosedRange<Int>?, bins: ClosedRange<Int>) -> FamilyDrawer {
			{ draws in
				let bounds = tableBounds(&draws, exponents: exponents)
				let count = draws.integer(in: bins)
				let weights = positiveList(&draws, count)
				return [famNum("min", bounds.0), famNum("max", bounds.1),
						FamilyParameter(name: "weights", value: .numbers(weights))]
			}
		}
		return familySpec(
			"Histogram", small: "support width 1e-8 to 1e-5, 1 to 2 bins", large: "support width 1e5 to 1e8, 100 to 300 bins",
			central: drawer(nil, bins: 2 ... 10), smallDraw: drawer(-8 ... -5, bins: 1 ... 2),
			largeDraw: drawer(5 ... 8, bins: 100 ... 300))
	}()

	/// A metalog: 2 to 6 coefficients, a scale `a2` that is the extreme, the higher terms small multiples of it so the
	/// quantile stays increasing, and a boundedness drawn from the four kinds.
	private static let metalogSpec: FamilySpec = {
		func drawer(_ scale: @escaping @Sendable (inout SweepDraws, Bool) -> String) -> FamilyDrawer {
			{ draws in
				let kind = draws.integer(in: 0 ... 3)
				let count = draws.integer(in: 2 ... 6)
				let a1 = draws.uniform("-10", "10")
				let a2 = scale(&draws, kind == 0)
				var coefficients: [String] = [a1, a2]
				for index in 3 ... max(count, 3) where index <= count {
					let limit = index <= 4 ? "0.15" : "0.03"
					let factor = draws.uniform("-" + limit, limit)
					coefficients.append(decimalProduct(a2, factor))
				}
				let lower = draws.uniform("-10", "0")
				let upper = decimalSum(lower, draws.uniform("5", "50"))
				let boundedness: FamilyValue
				switch kind {
				case 0: boundedness = .bounds("unbounded", [])
				case 1: boundedness = .bounds("below", [lower])
				case 2: boundedness = .bounds("above", [upper])
				default: boundedness = .bounds("bounded", [lower, upper])
				}
				return [FamilyParameter(name: "coefficients", value: .numbers(coefficients)),
						FamilyParameter(name: "boundedness", value: boundedness)]
			}
		}
		return familySpec(
			"Metalog", small: "scale coefficient 1e-6 to 1e-3", large: "scale coefficient 1e3 to 1e6 (10 to 40 if bounded)",
			central: drawer { draws, _ in draws.uniform("0.5", "5") },
			smallDraw: drawer { draws, _ in draws.magnitude(-6 ... -3) },
			largeDraw: drawer { draws, unbounded in unbounded ? draws.magnitude(3 ... 6) : draws.uniform("10", "40") })
	}()

	/// A moment fit: mean, deviation, skewness and a kurtosis `skewness^2 + 1 + excess`; ten cases share each fit.
	private static let momentFitSpec: FamilySpec = {
		func drawer(skew: (String, String), excess: (String, String)) -> FamilyDrawer {
			{ draws in
				let mean = draws.uniform("-50", "50")
				let deviation = draws.uniform("0.5", "20")
				let skewness = draws.uniform(skew.0, skew.1)
				let square = decimalProduct(skewness, skewness)
				let kurtosis = decimalSum(decimalSum(square, "1"), draws.uniform(excess.0, excess.1))
				return [famNum("mean", mean), famNum("standardDeviation", deviation), famNum("skewness", skewness),
						famNum("kurtosis", kurtosis)]
			}
		}
		return familySpec(
			"MomentFit", reuse: 10, small: "near normal: skewness within 0.05, kurtosis within 0.05 of 3",
			large: "skewness 1 to 2.5, excess kurtosis 10 to 40 over the bound",
			central: drawer(skew: ("-1", "1"), excess: ("1.5", "6")),
			smallDraw: drawer(skew: ("-0.05", "0.05"), excess: ("1.95", "2.05")),
			largeDraw: drawer(skew: ("1", "2.5"), excess: ("10", "40")))
	}()
}
