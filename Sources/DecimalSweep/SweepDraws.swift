//
//  SweepDraws.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import SwiftDeterminism

/// The random draws the accuracy sweeps and the fixture generator are built from.
///
/// Everything here is a function of the generator's raw 64-bit output and of nothing else, and
/// each mapping from bits to a value is spelled out below. That is deliberate. The standard
/// library's `Int.random(in:using:)` and `Double.random(in:using:)` do not document how they turn
/// bits into values, so the same seed is not promised to give the same arguments on another
/// toolchain; the rules here are fixed by this file.
///
/// ## The generator
///
/// ``init(seed:label:)`` takes `DeterministicContext.fixed(seed:).makeGenerator(for:)`, so the
/// stream is `Xoshiro256StarStar(seed: seed ^ fnv1a64(label))`, with `fnv1a64` the 64-bit FNV-1a
/// hash of the label's UTF-8 bytes. The label is the function name for a sweep, so two functions
/// swept under one seed draw independent streams, and adding a function does not move another's
/// arguments.
///
/// ## The mappings
///
/// - ``below(_:)``: an integer uniform on `0..<bound` by rejection. A raw word `x` is accepted
///   when `x >= 2^64 mod bound`, and the result is `x mod bound`; the accepted words are a whole
///   number of copies of `0..<bound`, so there is no modulo bias. A rejected word is discarded and
///   the next one is drawn.
/// - ``integer(in:)``: `low + below(high - low + 1)`.
/// - ``coin()``: `below(2) == 1`.
/// - ``digits(_:)``: the first digit is `1 + below(9)`, every later digit is `below(10)`, drawn
///   left to right, so the numeral has exactly the stated number of significant digits.
/// - ``fraction(digits:)``: `digits` decimal digits, each `below(10)`, left to right, read as
///   `0.d1d2...`; exactly uniform on that grid.
struct SweepDraws {
	/// The underlying generator.
	private var generator: Xoshiro256StarStar

	/// Creates a stream for `label` under `seed`.
	///
	/// - Parameters:
	///   - seed: The master seed.
	///   - label: Names the stream; a sweep uses the function's name.
	init(seed: UInt64, label: String) {
		generator = DeterministicContext.fixed(seed: seed).makeGenerator(for: label)
	}

	/// The next raw 64-bit word of the stream, for tests that pin the stream itself.
	mutating func rawWord() -> UInt64 {
		generator.next()
	}

	/// An integer uniform on `0..<bound`, by rejection of the biased words.
	///
	/// A word is rejected with probability under one half, whatever the bound, so the loop
	/// below is cut off after 64 rejections in a row (probability under 2^-64). The cut-off
	/// returns the last word reduced modulo the bound, which is in range and, at that
	/// probability, never reached.
	///
	/// - Parameter bound: The exclusive upper limit. A bound of 0 returns 0 without drawing.
	mutating func below(_ bound: UInt64) -> UInt64 {
		guard bound > 0 else { return 0 }
		// 2^64 mod bound, computed without overflow as (2^64 - bound) mod bound.
		let threshold: UInt64 = (0 &- bound) % bound
		var word: UInt64 = generator.next()
		var rejections = 0
		while word < threshold && rejections < 64 {
			word = generator.next()
			rejections += 1
		}
		return word % bound
	}

	/// An integer uniform on the closed range.
	///
	/// - Parameter range: The inclusive range. An empty or reversed range returns its lower bound.
	mutating func integer(in range: ClosedRange<Int>) -> Int {
		let span = range.upperBound.subtractingReportingOverflow(range.lowerBound)
		guard !span.overflow, span.partialValue >= 0 else { return range.lowerBound }
		let count = UInt64(span.partialValue) + 1
		return range.lowerBound + Int(below(count))
	}

	/// `true` or `false` with equal probability.
	mutating func coin() -> Bool {
		below(2) == 1
	}

	/// A numeral of `count` significant digits: a leading digit 1 to 9, then `count - 1` digits
	/// 0 to 9, as a string with no point.
	mutating func digits(_ count: Int) -> String {
		guard count > 0 else { return "" }
		var text = String(1 + below(9))
		for _ in 1..<max(count, 1) {
			text += String(below(10))
		}
		return text
	}

	/// `count` decimal digits `d1d2...`, each uniform on 0 to 9, for reading as `0.d1d2...`.
	mutating func fraction(digits count: Int) -> String {
		var text = ""
		for _ in 0..<max(count, 0) {
			text += String(below(10))
		}
		return text
	}
}
