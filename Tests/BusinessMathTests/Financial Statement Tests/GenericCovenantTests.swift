import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// Covenants work in the statements' own number type, with no radix-2 requirement.
@Suite("Covenants in the statements' number type")
struct GenericCovenantTests {
    private static let quarter = Period.quarter(year: 2025, quarter: 1)

    private func statements<T: Real & Sendable & Codable>(
        _: T.Type
    ) throws -> (income: IncomeStatement<T>, balance: BalanceSheet<T>) {
        let company = Entity(id: "C", primaryType: .ticker, name: "Covenant Co")
        let periods = [Self.quarter]
        func series(_ value: Int) -> TimeSeries<T> {
            TimeSeries(periods: periods, values: [T(value)])
        }
        let income = try IncomeStatement(entity: company, periods: periods, accounts: [
            Account(entity: company, name: "Sales", incomeStatementRole: .revenue,
                    timeSeries: series(1000)),
            Account(entity: company, name: "Interest Expense",
                    incomeStatementRole: .interestExpense, timeSeries: series(100)),
        ])
        let balance = try BalanceSheet(entity: company, periods: periods, accounts: [
            Account(entity: company, name: "Cash",
                    balanceSheetRole: .cashAndEquivalents, timeSeries: series(125)),
            Account(entity: company, name: "Payables",
                    balanceSheetRole: .accountsPayable, timeSeries: series(100)),
            Account(entity: company, name: "Equity",
                    balanceSheetRole: .commonStock, timeSeries: series(25)),
        ])
        return (income, balance)
    }

    /// 125 / 100 against a floor of 5 / 4: exactly on the line is compliant, with no headroom.
    private func onTheLine<T: Real & Sendable & Codable>(
        _ type: T.Type
    ) throws -> (result: CovenantComplianceResult<T>, headroom: T) {
        let (income, balance) = try statements(type)
        let floor: T = T(5) / T(4)
        let covenant = FinancialCovenant<T>(
            name: "Minimum current ratio",
            requirement: .minimumRatio(metric: .currentRatio, threshold: floor))
        let results = CovenantMonitor(covenants: [covenant]).checkCompliance(
            incomeStatement: income, balanceSheet: balance, period: Self.quarter)
        let result = try #require(results.first)
        let room = covenant.headroom(
            incomeStatement: income, balanceSheet: balance, period: Self.quarter)
        return (result, room)
    }

    @Test func aRatioExactlyOnTheThresholdComplies() throws {
        let found = try onTheLine(Float.self)
        #expect(found.result.status == .compliant)
        let ratioError: Float = abs(found.result.actualValue - 1.25)
        let roomError: Float = abs(found.headroom)
        #expect(ratioError < 1e-6)
        #expect(roomError < 1e-6)
    }

    /// This stopped the process with `preconditionFailure` for any type but `Double`.
    @Test func aCustomCovenantRunsOnNonDoubleStatements() throws {
        let (income, balance) = try statements(Float.self)
        let covenant = FinancialCovenant<Float>(
            name: "Equity cushion",
            requirement: .custom { _, sheet, period in
                guard let equity = sheet.totalEquity[period] else { return false }
                return equity >= 25
            })
        let results = CovenantMonitor(covenants: [covenant]).checkCompliance(
            incomeStatement: income, balanceSheet: balance, period: Self.quarter)
        let result = try #require(results.first)
        #expect(result.status == .compliant)
        #expect(results.allCompliant)
    }

    @Test func doubleCovenantsStillInferTheirType() throws {
        let (income, balance) = try statements(Double.self)
        let covenants = [
            FinancialCovenant(
                name: "Minimum current ratio",
                requirement: .minimumRatio(metric: .currentRatio, threshold: 1.5))
        ]
        let results = CovenantMonitor(covenants: covenants).checkCompliance(
            incomeStatement: income, balanceSheet: balance, period: Self.quarter)
        #expect(results.breaches.count == 1)
        #expect(results.violations.count == 1)
    }
}
