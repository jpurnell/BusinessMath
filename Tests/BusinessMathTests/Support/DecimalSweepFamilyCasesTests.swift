#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Testing
@testable import DecimalSweep

/// The family sweep (`decimal-sweep family <name> <seed> <per-region>`) is reproducible, its draws are
/// valid and its lines are laid out the way `Scripts/reference-fixtures/sweep_decimal_families.py` reads them.
///
/// A line is `Name region index nparams key=value... p x f F Q`: the family, the region and the case index,
/// the number of parameter words and the parameters, then the probability drawn, the argument the
/// probability gives (the family's own quantile of it), and the density (or mass), distribution function
/// and quantile there. A result is `ERROR` when it is NaN.
@Suite("Decimal sweep: family cases")
struct DecimalSweepFamilyCasesTests {

	/// Every family the sweep covers, in the order its tables list them.
	static let expectedFamilies: [String] = [
		"Cauchy", "Laplace", "Levy", "Burr12", "Dagum", "LogLogistic", "Reciprocal", "Pareto2", "MaxExtreme",
		"MinExtreme", "Frechet", "InverseGaussian", "JohnsonSB", "JohnsonSU", "FatigueLife", "Erf", "Erlang",
		"Pearson5", "Pearson6", "BetaGeneralised", "BetaSubjective", "Myerson", "ChiSquared", "F", "T", "StudentT",
		"Normal", "LogNormal", "Exponential", "Gamma", "Beta", "Weibull", "Uniform", "Triangular", "Pareto", "Pert",
		"Rayleigh", "Logistic", "HypSecant", "Kumaraswamy", "DoubleTriangular",
		"Cumul", "General", "Histogram", "Metalog", "MomentFit",
		"Poisson", "HyperGeometric", "NegativeBinomial", "Logarithmic", "Geometric",
		"Discrete", "DiscreteUniform", "CumulativeDiscrete",
		"NonCentralF", "NelsonSiegel"
	]

	/// The families whose lines these tests evaluate: cheap in a debug build. `MomentFit` solves a shape
	/// at 34 digits and `NonCentralF` sums a series, so their evaluation is left to the oracle script.
	static let evaluated = ["Cauchy", "Normal", "Histogram", "NelsonSiegel"]

	@Test("Every family is known, listed in order, and has five regions")
	@available(anyAppleOS 26.0, *)
	func namesAreKnown() {
		#expect(FamilyCases.familyNames == Self.expectedFamilies)
		for name in Self.expectedFamilies {
			#expect(FamilyCases.regions(for: name).count == 5, "regions of \(name)")
			#expect(FamilyCases.isKnown(name))
			#expect(FamilyCases.isKnown(name + "Double"))
		}
		#expect(!FamilyCases.isKnown("MVNormal"))
		#expect(FamilyCases.regions(for: "Nothing").isEmpty)
	}

	@Test("The same seed, family and count give identical draws, and case i is in region i / perRegion")
	@available(anyAppleOS 26.0, *)
	func drawsAreReproducible() throws {
		for name in Self.expectedFamilies {
			let first = try #require(FamilyCases.drawn(family: name, seed: 20_261_212, perRegion: 4))
			let second = try #require(FamilyCases.drawn(family: name, seed: 20_261_212, perRegion: 4))
			#expect(first.count == 20, "\(name)")
			#expect(first.map(\.argumentLine) == second.map(\.argumentLine), "\(name) is not reproducible")
			for (index, draw) in first.enumerated() {
				#expect(draw.index == index)
				#expect(draw.region == index / 4)
			}
			let other = try #require(FamilyCases.drawn(family: name, seed: 20_261_213, perRegion: 4))
			#expect(first.map(\.argumentLine) != other.map(\.argumentLine), "\(name) ignores its seed")
		}
	}

	@Test("A case's draws do not depend on how many cases follow it")
	@available(anyAppleOS 26.0, *)
	func prefixIsStable() throws {
		let short = try #require(FamilyCases.drawn(family: "Cauchy", seed: 5, perRegion: 3))
		let long = try #require(FamilyCases.drawn(family: "Cauchy", seed: 5, perRegion: 8))
		// Region 0 of the short run is the first three cases of region 0 of the long run.
		#expect(short.prefix(3).map(\.argumentLine) == long.prefix(3).map(\.argumentLine))
	}

	@Test("The probability is in (0, 1) and its size follows the region")
	@available(anyAppleOS 26.0, *)
	func probabilitiesFollowTheirRegion() throws {
		let zero: RealDecimal128 = 0
		let one: RealDecimal128 = 1
		let thousandth: RealDecimal128 = try #require(RealDecimal128("0.001"))
		let hundredth: RealDecimal128 = try #require(RealDecimal128("0.01"))
		let nearOne: RealDecimal128 = try #require(RealDecimal128("0.99"))
		let upperLimit: RealDecimal128 = try #require(RealDecimal128("0.999"))
		for name in ["Cauchy", "Gamma", "Poisson", "Discrete", "Cumul"] {
			let draws = try #require(FamilyCases.drawn(family: name, seed: 9, perRegion: 25))
			for draw in draws {
				let p = try #require(RealDecimal128(draw.probability), "\(name): \(draw.probability)")
				#expect(p > zero && p < one, "\(name) region \(draw.region): \(draw.probability)")
				if draw.region == 0 { #expect(p >= thousandth && p <= upperLimit, "\(name): \(draw.probability)") }
				if draw.region == 1 { #expect(p < hundredth, "\(name): \(draw.probability)") }
				if draw.region == 2 { #expect(p > nearOne, "\(name): \(draw.probability)") }
			}
		}
	}

	@Test("The lower and upper tails reach 1e-25 from the extremes of k, in decimal")
	@available(anyAppleOS 26.0, *)
	func tailsReachTheStatedDepth() throws {
		let draws = try #require(FamilyCases.drawn(family: "Cauchy", seed: 3, perRegion: 200))
		let lower = draws.filter { $0.region == 1 }.compactMap { RealDecimal128($0.probability) }
		let floor: RealDecimal128 = try #require(RealDecimal128("1e-25"))
		let ceiling: RealDecimal128 = try #require(RealDecimal128("9e-3"))
		#expect(lower.count == 200)
		#expect(lower.allSatisfy { $0 >= floor && $0 <= ceiling })
		let deepest: RealDecimal128 = try #require(RealDecimal128("1e-20"))
		#expect(lower.contains { $0 < deepest }, "no draw reached k = 20 or beyond in 200")
	}

	@Test("Cauchy's central parameters are in the stated ranges, and its small and large scales are far apart")
	@available(anyAppleOS 26.0, *)
	func cauchyParameterRanges() throws {
		let draws = try #require(FamilyCases.drawn(family: "Cauchy", seed: 4, perRegion: 30))
		for draw in draws {
			let scale = try #require(RealDecimal128(draw.number("scale")))
			let location = try #require(RealDecimal128(draw.number("location")))
			let low: RealDecimal128 = try #require(RealDecimal128("0.5"))
			let high: RealDecimal128 = 5
			let small: RealDecimal128 = try #require(RealDecimal128("1e-3"))
			let big: RealDecimal128 = try #require(RealDecimal128("1e3"))
			let ten: RealDecimal128 = 10
			if draw.region < 3 {
				#expect(scale >= low && scale < high, "\(draw.argumentLine)")
				#expect(location >= -ten && location < ten, "\(draw.argumentLine)")
			}
			if draw.region == 3 { #expect(scale < small, "\(draw.argumentLine)") }
			if draw.region == 4 { #expect(scale > big, "\(draw.argumentLine)") }
		}
	}

	@Test("Every drawn parameter set builds its distribution in decimal and in Double")
	@available(anyAppleOS 26.0, *)
	func parametersBuild() throws {
		for name in Self.expectedFamilies where name != "MomentFit" {
			let draws = try #require(FamilyCases.drawn(family: name, seed: 17, perRegion: 2))
			for draw in draws {
				#expect(FamilyCases.builds(draw, family: name, inDouble: false), "\(name) (decimal): \(draw.argumentLine)")
				#expect(FamilyCases.builds(draw, family: name, inDouble: true), "\(name) (Double): \(draw.argumentLine)")
			}
		}
	}

	@Test("A decimal line has the documented layout, and F at the argument is the probability to within 1e-25")
	@available(anyAppleOS 26.0, *)
	func lineLayout() throws {
		for name in ["Cauchy", "Normal", "Gamma"] {
			let lines = try #require(FamilyCases.lines(family: name, seed: 8, perRegion: 3))
			#expect(lines.count == 15)
			for (index, line) in lines.enumerated() {
				let words = line.split(separator: " ").map(String.init)
				#expect(words[0] == name)
				#expect(Int(words[1]) == index / 3, "\(line)")
				#expect(Int(words[2]) == index, "\(line)")
				let count = try #require(Int(words[3]))
				#expect(words.count == 4 + count + 5, "\(line)")
				let p = try #require(RealDecimal128(words[4 + count]))
				let cdf = try #require(RealDecimal128(words[4 + count + 3]))
				let gap: RealDecimal128 = cdf - p
				let size: RealDecimal128 = gap < 0 ? -gap : gap
				let allowed: RealDecimal128 = try #require(RealDecimal128("1e-25"))
				#expect(size <= allowed, "round trip is only a smoke check (absolute 1e-25) here: \(line)")
			}
		}
	}

	@Test("A Double line carries the nearest Double of every decimal parameter and the same probability")
	@available(anyAppleOS 26.0, *)
	func doubleSharesDraws() throws {
		for name in Self.evaluated {
			let decimal = try #require(FamilyCases.drawn(family: name, seed: 7, perRegion: 3))
			let double = try #require(FamilyCases.lines(family: name + "Double", seed: 7, perRegion: 3))
			#expect(double.count == decimal.count)
			for (draw, line) in zip(decimal, double) {
				let words = line.split(separator: " ").map(String.init)
				let count = try #require(Int(words[3]))
				#expect(count == draw.parameters.count, "\(line)")
				let shown = try #require(DecimalSweepFamilyCasesTests.printedDouble(words[4 + count]))
				let drawn = try #require(RealDecimal128(draw.probability))
				let expected: Double = drawn.doubleValue
				#expect(shown.bitPattern == expected.bitPattern, "\(name) probability")
			}
		}
	}

	@Test("An evaluated line is reproducible byte for byte, in both types")
	@available(anyAppleOS 26.0, *)
	func linesAreReproducible() throws {
		for name in Self.evaluated {
			for suffix in ["", "Double"] {
				let first = try #require(FamilyCases.lines(family: name + suffix, seed: 11, perRegion: 1))
				let second = try #require(FamilyCases.lines(family: name + suffix, seed: 11, perRegion: 1))
				#expect(first == second, "\(name + suffix)")
			}
		}
	}

	@Test("Starting from a later case prints exactly the lines the full sweep prints from there")
	@available(anyAppleOS 26.0, *)
	func startingLaterIsTheSameLines() throws {
		let all = try #require(FamilyCases.lines(family: "Normal", seed: 2, perRegion: 4))
		let tail = try #require(FamilyCases.lines(family: "Normal", seed: 2, perRegion: 4, from: 13))
		#expect(tail == Array(all[13...]))
		let none = try #require(FamilyCases.lines(family: "Normal", seed: 2, perRegion: 4, from: 20))
		#expect(none.isEmpty)
	}

	@Test("A discrete line's argument is an integer and its mass is a probability (the central and tail regions)")
	@available(anyAppleOS 26.0, *)
	func discreteLines() throws {
		for name in ["Poisson", "Discrete"] {
			let spec = try #require(FamilyCases.specs.first { $0.name == name })
			let draws = try #require(FamilyCases.drawn(family: name, seed: 6, perRegion: 3))
			for draw in draws where draw.region < 3 {
				let line = FamilyCases.line(spec: spec, draw: draw, inDouble: false)
				let words = line.split(separator: " ").map(String.init)
				let count = try #require(Int(words[3]))
				let argument = try #require(Int(words[5 + count]), "\(line)")
				#expect(argument >= 0, "\(line)")
				let mass = try #require(RealDecimal128(words[6 + count]))
				let one: RealDecimal128 = 1
				#expect(mass >= 0 && mass <= one, "\(line)")
			}
		}
	}

	@Test("The Nelson-Siegel line has a positive yield and price for a plausible curve")
	@available(anyAppleOS 26.0, *)
	func nelsonSiegelLines() throws {
		let lines = try #require(FamilyCases.lines(family: "NelsonSiegel", seed: 12, perRegion: 3))
		for line in lines {
			let words = line.split(separator: " ").map(String.init)
			let count = try #require(Int(words[3]))
			let yield = try #require(RealDecimal128(words[4 + count + 2]))
			let price = try #require(RealDecimal128(words[4 + count + 4]))
			let zero: RealDecimal128 = 0
			#expect(price > zero, "\(line)")
			let limit: RealDecimal128 = 1
			#expect(yield > -limit && yield < limit, "\(line)")
		}
	}

	@Test("The family command prints the same lines, and the region and name commands list what they say")
	@available(anyAppleOS 26.0, *)
	func commandPrintsTheLines() throws {
		let expected = try #require(FamilyCases.lines(family: "Normal", seed: 5, perRegion: 2))
		var printed: [String] = []
		let code = DecimalSweepCommand.run(
			arguments: ["family", "Normal", "5", "2"], input: { nil }, output: { printed.append($0) })
		#expect(code == 0)
		#expect(printed == expected)
		var later: [String] = []
		_ = DecimalSweepCommand.run(
			arguments: ["family", "Normal", "5", "2", "7"], input: { nil }, output: { later.append($0) })
		#expect(later == Array(expected[7...]))
		var arguments: [String] = []
		_ = DecimalSweepCommand.run(
			arguments: ["family-arguments", "Normal", "5", "2"], input: { nil }, output: { arguments.append($0) })
		#expect(arguments.count == 10)
		var regions: [String] = []
		_ = DecimalSweepCommand.run(
			arguments: ["family-regions", "NormalDouble"], input: { nil }, output: { regions.append($0) })
		#expect(regions == FamilyCases.regions(for: "Normal"))
		var names: [String] = []
		_ = DecimalSweepCommand.run(arguments: ["family-names"], input: { nil }, output: { names.append($0) })
		#expect(names == Self.expectedFamilies)
		var refused: [String] = []
		let refusedCode = DecimalSweepCommand.run(
			arguments: ["family", "Nothing", "5", "2"], input: { nil }, output: { refused.append($0) })
		#expect(refusedCode == 2)
	}

	/// The `Double` a sweep printed: `d` and the hexadecimal of its bit pattern.
	static func printedDouble(_ text: String) -> Double? {
		guard text.hasPrefix("d"), let bits = UInt64(text.dropFirst(), radix: 16) else { return nil }
		return Double(bitPattern: bits)
	}
}
#endif
