import Testing
import Foundation
import Numerics
@testable import BusinessMath

/// The coupon grid against Microsoft Excel's `COUPPCD` and `COUPNCD`.
///
/// `Fixtures/excelCouponDates.json` holds twelve rows measured in Microsoft Excel by the owner on
/// 2026-12-24: settlement, maturity, frequency, basis, and the previous and next coupon dates Excel
/// returned. Excel is the oracle; nothing in the fixture was computed by this library.
///
/// Nine rows tell the two roll rules apart (a maturity on the last day of a month shorter than 31
/// days) and Excel follows ``CouponRollRule/endOfMonth`` in every one, the same on bases 0, 1 and 4.
/// The other three are controls, where both rules give Excel's dates. That measurement is why
/// ``CouponRollRule/standard`` is ``CouponRollRule/endOfMonth``.
///
/// The accrued-interest and price checks take their day counts from Excel's dates through the
/// day-count convention, not from this library's own walk, so they test that `accruedInterest` and
/// `bondPrice` put the same bond on Excel's grid.
@Suite("The coupon grid reproduces Excel's COUPPCD and COUPNCD")
struct ExcelCouponDateTests {

	enum Cell: Decodable {
		case text(String)
		case number(Int)

		init(from decoder: any Decoder) throws {
			let container = try decoder.singleValueContainer()
			if let value = try? container.decode(Int.self) {
				self = .number(value)
			} else {
				self = .text(try container.decode(String.self))
			}
		}
	}

	struct Fixture: Decodable {
		let oracle: String
		let provenance: String
		let columns: [String]
		let rows: [[Cell]]
	}

	struct Row {
		let maturity: Date
		let settlement: Date
		let perYear: Int
		let basisNumber: Int
		let previous: Date
		let next: Date
		let label: String
	}

	struct FixtureMissing: Error {}
	struct BadRow: Error { let index: Int }

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		return calendar
	}()

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "excelCouponDates", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "excelCouponDates", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func date(_ text: String) -> Date? {
		let parts = text.split(separator: "-").compactMap { Int($0) }
		guard parts.count == 3 else { return nil }
		return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
	}

	static func text(_ date: Date) -> String {
		let parts = calendar.dateComponents([.year, .month, .day], from: date)
		let month = (parts.month ?? 0) < 10 ? "0\(parts.month ?? 0)" : "\(parts.month ?? 0)"
		let day = (parts.day ?? 0) < 10 ? "0\(parts.day ?? 0)" : "\(parts.day ?? 0)"
		return "\(parts.year ?? 0)-\(month)-\(day)"
	}

	static func rows() throws -> [Row] {
		try fixture().rows.enumerated().map { index, cells in
			guard cells.count == 6,
				  case .text(let maturity) = cells[0], case .text(let settlement) = cells[1],
				  case .number(let perYear) = cells[2], case .number(let basis) = cells[3],
				  case .text(let previous) = cells[4], case .text(let next) = cells[5],
				  let maturityDate = date(maturity), let settlementDate = date(settlement),
				  let previousDate = date(previous), let nextDate = date(next) else { throw BadRow(index: index) }
			return Row(maturity: maturityDate, settlement: settlementDate, perYear: perYear, basisNumber: basis,
					   previous: previousDate, next: nextDate,
					   label: "row \(index + 1): maturity \(maturity), settlement \(settlement), frequency \(perYear), basis \(basis)")
		}
	}

	static func frequency(_ perYear: Int) -> PaymentFrequency? {
		switch perYear {
		case 1: return .annual
		case 2: return .semiAnnual
		case 4: return .quarterly
		default: return nil
		}
	}

	/// Excel's basis numbers: 0 is US 30/360, 1 actual/actual, 4 European 30/360.
	static func basis(_ number: Int) -> DayCountConvention? {
		switch number {
		case 0: return .thirty360
		case 1: return .actualActual
		case 4: return .thirty360European
		default: return nil
		}
	}

	/// Whether the two rules disagree on this row, decided from Excel's dates and the calendar alone:
	/// maturity's day of the month, clamped to the month of each Excel date, is not that date's day.
	static func discriminates(_ row: Row) -> Bool {
		let maturityDay = calendar.component(.day, from: row.maturity)
		for excel in [row.previous, row.next] {
			guard let length = calendar.range(of: .day, in: .month, for: excel)?.count else { return true }
			let clamped = Swift.min(maturityDay, length)
			if clamped != calendar.component(.day, from: excel) { return true }
		}
		return false
	}

	@Test("The fixture is the owner's Excel measurement: twelve rows, nine that tell the rules apart")
	func fixtureIsTheMeasurement() throws {
		let fixture = try Self.fixture()
		#expect(fixture.provenance == "measured in Microsoft Excel by the owner, 2026-12-24; settlement, maturity, frequency, basis, COUPPCD, COUPNCD")
		#expect(fixture.columns == ["maturity", "settlement", "frequency", "basis", "previous", "next"])
		let rows = try Self.rows()
		#expect(rows.count == 12)
		let discriminating: [Int] = rows.indices.filter { Self.discriminates(rows[$0]) }.map { $0 + 1 }
		#expect(discriminating == [1, 2, 3, 5, 7, 8, 9, 10, 11])
		let bases: [Int] = Array(Set(rows.map { $0.basisNumber })).sorted()
		#expect(bases == [0, 1, 4])
	}

	@Test("The default grid gives Excel's previous and next coupon on every row")
	func defaultMatchesExcel() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let basis = try #require(Self.basis(row.basisNumber))
			let period = try CouponPeriod<Double>(settlement: row.settlement, maturity: row.maturity,
												  frequency: frequency, basis: basis)
			let observed: [String] = [Self.text(period.previousCouponDate), Self.text(period.nextCouponDate)]
			let excel: [String] = [Self.text(row.previous), Self.text(row.next)]
			#expect(observed == excel, "\(row.label)")
		}
	}

	@Test("endOfMonth matches Excel on every row; anchorDay misses exactly the nine that discriminate")
	func eachRuleAgainstExcel() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let basis = try #require(Self.basis(row.basisNumber))
			let excel: [String] = [Self.text(row.previous), Self.text(row.next)]
			let monthEnd = try CouponPeriod<Double>(settlement: row.settlement, maturity: row.maturity,
													frequency: frequency, basis: basis, rollRule: .endOfMonth)
			let anchored = try CouponPeriod<Double>(settlement: row.settlement, maturity: row.maturity,
													frequency: frequency, basis: basis, rollRule: .anchorDay)
			let monthEndDates: [String] = [Self.text(monthEnd.previousCouponDate), Self.text(monthEnd.nextCouponDate)]
			let anchoredDates: [String] = [Self.text(anchored.previousCouponDate), Self.text(anchored.nextCouponDate)]
			let anchoredMatches: Bool = anchoredDates == excel
			let expectedMatch: Bool = !Self.discriminates(row)
			#expect(monthEndDates == excel, "\(row.label)")
			#expect(anchoredMatches == expectedMatch, "\(row.label): anchorDay gave \(anchoredDates)")
		}
	}

	/// Months from Excel's next coupon to maturity, over the step, plus that coupon: Excel's `COUPNUM`.
	///
	/// Calendar months, not elapsed ones: 31 August 2024 to 28 February 2030 is 66 months on the grid
	/// although `dateComponents(.month)` counts only 65 whole months between them.
	static func couponsRemaining(_ row: Row) -> Int {
		let from = calendar.dateComponents([.year, .month], from: row.next)
		let to = calendar.dateComponents([.year, .month], from: row.maturity)
		let fromIndex: Int = (from.year ?? 0) * 12 + (from.month ?? 0)
		let toIndex: Int = (to.year ?? 0) * 12 + (to.month ?? 0)
		let step = 12 / row.perYear
		return (toIndex - fromIndex) / step + 1
	}

	/// The normal period length on Excel's grid: actual days on basis 1, a fixed 360 / frequency on 0 and 4.
	static func periodLength(_ row: Row, basis: DayCountConvention) -> Double {
		guard row.basisNumber == 1 else { return 360.0 / Double(row.perYear) }
		return basis.dayCount(from: row.previous, to: row.next)
	}

	@Test("The grid's day counts are Excel's, taken from Excel's dates")
	func dayCountsFromExcelDates() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let basis = try #require(Self.basis(row.basisNumber))
			let period = try CouponPeriod<Double>(settlement: row.settlement, maturity: row.maturity,
												  frequency: frequency, basis: basis)
			let accrued: Double = basis.dayCount(from: row.previous, to: row.settlement)
			let toNext: Double = basis.dayCount(from: row.settlement, to: row.next)
			let length: Double = Self.periodLength(row, basis: basis)
			#expect(period.daysAccrued.bitPattern == accrued.bitPattern, "\(row.label): A \(period.daysAccrued) vs \(accrued)")
			#expect(period.daysToNextCoupon.bitPattern == toNext.bitPattern, "\(row.label): DSC \(period.daysToNextCoupon) vs \(toNext)")
			#expect(period.daysInPeriod.bitPattern == length.bitPattern, "\(row.label): E \(period.daysInPeriod) vs \(length)")
			#expect(period.couponsRemaining == Self.couponsRemaining(row), "\(row.label): N \(period.couponsRemaining)")
		}
	}

	/// Excel's `PRICE` at a 5% coupon and a 6% yield, redemption 100, with A, DSC, E and N from Excel's dates.
	static func excelPrice(_ row: Row, basis: DayCountConvention) -> Double {
		let perYear: Double = Double(row.perYear)
		let periodicYield: Double = 0.06 / perYear
		let coupon: Double = 100 * 0.05 / perYear
		let length: Double = periodLength(row, basis: basis)
		let toNext: Double = basis.dayCount(from: row.settlement, to: row.next)
		let accruedDays: Double = basis.dayCount(from: row.previous, to: row.settlement)
		let unexpired: Double = toNext / length
		let growth: Double = 1 + periodicYield
		let remaining = couponsRemaining(row)
		var total: Double = 0
		for k in 1...remaining {
			let exponent: Double = Double(k - 1) + unexpired
			total += coupon / Double.pow(growth, exponent)
		}
		let redemptionExponent: Double = Double(remaining - 1) + unexpired
		total += 100 / Double.pow(growth, redemptionExponent)
		let fraction: Double = accruedDays / length
		let accrued: Double = coupon * fraction
		return total - accrued
	}

	@Test("PRICE on Excel's grid, to the bit")
	func priceOnExcelGrid() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let basis = try #require(Self.basis(row.basisNumber))
			let price: Double = try bondPrice(settlement: row.settlement, maturity: row.maturity, rate: 0.05, yield: 0.06,
											  frequency: frequency, basis: basis)
			let expected = Self.excelPrice(row, basis: basis)
			#expect(price.bitPattern == expected.bitPattern, "\(row.label): \(price) vs \(expected)")
		}
	}

	/// Accrued from Excel's previous coupon to settlement on 1,000 of par at 5%: A / E of one coupon. The
	/// quasi-coupon grid is anchored at maturity (passed as the first interest date), so it is the bond's own.
	@Test("ACCRINT from Excel's previous coupon, on Excel's grid, to the bit")
	func accruedOnExcelGrid() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let basis = try #require(Self.basis(row.basisNumber))
			let observed: Double = try accruedInterest(issue: row.previous, firstInterest: row.maturity,
													   settlement: row.settlement, rate: 0.05, par: 1_000,
													   frequency: frequency, basis: basis)
			let days: Double = basis.dayCount(from: row.previous, to: row.settlement)
			let length: Double = Self.periodLength(row, basis: basis)
			var fraction: Double = 0
			fraction += days / length
			let couponRate: Double = 0.05 / Double(row.perYear)
			let perPar: Double = 1_000 * couponRate
			let expected: Double = perPar * fraction
			#expect(observed.bitPattern == expected.bitPattern, "\(row.label): \(observed) vs \(expected)")
		}
	}

	@Test("A Bond on the same maturity pays on Excel's dates")
	func bondMatchesExcel() throws {
		for row in try Self.rows() {
			let frequency = try #require(Self.frequency(row.perYear))
			let issue = try #require(Self.calendar.date(byAdding: .year, value: -10, to: row.maturity))
			let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: row.maturity,
										paymentFrequency: frequency, issueDate: issue)
			let dates: [Date] = bond.cashFlowSchedule(asOf: issue).filter { $0.type == .coupon }.map { $0.date }
			let hasPrevious: Bool = dates.contains(row.previous)
			let hasNext: Bool = dates.contains(row.next)
			let between: [String] = dates.filter { $0 > row.previous && $0 < row.next }.map { Self.text($0) }
			#expect(hasPrevious, "\(row.label)")
			#expect(hasNext, "\(row.label)")
			#expect(between.isEmpty, "\(row.label): \(between)")
		}
	}
}
