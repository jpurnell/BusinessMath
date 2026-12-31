//
//  CallableBond.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2025-01-25.
//

import Foundation
import Numerics

// MARK: - Call Provision

/// A call provision specifying when and at what price a bond can be called
///
/// Call provisions allow the issuer to redeem bonds before maturity,
/// typically when interest rates decline. The call price is usually at
/// a premium to face value to compensate investors.
///
/// ## Example
///
/// ```swift
/// let callDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date()
///
/// // Callable at 105% of par after 3 years
/// let provision = CallProvision(
///     date: callDate,
///     callPrice: 1050.0
/// )
/// ```
public struct CallProvision<T: Real> where T: Sendable {
    /// Date when the bond becomes callable
    public let date: Date

    /// Price at which the bond can be called
    public let callPrice: T

    /// Creates a call provision specifying when and at what price a bond can be called.
    ///
    /// - Parameters:
    ///   - date: Date when the bond becomes callable
    ///   - callPrice: Price at which the issuer can redeem the bond (typically above par value)
    public init(date: Date, callPrice: T) {
        self.date = date
        self.callPrice = callPrice
    }
}

// MARK: - Callable Bond

/// Bond with embedded call option allowing issuer to redeem early
///
/// A callable bond gives the issuer the right (but not the obligation) to
/// redeem the bond before maturity at specified call prices. This embedded
/// call option has value to the issuer, making callable bonds trade at lower
/// prices than equivalent non-callable bonds.
///
/// ## The model
///
/// A recombining binomial tree for the short rate, stated exactly so that an independent
/// implementation can reproduce it (`Scripts/reference-fixtures/generate_callable_bond_tree.py` does,
/// in mpmath, and `CallableBondTreeTests` holds this code to it):
///
/// - **Time** is the year fraction from the valuation date under the bond's ``Bond/dayCount``. `T` is
///   the time to maturity, `N` the number of steps, `D = T / N`, and step `j` is at `t_j = j D`.
/// - **The short rate** at step `j` after `i` down-moves is `r0 + sigma sqrt(D) (j - 2i)`, where
///   `r0` is the risk-free rate plus the spread; each move has probability one half. The volatility is
///   therefore *additive* (normal), in rate units per square-root year: 0.01 is 100 basis points. There
///   is no floor; a rate may be negative.
/// - **Each remaining flow is counted once**, at the step `j` with `t_j < tau <= t_{j+1}` for its time
///   `tau`, discounted from `tau` back to `t_j` at that node's rate. So a node's value is the value of
///   the flows strictly after `t_j`.
/// - **Backward induction:** `V_N = 0`, and `V_{j,i} = exp(-r_{j,i} D) (V_{j+1,i} + V_{j+1,i+1}) / 2`
///   plus the node's flows.
/// - **A call provision** is a date on which the issuer may redeem at its price. One dated at or after
///   the valuation date and before maturity is exercised at the nearest step (ties to the earlier), where
///   `V = min(V, call price)`: the holder has received every flow up to that step and gives up the rest
///   for the call price. A provision before the valuation date has passed, and one at or after maturity
///   has nothing left to call. The date is rounded to the grid, an error of at most `D / 2` that a finer
///   tree removes.
///
/// With no volatility and no call the tree discounts each flow at `exp(-r0 tau)`, which is
/// ``Bond/price(yield:asOf:)`` at the yield `m (exp(r0 / m) - 1)` for `m` coupons a year.
///
/// ## Option-Adjusted Spread (OAS)
///
/// OAS is the constant spread over the risk-free rate that, when added to
/// all discount rates in the tree, produces the observed market price.
///
/// ## What changed on 2026-12-24
///
/// The tree matched each coupon to every step within one step's length of it, so a coupon was
/// counted at two steps; floored the rate at 0.1%; measured time in seconds over 365.25 days rather
/// than in the bond's day count; capped the value *including* the coupon paid on a call date; and
/// valued the option against ``Bond/price(yield:asOf:)`` at the tree's continuous rate read as a
/// semiannual yield. A five-year 5% bond with no call in effect priced 1,158.23 against 1,046.56 for
/// its flows discounted at the same rate, and its "option value" was -109.32. Each is fixed above.
/// Volatilities of 0.10 to 0.25 in the older examples read as proportional; in this normal model they
/// are 1,000 to 2,500 basis points a year.
///
/// ## Usage Example
///
/// ```swift
/// let maturity = Calendar.current.date(from: DateComponents(year: 2034, month: 1, day: 1)) ?? Date()
/// let today = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
/// let bond = try Bond(
///     faceValue: 1000.0,
///     couponRate: 0.06,
///     maturityDate: maturity,
///     paymentFrequency: .semiAnnual,
///     issueDate: today
/// )
///
/// let year3 = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date()
/// let year5 = Calendar.current.date(from: DateComponents(year: 2029, month: 1, day: 1)) ?? Date()
/// let year7 = Calendar.current.date(from: DateComponents(year: 2031, month: 1, day: 1)) ?? Date()
///
/// let callSchedule = [
///     CallProvision(date: year3, callPrice: 1050.0),
///     CallProvision(date: year5, callPrice: 1030.0),
///     CallProvision(date: year7, callPrice: 1010.0)
/// ]
///
/// let callableBond = try CallableBond(
///     bond: bond,
///     callSchedule: callSchedule
/// )
///
/// let price = callableBond.price(
///     riskFreeRate: 0.03,
///     spread: 0.02,
///     volatility: 0.01,
///     asOf: today
/// )
///
/// let oas = try callableBond.optionAdjustedSpread(
///     marketPrice: price,
///     riskFreeRate: 0.03,
///     volatility: 0.01,
///     asOf: today
/// )
/// ```
///
/// - SeeAlso:
///   - ``Bond`` for underlying bond specifications
///   - ``CallProvision`` for call schedule details
public struct CallableBond<T: Real> where T: Sendable {

    /// Underlying bond without call feature
    public let bond: Bond<T>

    /// Schedule of call dates and prices
    public let callSchedule: [CallProvision<T>]

    /// Creates a callable bond with embedded call option.
    ///
    /// - Parameters:
    ///   - bond: Underlying bond without the call feature
    ///   - callSchedule: Array of call provisions specifying when and at what prices the bond can be called
    /// - Throws: `BusinessMathError.invalidInput` ("A date the Gregorian calendar cannot answer for was
    ///   supplied as the call date") for a NaN, infinite or out-of-span call date. Until 2026-12-24 such
    ///   a date matched no step of the tree and the call was silently ignored. Source-breaking: callers
    ///   add `try`.
    public init(bond: Bond<T>, callSchedule: [CallProvision<T>]) throws {
        for provision in callSchedule where !isCalendarFaithful(provision.date) {
            throw calendarDomainError("call date", provision.date)
        }
        self.bond = bond
        self.callSchedule = callSchedule
    }

    /// Price callable bond using interest rate tree
    ///
    /// The tree is the one described on ``CallableBond``.
    ///
    /// - Parameters:
    ///   - riskFreeRate: The short rate at the valuation date.
    ///   - spread: The spread added to every rate in the tree.
    ///   - volatility: The additive (normal) volatility of the short rate, in rate units per
    ///     square-root year (0.01 is 100 basis points).
    ///   - asOf: Valuation date
    ///   - steps: Number of time steps in the tree (default: 50)
    /// - Returns: The callable bond's price. Exactly zero on or after maturity (nothing is left to pay;
    ///   see ``BondLike``). NaN when `asOf` is a date the Gregorian calendar cannot answer for (NaN,
    ///   infinite, or outside noon, 1 January 4713 BCE to 7 February 506713), or `steps` is below one.
    ///   Until 2026-12-24 such a valuation date trapped in `Int(_:)`, a negative `steps` trapped
    ///   constructing an array, and a date after maturity priced at the face value.
    public func price(
        riskFreeRate: T,
        spread: T,
        volatility: T,
        asOf: Date = Date(),
        steps: Int = 50
    ) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let shortRate: T = riskFreeRate + spread
        return treeValue(shortRate: shortRate, volatility: volatility, asOf: asOf, steps: steps, withCalls: true)
    }

    /// Calculate value of embedded call option
    ///
    /// The same tree without the calls, less the tree with them. A call can only take value from the
    /// holder (`min(V, K) <= V` at every node), so this is never negative. Until 2026-12-24 it
    /// subtracted the tree from ``Bond/price(yield:asOf:)`` at the tree's rate read as a semiannual
    /// yield, which measured the difference in compounding as well as the option and could be negative.
    ///
    /// - Parameters:
    ///   - riskFreeRate: The short rate at the valuation date.
    ///   - spread: The spread added to every rate in the tree.
    ///   - volatility: The additive volatility of the short rate.
    ///   - asOf: Valuation date
    ///   - steps: Number of time steps in the tree (default: 50)
    /// - Returns: The value of the issuer's call; zero after maturity, NaN where ``price(riskFreeRate:spread:volatility:asOf:steps:)`` is.
    public func callOptionValue(
        riskFreeRate: T,
        spread: T,
        volatility: T,
        asOf: Date = Date(),
        steps: Int = 50
    ) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let shortRate: T = riskFreeRate + spread
        let straight: T = treeValue(shortRate: shortRate, volatility: volatility, asOf: asOf, steps: steps, withCalls: false)
        let callable: T = treeValue(shortRate: shortRate, volatility: volatility, asOf: asOf, steps: steps, withCalls: true)
        return straight - callable
    }

    /// Calculate option-adjusted spread (OAS) from market price
    ///
    /// The spread at which ``price(riskFreeRate:spread:volatility:asOf:steps:)`` equals the market
    /// price. The price falls as the spread rises, so the root is bracketed and then bisected until the
    /// bracket is two adjacent numbers of `T`; the one whose price is nearer the market's is returned.
    /// Until 2026-12-24 a Newton iteration stopped when the price was within 1/10,000 in currency
    /// units, and kept the spread within -10% and 100%.
    ///
    /// - Parameters:
    ///   - marketPrice: Observed market price of callable bond
    ///   - riskFreeRate: Risk-free short rate
    ///   - volatility: The additive volatility of the short rate
    ///   - asOf: Valuation date
    ///   - steps: Number of time steps in the tree (default: 50)
    /// - Returns: Option-adjusted spread (as decimal)
    /// - Throws: `BusinessMathError.invalidInput` when `asOf` is a date the calendar cannot answer for,
    ///   no cash flow remains after it, the market price is not a positive finite number, `steps` is
    ///   below one, or the bond can be called now at a price at or below the market price (every spread
    ///   low enough for the call to bind prices it there, so no spread is determined);
    ///   `OptimizationError.failedToConverge` if no spread brackets the price.
    ///
    /// ## Example
    ///
    /// ```swift
    /// let today = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
    /// let maturity = Calendar.current.date(from: DateComponents(year: 2034, month: 1, day: 1)) ?? Date()
    /// let year3 = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date()
    ///
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.06,
    ///     maturityDate: maturity,
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: today
    /// )
    /// let callableBond = try CallableBond(
    ///     bond: bond,
    ///     callSchedule: [CallProvision(date: year3, callPrice: 1050.0)]
    /// )
    ///
    /// let oas = try callableBond.optionAdjustedSpread(
    ///     marketPrice: 980.0,
    ///     riskFreeRate: 0.03,
    ///     volatility: 0.01,
    ///     asOf: today
    /// )
    /// ```
    public func optionAdjustedSpread(
        marketPrice: T,
        riskFreeRate: T,
        volatility: T,
        asOf: Date = Date(),
        steps: Int = 50
    ) throws -> T {
        guard isCalendarFaithful(asOf) else { throw calendarDomainError("valuation date", asOf) }
        guard !bond.cashFlowSchedule(asOf: asOf).isEmpty else { throw noCashFlowsRemainError(asOf) }
        guard marketPrice.isFinite, marketPrice > T.zero else {
            throw BusinessMathError.invalidInput(
                message: "The market price must be a positive finite number",
                value: "\(marketPrice)", expectedRange: "(0, ∞)")
        }
        guard steps >= 1 else {
            throw BusinessMathError.invalidInput(
                message: "The tree needs at least one step", value: "\(steps)", expectedRange: "1 or more")
        }
        let grid = treeGrid(asOf: asOf, steps: steps)
        if let callNow = grid.calls[0], marketPrice >= callNow {
            throw BusinessMathError.invalidInput(
                message: "The market price is at or above the price at which the bond can be called now, so no spread is determined",
                value: "\(marketPrice)", expectedRange: "below \(callNow)")
        }
        let priceAt: (T) -> T = { spread in
            let shortRate: T = riskFreeRate + spread
            return self.treeValue(shortRate: shortRate, volatility: volatility, asOf: asOf, steps: steps, withCalls: true)
        }
        let (low, high) = try bracketSpread(around: priceAt, marketPrice: marketPrice)
        return bisectSpread(low: low, high: high, priceAt: priceAt, marketPrice: marketPrice)
    }

    /// Calculate effective duration accounting for embedded call option
    ///
    /// ```
    /// Effective Duration = (P- - P+) / (2 × P₀ × Δy)
    /// ```
    ///
    /// with `P-` and `P+` the tree prices at the risk-free rate moved down and up by `shift`.
    ///
    /// - Parameters:
    ///   - riskFreeRate: Risk-free short rate
    ///   - spread: Credit spread
    ///   - volatility: The additive volatility of the short rate
    ///   - asOf: Valuation date
    ///   - shift: Rate shift for calculation (default: 0.01 = 100 bps)
    ///   - steps: Number of time steps in the tree (default: 50)
    /// - Returns: Effective duration in years. NaN after maturity (no price to weight by; see
    ///   ``BondLike``), for a `shift` that is not a positive finite number, and where
    ///   ``price(riskFreeRate:spread:volatility:asOf:steps:)`` is NaN. Until 2026-12-24 it was 0.0
    ///   after maturity.
    ///
    /// ## Example
    ///
    /// ```swift
    /// let today = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
    /// let maturity = Calendar.current.date(from: DateComponents(year: 2034, month: 1, day: 1)) ?? Date()
    /// let year3 = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date()
    ///
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.06,
    ///     maturityDate: maturity,
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: today
    /// )
    /// let callableBond = try CallableBond(
    ///     bond: bond,
    ///     callSchedule: [CallProvision(date: year3, callPrice: 1050.0)]
    /// )
    ///
    /// let effDuration = callableBond.effectiveDuration(
    ///     riskFreeRate: 0.03,
    ///     spread: 0.02,
    ///     volatility: 0.01,
    ///     asOf: today
    /// )
    /// ```
    public func effectiveDuration(
        riskFreeRate: T,
        spread: T,
        volatility: T,
        asOf: Date = Date(),
        shift: T = T(1) / T(100),  // 1% = 100 bps
        steps: Int = 50
    ) -> T {
        guard shift.isFinite, shift > T.zero else { return T.nan }
        let p0: T = price(riskFreeRate: riskFreeRate, spread: spread, volatility: volatility, asOf: asOf, steps: steps)
        // Nothing left to pay (a price of exactly zero) has no duration; NaN stays NaN.
        guard !p0.isZero, !p0.isNaN else { return T.nan }
        let lowerRate: T = riskFreeRate - shift
        let higherRate: T = riskFreeRate + shift
        let pMinus: T = price(riskFreeRate: lowerRate, spread: spread, volatility: volatility, asOf: asOf, steps: steps)
        let pPlus: T = price(riskFreeRate: higherRate, spread: spread, volatility: volatility, asOf: asOf, steps: steps)
        let numerator: T = pMinus - pPlus
        let scaled: T = T(2) * p0
        let denominator: T = scaled * shift
        return numerator / denominator // fp-safety:disable — p0 is checked non-zero above and shift positive
    }

    // MARK: - The tree

    /// The grid a tree of `steps` steps lays over the bond's remaining life: the step length, each
    /// remaining flow at its step with its time past that step, and the lowest call price exercisable at
    /// each step. `delta` is zero when nothing remains.
    private func treeGrid(asOf: Date, steps: Int) -> (delta: T, flows: [[(offset: T, amount: T)]], calls: [T?]) {
        let dayCount = bond.dayCount
        let horizon: T = dayCount.yearFraction(from: asOf, to: bond.maturityDate)
        var flows: [[(offset: T, amount: T)]] = Array(repeating: [], count: steps)
        var calls: [T?] = Array(repeating: nil, count: steps)
        guard horizon > T.zero else { return (T.zero, flows, calls) }
        let delta: T = horizon / T(steps)

        for flow in bond.cashFlowSchedule(asOf: asOf) {
            let tau: T = dayCount.yearFraction(from: asOf, to: flow.date)
            var step = 0
            while step + 1 < steps {
                let next: T = T(step + 1) * delta
                guard next < tau else { break }
                step += 1
            }
            let stepStart: T = T(step) * delta
            let offset: T = tau - stepStart
            flows[step].append((offset: offset, amount: flow.amount))
        }

        for provision in callSchedule {
            let tau: T = dayCount.yearFraction(from: asOf, to: provision.date)
            guard tau >= T.zero, tau < horizon else { continue }
            var step = 0
            while step < steps {
                let stepStart: T = T(step) * delta
                let nextStart: T = T(step + 1) * delta
                let sinceStep: T = tau - stepStart
                let untilNext: T = nextStart - tau
                guard sinceStep > untilNext else { break }
                step += 1
            }
            guard step < steps else { continue }
            let lowest: T = calls[step].map { Swift.min($0, provision.callPrice) } ?? provision.callPrice
            calls[step] = lowest
        }
        return (delta, flows, calls)
    }

    /// The tree's value at the valuation date, which the caller has screened.
    private func treeValue(shortRate: T, volatility: T, asOf: Date, steps: Int, withCalls: Bool) -> T {
        guard steps >= 1 else { return T.nan }
        let grid = treeGrid(asOf: asOf, steps: steps)
        // Nothing left to pay: the value of no flows.
        guard grid.delta > T.zero else { return T.zero }
        let delta: T = grid.delta
        let rootDelta: T = T.sqrt(delta)
        let rateStep: T = volatility * rootDelta
        let half: T = T(1) / T(2)

        var values = Array(repeating: T.zero, count: steps + 1)
        for step in stride(from: steps - 1, through: 0, by: -1) {
            for node in 0...step {
                let moves: T = T(step - 2 * node)
                let rate: T = shortRate + rateStep * moves
                let stepExponent: T = -rate * delta
                let stepDiscount: T = T.exp(stepExponent)
                let mean: T = (values[node] + values[node + 1]) * half
                var value: T = stepDiscount * mean
                for flow in grid.flows[step] {
                    let flowExponent: T = -rate * flow.offset
                    let discounted: T = flow.amount * T.exp(flowExponent)
                    value += discounted
                }
                if withCalls, let callPrice = grid.calls[step] {
                    value = Swift.min(value, callPrice)
                }
                values[node] = value
            }
        }
        return values[0]
    }

    // MARK: - Solving for the spread

    /// Two spreads whose prices lie either side of the market price, found by widening a step of
    /// 0.01 from zero, doubling it each time.
    private func bracketSpread(around priceAt: (T) -> T, marketPrice: T) throws -> (T, T) {
        var width: T = T(1) / T(100)
        let atZero: T = priceAt(T.zero)
        guard !atZero.isNaN else {
            throw OptimizationError.failedToConverge(message: "OAS: the tree price at a spread of zero is not a number")
        }
        var near: T = T.zero
        let rising: Bool = atZero > marketPrice
        for _ in 0..<200 {
            let far: T = rising ? near + width : near - width
            let farPrice: T = priceAt(far)
            guard !farPrice.isNaN else { break }
            let crossed: Bool = rising ? farPrice <= marketPrice : farPrice > marketPrice
            if crossed { return rising ? (near, far) : (far, near) }
            near = far
            width = width * T(2)
        }
        throw OptimizationError.failedToConverge(message: "OAS: no spread brackets the market price")
    }

    /// Bisects `[low, high]`, where the price at `low` is above the market price and at `high` is not,
    /// until the two are adjacent; returns the one whose price is nearer.
    private func bisectSpread(low: T, high: T, priceAt: (T) -> T, marketPrice: T) -> T {
        var low: T = low
        var high: T = high
        let half: T = T(1) / T(2)
        for _ in 0..<4_096 {
            let gap: T = high - low
            let middle: T = low + gap * half
            guard middle != low, middle != high else { break }
            if priceAt(middle) > marketPrice { low = middle } else { high = middle }
        }
        let lowMiss: T = abs(priceAt(low) - marketPrice)
        let highMiss: T = abs(priceAt(high) - marketPrice)
        return lowMiss <= highMiss ? low : high
    }
}
