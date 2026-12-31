//
//  main.swift
//  PowBench
//
//  Added 2026-12-31 for Stage B (POW_CORRECTLY_ROUNDED.md): the time of pow and of the money functions that use it, in
//  RealDecimal128, through the public API, so one source builds against the trees before and after.
//
//    PowBench <run-label> <out.csv>
//
//  Each row is a fixed list of calls. A rep runs the list repeatedly for at least 20 ms and records nanoseconds per call;
//  7 reps per row, the rows interleaved rep by rep. The CSV has one line per row and rep; a result checksum is printed
//  so the work cannot be optimised away.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
#if canImport(Glibc)
import Glibc
#endif

typealias D = RealDecimal128

func d(_ s: String) -> D { D(s) ?? .nan }

func now() -> UInt64 {
	var t = timespec()
	clock_gettime(CLOCK_MONOTONIC, &t)
	return UInt64(t.tv_sec) * 1_000_000_000 + UInt64(t.tv_nsec)
}

struct Row {
	let id: String
	let calls: [() -> D]
}

@available(anyAppleOS 26.0, *)
func rows() -> [Row] {
	let wholePairs: [(String, Int)] = [("1.005", 360), ("1.0041666666666667", 360), ("1.07", 30), ("1.0025", 120),
									   ("1.08", 12), ("1.000123", 1200), ("1.15", 480), ("0.995", 240)]
	let realPairs: [(String, String)] = [("1.005", "359.5"), ("1.0041666666666667", "12.25"), ("1.07", "0.5833333333"),
										 ("1.0025", "119.75"), ("1.08", "1.5"), ("1.000123", "1199.9"), ("1.15", "4.75"),
										 ("0.995", "2.333")]
	let generalPairs: [(String, String)] = [("10.5", "2.75"), ("1.00390625", "120"), ("7.25", "0.125"), ("3.5", "-0.75"),
											("0.0123", "17.3"), ("123456.789", "-3.21"), ("2", "0.333"), ("1.5", "-45.5")]
	let rates: [String] = ["0.005", "0.0041666666666667", "0.07", "0.0025", "0.08", "0.000123", "0.15", "0.01"]
	let terms: [Int] = [360, 360, 30, 120, 12, 1200, 480, 240]
	let flows: [D] = ["-100000", "12000", "13000", "14000", "15000", "16000", "17000", "18000", "19000", "20000", "21000",
					  "22000", "23000", "24000", "25000", "26000", "27000", "28000", "29000", "30000"].map(d)
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
	let settlement: Date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 17)) ?? Date(timeIntervalSince1970: 0)
	let maturities: [Date] = [2031, 2036, 2046, 2056].compactMap { calendar.date(from: DateComponents(year: $0, month: 1, day: 15)) }
	return [
		Row(id: "pow.tvmWhole", calls: wholePairs.map { p in let x = d(p.0); return { D.pow(x, p.1) } }),
		Row(id: "pow.tvmWholeReal", calls: wholePairs.map { p in let x = d(p.0); let y = D(p.1); return { D.pow(x, y) } }),
		Row(id: "pow.tvmReal", calls: realPairs.map { p in let x = d(p.0); let y = d(p.1); return { D.pow(x, y) } }),
		Row(id: "pow.general", calls: generalPairs.map { p in let x = d(p.0); let y = d(p.1); return { D.pow(x, y) } }),
		Row(id: "futureValue", calls: zip(rates, terms).map { r, n in let rr = d(r); return { futureValue(presentValue: D(1000), rate: rr, periods: n) } }),
		Row(id: "presentValue", calls: zip(rates, terms).map { r, n in let rr = d(r); return { presentValue(futureValue: D(1000), rate: rr, periods: n) } }),
		Row(id: "payment", calls: zip(rates, terms).map { r, n in let rr = d(r); return { payment(presentValue: D(250000), rate: rr, periods: n) } }),
		Row(id: "interestPayment", calls: zip(rates, terms).map { r, n in let rr = d(r); return { interestPayment(rate: rr, period: n / 2, totalPeriods: n, presentValue: D(250000)) } }),
		Row(id: "npv20", calls: rates.map { r in let rr = d(r); return { npv(discountRate: rr, cashFlows: flows) } }),
		Row(id: "bondPrice", calls: maturities.map { m in { (try? bondPrice(settlement: settlement, maturity: m, rate: d("0.0575"), yield: d("0.065"), frequency: .semiAnnual)) ?? .nan } })
	]
}

let args = CommandLine.arguments
guard args.count == 3 else {
	print("usage: PowBench <run-label> <out.csv>")
	exit(2)
}
if #available(anyAppleOS 26.0, *) {
	let all: [Row] = rows()
	var lines: [String] = ["run,row,rep,ns_per_call,calls"]
	var checksum: D = 0
	for rep in 1...7 {
		for row in all {
			var count: Int = 0
			let start: UInt64 = now()
			var elapsed: UInt64 = 0
			while elapsed < 20_000_000 {
				for call in row.calls {
					let value: D = call()
					if value.isFinite, value.magnitude < 1_000_000_000_000 { checksum += value }
				}
				count += row.calls.count
				elapsed = now() - start
			}
			let ns: Double = Double(elapsed) / Double(count)
			lines.append("\(args[1]),\(row.id),\(rep),\(String(format: "%.1f", ns)),\(count)")
		}
	}
	guard FileManager.default.createFile(atPath: args[2], contents: Data((lines.joined(separator: "\n") + "\n").utf8)) else { exit(1) }
	print("checksum \(checksum)")
}
exit(0)
