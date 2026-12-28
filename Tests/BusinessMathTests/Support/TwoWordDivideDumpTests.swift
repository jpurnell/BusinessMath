import Foundation
import Numerics
import SwiftDeterminism
import Testing
import TestSupport
@testable import BusinessMath

/// Writes operand pairs and both two-word quotients (three quotient digits, and two) for
/// `Scripts/reference-fixtures/check_two_word_divide.py`, which holds each against exact rational arithmetic.
///
/// Every draw is from `DeterministicRNG` at a fixed seed, so the file is the same on every run; the script draws nothing. Runs only
/// where `TWO_WORD_DIVIDE_DUMP` names a directory (the file is half a gigabyte):
///
/// ```
/// TWO_WORD_DIVIDE_DUMP=/some/dir swift test --filter TwoWordDivideDumpTests
/// python3 Scripts/reference-fixtures/check_two_word_divide.py /some/dir/two_word_divide.tsv
/// ```
///
/// Each line is a category and eight words in hex: `xh xl yh yl`, the three-digit quotient's two words, the two-digit quotient's.
@Suite("Two-word division: operands and quotients for the exact check", .timeLimit(testHangGuard))
struct TwoWordDivideDumpTests {
	typealias Word = DoubleWord<Double>

	static let seed: UInt64 = 20261228
	static let directory: String? = ProcessInfo.processInfo.environment["TWO_WORD_DIVIDE_DUMP"]

	static let arithmetic = DoubleWordArithmetic<Double>()

	/// A `Double` with a random 52-bit fraction, a random sign and the given exponent.
	static func leading(_ generator: inout DeterministicRNG, exponent: Int) -> Double {
		let bits: UInt64 = generator.next()
		let fraction: Double = Double(bits >> 12) * 0x1p-52
		let sign: FloatingPointSign = bits & 1 == 0 ? .plus : .minus
		return Double(sign: sign, exponent: exponent, significand: 1 + fraction)
	}

	/// A second word for `high`: uniform in `[-1/2, 1/2)` of its unit in the last place.
	static func trailing(_ generator: inout DeterministicRNG, under high: Double) -> Double {
		let bits: UInt64 = generator.next()
		let position: Double = Double(bits >> 11) * 0x1p-53 - 0.5
		return high.ulp * position
	}

	static func exponent(_ generator: inout DeterministicRNG, within bound: Int) -> Int {
		let bits: UInt64 = generator.next()
		return Int(bits % UInt64(2 * bound + 1)) - bound
	}

	/// A normalized two-word number of the given leading exponent.
	static func word(_ generator: inout DeterministicRNG, exponent: Int) -> Word {
		let high: Double = leading(&generator, exponent: exponent)
		return arithmetic.fastSum(high, trailing(&generator, under: high))
	}

	static func hex(_ value: Double) -> String { String(value.bitPattern, radix: 16) }

	static func line(_ category: String, _ x: Word, _ y: Word) -> String {
		let three = arithmetic.divide(x, y)
		let two = arithmetic.divideByTwoDigits(x, y)
		return "\(category)\t\(hex(x.high))\t\(hex(x.low))\t\(hex(y.high))\t\(hex(y.low))\t\(hex(three.high))\t\(hex(three.low))\t\(hex(two.high))\t\(hex(two.low))"
	}

	/// The cases of one category, in order.
	static func cases(_ category: String, count: Int, _ generator: inout DeterministicRNG, _ emit: (String) -> Void) {
		for index in 0..<count {
			switch category {
			case "random":
				let x = word(&generator, exponent: exponent(&generator, within: 300))
				let y = word(&generator, exponent: exponent(&generator, within: 300))
				emit(line(category, x, y))
			case "cancel":
				// The quotient is a one-word number, or nearly: the remainder after the first digit is all cancellation.
				let y = word(&generator, exponent: exponent(&generator, within: 200))
				let t: Double = leading(&generator, exponent: exponent(&generator, within: 200))
				var x = arithmetic.multiply(y, t)
				if index % 4 == 1 { x = y }
				if index % 4 == 2 { x = arithmetic.fastSum(x.high, x.low + x.low.ulp) }
				if index % 4 == 3 { x = arithmetic.fastSum(x.high, x.low - x.high.ulp * 0x1p-30) }
				emit(line(category, x, y))
			case "ones":
				// Both operands within a few units of one, on either side of it.
				func nearOne(_ generator: inout DeterministicRNG) -> Word {
					let step = exponent(&generator, within: 4)
					let high: Double = step >= 0 ? 1 + Double(step) * 0x1p-52 : 1 - Double(-step) * 0x1p-53
					let choice = exponent(&generator, within: 3)
					let low: Double
					switch choice {
					case 0: low = 0
					case 1: low = high.ulp / 4
					case -1: low = -high.ulp / 4
					case 2: low = high.ulp * 0x1p-40
					case -2: low = -high.ulp * 0x1p-40
					default: low = trailing(&generator, under: high)
					}
					return arithmetic.fastSum(high, low)
				}
				emit(line(category, nearOne(&generator), nearOne(&generator)))
			case "powers":
				// A leading word that is a power of two, where the spacing below is half the spacing above.
				let ex = exponent(&generator, within: 300)
				let ey = exponent(&generator, within: 300)
				let xh: Double = Double(sign: .plus, exponent: ex, significand: 1)
				let yh: Double = Double(sign: index % 2 == 0 ? .plus : .minus, exponent: ey, significand: 1)
				let x = index % 3 == 0 ? word(&generator, exponent: ex) : arithmetic.fastSum(xh, trailing(&generator, under: xh) / 2)
				let y = arithmetic.fastSum(yh, trailing(&generator, under: yh) / 2)
				emit(line(category, x, y))
			case "extreme":
				// Leading exponents out to ±890, with the quotient's inside ±890 too.
				let ex = exponent(&generator, within: 890)
				var ey = exponent(&generator, within: 890)
				if ex - ey > 890 { ey = ex - 890 }
				if ex - ey < -890 { ey = ex + 890 }
				emit(line(category, word(&generator, exponent: ex), word(&generator, exponent: ey)))
			case "lowzero":
				// One or both second words exactly zero.
				var x = word(&generator, exponent: exponent(&generator, within: 300))
				var y = word(&generator, exponent: exponent(&generator, within: 300))
				if index % 3 != 1 { y = Word(high: y.high, low: 0) }
				if index % 3 != 0 { x = Word(high: x.high, low: 0) }
				emit(line(category, x, y))
			default:
				// "halves": a second word of exactly half a unit, the largest a normalized pair can carry (the leading word even).
				func half(_ generator: inout DeterministicRNG) -> Word {
					let raw: Double = leading(&generator, exponent: exponent(&generator, within: 300))
					let even: Double = Double(bitPattern: raw.bitPattern & ~1)
					let bits: UInt64 = generator.next()
					return Word(high: even, low: bits & 1 == 0 ? even.ulp / 2 : -even.ulp / 2)
				}
				emit(line(category, half(&generator), half(&generator)))
			}
		}
	}

	static let plan: [(String, Int)] = [
		("random", 1_500_000), ("cancel", 1_000_000), ("ones", 500_000), ("powers", 500_000), ("extreme", 300_000),
		("lowzero", 200_000), ("halves", 200_000)
	]

	@Test("The operands and both quotients are written", .enabled(if: directory != nil, "needs TWO_WORD_DIVIDE_DUMP"))
	func dump() throws {
		let directory = try #require(Self.directory)
		let path = directory + "/two_word_divide.tsv"
		#expect(FileManager.default.createFile(atPath: path, contents: nil))
		let handle = try #require(FileHandle(forWritingAtPath: path))
		var generator = DeterministicRNG(seed: Self.seed)
		var buffer: [String] = []
		var written = 0
		for (category, count) in Self.plan {
			Self.cases(category, count: count, &generator) { text in
				buffer.append(text)
				written += 1
				if buffer.count == 20_000 {
					handle.write(Data((buffer.joined(separator: "\n") + "\n").utf8))
					buffer.removeAll(keepingCapacity: true)
				}
			}
		}
		handle.write(Data((buffer.joined(separator: "\n") + "\n").utf8))
		try handle.close()
		#expect(written == 4_200_000, "\(written) cases")
	}

	/// Kept in every run: a handful of the same cases, so the two functions are exercised where no directory is named.
	@Test("Both quotients agree to their leading word on a sample of every category")
	func sample() {
		var generator = DeterministicRNG(seed: Self.seed)
		var lines = 0
		var differing = 0
		for (category, _) in Self.plan {
			Self.cases(category, count: 200, &generator) { text in
				let fields = text.split(separator: "\t")
				lines += 1
				if fields.count == 9, fields[5] != fields[7] { differing += 1 }
			}
		}
		#expect(lines == 1400)
		// A quotient within a few 2^-106 of a midpoint between two Doubles may lead with either; nothing else may differ.
		#expect(differing <= 2, "\(differing) of \(lines) lead with different words")
	}
}
