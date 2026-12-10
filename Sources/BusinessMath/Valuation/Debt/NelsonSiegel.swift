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

/// Calibration is in `Double`: the minimiser (`MultivariateLBFGS`) carries a gradient tolerance, a memory size and
/// line-search constants written for `Double`, and its accuracy in another type is unmeasured. The curve, its bond pricing
/// and the pricing error are generic; a `RealDecimal128` curve is priced as it is, and takes the parameters of a `Double` fit.
extension NelsonSiegelYieldCurve where T == Double {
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
		to bonds: [BondMarketData<Double>],
		fixedLambda: Double = 2.5,
		initialGuess: NelsonSiegelParameters<Double>? = nil,
		maxIterations: Int = 200,
		tolerance: Double = 1e-6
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

		// Create objective function: minimize sum of squared pricing errors
		// We optimize over (β₀, β₁, β₂) with λ fixed
		let objective: @Sendable (VectorN<Double>) -> Double = { params in
			let beta0 = params[0]
			let beta1 = params[1]
			let beta2 = params[2]

			let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(
				beta0: beta0,
				beta1: beta1,
				beta2: beta2,
				lambda: fixedLambda
			))

			return curve.sumSquaredErrors(bonds: bonds)
		}

		// Set up L-BFGS optimizer
		let optimizer = MultivariateLBFGS<VectorN<Double>>(
			memorySize: 10,
			maxIterations: maxIterations,
			tolerance: tolerance,
			useLineSearch: true,
			recordHistory: false
		)

		// Initial guess as vector
		let x0 = VectorN([initial.beta0, initial.beta1, initial.beta2])

		// Run optimization
		let result = try optimizer.minimizeLBFGS(function: objective, initialGuess: x0)

		// Extract optimized parameters
		let optimizedParams = NelsonSiegelParameters(
			beta0: result.solution[0],
			beta1: result.solution[1],
			beta2: result.solution[2],
			lambda: fixedLambda
		)

		return NelsonSiegelYieldCurve(parameters: optimizedParams)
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
		bonds: [BondMarketData<Double>],
		lambda: Double
	) -> NelsonSiegelParameters<Double> {
		// Approximate yields from bond prices
		let approxYields = bonds.map { bond -> Double in
			// Simple yield approximation: (FV - Price) / Price / Maturity + Coupon
			let yieldEst = (bond.faceValue - bond.marketPrice) / bond.marketPrice / bond.maturity + bond.couponRate // fp-safety:disable — marketPrice and maturity > 0 for valid bonds
			return min(max(yieldEst, 0.01), 0.20)  // Clamp to [1%, 20%]
		}

		// β₀: Average yield (long-term level)
		let avgYield = approxYields.reduce(0, +) / Double(approxYields.count) // fp-safety:disable — bonds array nonempty (caller provides)
		let beta0 = min(max(avgYield, 0.03), 0.10)

		// β₁: Slope (short rate - long rate)
		// Approximate as difference between shortest and longest
		if let shortYield = approxYields.first, let longYield = approxYields.last {
			let slope = shortYield - longYield
			let beta1 = min(max(slope, -0.03), 0.03)

			// β₂: Small curvature
			let beta2 = 0.005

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

	/// Number of optimization iterations
	public let iterations: Int

	/// Whether optimization converged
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

extension NelsonSiegelYieldCurve where T == Double {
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
		to bonds: [BondMarketData<Double>],
		fixedLambda: Double = 2.5,
		initialGuess: NelsonSiegelParameters<Double>? = nil,
		maxIterations: Int = 200,
		tolerance: Double = 1e-6
	) throws -> NelsonSiegelCalibrationResult<Double> {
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

		let objective: @Sendable (VectorN<Double>) -> Double = { params in
			let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(
				beta0: params[0],
				beta1: params[1],
				beta2: params[2],
				lambda: fixedLambda
			))
			return curve.sumSquaredErrors(bonds: bonds)
		}

		let optimizer = MultivariateLBFGS<VectorN<Double>>(
			memorySize: 10,
			maxIterations: maxIterations,
			tolerance: tolerance,
			useLineSearch: true,
			recordHistory: true
		)

		let x0 = VectorN([initial.beta0, initial.beta1, initial.beta2])
		let result = try optimizer.minimizeLBFGS(function: objective, initialGuess: x0)

		let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(
			beta0: result.solution[0],
			beta1: result.solution[1],
			beta2: result.solution[2],
			lambda: fixedLambda
		))

		return NelsonSiegelCalibrationResult(
			curve: curve,
			bonds: bonds,
			iterations: result.iterations,
			converged: result.converged
		)
	}
}
