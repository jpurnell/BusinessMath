//
//  NelsonSiegel.swift
//  BusinessMath
//
//  Nelson-Siegel yield curve model for term structure of interest rates
//
//  Created by Justin Purnell on 2026-02-05.
//

import Foundation
import Numerics

// MARK: - Nelson-Siegel Parameters

/// Parameters for the Nelson-Siegel yield curve model
///
/// The Nelson-Siegel model represents the yield curve using four parameters:
/// ```
/// Y(τ) = β₀ + β₁·[(1-exp(-τ/λ))/(τ/λ)] + β₂·[(1-exp(-τ/λ))/(τ/λ) - exp(-τ/λ)]
/// ```
///
/// Where:
/// - **β₀** (level): Long-term rate (lim τ→∞ Y(τ))
/// - **β₁** (slope): Short-term component (determines Y(0) - Y(∞))
/// - **β₂** (curvature): Medium-term hump or trough
/// - **λ** (decay): Controls the decay rate and location of maximum curvature
public struct NelsonSiegelParameters<T: Real & Sendable>: Sendable {
	/// Long-term interest rate level
	public var beta0: T

	/// Short-term slope component
	public var beta1: T

	/// Medium-term curvature component
	public var beta2: T

	/// Decay parameter (controls shape flexibility)
	public var lambda: T

	/// Creates Nelson-Siegel parameters with specified values
	///
	/// - Parameters:
	///   - beta0: Level parameter (typically 0.03-0.08 for 3-8%)
	///   - beta1: Slope parameter (typically -0.03 to 0.03)
	///   - beta2: Curvature parameter (typically -0.03 to 0.03)
	///   - lambda: Decay parameter (typically 1.0-5.0, default: 2.5)
	public init(beta0: T, beta1: T, beta2: T, lambda: T = T(5) / T(2)) {
		self.beta0 = beta0
		self.beta1 = beta1
		self.beta2 = beta2
		self.lambda = lambda
	}

	/// Creates parameters with typical starting values for calibration
	public static func defaultInitial() -> NelsonSiegelParameters {
		NelsonSiegelParameters(beta0: T(5) / T(100), beta1: -T(1) / T(100), beta2: T(5) / T(1000), lambda: T(5) / T(2))
	}
}

// MARK: - Nelson-Siegel Yield Curve

/// Nelson-Siegel parametric yield curve model
///
/// The Nelson-Siegel model is a widely-used parametric model for fitting and forecasting
/// the term structure of interest rates. It was introduced by Nelson and Siegel (1987)
/// and is used by central banks and financial institutions worldwide.
///
/// ## Key Features
///
/// - **Parsimony**: Only 4 parameters describe entire yield curve
/// - **Flexibility**: Can capture level, slope, and curvature (humps/troughs)
/// - **Interpretability**: Parameters have economic meaning
/// - **Smoothness**: Produces smooth, realistic curves
///
/// ## Model Specification
///
/// ```
/// Y(τ) = β₀ + β₁·f₁(τ) + β₂·f₂(τ)
/// ```
///
/// Where:
/// - f₁(τ) = (1-exp(-τ/λ))/(τ/λ) → Short-term factor (1 at τ=0, decays to 0)
/// - f₂(τ) = f₁(τ) - exp(-τ/λ) → Medium-term factor (hump-shaped)
///
/// ## Usage Example
///
/// ```swift
/// // Calibrate to market bond prices
/// let bonds: [BondMarketData] = [
///     BondMarketData(maturity: 2.0, couponRate: 0.04, faceValue: 100.0, marketPrice: 99.0),
///     BondMarketData(maturity: 5.0, couponRate: 0.045, faceValue: 100.0, marketPrice: 100.5),
///     BondMarketData(maturity: 10.0, couponRate: 0.05, faceValue: 100.0, marketPrice: 102.5)
/// ]
/// let curve = try NelsonSiegelYieldCurve.calibrate(to: bonds)
///
/// // Get yields at any maturity
/// let yield5Y = curve.yield(maturity: 5.0)
/// let yield10Y = curve.yield(maturity: 10.0)
///
/// // Price a bond using the fitted curve
/// let bond = BondMarketData(maturity: 10.0, couponRate: 0.05, faceValue: 100.0, marketPrice: 102.5)
/// let price = curve.price(bond: bond)
/// ```
public struct NelsonSiegelYieldCurve<T: Real & Sendable>: Sendable {
	/// Model parameters
	public var parameters: NelsonSiegelParameters<T>

	/// Creates a Nelson-Siegel yield curve with specified parameters
	public init(parameters: NelsonSiegelParameters<T>) {
		self.parameters = parameters
	}

	// MARK: - Yield Calculation

	/// Calculate the yield for a given maturity
	///
	/// - Parameter maturity: Time to maturity in years
	/// - Returns: Continuously compounded yield (as decimal, e.g., 0.05 = 5%)
	public func yield(maturity: T) -> T {
		let tau = maturity
		let beta0 = parameters.beta0
		let beta1 = parameters.beta1
		let beta2 = parameters.beta2
		let lambda = parameters.lambda

		// A zero decay parameter has no curve; saying so is better than the infinities it used to produce.
		guard lambda != 0 else { return T.nan }
		let scaled: T = tau / lambda

		// Limit as tau → 0: Y(0) = β₀ + β₁ (f₁ → 1, f₂ → 0). The fixed threshold of `1e-6` that stood
		// here returned this limit for any maturity under it, an error of about `β₁ τ / 2λ` and no better
		// in a type with more digits; `expMinusOne` makes the formula below exact down to the smallest τ.
		guard scaled != 0 else { return beta0 + beta1 }

		// f₁(τ) = (1 − exp(−τ/λ)) / (τ/λ), as −expm1(−τ/λ)/(τ/λ): no cancellation for a small τ/λ.
		let expTerm: T = T.exp(-scaled)
		let factor1: T = -T.expMinusOne(-scaled) / scaled

		// f₂(τ) = f₁(τ) − exp(−τ/λ)
		let factor2: T = factor1 - expTerm

		// Y(τ) = β₀ + β₁·f₁(τ) + β₂·f₂(τ)
		let slope: T = beta1 * factor1
		let curvature: T = beta2 * factor2
		return beta0 + slope + curvature
	}

	/// Calculate yields for multiple maturities
	///
	/// - Parameter maturities: Array of maturities in years
	/// - Returns: Array of yields (same length as input)
	public func yields(maturities: [T]) -> [T] {
		maturities.map { yield(maturity: $0) }
	}

	// MARK: - Forward Rates

	/// Calculate the instantaneous forward rate at a given maturity
	///
	/// The forward rate f(τ) is the derivative of the yield curve:
	/// ```
	/// f(τ) = Y(τ) + τ·dY/dτ
	/// ```
	///
	/// - Parameter maturity: Time to maturity in years
	/// - Returns: Instantaneous forward rate
	public func forwardRate(maturity: T) -> T {
		let tau = maturity
		let beta1 = parameters.beta1
		let beta2 = parameters.beta2
		let lambda = parameters.lambda

		guard lambda != 0 else { return T.nan }
		let scaled: T = tau / lambda
		let expTerm: T = T.exp(-scaled)

		// f(τ) = β₀ + β₁·exp(−τ/λ) + β₂·(τ/λ)·exp(−τ/λ); at τ = 0 this is β₀ + β₁.
		let slope: T = beta1 * expTerm
		let hump: T = beta2 * scaled * expTerm
		return parameters.beta0 + slope + hump
	}
}

// MARK: - Bond Market Data

/// Market data for a bond used in yield curve calibration
public struct BondMarketData<T: Real & Sendable>: Sendable {
	/// Years to maturity
	public let maturity: T

	/// Annual coupon rate (as decimal, e.g., 0.05 = 5%)
	public let couponRate: T

	/// Face value (par value)
	public let faceValue: T

	/// Observed market price
	public let marketPrice: T

	/// Payment frequency (payments per year)
	public let frequency: Int

	/// Creates bond market data for Nelson-Siegel calibration.
	///
	/// The initialiser stores what it is given; nothing is rejected or repaired here, because
	/// every property is a public `let` a caller may legitimately read back. What decides
	/// whether the bond can take part in pricing or calibration is ``isSchedulable``, and both
	/// `NelsonSiegelYieldCurve.price(bond:)` and `NelsonSiegelYieldCurve.calibrate(to:)`
	/// consult it before the bond reaches a payment schedule.
	///
	/// - Parameters:
	///   - maturity: Time to maturity in years (e.g., 5.0 for 5-year bond). Must be finite and
	///     positive for the bond to be schedulable.
	///   - couponRate: Annual coupon rate as decimal (e.g., 0.05 for 5%)
	///   - faceValue: Par value of the bond (typically 100 or 1000)
	///   - marketPrice: Observed market price for the bond
	///   - frequency: Number of coupon payments per year (default: 2 for semiannual). Must be
	///     at least 1 for the bond to be schedulable.
	public init(maturity: T, couponRate: T, faceValue: T, marketPrice: T, frequency: Int = 2) {
		self.maturity = maturity
		self.couponRate = couponRate
		self.faceValue = faceValue
		self.marketPrice = marketPrice
		self.frequency = frequency
	}

	/// The largest coupon schedule this type will build.
	///
	/// A termination bound, not a market one: `maturity * frequency` is both the argument of a
	/// trapping `Int(_:)` conversion and the trip count of the coupon loop in
	/// `NelsonSiegelYieldCurve.price(bond:)`, so screening only for a value `Int` accepts
	/// would replace a crash with a loop of 10¹⁸ discountings. A million coupon dates is two
	/// orders of magnitude past a 1,000-year monthly-pay bond.
	private static var maxCouponPayments: T { T(1_000_000) }

	/// Whether this bond can be placed on a coupon schedule at all.
	///
	/// `price(bond:)` converts `maturity * frequency` with `Int(_:)`, which **traps** — on a
	/// non-finite value and on anything outside `Int`'s range alike. Because the same bond is
	/// priced inside the calibration objective, one unschedulable bond does not spoil one
	/// price: it takes down the process in the middle of fitting a whole curve. That blast
	/// radius is why the test lives on the data rather than at the conversion.
	///
	/// The two divisions by `periodsPerYear` in `price(bond:)` carry
	/// `fp-safety:disable — frequency >= 1 by BondMarketData init` justifications. That claim
	/// was not true of any code: the initialiser checked nothing. It is this property, and the
	/// guards that consult it, that make it true.
	///
	/// - Returns: `true` when `maturity` is finite and positive, `frequency` is at least one,
	///   and the implied number of coupon dates is representable.
	public var isSchedulable: Bool {
		guard maturity.isFinite, maturity > 0, frequency >= 1 else { return false }
		let payments = maturity * T(frequency)
		return payments.isFinite && payments <= Self.maxCouponPayments
	}
}

// Codable only where the number type is: a stored `T` is encoded as itself.
extension NelsonSiegelParameters: Codable where T: Codable {}
extension NelsonSiegelYieldCurve: Codable where T: Codable {}
extension BondMarketData: Codable where T: Codable {}


extension NelsonSiegelYieldCurve {
	/// Bond pricing using the Nelson-Siegel yield curve
	///
	/// Prices a bond by discounting cash flows using yields from the curve.
	/// Uses continuous compounding: PV = CF · exp(-y·t)
	///
	/// - Parameter bond: Bond market data
	/// - Returns: Theoretical price based on the yield curve, or `nan` when the bond cannot be
	///   placed on a coupon schedule — see ``BondMarketData/isSchedulable``.
	public func price(bond: BondMarketData<T>) -> T {
		// Without this the next line traps and the process dies: `Int(_:)` refuses a
		// non-finite product and an out-of-range one. A price is a number a caller charts and
		// sums, so there is no safe substitute to hand back — zero would be "this bond is
		// worthless" and the face value would be "it is priced at par". Contract §3.1.
		guard bond.isSchedulable else { return T.nan }

		let periodsPerYear: T = T(bond.frequency)
		let periods: T = bond.maturity * periodsPerYear
		// `isSchedulable` bounds the product, so the conversion cannot fail; `nan` if it somehow does.
		guard let totalPeriods = truncatedInteger(of: periods) else { return T.nan }
		let faceCoupon: T = bond.faceValue * bond.couponRate
		let couponPayment: T = faceCoupon / periodsPerYear // `frequency >= 1`, checked by `isSchedulable`

		var price: T = 0

		// Present value of coupons
		for t in 1...max(1, totalPeriods) {
			let timeToPayment: T = T(t) / periodsPerYear
			let yieldRate: T = yield(maturity: timeToPayment)
			let exponent: T = -yieldRate * timeToPayment
			let discountFactor: T = T.exp(exponent)
			price += couponPayment * discountFactor
		}

		// Present value of face value
		let finalYield: T = yield(maturity: bond.maturity)
		let finalExponent: T = -finalYield * bond.maturity
		price += bond.faceValue * T.exp(finalExponent)

		return price
	}

	/// Calculate sum of squared pricing errors across all bonds
	///
	/// This is the objective function for calibration:
	/// ```
	/// SSE = Σ(P_market - P_model)²
	/// ```
	///
	/// - Parameter bonds: Array of bond market data
	/// - Returns: Sum of squared errors
	public func sumSquaredErrors(bonds: [BondMarketData<T>]) -> T {
		bonds.reduce(T(0)) { sum, bond in
			let modelPrice = price(bond: bond)
			let error = bond.marketPrice - modelPrice
			return sum + error * error
		}
	}
}

// MARK: - Calibration

/// Calibration is generic over `Codable` number types. For `Double` an L-BFGS stage runs first (its gradient tolerance, memory size
/// and line-search constants were written for `Double`) and a Levenberg-Marquardt refinement finishes the fit; for any other type
/// (`RealDecimal128`) the refinement runs alone, from the heuristic initial guess. See `fit`.
extension NelsonSiegelYieldCurve where T: Codable {
	/// Calibrate Nelson-Siegel parameters to fit bond market prices
	///
	/// Uses L-BFGS optimization to minimize sum of squared pricing errors.
	/// The optimization finds β₀, β₁, β₂ that best fit observed bond prices,
	/// while keeping λ fixed.
	///
	/// - Parameters:
	///   - bonds: Array of bond market observations
	///   - fixedLambda: Decay parameter (fixed during optimization, default: 2.5)
	///   - initialGuess: Starting parameter values (if nil, uses defaults)
	///   - maxIterations: Maximum optimization iterations
	///   - tolerance: Convergence tolerance
	///
	/// - Returns: Calibrated yield curve
	/// - Throws: ``BusinessMathError/dataQuality(message:context:)`` when any bond cannot be
	///   placed on a coupon schedule (see ``BondMarketData/isSchedulable``), or
	///   `OptimizationError` if the fit itself fails.
	///
	/// ## Example
	/// ```swift
	/// let marketPrice = TimeSeries(periods: Period.documentationQuarters, values: [45, 47, 49, 51])
	/// let treasuries = [
	///     BondMarketData<Double>(maturity: 1, couponRate: 0.05, faceValue: 100, marketPrice: 98.8),
	///     BondMarketData<Double>(maturity: 5, couponRate: 0.06, faceValue: 100, marketPrice: 96.5),
	///     BondMarketData<Double>(maturity: 10, couponRate: 0.062, faceValue: 100, marketPrice: 95.2)
	/// ]
	///
	/// let curve = try NelsonSiegelYieldCurve.calibrate(to: treasuries)
	/// print("Calibrated β₀: \(curve.parameters.beta0)")
	/// ```
	public static func calibrate(
		to bonds: [BondMarketData<T>],
		fixedLambda: T = T(5) / T(2),
		initialGuess: NelsonSiegelParameters<T>? = nil,
		maxIterations: Int = 200,
		tolerance: T = T(1) / T(1_000_000)
	) throws -> NelsonSiegelYieldCurve {
		// A bond that cannot be sized should not enter the calibration set at all. Every bond
		// here is priced once per objective evaluation, so one unschedulable bond is not a
		// wrong price among many — it is a trap in the inner loop of the fit, and the whole
		// curve dies with it. This function already throws, so the caller learns which bonds
		// were at fault instead of losing the process. Contract §3.2.
		let unschedulable = bonds.filter { !$0.isSchedulable }
		guard unschedulable.isEmpty else {
			throw BusinessMathError.dataQuality(
				message: "Nelson-Siegel calibration requires every bond to have a finite, positive maturity and a payment frequency of at least 1",
				context: ["invalid_count": "\(unschedulable.count)", "bond_count": "\(bonds.count)"]
			)
		}

		// Get initial parameter guess
		let initial = initialGuess ?? estimateInitialParameters(bonds: bonds, lambda: fixedLambda)

		let fitted = try fit(bonds: bonds, lambda: fixedLambda, initial: initial, maxIterations: maxIterations, tolerance: tolerance, recordHistory: false)
		let optimizedParams = NelsonSiegelParameters(
			beta0: fitted.beta0,
			beta1: fitted.beta1,
			beta2: fitted.beta2,
			lambda: fixedLambda
		)

		return NelsonSiegelYieldCurve(parameters: optimizedParams)
	}

	/// The fit both entry points share: an L-BFGS stage where it was written and measured (`Double`), then a Levenberg-Marquardt
	/// refinement with the analytic Jacobian, which is the stage that carries the answer to the digits the type holds.
	///
	/// L-BFGS stops at a gradient tolerance (1e-6 by default) and recovers the generating parameters of exactly generated prices to
	/// about 8e-10 in `Double`. In `RealDecimal128` the same stage took more than ten minutes for one eight-bond fit without finishing
	/// (its gradient is a finite difference and every objective evaluation prices every coupon in decimal), so it is run only
	/// for `Double`; for any other type the refinement starts from the heuristic initial guess. The price is `exp` of a linear
	/// function of the three betas, and its derivative with respect to each is the discounted cash flows weighted by `-t * loading`,
	/// so the Gauss-Newton step is three-by-three.
	private static func fit(
		bonds: [BondMarketData<T>],
		lambda: T,
		initial: NelsonSiegelParameters<T>,
		maxIterations: Int,
		tolerance: T,
		recordHistory: Bool
	) throws -> (beta0: T, beta1: T, beta2: T, iterations: Int, converged: Bool) {
		var theta: [T] = [initial.beta0, initial.beta1, initial.beta2]
		var iterations = 0
		if T.self == Double.self {
			let objective: @Sendable (VectorN<T>) -> T = { params in
				let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(beta0: params[0], beta1: params[1], beta2: params[2], lambda: lambda))
				return curve.sumSquaredErrors(bonds: bonds)
			}
			let optimizer = MultivariateLBFGS<VectorN<T>>(memorySize: 10, maxIterations: maxIterations, tolerance: tolerance, useLineSearch: true, recordHistory: recordHistory)
			let result = try optimizer.minimizeLBFGS(function: objective, initialGuess: VectorN(theta))
			theta = [result.solution[0], result.solution[1], result.solution[2]]
			iterations = result.iterations
		}
		// The refinement carries the answer, so its verdict is the fit's: the L-BFGS stage only chooses where it starts, and
		// can end short of its gradient tolerance (it did on x86_64 macOS, where it stalled) while the refinement converges.
		// The iterations are both stages' together.
		let refined = refine(bonds: bonds, lambda: lambda, start: theta, maxIterations: 100)
		theta = refined.theta
		iterations += refined.iterations
		return (theta[0], theta[1], theta[2], iterations, refined.converged)
	}

	/// Gauss-Newton with a Levenberg-Marquardt fallback on the sum of squared pricing errors, converged when the Gauss-Newton
	/// step is below 16 units in the last place of the parameters.
	///
	/// The sum is formed from prices near 100, so its rounding is about 1e-15 and it cannot rank points nearer the minimum than
	/// that: for the four bonds of `NelsonSiegelTests` "Realistic calibration" a point whose `beta2` is 1.25e-7 (relative) from
	/// the minimiser has a computed sum *below* the minimiser's. Two rules follow from that.
	///
	/// - **Convergence is the Gauss-Newton step, not the step taken.** The test used to be the size of the step just accepted.
	///   Near the minimum the Gauss-Newton step was rejected by the rounding of the sum, the damping grew until the step was a
	///   sliver, the rounding let a sliver through, and the fit reported convergence where it stood: from 1,203 starts within
	///   2e-7 of that minimiser, 479 ended more than 1e-12 (relative) from it, up to 3e-8, every one "converged"
	///   (`NelsonSiegelRefinementTests`).
	/// - **A Gauss-Newton step the sum cannot judge is judged by the step after it.** It is taken if it lowers the computed sum,
	///   or if the Gauss-Newton step from where it lands is at most half as large: that contraction is what Gauss-Newton shows
	///   inside its basin, and the rounding of the sum does not reach it. Otherwise the damped steps of Levenberg-Marquardt are
	///   tried as before, each taken only if it lowers the sum; when none does, the fit stops and says it did not converge.
	static func refine(bonds: [BondMarketData<T>], lambda: T, start: [T], maxIterations: Int) -> (theta: [T], iterations: Int, converged: Bool) {
		func curve(_ theta: [T]) -> NelsonSiegelYieldCurve<T> {
			NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(beta0: theta[0], beta1: theta[1], beta2: theta[2], lambda: lambda))
		}
		func moved(_ theta: [T], by step: [T]) -> [T] {
			[theta[0] + step[0], theta[1] + step[1], theta[2] + step[2]]
		}
		var theta: [T] = start
		var current: T = curve(theta).sumSquaredErrors(bonds: bonds)
		guard current.isFinite else { return (theta, 0, false) }
		var damping: T = T(1) / T(1_000_000)
		var iterations = 0
		while iterations < maxIterations {
			iterations += 1
			if current == 0 { return (theta, iterations, true) }
			let (gram, gradient) = normalEquations(bonds: bonds, curve: curve(theta))
			if let newton = solveThree(gram, gradient) {
				let size: T = largestMagnitude(newton)
				// Below the floor the step is the correction the rounding still lets Gauss-Newton see; it is taken, not dropped.
				if size <= convergenceFloor(theta) { return (moved(theta, by: newton), iterations, true) }
				let trial: [T] = moved(theta, by: newton)
				let error: T = curve(trial).sumSquaredErrors(bonds: bonds)
				if error.isFinite {
					var take: Bool = error <= current
					if !take {
						let (nextGram, nextGradient) = normalEquations(bonds: bonds, curve: curve(trial))
						if let next = solveThree(nextGram, nextGradient) {
							let half: T = size / 2
							take = largestMagnitude(next) <= half
						}
					}
					if take {
						theta = trial
						current = error
						continue
					}
				}
			}
			var accepted = false
			for _ in 0..<40 {
				var system = gram
				for diagonal in 0..<3 { system[diagonal][diagonal] += damping * (gram[diagonal][diagonal] + T.leastNormalMagnitude) }
				guard let candidate = solveThree(system, gradient) else { damping = damping * 10; continue }
				let trial: [T] = moved(theta, by: candidate)
				let error: T = curve(trial).sumSquaredErrors(bonds: bonds)
				if error.isFinite, error <= current {
					theta = trial
					current = error
					damping = Swift.max(damping / 10, T(1) / T(1_000_000_000_000))
					accepted = true
					break
				}
				damping = damping * 10
			}
			guard accepted else { return (theta, iterations, false) }
		}
		return (theta, iterations, false)
	}

	/// The Gauss-Newton normal equations `JᵀJ δ = Jᵀ r` at `curve`, with `r = market - model` and `J = d model / d beta`.
	private static func normalEquations(bonds: [BondMarketData<T>], curve: NelsonSiegelYieldCurve<T>) -> (gram: [[T]], gradient: [T]) {
		var gram: [[T]] = Array(repeating: Array(repeating: T(0), count: 3), count: 3)
		var gradient: [T] = [T(0), T(0), T(0)]
		for bond in bonds {
			let (value, slopes) = priceAndSlopes(bond: bond, curve: curve)
			let residual: T = bond.marketPrice - value
			for row in 0..<3 {
				gradient[row] += slopes[row] * residual
				for column in 0..<3 { gram[row][column] += slopes[row] * slopes[column] }
			}
		}
		return (gram, gradient)
	}

	/// The largest magnitude among `values`.
	private static func largestMagnitude(_ values: [T]) -> T {
		values.reduce(T(0)) { Swift.max($0, abs($1)) }
	}

	/// 16 units in the last place of the largest parameter, or of 1 when every parameter is smaller.
	private static func convergenceFloor(_ theta: [T]) -> T {
		let scale: T = Swift.max(T(1), largestMagnitude(theta))
		return 16 * T.ulpOfOne * scale
	}

	/// The model price of `bond` and its derivative with respect to each of the three betas.
	private static func priceAndSlopes(bond: BondMarketData<T>, curve: NelsonSiegelYieldCurve<T>) -> (T, [T]) {
		let lambda: T = curve.parameters.lambda
		func loadings(_ maturity: T) -> [T] {
			let unit: (T, T, T) -> T = { b0, b1, b2 in
				NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(beta0: b0, beta1: b1, beta2: b2, lambda: lambda)).yield(maturity: maturity)
			}
			return [unit(1, 0, 0), unit(0, 1, 0), unit(0, 0, 1)]
		}
		guard bond.isSchedulable, let totalPeriods = truncatedInteger(of: bond.maturity * T(bond.frequency)) else { return (T.nan, [T.nan, T.nan, T.nan]) }
		let periodsPerYear: T = T(bond.frequency)
		let coupon: T = bond.faceValue * bond.couponRate / periodsPerYear
		var value: T = 0
		var slopes: [T] = [T(0), T(0), T(0)]
		func add(_ cashFlow: T, at maturity: T) {
			let discount: T = T.exp(-curve.yield(maturity: maturity) * maturity)
			let present: T = cashFlow * discount
			value += present
			let weights = loadings(maturity)
			for k in 0..<3 { slopes[k] -= present * maturity * weights[k] }
		}
		for t in 1...Swift.max(1, totalPeriods) { add(coupon, at: T(t) / periodsPerYear) }
		add(bond.faceValue, at: bond.maturity)
		return (value, slopes)
	}

	/// Solves the three-by-three system `a x = b` by elimination with partial pivoting; `nil` where it is singular.
	private static func solveThree(_ a: [[T]], _ b: [T]) -> [T]? {
		var m: [[T]] = [a[0] + [b[0]], a[1] + [b[1]], a[2] + [b[2]]]
		for column in 0..<3 {
			var pivot = column
			for row in (column + 1)..<3 where abs(m[row][column]) > abs(m[pivot][column]) { pivot = row }
			guard abs(m[pivot][column]) > T.leastNormalMagnitude else { return nil }
			m.swapAt(column, pivot)
			for row in (column + 1)..<3 {
				let factor: T = m[row][column] / m[column][column]
				for k in column..<4 { m[row][k] -= factor * m[column][k] }
			}
		}
		var x: [T] = [T(0), T(0), T(0)]
		for row in stride(from: 2, through: 0, by: -1) {
			var sum: T = m[row][3]
			for k in (row + 1)..<3 { sum -= m[row][k] * x[k] }
			x[row] = sum / m[row][row]
		}
		return x
	}

	/// Estimate initial parameters from bond data
	///
	/// Uses simple heuristics to provide a reasonable starting point:
	/// - β₀: Average yield across all bonds (proxy for long-term rate)
	/// - β₁: Difference between short and long rates (slope)
	/// - β₂: Small curvature to allow hump fitting
	///
	/// - Parameters:
	///   - bonds: Bond market data
	///   - lambda: Fixed decay parameter
	/// - Returns: Initial parameter guess
	private static func estimateInitialParameters(
		bonds: [BondMarketData<T>],
		lambda: T
	) -> NelsonSiegelParameters<T> {
		// Approximate yields from bond prices
		let lowYield: T = T(1) / T(100)
		let highYield: T = T(1) / T(5)
		let approxYields = bonds.map { bond -> T in
			// Simple yield approximation: (FV - Price) / Price / Maturity + Coupon
			let yieldEst: T = (bond.faceValue - bond.marketPrice) / bond.marketPrice / bond.maturity + bond.couponRate // fp-safety:disable — marketPrice and maturity > 0 for valid bonds
			return Swift.min(Swift.max(yieldEst, lowYield), highYield)  // Clamp to [1%, 20%]
		}

		// β₀: Average yield (long-term level)
		let avgYield = approxYields.reduce(T(0), +) / T(approxYields.count) // fp-safety:disable — bonds array nonempty (caller provides)
		let beta0: T = Swift.min(Swift.max(avgYield, T(3) / T(100)), T(1) / T(10))

		// β₁: Slope (short rate - long rate)
		// Approximate as difference between shortest and longest
		if let shortYield = approxYields.first, let longYield = approxYields.last {
			let slope: T = shortYield - longYield
			let slopeBound: T = T(3) / T(100)
			let beta1: T = Swift.min(Swift.max(slope, -slopeBound), slopeBound)

			// β₂: Small curvature
			let beta2: T = T(5) / T(1000)

			return NelsonSiegelParameters(beta0: beta0, beta1: beta1, beta2: beta2, lambda: lambda)
		}

		// Fallback to defaults
		return NelsonSiegelParameters.defaultInitial()
	}
}

// MARK: - Calibration Result

/// Result of Nelson-Siegel calibration with diagnostics
public struct NelsonSiegelCalibrationResult<T: Real & Sendable>: Sendable {
	/// Calibrated yield curve
	public let curve: NelsonSiegelYieldCurve<T>

	/// Sum of squared pricing errors
	public let sumSquaredErrors: T

	/// Mean absolute pricing error
	public let meanAbsoluteError: T

	/// Root mean squared error
	public let rootMeanSquaredError: T

	/// Number of optimization iterations: the L-BFGS stage's (for `Double`) and the refinement's together.
	public let iterations: Int

	/// Whether the fit converged: the verdict of the refinement that produces the answer, which converges when its
	/// Gauss-Newton step is below 16 units in the last place of the parameters. Before 2026-12-24 a `Double` fit reported the
	/// L-BFGS stage's verdict instead, which said `false` on x86_64 macOS for a fit the refinement could finish.
	public let converged: Bool

	/// Individual bond pricing errors
	public let bondErrors: [(maturity: T, marketPrice: T, modelPrice: T, error: T)]

	/// Creates calibration result with error statistics.
	///
	/// Automatically computes pricing errors and fit statistics from the calibrated curve.
	///
	/// - Parameters:
	///   - curve: Calibrated Nelson-Siegel yield curve
	///   - bonds: Market bond data used for calibration
	///   - iterations: Number of optimization iterations performed
	///   - converged: Whether the optimization converged to a solution
	public init(
		curve: NelsonSiegelYieldCurve<T>,
		bonds: [BondMarketData<T>],
		iterations: Int,
		converged: Bool
	) {
		self.curve = curve
		self.iterations = iterations
		self.converged = converged

		// Calculate pricing errors
		var errors: [(T, T, T, T)] = []
		var sumSquaredErr: T = 0
		var sumAbsErr: T = 0

		for bond in bonds {
			let modelPrice: T = curve.price(bond: bond)
			let error: T = bond.marketPrice - modelPrice
			errors.append((bond.maturity, bond.marketPrice, modelPrice, error))
			sumSquaredErr += error * error
			sumAbsErr += abs(error)
		}

		self.sumSquaredErrors = sumSquaredErr
		// An empty list has no mean: `nan`, not a division by zero.
		let count: T = T(bonds.count)
		self.meanAbsoluteError = count > 0 ? sumAbsErr / count : T.nan
		self.rootMeanSquaredError = count > 0 ? (sumSquaredErr / count).squareRoot() : T.nan
		self.bondErrors = errors
	}
}

extension NelsonSiegelYieldCurve where T: Codable {
	/// Calibrate with detailed diagnostic results
	///
	/// Same as `calibrate(to:)` but returns comprehensive calibration diagnostics
	/// including pricing errors, convergence info, and fit statistics.
	///
	/// - Parameters:
	///   - bonds: Bond market data
	///   - fixedLambda: Decay parameter (default: 2.5)
	///   - initialGuess: Starting parameters (optional)
	///   - maxIterations: Maximum iterations
	///   - tolerance: Convergence tolerance
	///
	/// - Returns: Detailed calibration result with diagnostics
	/// - Throws: ``BusinessMathError/dataQuality(message:context:)`` when any bond cannot be
	///   placed on a coupon schedule (see ``BondMarketData/isSchedulable``), or
	///   `OptimizationError` if the fit itself fails.
	public static func calibrateWithDiagnostics(
		to bonds: [BondMarketData<T>],
		fixedLambda: T = T(5) / T(2),
		initialGuess: NelsonSiegelParameters<T>? = nil,
		maxIterations: Int = 200,
		tolerance: T = T(1) / T(1_000_000)
	) throws -> NelsonSiegelCalibrationResult<T> {
		// The same screen as `calibrate(to:...)`, for the same reason: this is the second entry
		// point into the same objective, and a sibling that refused a bond while its twin
		// crashed on it would be the inconsistency this sweep exists to remove. Contract §3.2.
		let unschedulable = bonds.filter { !$0.isSchedulable }
		guard unschedulable.isEmpty else {
			throw BusinessMathError.dataQuality(
				message: "Nelson-Siegel calibration requires every bond to have a finite, positive maturity and a payment frequency of at least 1",
				context: ["invalid_count": "\(unschedulable.count)", "bond_count": "\(bonds.count)"]
			)
		}

		let initial = initialGuess ?? estimateInitialParameters(bonds: bonds, lambda: fixedLambda)

		let fitted = try fit(bonds: bonds, lambda: fixedLambda, initial: initial, maxIterations: maxIterations, tolerance: tolerance, recordHistory: true)
		let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(
			beta0: fitted.beta0,
			beta1: fitted.beta1,
			beta2: fitted.beta2,
			lambda: fixedLambda
		))

		return NelsonSiegelCalibrationResult(
			curve: curve,
			bonds: bonds,
			iterations: fitted.iterations,
			converged: fitted.converged
		)
	}
}
