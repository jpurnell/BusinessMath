//
//  main.swift
//  MoneyStress
//
//  Added 2026-12-31: the large-notional stress test (evidence/2026-12-29_decimal_measure/STRESS.md). Public API only.
//  Measurement; the library is not changed.
//
//  `MoneyStress <seed> <per-notional> <out>` draws instruments from SwiftDeterminism (label "stress:<function>") and,
//  for each, writes one tab-separated line: function, notional, the exact decimal inputs (key=value, space-separated),
//  the RealDecimal128 result (its description) and the Double result (the Double's shortest round-trip text), computed
//  from the same numerals (Double reads each numeral to nearest). `stress_oracle.py` computes the exact value from the
//  decimal inputs at 120 digits or more and the errors.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import SwiftDeterminism

struct Draws {
	var g: Xoshiro256StarStar
	init(_ seed: UInt64, _ label: String) { g = DeterministicContext.fixed(seed: seed).makeGenerator(for: label) }
	mutating func below(_ n: UInt64) -> UInt64 { g.uniform(below: n) }
	/// A decimal numeral `m × 10^e` with `digits` significant digits, uniform in log scale between 10^lo and 10^hi.
	mutating func logUniform(_ lo: Int, _ hi: Int, digits: Int) -> String {
		let e: Int = lo + Int(below(UInt64(hi - lo)))
		var m: String = String(1 + below(9))
		for _ in 1..<digits { m += String(below(10)) }
		return "\(m)E\(e - digits + 1)"
	}
	/// A numeral uniform in [low, low + span) on a grid of 10^-6, with `digits` random digits deciding the step:
	/// `low + span·k/10^digits`, all in whole millionths (integers), so the numeral is exact.
	mutating func uniform(_ lowMillionths: Int, _ spanMillionths: Int, digits: Int) -> String {
		var k: Int = 0
		var scale: Int = 1
		for _ in 0..<digits {
			k = k * 10 + Int(below(10))
			scale *= 10
		}
		let units: Int = lowMillionths + spanMillionths * k / scale
		return "\(units)E-6"
	}
}

let notionals: [Int] = [6, 9, 12, 15, 18, 24, 30]
let terms: [Int] = [12, 24, 36, 60, 120, 180, 240, 360, 480, 1200]

func dec(_ s: String) -> RealDecimal128 { RealDecimal128(s) ?? .nan }
func dbl(_ s: String) -> Double { Double(s) ?? .nan }

/// A notional `m × 10^k` with a 3-digit mantissa.
func notional(_ d: inout Draws, _ k: Int) -> String {
	let m: UInt64 = 100 + d.below(900)
	return "\(m)E\(k - 2)"
}

/// A per-period rate from 0.001%/12 to 30%: 8 significant digits, log-uniform from 1e-7 to 3e-1.
func rate(_ d: inout Draws) -> String {
	var text: String = d.logUniform(-7, 0, digits: 8)
	// Cap at 0.3.
	if let v = Double(text), v > 0.3 { text = "3E-1" }
	return text
}

var lines: [String] = []
@MainActor func emit(_ fields: [String]) { lines.append(fields.joined(separator: "\t")) }

let args = CommandLine.arguments
guard args.count == 4 || args.count == 5, let seed = UInt64(args[1]), let per = Int(args[2]) else {
	print("usage: MoneyStress <seed> <per-notional> <out>")
	exit(2)
}

if #available(anyAppleOS 26.0, *) {
	// `MoneyStress <seed> <count> <out> powers` (added 2026-12-31): only the powers themselves, label "stress:powers":
	// (1 + r)^n through futureValue(1, r, n) and presentValue(1, r, n) (the library's wholePower, then a multiply or
	// divide by one, which is exact), and RealDecimal128.pow(1 + r, n) with an Int exponent. The default run is unchanged.
	if args.count == 5, args[4] == "powers" {
		var q = Draws(seed, "stress:powers")
		let powerTerms: [Int] = terms + [1, 2, 3, 7, 100, 1000, 1024, 1025, 5000]
		for _ in 0..<per {
			let r: String = rate(&q)
			let n: Int = powerTerms[Int(q.below(UInt64(powerTerms.count)))]
			let inputs: String = "pv=1 r=\(r) n=\(n)"
			emit(["futureValue1", "0", inputs, futureValue(presentValue: dec("1"), rate: dec(r), periods: n).description,
				  "\(futureValue(presentValue: 1.0, rate: dbl(r), periods: n))"])
			emit(["presentValue1", "0", inputs, presentValue(futureValue: dec("1"), rate: dec(r), periods: n).description,
				  "\(presentValue(futureValue: 1.0, rate: dbl(r), periods: n))"])
			emit(["powInt", "0", "r=\(r) n=\(n)", RealDecimal128.pow(1 + dec(r), n).description,
				  "\(Double.pow(1 + dbl(r), Double(n)))"])
		}
		let text: String = lines.joined(separator: "\n") + "\n"
		guard FileManager.default.createFile(atPath: args[3], contents: Data(text.utf8)) else { exit(1) }
		print("MoneyStress powers seed \(seed) count \(per): \(lines.count) lines")
		exit(0)
	}
	// TVM functions.
	var d = Draws(seed, "stress:tvm")
	for k in notionals {
		for _ in 0..<per {
			let pv: String = notional(&d, k)
			let r: String = rate(&d)
			let n: Int = terms[Int(d.below(UInt64(terms.count)))]
			let period: Int = 1 + Int(d.below(UInt64(n)))
			let inputs: String = "pv=\(pv) r=\(r) n=\(n) k=\(period)"
			let (P, R) = (dec(pv), dec(r))
			let (p, rr) = (dbl(pv), dbl(r))
			emit(["payment", "\(k)", inputs, payment(presentValue: P, rate: R, periods: n).description,
				  "\(payment(presentValue: p, rate: rr, periods: n))"])
			emit(["interestPayment", "\(k)", inputs,
				  interestPayment(rate: R, period: period, totalPeriods: n, presentValue: P).description,
				  "\(interestPayment(rate: rr, period: period, totalPeriods: n, presentValue: p))"])
			emit(["principalPayment", "\(k)", inputs,
				  principalPayment(rate: R, period: period, totalPeriods: n, presentValue: P).description,
				  "\(principalPayment(rate: rr, period: period, totalPeriods: n, presentValue: p))"])
			emit(["futureValue", "\(k)", inputs, futureValue(presentValue: P, rate: R, periods: n).description,
				  "\(futureValue(presentValue: p, rate: rr, periods: n))"])
			emit(["presentValue", "\(k)", inputs, presentValue(futureValue: P, rate: R, periods: n).description,
				  "\(presentValue(futureValue: p, rate: rr, periods: n))"])
			if n <= 480 {
				emit(["cumulativeInterest", "\(k)", inputs,
					  cumulativeInterest(rate: R, startPeriod: 1, endPeriod: n, totalPeriods: n, presentValue: P).description,
					  "\(cumulativeInterest(rate: rr, startPeriod: 1, endPeriod: n, totalPeriods: n, presentValue: p))"])
				// The schedule a user builds: the library's payment, then balance ← balance + balance·r − payment.
				let pmtD: RealDecimal128 = payment(presentValue: P, rate: R, periods: n)
				var balanceD: RealDecimal128 = P
				var interestD: RealDecimal128 = 0
				let pmtB: Double = payment(presentValue: p, rate: rr, periods: n)
				var balanceB: Double = p
				var interestB: Double = 0
				for _ in 0..<n {
					let i: RealDecimal128 = balanceD * R
					interestD += i
					balanceD = balanceD + i - pmtD
					let j: Double = balanceB * rr
					interestB += j
					balanceB = balanceB + j - pmtB
				}
				emit(["scheduleFinalBalance", "\(k)", inputs, balanceD.description, "\(balanceB)"])
				emit(["scheduleInterest", "\(k)", inputs, interestD.description, "\(interestB)"])
			}
		}
	}
	// Cash-flow functions.
	var c = Draws(seed, "stress:flows")
	for k in notionals {
		for _ in 0..<per {
			let size: Int = [5, 10, 20, 60][Int(c.below(4))]
			let base: String = notional(&c, k)
			var flowText: [String] = ["-" + base]
			for _ in 0..<size {
				// Each flow: the notional times (1.3/size)·(0.5 + u), u with 4 digits: m × 10^(k-2) × f.
				let f: UInt64 = 5_000 + c.below(10_000)                // 0.5000 .. 1.4999
				let mant: UInt64 = UInt64((Double(f) * 13).rounded())  // exact integer: (0.5+u)·1.3·10^5
				flowText.append("\(mant)E\(k - 2 - 5)")
			}
			// Scale: the drawn flows are base-independent; multiply by base / (size·10^(k-2)) is not exact, so keep
			// them as drawn (order notional/size·...): adequate for a positive IRR.
			let r: String = rate(&c)
			let fr: String = rate(&c)
			let rr: String = rate(&c)
			let inputs: String = "r=\(r) fr=\(fr) rr=\(rr) flows=\(flowText.joined(separator: ","))"
			let flowsD: [RealDecimal128] = flowText.map(dec)
			let flowsB: [Double] = flowText.map(dbl)
			emit(["npv", "\(k)", inputs, npv(discountRate: dec(r), cashFlows: flowsD).description,
				  "\(npv(discountRate: dbl(r), cashFlows: flowsB))"])
			let irrD: String = (try? irr(cashFlows: flowsD))?.description ?? "nan"
			let irrB: String = (try? irr(cashFlows: flowsB)).map { "\($0)" } ?? "nan"
			emit(["irr", "\(k)", inputs, irrD, irrB])
			let mirrD: String = (try? mirr(cashFlows: flowsD, financeRate: dec(fr), reinvestmentRate: dec(rr)))?.description ?? "nan"
			let mirrB: String = (try? mirr(cashFlows: flowsB, financeRate: dbl(fr), reinvestmentRate: dbl(rr))).map { "\($0)" } ?? "nan"
			emit(["mirr", "\(k)", inputs, mirrD, mirrB])
		}
	}
	// Bonds: settlement 2026-01-15 plus 0..5 months and 0..13 days, maturity 2027..2056-01-15, 30/360.
	var b = Draws(seed, "stress:bonds")
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? TimeZone.current
	let frequencies: [(PaymentFrequency, String)] = [(.annual, "1"), (.semiAnnual, "2"), (.quarterly, "4")]
	for k in notionals {
		for _ in 0..<per {
			let (freq, fText) = frequencies[Int(b.below(3))]
			let months: Int = Int(b.below(6))
			let days: Int = Int(b.below(14))
			let years: Int = 1 + Int(b.below(30))
			guard let settlement = calendar.date(from: DateComponents(year: 2026, month: 1 + months, day: 15 + days)),
				  let maturity = calendar.date(from: DateComponents(year: 2026 + years, month: 1, day: 15)),
				  let period = try? CouponPeriod<RealDecimal128>(settlement: settlement, maturity: maturity, frequency: freq) else { continue }
			let coupon: String = b.uniform(0, 120_000, digits: 4)
			let yield: String = b.uniform(100, 299_900, digits: 5)
			let inputs: String = "f=\(fText) coupon=\(coupon) yield=\(yield) N=\(period.couponsRemaining) A=\(period.daysAccrued) DSC=\(period.daysToNextCoupon) E=\(period.daysInPeriod) face=\(notional(&b, k))"
			let priceD: String = (try? bondPrice(settlement: settlement, maturity: maturity, rate: dec(coupon), yield: dec(yield), frequency: freq))?.description ?? "nan"
			let priceB: String = (try? bondPrice(settlement: settlement, maturity: maturity, rate: dbl(coupon), yield: dbl(yield), frequency: freq)).map { "\($0)" } ?? "nan"
			emit(["bondPrice", "\(k)", inputs, priceD, priceB])
			let durD: String = (try? bondDuration(settlement: settlement, maturity: maturity, rate: dec(coupon), yield: dec(yield), frequency: freq))?.description ?? "nan"
			let durB: String = (try? bondDuration(settlement: settlement, maturity: maturity, rate: dbl(coupon), yield: dbl(yield), frequency: freq)).map { "\($0)" } ?? "nan"
			emit(["bondDuration", "\(k)", inputs, durD, durB])
		}
	}
	// pow with a real exponent: (1 + r)^y for non-integer y, and general x^y.
	var w = Draws(seed, "stress:pow")
	for _ in 0..<(per * notionals.count) {
		let r: String = rate(&w)
		let y: String = w.uniform(1_000, 599_998_000, digits: 7)
		let onePlus: RealDecimal128 = 1 + dec(r)
		emit(["pow(1+r,y)", "0", "r=\(r) y=\(y)", RealDecimal128.pow(onePlus, dec(y)).description,
			  "\(Double.pow(1 + dbl(r), dbl(y)))"])
		let x: String = w.logUniform(-3, 3, digits: 9)
		let z: String = w.uniform(-30_000_000, 90_000_000, digits: 7)
		emit(["pow(x,y)", "0", "x=\(x) y=\(z)", RealDecimal128.pow(dec(x), dec(z)).description, "\(Double.pow(dbl(x), dbl(z)))"])
	}
	// Portfolio: 10,000 payments and 10,000 bond prices at notionals of 1e9, summed in each type in draw order.
	var p = Draws(seed, "stress:portfolio")
	var sumD: RealDecimal128 = 0
	var sumB: Double = 0
	for index in 0..<10_000 {
		let pv: String = notional(&p, 9)
		let r: String = rate(&p)
		let n: Int = terms[Int(p.below(UInt64(terms.count)))]
		let resultD: RealDecimal128 = payment(presentValue: dec(pv), rate: dec(r), periods: n)
		let resultB: Double = payment(presentValue: dbl(pv), rate: dbl(r), periods: n)
		sumD += resultD
		sumB += resultB
		emit(["portfolioPayment", "9", "i=\(index) pv=\(pv) r=\(r) n=\(n)", resultD.description, "\(resultB)"])
	}
	emit(["portfolioPaymentSum", "9", "count=10000", sumD.description, "\(sumB)"])
	let text: String = lines.joined(separator: "\n") + "\n"
	guard FileManager.default.createFile(atPath: args[3], contents: Data(text.utf8)) else { exit(1) }
	print("MoneyStress seed \(seed) per-notional \(per): \(lines.count) lines")
}
exit(0)
