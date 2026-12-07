//
//  NelderMeadTypes.swift
//  BusinessMath
//
//  Created on December 30, 2025.
//

import Foundation
import Numerics

// MARK: - Nelder-Mead Configuration

/// Configuration for Nelder-Mead simplex optimization.
///
/// The Nelder-Mead method is a derivative-free optimization algorithm that maintains a simplex
/// (n+1 vertices in n dimensions) and iteratively transforms it to find the minimum.
///
/// ## Usage Example
///
/// ```swift
/// // Default configuration
/// let config = NelderMeadConfig.default
///
/// // High precision configuration
/// let preciseConfig = NelderMeadConfig.highPrecision
///
/// // Custom configuration
/// let customConfig = NelderMeadConfig(
///     reflectionCoefficient: 1.0,
///     expansionCoefficient: 2.0,
///     contractionCoefficient: 0.5,
///     shrinkCoefficient: 0.5,
///     tolerance: 1e-8,
///     maxIterations: 1000
/// )
/// ```
///
/// ## Simplex Operations
///
/// - **Reflection** (α = 1.0): Reflect worst point through centroid
/// - **Expansion** (γ = 2.0): Extend reflection if promising
/// - **Contraction** (ρ = 0.5): Contract toward better point
/// - **Shrink** (σ = 0.5): Shrink entire simplex toward best
public struct NelderMeadConfig: Sendable {

    /// Reflection coefficient (typical: 1.0)
    public let reflectionCoefficient: Double

    /// Expansion coefficient (typical: 2.0)
    public let expansionCoefficient: Double

    /// Contraction coefficient (typical: 0.5)
    public let contractionCoefficient: Double

    /// Shrink coefficient (typical: 0.5)
    public let shrinkCoefficient: Double

    /// Initial simplex size relative to starting point
    public let initialSimplexSize: Double

    /// Convergence tolerance for simplex size
    public let tolerance: Double

    /// Maximum number of iterations
    public let maxIterations: Int

    /// The **starting** weight for the augmented-Lagrangian outer loop, and no longer what
    /// decides whether the answer is feasible.
    ///
    /// It used to be exactly that: constrained solves minimised
    /// `objective(x) + weight · Σ violation(x)²` once, and how far outside the feasible region the
    /// answer settled came down to how this compared with the objective's magnitude. A penalty of
    /// 100 against an objective measured in millions left a 91% constraint violation, and nothing
    /// in the result said so.
    ///
    /// Feasibility is now a guarantee rather than a setting — see ``TerminationReason/infeasible``
    /// — so this conditions the search and not the outcome. A smaller starting weight gives a
    /// gentler first subproblem, which is the better-conditioned place to begin on a badly scaled
    /// objective; the loop raises it only when the multipliers are closing the gap too slowly.
    /// Measured across 0.001 to 1e12 on a well-behaved problem, every value returned the same point
    /// in the same number of iterations.
    ///
    /// A non-positive or non-finite value falls back to the default rather than being honoured.
    public let constraintPenaltyWeight: Double

    /// Create a Nelder-Mead configuration.
    ///
    /// - Parameters:
    ///   - reflectionCoefficient: Reflection factor (default: 1.0)
    ///   - expansionCoefficient: Expansion factor (default: 2.0)
    ///   - contractionCoefficient: Contraction factor (default: 0.5)
    ///   - shrinkCoefficient: Shrink factor (default: 0.5)
    ///   - initialSimplexSize: Initial simplex size (default: 1.0)
    ///   - tolerance: Convergence tolerance (default: 1e-6)
    ///   - maxIterations: Maximum iterations (default: 500)
        ///   - constraintPenaltyWeight: Penalty weight for constrained solves (default: 100)
        public init(
        reflectionCoefficient: Double = 1.0,
        expansionCoefficient: Double = 2.0,
        contractionCoefficient: Double = 0.5,
        shrinkCoefficient: Double = 0.5,
        initialSimplexSize: Double = 1.0,
        tolerance: Double = 1e-6,
        maxIterations: Int = 500,
    	constraintPenaltyWeight: Double = 100
    ) {
        let penaltyFallback: Double = 100
        let penaltyIsUsable = constraintPenaltyWeight > 0 && constraintPenaltyWeight.isFinite
        self.constraintPenaltyWeight = penaltyIsUsable ? constraintPenaltyWeight : penaltyFallback
        self.reflectionCoefficient = usableParameter(reflectionCoefficient, fallback: 1.0)
        self.expansionCoefficient = usableParameter(expansionCoefficient, fallback: 2.0)
        self.contractionCoefficient = usableParameter(contractionCoefficient, fallback: 0.5)
        self.shrinkCoefficient = usableParameter(shrinkCoefficient, fallback: 0.5)
        self.initialSimplexSize = usableParameter(initialSimplexSize, fallback: 1.0)
        self.tolerance = usableParameter(tolerance, fallback: 1e-6)
        self.maxIterations = maxIterations
    }

    /// Default configuration suitable for most problems.
    ///
    /// ## Parameters
    ///
    /// - Reflection: 1.0
    /// - Expansion: 2.0
    /// - Contraction: 0.5
    /// - Shrink: 0.5
    /// - Initial simplex: 1.0
    /// - Tolerance: 1e-6
    /// - Max iterations: 500
    public static let `default` = NelderMeadConfig()

    /// High precision configuration for demanding problems.
    ///
    /// ## Parameters
    ///
    /// - Reflection: 1.0
    /// - Expansion: 2.0
    /// - Contraction: 0.5
    /// - Shrink: 0.5
    /// - Initial simplex: 0.5
    /// - Tolerance: 1e-10
    /// - Max iterations: 2000
    ///
    /// The tolerance bounds the simplex, not the answer's accuracy. Near a minimum the objective
    /// changes by about curvature × step², and `Double` cannot tell values apart closer than about
    /// `ε × |f|`, so position is only resolvable to about `√(ε × |f| / curvature)`. With a
    /// minimum near zero this preset lands within about 1e-10 on a unit bowl. With a minimum of
    /// 1e6 it still reaches the 1e-10 tolerance, but about 4e-6 from the true minimum.
    public static let highPrecision = NelderMeadConfig(
        initialSimplexSize: 0.5,
        tolerance: 1e-10,
        maxIterations: 2000
    )

    /// Fast configuration for quick exploration.
    ///
    /// ## Parameters
    ///
    /// - Reflection: 1.0
    /// - Expansion: 2.5
    /// - Contraction: 0.5
    /// - Shrink: 0.5
    /// - Initial simplex: 1.5
    /// - Tolerance: 1e-4
    /// - Max iterations: 200
    public static let fast = NelderMeadConfig(
        expansionCoefficient: 2.5,
        initialSimplexSize: 1.5,
        tolerance: 1e-4,
        maxIterations: 200
    )
}

// MARK: - Nelder-Mead Result

/// Result of Nelder-Mead simplex optimization.
///
/// Contains the best solution found, function value, and convergence information.
///
/// ## Usage Example
///
/// ```swift
/// let rosenbrock: @Sendable (VectorN<Double>) -> Double = { v in let a = 1.0 - v[0]; let b = v[1] - v[0] * v[0]; return a * a + 100.0 * b * b }
/// let optimizer = NelderMead<VectorN<Double>>(config: .default)
/// let guess = VectorN<Double>([-1.2, 1.0])
/// let result = optimizer.optimizeDetailed(objective: rosenbrock, initialGuess: guess)
///
/// print("Solution: \(result.solution)")
/// print("Value: \(result.value)")
/// print("Converged: \(result.converged)")
/// print("Reason: \(result.convergenceReason)")
/// print("Simplex size: \(result.finalSimplexSize)")
/// ```
public struct NelderMeadResult<V: VectorSpace> where V.Scalar: Real {

    /// Best solution found
    public let solution: V

    /// Objective function value at solution
    public let value: V.Scalar

    /// Number of iterations performed
    public let iterations: Int

    /// Number of objective function evaluations
    public let evaluations: Int

    /// Whether optimization converged
    public let converged: Bool

    /// Reason for convergence or termination
    public let convergenceReason: String

    /// Final simplex size at termination
    public let finalSimplexSize: V.Scalar

    /// Optional history of best value over iterations
    public let convergenceHistory: [V.Scalar]?

    /// Create a Nelder-Mead result.
    ///
    /// - Parameters:
    ///   - solution: Best solution found
    ///   - value: Objective value at solution
    ///   - iterations: Number of iterations
    ///   - evaluations: Number of evaluations
    ///   - converged: Convergence flag
    ///   - convergenceReason: Reason for stopping
    ///   - finalSimplexSize: Final simplex diameter
    ///   - convergenceHistory: Optional value history
    public init(
        solution: V,
        value: V.Scalar,
        iterations: Int,
        evaluations: Int,
        converged: Bool,
        convergenceReason: String,
        finalSimplexSize: V.Scalar,
        convergenceHistory: [V.Scalar]? = nil
    ) {
        self.solution = solution
        self.value = value
        self.iterations = iterations
        self.evaluations = evaluations
        self.converged = converged
        self.convergenceReason = convergenceReason
        self.finalSimplexSize = finalSimplexSize
        self.convergenceHistory = convergenceHistory
    }
}
