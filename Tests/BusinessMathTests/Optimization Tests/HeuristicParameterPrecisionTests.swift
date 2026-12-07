import Testing
import Numerics
@testable import BusinessMath

/// Settings smaller than a millionth must reach the optimizer unchanged.
///
/// The heuristics used to convert each `Double` setting to the scalar type through
/// `Int(x * 1_000_000) / 1_000_000`, which truncates to a multiple of 1e-6. A tolerance of
/// 1e-8 (the documented example) or 1e-10 (the `highPrecision` preset) became zero, so the
/// simplex-size test could never pass; an initial simplex or perturbation scale below 1e-6
/// became zero, so the search could not move at all.
@Suite("Heuristic optimizer settings below 1e-6")
struct HeuristicParameterPrecisionTests {

	/// A steep bowl: its value falls fast enough that the 50-iteration stall rule
	/// (improvement below 1e-6) does not stop the run before the simplex is 5e-7 wide.
	/// Measured: it stops on the stall rule at about 2.6e-8, so a tolerance of 1e-8 is
	/// still decided by that rule rather than by the tolerance.
	private static let steepBowl: @Sendable (Vector2D<Double>) -> Double = { point in
		let dx = point.x - 1.0
		let dy = point.y + 2.0
		let squared = dx * dx + dy * dy
		return 1e12 * squared
	}

	@Test("Nelder-Mead stops on a simplex tolerance below 1e-6")
	func nelderMeadHonoursSmallTolerance() {
		let optimizer = NelderMead<Vector2D<Double>>(
			config: NelderMeadConfig(initialSimplexSize: 0.5, tolerance: 5e-7, maxIterations: 5_000))
		let result = optimizer.optimizeDetailed(objective: Self.steepBowl, initialGuess: Vector2D(x: 0.0, y: 0.0))
		#expect(result.convergenceReason.hasPrefix("Simplex size below tolerance"),
				"stopped because: \(result.convergenceReason)")
		let ceiling: Double = 5e-7
		#expect(result.finalSimplexSize < ceiling, "final simplex \(result.finalSimplexSize)")
	}

	@Test("Nelder-Mead moves from an initial simplex smaller than 1e-6")
	func nelderMeadMovesFromTinySimplex() throws {
		let start = Vector2D(x: 0.0, y: 0.0)
		let optimizer = NelderMead<Vector2D<Double>>(
			config: NelderMeadConfig(initialSimplexSize: 5e-7, tolerance: 1e-12, maxIterations: 200))
		let result = try optimizer.minimize(Self.steepBowl, from: start)
		// A degenerate simplex (every vertex at the start) can never improve on the start.
		let startValue: Double = Self.steepBowl(start)
		let improved: Double = startValue - result.value
		let meaningful: Double = startValue * 1e-6
		#expect(improved > meaningful, "value \(result.value) against start \(startValue)")
	}

	@Test("Simulated annealing moves with a perturbation scale below 1e-6")
	func annealingMovesWithTinyScale() throws {
		let start = Vector2D(x: 0.5, y: 0.5)
		let annealer = SimulatedAnnealing<Vector2D<Double>>(
			config: SimulatedAnnealingConfig(maxIterations: 400, perturbationScale: 1e-7, seed: 20_261_207),
			searchSpace: [(lower: -1.0, upper: 1.0), (lower: -1.0, upper: 1.0)])
		let result = try annealer.minimize({ point in
			let dx = point.x - 0.6
			let dy = point.y - 0.6
			return dx * dx + dy * dy
		}, from: start)
		let dx: Double = result.solution.x - start.x
		let dy: Double = result.solution.y - start.y
		let moved: Double = (dx * dx + dy * dy).squareRoot()
		// Each step is about 2e-7 (scale × range); a few hundred accepted steps move
		// well beyond 1e-9. Truncation made every step exactly zero.
		let floor: Double = 1e-9
		#expect(moved > floor, "moved \(moved)")
	}
}
