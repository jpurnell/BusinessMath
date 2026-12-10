//
//  FamilySpecs.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-12.
//

import BusinessMathDecimal

/// A draw of one family's parameters.
@available(anyAppleOS 26.0, *)
typealias FamilyDrawer = @Sendable (inout SweepDraws) -> [FamilyParameter]

/// A numeral parameter.
@available(anyAppleOS 26.0, *)
func famNum(_ name: String, _ numeral: String) -> FamilyParameter {
	FamilyParameter(name: name, value: .number(numeral))
}

/// An integer parameter.
@available(anyAppleOS 26.0, *)
func famInt(_ name: String, _ value: Int) -> FamilyParameter {
	FamilyParameter(name: name, value: .integer(value))
}

/// The five region labels: three fixed, two named by the family.
@available(anyAppleOS 26.0, *)
func familyLabels(small: String, large: String) -> [String] {
	[
		"central parameters, p in [0.001, 0.999)",
		"central parameters, lower tail p = d e-k, k 3 to 25",
		"central parameters, upper tail p = 1 - d e-k, k 3 to 25",
		small + "; p central or either tail",
		large + "; p central or either tail"
	]
}

/// A family whose regions 0 to 2 use `central`, region 3 `small` and region 4 `large`.
@available(anyAppleOS 26.0, *)
func familySpec(
	_ name: String, kind: FamilyKind = .continuous, reuse: Int = 1, small: String, large: String,
	central: @escaping FamilyDrawer, smallDraw: @escaping FamilyDrawer, largeDraw: @escaping FamilyDrawer
) -> FamilySpec {
	FamilySpec(name: name, kind: kind, reuse: reuse, labels: familyLabels(small: small, large: large)) { draws, region in
		switch region {
		case 3: return smallDraw(&draws)
		case 4: return largeDraw(&draws)
		default: return central(&draws)
		}
	}
}

/// A location and a scale; the extremes are a scale of 1e-8 to 1e-4 and of 1e4 to 1e8.
@available(anyAppleOS 26.0, *)
func locationScaleSpec(_ name: String, location: String = "location", scale: String = "scale", centralScale: (String, String) = ("0.5", "5")) -> FamilySpec {
	familySpec(
		name, small: "\(scale) in 1e-8 to 1e-4", large: "\(scale) in 1e4 to 1e8",
		central: { [famNum(location, $0.uniform("-10", "10")), famNum(scale, $0.uniform(centralScale.0, centralScale.1))] },
		smallDraw: { [famNum(location, $0.uniform("-1", "1")), famNum(scale, $0.magnitude(-8 ... -4))] },
		largeDraw: { [famNum(location, $0.uniform("-1000", "1000")), famNum(scale, $0.magnitude(4 ... 8))] })
}

/// A family with fixed leading parameters and shape parameters drawn on a range per region.
@available(anyAppleOS 26.0, *)
func shapeSpec(
	_ name: String, base: @escaping FamilyDrawer, shapes: [String],
	central: (String, String), small: (String, String), large: (String, String)
) -> FamilySpec {
	func drawer(_ range: (String, String)) -> FamilyDrawer {
		{ draws in
			var parameters: [FamilyParameter] = base(&draws)
			for shape in shapes { parameters.append(famNum(shape, draws.uniform(range.0, range.1))) }
			return parameters
		}
	}
	let names: String = shapes.joined(separator: ", ")
	return familySpec(
		name, small: "\(names) in [\(small.0), \(small.1))", large: "\(names) in [\(large.0), \(large.1))",
		central: drawer(central), smallDraw: drawer(small), largeDraw: drawer(large))
}

/// A bounded-support family: `[min, max]` with its width on a range per region, plus `extra` parameters.
@available(anyAppleOS 26.0, *)
func widthSpec(
	_ name: String, minKey: String = "min", maxKey: String = "max",
	extra: @escaping @Sendable (inout SweepDraws, String, String) -> [FamilyParameter] = { _, _, _ in [] },
	small: (Int, Int) = (-10, -6), large: (Int, Int) = (6, 12)
) -> FamilySpec {
	familySpec(
		name, small: "support width 1e\(small.0) to 1e\(small.1)", large: "support width 1e\(large.0) to 1e\(large.1)",
		central: { draws in
			let bounds = draws.interval(low: ("-10", "10"), span: ("0.5", "20"))
			return [famNum(minKey, bounds.0), famNum(maxKey, bounds.1)] + extra(&draws, bounds.0, bounds.1)
		},
		smallDraw: { draws in
			let lower = draws.uniform("-10", "10")
			let width = draws.magnitude(small.0 ... small.1)
			let upper = decimalSum(lower, width)
			return [famNum(minKey, lower), famNum(maxKey, upper)] + extra(&draws, lower, upper)
		},
		largeDraw: { draws in
			let lower = draws.uniform("-10", "10")
			let width = draws.magnitude(large.0 ... large.1)
			let upper = decimalSum(lower, width)
			return [famNum(minKey, lower), famNum(maxKey, upper)] + extra(&draws, lower, upper)
		})
}

@available(anyAppleOS 26.0, *)
extension FamilyCases {
	/// Every family of the sweep, in table order.
	static let specs: [FamilySpec] = continuousSpecs + boundedSpecs + tableSpecs + discreteSpecs + otherSpecs

	/// Location, scale and shape families, and the gamma, beta and Student families.
	private static let continuousSpecs: [FamilySpec] = {
		let locationScale: FamilyDrawer = { [famNum("location", $0.uniform("-5", "5")), famNum("scale", $0.uniform("0.5", "5"))] }
		let scaleOnly: FamilyDrawer = { [famNum("scale", $0.uniform("0.5", "5"))] }
		let pair: (String, String) = ("0.8", "6")
		return [
			locationScaleSpec("Cauchy"),
			locationScaleSpec("Laplace"),
			locationScaleSpec("Levy"),
			shapeSpec("Burr12", base: locationScale, shapes: ["shape1", "shape2"],
				central: pair, small: ("0.05", "0.3"), large: ("30", "100")),
			shapeSpec("Dagum", base: locationScale, shapes: ["shape1", "shape2"],
				central: pair, small: ("0.05", "0.3"), large: ("30", "100")),
			shapeSpec("LogLogistic", base: locationScale, shapes: ["shape"],
				central: pair, small: ("0.05", "0.3"), large: ("30", "100")),
			reciprocalSpec,
			shapeSpec("Pareto2", base: scaleOnly, shapes: ["shape"],
				central: ("0.5", "8"), small: ("0.05", "0.3"), large: ("30", "100")),
			locationScaleSpec("MaxExtreme"),
			locationScaleSpec("MinExtreme"),
			shapeSpec("Frechet", base: locationScale, shapes: ["shape"],
				central: ("0.5", "8"), small: ("0.05", "0.3"), large: ("30", "100")),
			inverseGaussianSpec,
			shapeSpec("JohnsonSB", base: { draws in
				let bounds = draws.interval(low: ("-5", "5"), span: ("1", "20"))
				return [famNum("shape1", draws.uniform("-2", "2")), famNum("min", bounds.0), famNum("max", bounds.1)]
			}, shapes: ["shape2"], central: ("0.5", "3"), small: ("0.05", "0.2"), large: ("10", "50")),
			shapeSpec("JohnsonSU", base: { draws in
				[famNum("shape1", draws.uniform("-2", "2")), famNum("location", draws.uniform("-5", "5")),
				 famNum("scale", draws.uniform("0.5", "5"))]
			}, shapes: ["shape2"], central: ("0.5", "3"), small: ("0.05", "0.2"), large: ("10", "50")),
			shapeSpec("FatigueLife", base: locationScale, shapes: ["shape"],
				central: ("0.3", "2"), small: ("0.01", "0.1"), large: ("3", "10")),
			familySpec(
				"Erf", small: "h in 1e-6 to 1e-3", large: "h in 1e3 to 1e6",
				central: { [famNum("h", $0.uniform("0.2", "5"))] },
				smallDraw: { [famNum("h", $0.magnitude(-6 ... -3))] },
				largeDraw: { [famNum("h", $0.magnitude(3 ... 6))] }),
			familySpec(
				"Erlang", small: "1 stage, scale 1e-6 to 1e-3", large: "200 to 2000 stages",
				central: { [famInt("stages", $0.integer(in: 1 ... 20)), famNum("scale", $0.uniform("0.2", "5"))] },
				smallDraw: { [famInt("stages", 1), famNum("scale", $0.magnitude(-6 ... -3))] },
				largeDraw: { [famInt("stages", $0.integer(in: 200 ... 2000)), famNum("scale", $0.uniform("0.2", "5"))] }),
			shapeSpec("Pearson5", base: { [famNum("beta", $0.uniform("0.5", "5"))] }, shapes: ["alpha"],
				central: ("0.8", "8"), small: ("0.05", "0.3"), large: ("30", "300")),
			shapeSpec("Pearson6", base: { [famNum("beta", $0.uniform("0.5", "5"))] }, shapes: ["alpha1", "alpha2"],
				central: ("0.8", "8"), small: ("0.05", "0.3"), large: ("30", "300")),
			shapeSpec("BetaGeneralised", base: { draws in
				let bounds = draws.interval(low: ("-5", "5"), span: ("1", "20"))
				return [famNum("min", bounds.0), famNum("max", bounds.1)]
			}, shapes: ["shape1", "shape2"], central: ("0.8", "8"), small: ("0.05", "0.3"), large: ("30", "300")),
			betaSubjectiveSpec,
			myersonSpec,
			shapeSpec("ChiSquared", base: { _ in [] }, shapes: ["degreesOfFreedom"],
				central: ("0.5", "50"), small: ("0.05", "0.3"), large: ("1000", "100000")),
			integerPairSpec("F", keys: ["df1", "df2"], central: 1 ... 60, small: 1 ... 2, large: 1000 ... 100_000),
			integerPairSpec("T", keys: ["degreesOfFreedom"], central: 1 ... 60, small: 1 ... 2, large: 1000 ... 1_000_000),
			shapeSpec("StudentT", base: { _ in [] }, shapes: ["degreesOfFreedom"],
				central: ("0.5", "60"), small: ("0.05", "0.3"), large: ("1000", "1000000"))
		]
	}()

	/// Reciprocal: a range whose ratio is the extreme.
	private static let reciprocalSpec: FamilySpec = familySpec(
		"Reciprocal", small: "max/min - 1 in 1e-6 to 1e-3", large: "max/min in 1e8 to 1e15",
		central: { draws in
			let low = draws.uniform("0.1", "10")
			let ratio = draws.uniform("2", "100")
			return [famNum("min", low), famNum("max", decimalProduct(low, ratio))]
		},
		smallDraw: { draws in
			let low = draws.uniform("0.1", "10")
			let excess = draws.magnitude(-6 ... -4)
			return [famNum("min", low), famNum("max", decimalProduct(low, decimalSum("1", excess)))]
		},
		largeDraw: { draws in
			let low = draws.uniform("0.1", "10")
			let ratio = draws.magnitude(8 ... 15)
			return [famNum("min", low), famNum("max", decimalProduct(low, ratio))]
		})

	/// Inverse Gaussian: the shape `lambda` is the extreme.
	private static let inverseGaussianSpec: FamilySpec = familySpec(
		"InverseGaussian", small: "lambda in 1e-6 to 1e-3", large: "lambda in 1e4 to 1e8",
		central: { [famNum("mu", $0.uniform("0.5", "5")), famNum("lambda", $0.uniform("0.5", "10"))] },
		smallDraw: { [famNum("mu", $0.uniform("0.5", "5")), famNum("lambda", $0.magnitude(-6 ... -3))] },
		largeDraw: { [famNum("mu", $0.uniform("0.5", "5")), famNum("lambda", $0.magnitude(4 ... 8))] })

	/// The beta on `[min, max]` whose mean is `(min + lambda likely + max) / (lambda + 2)`.
	private static let betaSubjectiveSpec: FamilySpec = {
		func drawer(_ weight: (String, String)) -> FamilyDrawer {
			{ draws in
				let bounds = draws.interval(low: ("-5", "5"), span: ("2", "20"))
				let fraction = draws.uniform("0.15", "0.85")
				let lambda = draws.uniform(weight.0, weight.1)
				return betaSubjectiveParameters(min: bounds.0, max: bounds.1, fraction: fraction, lambda: lambda)
			}
		}
		return familySpec(
			"BetaSubjective", small: "PERT weight lambda in [0.01, 0.1) (shapes near 1)",
			large: "PERT weight lambda in [50, 200) (shapes in the hundreds)",
			central: drawer(("2", "6")), smallDraw: drawer(("0.01", "0.1")), largeDraw: drawer(("50", "200")))
	}()

	/// The `min`, `likely`, `mean`, `max` of a beta whose mode sits at `fraction` of the range and whose weight is `lambda`.
	static func betaSubjectiveParameters(min: String, max: String, fraction: String, lambda: String) -> [FamilyParameter] {
		let low: RealDecimal128 = RealDecimal128(min) ?? 0
		let high: RealDecimal128 = RealDecimal128(max) ?? 1
		let share: RealDecimal128 = RealDecimal128(fraction) ?? RealDecimal128(1) / RealDecimal128(2)
		let weight: RealDecimal128 = RealDecimal128(lambda) ?? 4
		let width: RealDecimal128 = high - low
		let offset: RealDecimal128 = share * width
		let likely: RealDecimal128 = low + offset
		let weighted: RealDecimal128 = weight * likely
		let numerator: RealDecimal128 = low + weighted + high
		let divisor: RealDecimal128 = weight + 2
		let mean: RealDecimal128 = numerator / divisor
		return [famNum("min", min), famNum("likely", likely.description), famNum("mean", mean.description), famNum("max", max)]
	}

	/// Myerson: the probability the bounds enclose is the extreme.
	private static let myersonSpec: FamilySpec = {
		func drawer(_ probability: @escaping @Sendable (inout SweepDraws) -> String) -> FamilyDrawer {
			{ draws in
				let low = draws.uniform("-5", "5")
				let mode = decimalSum(low, draws.uniform("1", "5"))
				let high = decimalSum(mode, draws.uniform("1", "10"))
				return [famNum("low", low), famNum("mode", mode), famNum("high", high), famNum("probability", probability(&draws))]
			}
		}
		return familySpec(
			"Myerson", small: "probability in [0.5, 0.6)", large: "probability = 1 - d e-k, k 3 to 6",
			central: drawer { $0.uniform("0.8", "0.99") },
			smallDraw: drawer { $0.uniform("0.5", "0.6") },
			largeDraw: drawer { $0.underOne(kLow: 3, kHigh: 6) })
	}()

	/// A family of integer parameters named `keys`, on a range per region.
	private static func integerPairSpec(
		_ name: String, keys: [String], central: ClosedRange<Int>, small: ClosedRange<Int>, large: ClosedRange<Int>
	) -> FamilySpec {
		func drawer(_ range: ClosedRange<Int>) -> FamilyDrawer {
			{ draws in keys.map { famInt($0, draws.integer(in: range)) } }
		}
		return familySpec(
			name, small: "\(keys.joined(separator: ", ")) in \(small.lowerBound) to \(small.upperBound)",
			large: "\(keys.joined(separator: ", ")) in \(large.lowerBound) to \(large.upperBound)",
			central: drawer(central), smallDraw: drawer(small), largeDraw: drawer(large))
	}
}
