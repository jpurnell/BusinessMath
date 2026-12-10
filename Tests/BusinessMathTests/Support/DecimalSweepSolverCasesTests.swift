#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Testing
@testable import DecimalSweep

/// The solver sweeps (`decimal-sweep sweep incompleteBeta ...`) are reproducible and their
/// arguments are valid.
///
/// These sweeps feed `Scripts/reference-fixtures/sweep_decimal_solvers.py`. The tests do not pin
/// literal draws (the stream itself is pinned by `DecimalSweepDrawsTests`); they check what the
/// script relies on: the same seed gives the same lines, every stratum is reached, and the
/// arguments lie where the functions are defined.
@Suite("Decimal sweep: solver cases")
struct DecimalSweepSolverCasesTests {

	@Test("Every solver name is known and listed")
	@available(anyAppleOS 26.0, *)
	func namesAreKnown() {
		let names = SolverCases.functionNames
		#expect(names == ["incompleteBeta", "incompleteGamma", "inverseBeta", "inverseGamma",
						  "bondYield", "amortizingYield"])
		for name in names {
			#expect(!SolverCases.strata(for: name).isEmpty, "no strata for \(name)")
		}
	}

	@Test("The same seed, name and count give byte-identical lines")
	@available(anyAppleOS 26.0, *)
	func linesAreReproducible() throws {
		for name in SolverCases.functionNames {
			let first = try #require(SolverCases.lines(function: name, seed: 20_261_211, count: 12))
			let second = try #require(SolverCases.lines(function: name, seed: 20_261_211, count: 12))
			#expect(first == second, "\(name) is not reproducible")
			#expect(first.count == 12)
		}
	}

	@Test("The incomplete beta's x lies in (0, 1) and its result in [0, 1]")
	@available(anyAppleOS 26.0, *)
	func betaArgumentsAreInDomain() throws {
		let lines = try #require(SolverCases.lines(function: "incompleteBeta", seed: 1, count: 60))
		for line in lines {
			let words = line.split(separator: " ").map(String.init)
			#expect(words.count == 5)
			let x = try #require(RealDecimal128(words[1]))
			let a = try #require(RealDecimal128(words[2]))
			let b = try #require(RealDecimal128(words[3]))
			let result = try #require(RealDecimal128(words[4]))
			let zero: RealDecimal128 = 0
			let one: RealDecimal128 = 1
			#expect(x > zero && x < one, "x outside (0, 1) in \(line)")
			#expect(a > zero && b > zero)
			#expect(result >= zero && result <= one)
		}
	}

	@Test("A bond line carries a price and a cash-flow schedule the oracle can solve")
	@available(anyAppleOS 26.0, *)
	func bondLinesCarryTheirSchedule() throws {
		for name in ["bondYield", "amortizingYield"] {
			let lines = try #require(SolverCases.lines(function: name, seed: 3, count: 8))
			for line in lines {
				let words = line.split(separator: " ").map(String.init)
				// name, compounding, yield, price, count, count x "amount:years", result
				let count = try #require(Int(words[4]))
				#expect(words.count == 5 + count + 1, "\(name): \(line)")
				let compounding = try #require(RealDecimal128(words[1]))
				let yield = try #require(RealDecimal128(words[2]))
				let price = try #require(RealDecimal128(words[3]))
				var sum: RealDecimal128 = 0
				for pair in words[5..<(5 + count)] {
					let parts = pair.split(separator: ":").map(String.init)
					let amount = try #require(RealDecimal128(parts[0]))
					let years = try #require(RealDecimal128(parts[1]))
					let periodic: RealDecimal128 = yield / compounding
					let base: RealDecimal128 = 1 + periodic
					let exponent: RealDecimal128 = years * compounding
					let factor: RealDecimal128 = RealDecimal128.pow(base, exponent)
					let present: RealDecimal128 = amount / factor
					sum += present
				}
				let gap: RealDecimal128 = (sum - price) / price
				let size: RealDecimal128 = gap < 0 ? -gap : gap
				let ceiling: RealDecimal128 = RealDecimal128("1e-30") ?? 0
				#expect(size < ceiling, "the printed price is not the schedule's price at the yield: \(line)")
			}
		}
	}

	@Test("A Double sweep draws the same arguments as its decimal sweep, printed as exact bit patterns")
	@available(anyAppleOS 26.0, *)
	func doubleSweepSharesTheDecimalArguments() throws {
		for name in ["incompleteBeta", "incompleteGamma", "inverseBeta", "inverseGamma"] {
			let decimal = try #require(SolverCases.lines(function: name, seed: 5, count: 6))
			let double = try #require(SolverCases.lines(function: name + "Double", seed: 5, count: 6))
			#expect(decimal.count == double.count)
			for (left, right) in zip(decimal, double) {
				let leftWords = left.split(separator: " ").map(String.init)
				let rightWords = right.split(separator: " ").map(String.init)
				#expect(rightWords.first == name + "Double")
				#expect(leftWords.count == rightWords.count, "\(name): \(left) against \(right)")
				// Every argument (all words but the name and the result) is the nearest Double.
				for index in 1..<(leftWords.count - 1) {
					let drawn = try #require(RealDecimal128(leftWords[index]))
					let printed = try #require(Self.printedDouble(rightWords[index]))
					let expected: Double = drawn.doubleValue
					#expect(printed.bitPattern == expected.bitPattern, "\(name) argument \(index)")
				}
			}
		}
	}

	/// The `Double` a sweep printed: `d` and the hexadecimal of its bit pattern.
	static func printedDouble(_ text: String) -> Double? {
		guard text.hasPrefix("d"), let bits = UInt64(text.dropFirst(), radix: 16) else { return nil }
		return Double(bitPattern: bits)
	}

	@Test("A Double bond line carries a price and the schedule the Double bond used")
	@available(anyAppleOS 26.0, *)
	func doubleBondLinesCarryTheirSchedule() throws {
		for name in ["bondYieldDouble", "amortizingYieldDouble"] {
			let lines = try #require(SolverCases.lines(function: name, seed: 3, count: 4))
			for line in lines {
				let words = line.split(separator: " ").map(String.init)
				let count = try #require(Int(words[4]))
				#expect(words.count == 5 + count + 1, "\(name): \(line)")
				let yield = try #require(Self.printedDouble(words[2]))
				let price = try #require(Self.printedDouble(words[3]))
				#expect(yield > 0 && price > 0, "\(name): \(line)")
			}
		}
	}
}
#endif
