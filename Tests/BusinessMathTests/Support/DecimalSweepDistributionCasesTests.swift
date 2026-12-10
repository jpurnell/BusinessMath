#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Testing
@testable import DecimalSweep

/// The distribution sweeps (`decimal-sweep sweep inverseNormal ...`) are reproducible and their
/// arguments are valid. They feed `Scripts/reference-fixtures/sweep_decimal_distributions.py`.
@Suite("Decimal sweep: distribution cases")
struct DecimalSweepDistributionCasesTests {

	/// The functions whose lines these tests evaluate, at the library's current state.
	///
	/// `binomial` is listed and drawn but not evaluated here yet: the unfixed `binomialPMF` traps on
	/// an overflowing `Int` coefficient, which would end the test process (the oracle script isolates
	/// such a case with the `only` index). The non-central CDFs are checked on their drawn arguments
	/// (`DistributionCases.drawn`) and not evaluated: the old `nonCentralTCDF` costs a second or more a
	/// call in a debug build in decimal. Their evaluation is tested by `RealDecimal128DistributionTests`.
	static let evaluated = ["inverseNormal", "hypergeometric", "bondYieldNegative", "amortizingYieldNegative"]

	@Test("Every distribution sweep name is known, listed and has strata")
	@available(anyAppleOS 26.0, *)
	func namesAreKnown() {
		let names = DistributionCases.functionNames
		#expect(names == ["inverseNormal", "nonCentralChi2", "nonCentralT", "hypergeometric", "binomial",
						  "bondYieldNegative", "amortizingYieldNegative"])
		for name in names {
			#expect(!DistributionCases.strata(for: name).isEmpty, "no strata for \(name)")
			#expect(DistributionCases.isKnown(name))
			#expect(DistributionCases.isKnown(name + "Double"))
		}
		#expect(!DistributionCases.isKnown("incompleteBeta"))
		#expect(!SolverCases.isKnown("inverseNormal"))
	}

	@Test("The same seed, name and count give byte-identical lines, in both types")
	@available(anyAppleOS 26.0, *)
	func linesAreReproducible() throws {
		for name in Self.evaluated {
			for suffix in ["", "Double"] {
				let first = try #require(DistributionCases.lines(function: name + suffix, seed: 20_261_212, count: 12))
				let second = try #require(DistributionCases.lines(function: name + suffix, seed: 20_261_212, count: 12))
				#expect(first == second, "\(name + suffix) is not reproducible")
				#expect(first.count == 12)
			}
		}
	}

	@Test("A Double line carries the same arguments as its decimal line")
	@available(anyAppleOS 26.0, *)
	func doubleSharesArguments() throws {
		// Integer arguments (degrees of freedom, counts) are printed as plain integers in both types.
		let integerColumns: [String: Set<Int>] = [
			"inverseNormal": [], "nonCentralChi2": [2], "nonCentralT": [2],
			"hypergeometric": [1, 2, 3, 4], "binomial": [1, 2]
		]
		for name in Self.evaluated where !name.hasSuffix("Negative") {
			let decimal = try #require(DistributionCases.lines(function: name, seed: 7, count: 12))
			let double = try #require(DistributionCases.lines(function: name + "Double", seed: 7, count: 12))
			for (left, right) in zip(decimal, double) {
				let leftWords = left.split(separator: " ").map(String.init)
				let rightWords = right.split(separator: " ").map(String.init)
				#expect(leftWords.count == rightWords.count, "\(name): \(left) against \(right)")
				for index in 1..<(leftWords.count - 1) {
					if integerColumns[name, default: []].contains(index) {
						#expect(leftWords[index] == rightWords[index], "\(name) integer argument \(index)")
					} else {
						let drawn = try #require(RealDecimal128(leftWords[index]))
						let printed = try #require(DecimalSweepSolverCasesTests.printedDouble(rightWords[index]))
						let expected: Double = drawn.doubleValue
						#expect(printed.bitPattern == expected.bitPattern, "\(name) argument \(index)")
					}
				}
			}
		}
	}

	@Test("A hypergeometric line is inside the distribution's support and its result is a probability")
	@available(anyAppleOS 26.0, *)
	func hypergeometricArgumentsAreValid() throws {
		let lines = try #require(DistributionCases.lines(function: "hypergeometric", seed: 3, count: 50))
		for line in lines {
			let words = line.split(separator: " ").map(String.init)
			#expect(words.count == 6)
			let total = try #require(Int(words[1]))
			let successes = try #require(Int(words[2]))
			let draws = try #require(Int(words[3]))
			let observed = try #require(Int(words[4]))
			let result = try #require(RealDecimal128(words[5]))
			let zero: RealDecimal128 = 0
			let one: RealDecimal128 = 1
			#expect(successes <= total && draws <= total, "\(line)")
			#expect(observed <= min(successes, draws), "\(line)")
			#expect(draws - observed <= total - successes, "\(line)")
			#expect(result >= zero && result <= one, "\(line)")
		}
	}

	@Test("An inverse normal line has p in (0, 1)")
	@available(anyAppleOS 26.0, *)
	func inverseNormalArgumentsAreValid() throws {
		let lines = try #require(DistributionCases.lines(function: "inverseNormal", seed: 3, count: 60))
		for line in lines {
			let words = line.split(separator: " ").map(String.init)
			#expect(words.count == 3)
			let p = try #require(RealDecimal128(words[1]))
			let zero: RealDecimal128 = 0
			let one: RealDecimal128 = 1
			#expect(p > zero && p < one, "\(line)")
		}
	}

	@Test("Non-central arguments are valid and reproducible, drawn without evaluating")
	@available(anyAppleOS 26.0, *)
	func nonCentralArgumentsAreValid() throws {
		let chi = try #require(DistributionCases.drawn(function: "nonCentralChi2", seed: 3, count: 36))
		let again = try #require(DistributionCases.drawn(function: "nonCentralChi2", seed: 3, count: 36))
		#expect(chi == again)
		for words in chi {
			#expect(words.count == 3)
			let x = try #require(RealDecimal128(words[0]))
			let df = try #require(Int(words[1]))
			let lambda = try #require(RealDecimal128(words[2]))
			let zero: RealDecimal128 = 0
			#expect(x > zero && df > 0 && lambda > zero, "\(words)")
		}
		let student = try #require(DistributionCases.drawn(function: "nonCentralT", seed: 3, count: 42))
		for words in student {
			#expect(words.count == 3)
			let df = try #require(Int(words[1]))
			#expect(df > 0, "\(words)")
			let t = try #require(RealDecimal128(words[0]))
			let delta = try #require(RealDecimal128(words[2]))
			let limit: RealDecimal128 = 100
			#expect(t > -limit && t < limit && delta > -limit && delta < limit, "\(words)")
		}
	}

	@Test("A binomial draw has k within 0...n and p strictly inside (0, 1)")
	@available(anyAppleOS 26.0, *)
	func binomialArgumentsAreValid() throws {
		let drawn = try #require(DistributionCases.drawn(function: "binomial", seed: 3, count: 50))
		for words in drawn {
			#expect(words.count == 3)
			let trials = try #require(Int(words[0]))
			let successes = try #require(Int(words[1]))
			let p = try #require(RealDecimal128(words[2]))
			let zero: RealDecimal128 = 0
			let one: RealDecimal128 = 1
			#expect(successes >= 0 && successes <= trials, "\(words)")
			#expect(p > zero && p < one, "\(words)")
		}
	}

	@Test("Asking for one case returns exactly that line of the full sweep, so a case that traps can be isolated")
	@available(anyAppleOS 26.0, *)
	func oneCaseIsTheSameLine() throws {
		for name in ["inverseNormal", "hypergeometricDouble"] {
			let all = try #require(DistributionCases.lines(function: name, seed: 11, count: 15))
			for index in [0, 4, 14] {
				let one = try #require(DistributionCases.lines(function: name, seed: 11, count: 15, only: index))
				#expect(one == [all[index]], "\(name) case \(index)")
			}
			let outside = DistributionCases.lines(function: name, seed: 11, count: 15, only: 15)
			#expect(outside == nil)
		}
	}

	@Test("A negative-yield bond line is priced at a yield below zero in two of its three regions, and carries its schedule")
	@available(anyAppleOS 26.0, *)
	func negativeYieldLines() throws {
		for name in ["bondYieldNegative", "amortizingYieldNegative"] {
			let lines = try #require(DistributionCases.lines(function: name, seed: 9, count: 9))
			var negative = 0
			for line in lines {
				let words = line.split(separator: " ").map(String.init)
				let count = try #require(Int(words[4]))
				#expect(words.count == 5 + count + 1, "\(name): \(line)")
				let yield = try #require(RealDecimal128(words[2]))
				let zero: RealDecimal128 = 0
				let floor: RealDecimal128 = try #require(RealDecimal128("-0.5"))
				#expect(yield > floor, "\(name): \(line)")
				if yield < zero { negative += 1 }
			}
			// Regions 1 and 3 are negative throughout; region 2 straddles zero.
			#expect(negative >= 6, "\(name) has \(negative) negative yields of 9")
		}
	}

	@Test("The arguments command prints the drawn arguments, one case to a line, without evaluating")
	@available(anyAppleOS 26.0, *)
	func argumentsCommandPrintsTheDraws() throws {
		let drawn = try #require(DistributionCases.drawn(function: "binomial", seed: 5, count: 7))
		var printed: [String] = []
		let code = DecimalSweepCommand.run(
			arguments: ["arguments", "binomial", "5", "7"], input: { nil }, output: { printed.append($0) })
		#expect(code == 0)
		#expect(printed == drawn.map { (["binomial"] + $0).joined(separator: " ") })
		var refused: [String] = []
		let refusedCode = DecimalSweepCommand.run(
			arguments: ["arguments", "incompleteBeta", "5", "7"], input: { nil }, output: { refused.append($0) })
		#expect(refusedCode == 2)
	}
}
#endif
