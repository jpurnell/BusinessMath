//
//  main.swift
//  TVMMeasure
//
//  Added 2026-12-31 (evidence/2026-12-31_tvm_conditioning). Measurement only.
//
//  `TVMMeasure IN.tsv OUT.tsv` reads the measurement inputs written by
//  `generate_tvm_conditioning.py --measure` (function, class, JSON arguments) and writes, for each line,
//  its index, the RealDecimal128 result (its description) and the Double result (shortest round trip),
//  each `nan` when the call threw. Double reads each numeral to nearest, as `Double(String)` does.
//

import BusinessMathDecimal
import Foundation
import Numerics
@testable import BusinessMath

func evaluate<T: Real>(_ function: String, _ a: [String: String], _ read: (String) -> T?) -> T? {
	func number(_ key: String) -> T? { a[key].flatMap(read) }
	func whole(_ key: String) -> Int? { a[key].flatMap { Int($0) } }
	let type: AnnuityType = a["type"] == "due" ? .due : .ordinary
	switch function {
	case "payment":
		guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv") else { return nil }
		return payment(presentValue: pv, rate: r, periods: n, futureValue: fv, type: type)
	case "interestPayment", "principalPayment":
		guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv"),
			let k = whole("k") else { return nil }
		if function == "interestPayment" {
			return interestPayment(rate: r, period: k, totalPeriods: n, presentValue: pv, futureValue: fv, type: type)
		}
		return principalPayment(rate: r, period: k, totalPeriods: n, presentValue: pv, futureValue: fv, type: type)
	case "cumulativeInterest", "cumulativePrincipal":
		guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv"),
			let s = whole("s"), let e = whole("e") else { return nil }
		if function == "cumulativeInterest" {
			return cumulativeInterest(rate: r, startPeriod: s, endPeriod: e, totalPeriods: n,
									  presentValue: pv, futureValue: fv, type: type)
		}
		return cumulativePrincipal(rate: r, startPeriod: s, endPeriod: e, totalPeriods: n,
								   presentValue: pv, futureValue: fv, type: type)
	case "futureValueAnnuity", "presentValueAnnuity":
		guard let pmt = number("pmt"), let r = number("r"), let n = whole("n") else { return nil }
		if function == "futureValueAnnuity" { return futureValueAnnuity(payment: pmt, rate: r, periods: n, type: type) }
		return presentValueAnnuity(payment: pmt, rate: r, periods: n, type: type)
	case "mirr":
		guard let flowText = a["flows"], let fr = number("fr"), let rr = number("rr") else { return nil }
		let flows: [T] = flowText.split(separator: ",").compactMap { read(String($0)) }
		return try? mirr(cashFlows: flows, financeRate: fr, reinvestmentRate: rr)
	case "nominalRate", "effectiveRate":
		guard let rate = number("rate"), let k = number("periodsPerYear") else { return nil }
		if function == "nominalRate" { return try? nominalRate(effectiveRate: rate, periodsPerYear: k) }
		return try? effectiveRate(nominalRate: rate, periodsPerYear: k)
	case "equivalentRate", "cagr":
		guard let n = number("periods"), let pv = number("pv"), let fv = number("fv") else { return nil }
		if function == "cagr" { return cagr(beginningValue: pv, endingValue: fv, years: n) }
		return try? equivalentRate(periods: n, presentValue: pv, futureValue: fv)
	case "periodsToGrow":
		guard let r = number("r"), let pv = number("pv"), let fv = number("fv") else { return nil }
		return try? periodsToGrow(rate: r, presentValue: pv, futureValue: fv)
	case "numberOfPeriods":
		guard let r = number("r"), let pmt = number("pmt"), let pv = number("pv"), let fv = number("fv") else { return nil }
		return try? numberOfPeriods(rate: r, payment: pmt, presentValue: pv, futureValue: fv, type: type)
	case "annuityResidual":
		guard let r = number("r"), let n = number("n"), let pmt = number("pmt"), let pv = number("pv"),
			let fv = number("fv") else { return nil }
		return annuityResidual(rate: r, periods: n, payment: pmt, presentValue: pv, futureValue: fv, type: type)
	default:
		return nil
	}
}

let args = CommandLine.arguments
guard args.count == 3, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else {
	print("usage: TVMMeasure IN.tsv OUT.tsv")
	exit(2)
}

if #available(anyAppleOS 26.0, *) {
	var out: [String] = []
	for (index, line) in text.split(separator: "\n").enumerated() {
		let fields = line.split(separator: "\t", maxSplits: 2).map(String.init)
		guard fields.count == 3, let data = fields[2].data(using: .utf8),
			let arguments = try? JSONDecoder().decode([String: String].self, from: data) else { continue }
		let dec: String = evaluate(fields[0], arguments, { RealDecimal128($0) }).map { $0.description } ?? "nan"
		let dbl: String = evaluate(fields[0], arguments, { Double($0) }).map { "\($0)" } ?? "nan"
		out.append("\(index)\t\(dec)\t\(dbl)")
	}
	try? (out.joined(separator: "\n") + "\n").write(toFile: args[2], atomically: true, encoding: .utf8)
}
