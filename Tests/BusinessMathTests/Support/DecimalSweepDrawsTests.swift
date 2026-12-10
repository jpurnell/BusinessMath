#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Testing
@testable import DecimalSweep

/// The arguments the decimal accuracy sweeps draw are pinned.
///
/// `decimal-sweep` is how `Scripts/reference-fixtures/sweep_decimal_functions.py` and
/// `generate_decimal_functions.py` get their arguments, so a change in what a seed produces is a
/// change in every accuracy figure the project quotes. These tests fix the stream at literal
/// values.
///
/// The literals were not copied from the Swift code. They come from
/// `Scripts/reference-fixtures/pin_sweep_draws.py`, a second implementation, written from the
/// definitions of SplitMix64, xoshiro256** and FNV-1a, that imports no random module. For the
/// first word there is also a check anyone can do by hand: the bounded draw `below(10)` rejects a
/// word only when it is under 2^64 mod 10 = 6, so the first accepted draw of 0 to 9 is the first
/// raw word modulo 10. 0xA853507CD2D86567 is 12129126718482441575 in decimal, which ends in 5, and
/// the first `below(10)` is 5.
@Suite("Decimal sweep draws")
struct DecimalSweepDrawsTests {

	@Test("The stream for a seed and label is the pinned one")
	func rawWordsArePinned() {
		var draws = SweepDraws(seed: 20_261_209, label: "exp")
		let words: [UInt64] = [draws.rawWord(), draws.rawWord(), draws.rawWord()]
		#expect(words == [0xA853_507C_D2D8_6567, 0x003B_709B_DA38_669D, 0x067C_6BC1_19B6_3555])
	}

	@Test("A bounded draw is the raw word modulo the bound when the word is not rejected")
	func boundedDrawIsPinned() {
		var draws = SweepDraws(seed: 20_261_209, label: "exp")
		var values: [UInt64] = []
		for _ in 0..<8 { values.append(draws.below(10)) }
		#expect(values == [5, 9, 5, 1, 1, 6, 3, 1])
		// The by-hand check on the first value: 0xA853507CD2D86567 mod 10 is 5, and the word
		// is above the rejection threshold 2^64 mod 10 = 6.
		let firstWord: UInt64 = 0xA853_507C_D2D8_6567
		let digit: UInt64 = firstWord % 10
		#expect(values[0] == digit)
	}

	@Test("A different label gives a different stream, and a bounded integer follows the rejection rule")
	func integersArePinned() {
		var draws = SweepDraws(seed: 7, label: "gamma")
		var values: [Int] = []
		for _ in 0..<4 { values.append(draws.integer(in: 1...220)) }
		#expect(values == [150, 199, 202, 93])
	}

	@Test("The first argument of the exp sweep is the pinned numeral")
	func firstArgumentIsPinned() throws {
		guard #available(anyAppleOS 26.0, *) else { return }
		let lines = try #require(SweepCases.lines(function: "exp", seed: 20_261_209, count: 1))
		let words = try #require(lines.first).split(separator: " ").map(String.init)
		#expect(words.count == 3)
		let drawn = try #require(RealDecimal128(words[1]))
		let expected = try #require(RealDecimal128("-9.951163177781634609354045592583604e-3"))
		#expect(drawn == expected)
	}

	@Test("The same seed and count give byte-identical lines, and another seed does not")
	func sweepsRepeat() throws {
		guard #available(anyAppleOS 26.0, *) else { return }
		for function in ["exp", "pow", "gamma", "logGamma", "wholePower", "sin", "atan2", "exp2"] {
			let first = try #require(SweepCases.lines(function: function, seed: 11, count: 60))
			let second = try #require(SweepCases.lines(function: function, seed: 11, count: 60))
			let other = try #require(SweepCases.lines(function: function, seed: 12, count: 60))
			#expect(first == second, "\(function) differed between two runs of one seed")
			#expect(first != other, "\(function) ignored the seed")
		}
	}

	@Test("Every one of the twenty-eight functions has regions and evaluates")
	func everyFunctionIsCovered() throws {
		guard #available(anyAppleOS 26.0, *) else { return }
		#expect(SweepCases.functionNames.count == 28)
		for function in SweepCases.functionNames {
			let regions = SweepCases.strata(for: function)
			#expect(!regions.isEmpty, "\(function) has no regions")
			let lines = try #require(SweepCases.lines(function: function, seed: 3, count: regions.count))
			#expect(lines.count == regions.count)
			for line in lines {
				let words = line.split(separator: " ")
				#expect(words.count == SweepCases.arity(of: function) + 2, "\(function): \(line)")
			}
		}
	}

	@Test("The benchmark's inputs are a function of the seed and the operation, inside each range")
	func benchmarkInputsAreDeterministic() throws {
		guard #available(anyAppleOS 26.0, *) else { return }
		for operation in BenchOp.allCases {
			let first = BenchmarkInputs.numerals(for: operation)
			let second = BenchmarkInputs.numerals(for: operation)
			#expect(first == second, "\(operation.rawValue) differed between two draws")
			#expect(first.count == BenchmarkInputs.rowCount)
			let domains = operation.domains
			for row in first {
				#expect(row.count == domains.count)
				for (text, domain) in zip(row, domains) {
					let value = try #require(RealDecimal128(text), "\(text) is not a number")
					let low = try #require(RealDecimal128(domain.low))
					let high = try #require(RealDecimal128(domain.high))
					#expect(value >= low && value <= high, "\(operation.rawValue): \(text) outside \(domain.low)...\(domain.high)")
				}
			}
		}
		// Two operations over one range still draw different numbers: the stream is labelled by operation.
		#expect(BenchmarkInputs.numerals(for: .log2) != BenchmarkInputs.numerals(for: .log10))
	}

	@Test("Both types are given the same values: the Double rows are the decimal rows read once as Double")
	func benchmarkRowsAgree() throws {
		guard #available(anyAppleOS 26.0, *) else { return }
		let numerals = BenchmarkInputs.numerals(for: .atan2)
		let doubles: [BenchRow<Double>] = BenchmarkInputs.rows(for: .atan2, read: { $0.doubleValue }, numerals: numerals)
		let decimals: [BenchRow<RealDecimal128>] = BenchmarkInputs.rows(for: .atan2, read: { $0 }, numerals: numerals)
		#expect(doubles.count == decimals.count)
		for (double, decimal) in zip(doubles, decimals) {
			#expect(double.first.bitPattern == decimal.first.doubleValue.bitPattern)
			#expect(double.second.bitPattern == decimal.second.doubleValue.bitPattern)
		}
	}
}
#endif
