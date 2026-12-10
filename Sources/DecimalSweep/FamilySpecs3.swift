//
//  FamilySpecs3.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-12.
//

import BusinessMathDecimal

@available(anyAppleOS 26.0, *)
extension FamilyCases {
	/// The discrete families: the count families, then the three tables.
	static let discreteSpecs: [FamilySpec] = [
		familySpec(
			"Poisson", kind: .discrete, small: "lambda in 1e-6 to 1e-2", large: "lambda in [500, 20000)",
			central: { [famNum("lambda", $0.uniform("0.5", "50"))] },
			smallDraw: { [famNum("lambda", $0.magnitude(-6 ... -2))] },
			largeDraw: { [famNum("lambda", $0.uniform("500", "20000"))] }),
		hyperGeometricSpec,
		familySpec(
			"NegativeBinomial", kind: .discrete, small: "1 to 3 successes, p in 1e-4 to 1e-2",
			large: "100 to 5000 successes, p in [0.2, 0.9)",
			central: { [famInt("successes", $0.integer(in: 1 ... 30)), famNum("p", $0.uniform("0.05", "0.95"))] },
			smallDraw: { [famInt("successes", $0.integer(in: 1 ... 3)), famNum("p", $0.magnitude(-4 ... -2))] },
			largeDraw: { [famInt("successes", $0.integer(in: 100 ... 5000)), famNum("p", $0.uniform("0.2", "0.9"))] }),
		familySpec(
			"Logarithmic", kind: .discrete, reuse: 5, small: "p in 1e-6 to 1e-3", large: "p = 1 - d e-k, k 2 to 4",
			central: { [famNum("p", $0.uniform("0.05", "0.95"))] },
			smallDraw: { [famNum("p", $0.magnitude(-6 ... -3))] },
			largeDraw: { [famNum("p", $0.underOne(kLow: 2, kHigh: 4))] }),
		familySpec(
			"Geometric", kind: .discrete, small: "p in 1e-6 to 1e-3", large: "p = 1 - d e-k, k 3 to 12",
			central: { [famNum("p", $0.uniform("0.05", "0.95"))] },
			smallDraw: { [famNum("p", $0.magnitude(-6 ... -3))] },
			largeDraw: { [famNum("p", $0.underOne(kLow: 3, kHigh: 12))] }),
		discreteSpec, discreteUniformSpec, cumulativeDiscreteSpec
	]

	/// Hypergeometric: the population is the extreme; ten cases share a parameter set so the oracle's cumulative table is built once.
	private static let hyperGeometricSpec: FamilySpec = {
		func drawer(_ population: ClosedRange<Int>) -> FamilyDrawer {
			{ draws in
				let total = draws.integer(in: population)
				let draw = draws.integer(in: 1 ... (total - 1))
				let successes = draws.integer(in: 1 ... (total - 1))
				return [famInt("draws", draw), famInt("successes", successes), famInt("population", total)]
			}
		}
		return familySpec(
			"HyperGeometric", kind: .discrete, reuse: 10, small: "population 5 to 30", large: "population 2000 to 10000",
			central: drawer(10 ... 200), smallDraw: drawer(5 ... 30), largeDraw: drawer(2000 ... 10_000))
	}()

	/// A table of weighted outcomes.
	private static let discreteSpec: FamilySpec = {
		func drawer(count: ClosedRange<Int>, ratio: Bool) -> FamilyDrawer {
			{ draws in
				let size = draws.integer(in: count)
				let values = draws.uniformList(count: size, low: "-10", high: "10")
				var weights: [String] = draws.uniformList(count: size, low: "0.1", high: "10")
				if ratio, size >= 2 { weights[0] = draws.magnitude(-8 ... -4) }
				return [FamilyParameter(name: "values", value: .numbers(values)),
						FamilyParameter(name: "weights", value: .numbers(weights))]
			}
		}
		return familySpec(
			"Discrete", kind: .discrete, small: "2 outcomes, one weight 1e-8 to 1e-4 of the other",
			large: "50 to 200 outcomes",
			central: drawer(count: 3 ... 8, ratio: false), smallDraw: drawer(count: 2 ... 2, ratio: true),
			largeDraw: drawer(count: 50 ... 200, ratio: false))
	}()

	/// Equally likely outcomes `1 ... n`.
	private static let discreteUniformSpec: FamilySpec = {
		func drawer(_ count: ClosedRange<Int>) -> FamilyDrawer {
			{ draws in
				let size = draws.integer(in: count)
				let values: [String] = (1 ... max(size, 1)).map { String($0) }
				return [FamilyParameter(name: "values", value: .numbers(values))]
			}
		}
		return familySpec(
			"DiscreteUniform", kind: .discrete, small: "1 to 2 outcomes", large: "500 to 5000 outcomes",
			central: drawer(2 ... 20), smallDraw: drawer(1 ... 2), largeDraw: drawer(500 ... 5000))
	}()

	/// Integer outcomes with a cumulative probability table ending at one.
	private static let cumulativeDiscreteSpec: FamilySpec = {
		func drawer(count: ClosedRange<Int>, firstTiny: Bool) -> FamilyDrawer {
			{ draws in
				let size = draws.integer(in: count)
				var value = draws.integer(in: -5 ... 5)
				var values: [Int] = []
				for _ in 0..<size {
					values.append(value)
					value += draws.integer(in: 1 ... 4)
				}
				var cumulative: [String] = draws.sortedUniform(count: size - 1, low: "0.01", high: "0.99")
				if firstTiny, !cumulative.isEmpty { cumulative[0] = draws.magnitude(-8 ... -4) }
				cumulative.append("1")
				return [FamilyParameter(name: "values", value: .integers(values)),
						FamilyParameter(name: "cumulative", value: .numbers(cumulative))]
			}
		}
		return familySpec(
			"CumulativeDiscrete", kind: .discrete, small: "2 outcomes, the first of probability 1e-8 to 1e-4",
			large: "100 to 300 outcomes",
			central: drawer(count: 3 ... 10, firstTiny: false), smallDraw: drawer(count: 2 ... 2, firstTiny: true),
			largeDraw: drawer(count: 100 ... 300, firstTiny: false))
	}()

	/// The non-central F and the Nelson-Siegel curve.
	static let otherSpecs: [FamilySpec] = [nonCentralFSpec, nelsonSiegelSpec]

	/// Non-central F: `x` is the central F's quantile at `p` moved by the non-centrality, times a factor on [0.5, 1.5).
	private static let nonCentralFSpec: FamilySpec = {
		func drawer(df: ClosedRange<Int>, lambda: @escaping @Sendable (inout SweepDraws) -> String) -> FamilyDrawer {
			{ draws in
				[famInt("df1", draws.integer(in: df)), famInt("df2", draws.integer(in: df)),
				 famNum("lambda", lambda(&draws)), famNum("factor", draws.uniform("0.5", "1.5"))]
			}
		}
		return familySpec(
			"NonCentralF", kind: .nonCentralF, small: "lambda in 1e-6 to 1e-3, degrees of freedom 1 to 10",
			large: "lambda in [1000, 10000)",
			central: drawer(df: 1 ... 60) { $0.uniform("0.1", "50") },
			smallDraw: drawer(df: 1 ... 10) { $0.magnitude(-6 ... -3) },
			largeDraw: drawer(df: 1 ... 60) { $0.uniform("1000", "10000") })
	}()

	/// Nelson-Siegel: the maturity and the curve's decay are the regions. Region 1 is the short end,
	/// maturities `d e-k` with `k` 3 to 25; region 2 the long end, 30 to 200 years.
	private static let nelsonSiegelSpec: FamilySpec = FamilySpec(
		name: "NelsonSiegel", kind: .nelsonSiegel, reuse: 1,
		labels: [
			"maturity in [0.1, 30) years, decay 0.5 to 5",
			"short end: maturity d e-k years, k 3 to 25",
			"long end: maturity in [30, 200) years",
			"decay lambda in [0.01, 0.1); p unused",
			"decay lambda in [20, 100); p unused"
		]) { draws, region in
		let beta0 = draws.uniform("0.01", "0.08")
		let beta1 = draws.uniform("-0.05", "0.05")
		let beta2 = draws.uniform("-0.05", "0.05")
		let lambda: String
		switch region {
		case 3: lambda = draws.uniform("0.01", "0.1")
		case 4: lambda = draws.uniform("20", "100")
		default: lambda = draws.uniform("0.5", "5")
		}
		let tau: String
		switch region {
		case 1: tau = draws.tiny(kLow: 3, kHigh: 25)
		case 2: tau = draws.uniform("30", "200")
		default: tau = draws.uniform("0.1", "30")
		}
		let years = draws.integer(in: 1 ... 40)
		let frequencies: [Int] = [1, 2, 4, 12]
		let frequency = frequencies[draws.integer(in: 0 ... 3)]
		let coupon = draws.uniform("0.01", "0.1")
		return [famNum("beta0", beta0), famNum("beta1", beta1), famNum("beta2", beta2), famNum("lambda", lambda),
				famNum("tau", tau), famInt("years", years), famInt("frequency", frequency), famNum("coupon", coupon)]
	}
}
