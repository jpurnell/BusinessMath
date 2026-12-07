import Testing
import Numerics
@testable import BusinessMath

/// The heuristics' "no further improvement" exits must not depend on the objective's units.
///
/// Every decision these optimizers make compares objective values (simulated annealing also
/// divides a difference by the temperature), so multiplying the objective by a constant, and
/// the temperatures with it, leaves the search unchanged. A power-of-two factor makes the
/// multiplication exact, so the run must be bit-identical at every scale. The stall exits used
/// to compare improvement with an absolute 1e-6, which broke that: the same problem stated in
/// smaller units stopped sooner and in larger units ran on. Particle swarm's diversity exit had
/// the same defect in the coordinates, so the search space is scaled for that one.
@Suite("Heuristic stall exits are independent of units")
struct HeuristicStallScaleInvarianceTests {

	/// Exact powers of two: about 9.3e-10 and 1.05e6.
	private static let factors: [Double] = [0x1p-30, 0x1p20]

	private static let space: [(lower: Double, upper: Double)] = [(lower: -2.0, upper: 2.0), (lower: -2.0, upper: 2.0)]

	private static func bowl(_ point: VectorN<Double>) -> Double {
		let dx = point[0] - 0.3
		let dy = point[1] + 0.7
		return dx * dx + dy * dy
	}

	private static func scaled(_ point: VectorN<Double>, by factor: Double) -> VectorN<Double> {
		VectorN(point.toArray().map { $0 * factor })
	}

	private static func bits(_ point: VectorN<Double>) -> [UInt64] {
		point.toArray().map { $0.bitPattern }
	}

	private static func bits(_ point: Vector2D<Double>) -> [UInt64] {
		[point.x.bitPattern, point.y.bitPattern]
	}

	@Test("Nelder-Mead (highPrecision) stops at the same point in any units")
	func nelderMead() {
		let start = Vector2D(x: 0.137, y: 0.291)
		let unit: @Sendable (Vector2D<Double>) -> Double = { p in
			let dx = p.x - 1.0
			let dy = p.y + 2.0
			return dx * dx + dy * dy
		}
		let reference = NelderMead<Vector2D<Double>>(config: .highPrecision).optimizeDetailed(objective: unit, initialGuess: start)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let scaled: @Sendable (Vector2D<Double>) -> Double = { p in factor * unit(p) }
			let run = NelderMead<Vector2D<Double>>(config: .highPrecision).optimizeDetailed(objective: scaled, initialGuess: start)
			let runBits = Self.bits(run.solution)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.iterations == reference.iterations, "factor \(factor): \(run.convergenceReason)")
		}
	}

	@Test("Differential evolution stops at the same point in any units")
	func differentialEvolution() throws {
		let config = DifferentialEvolutionConfig(populationSize: 20, generations: 300, seed: 7_301)
		let reference = try DifferentialEvolution<VectorN<Double>>(config: config, searchSpace: Self.space)
			.optimizeDetailed(objective: Self.bowl)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let run = try DifferentialEvolution<VectorN<Double>>(config: config, searchSpace: Self.space)
				.optimizeDetailed(objective: { p in factor * Self.bowl(p) })
			let runBits = Self.bits(run.solution)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.generations == reference.generations, "factor \(factor): \(run.convergenceReason)")
		}
	}

	@Test("Particle swarm stops at the same point in any objective units")
	func particleSwarmObjectiveUnits() throws {
		let config = ParticleSwarmConfig(swarmSize: 20, maxIterations: 300, seed: 7_302)
		let reference = try ParticleSwarmOptimization<VectorN<Double>>(config: config, searchSpace: Self.space)
			.optimizeDetailed(objective: Self.bowl)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let run = try ParticleSwarmOptimization<VectorN<Double>>(config: config, searchSpace: Self.space)
				.optimizeDetailed(objective: { p in factor * Self.bowl(p) })
			let runBits = Self.bits(run.solution)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.iterations == reference.iterations, "factor \(factor): \(run.convergenceReason)")
		}
	}

	@Test("Particle swarm stops at the same point in any coordinate units")
	func particleSwarmCoordinateUnits() throws {
		let config = ParticleSwarmConfig(swarmSize: 20, maxIterations: 300, seed: 7_303)
		let reference = try ParticleSwarmOptimization<VectorN<Double>>(config: config, searchSpace: Self.space)
			.optimizeDetailed(objective: Self.bowl)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let space = Self.space.map { (lower: $0.lower * factor, upper: $0.upper * factor) }
			let inverse: Double = 1.0 / factor
			let run = try ParticleSwarmOptimization<VectorN<Double>>(config: config, searchSpace: space)
				.optimizeDetailed(objective: { p in Self.bowl(Self.scaled(p, by: inverse)) })
			let restored = Self.scaled(run.solution, by: inverse)
			let runBits = Self.bits(restored)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.iterations == reference.iterations, "factor \(factor): \(run.convergenceReason)")
		}
	}

	@Test("Genetic algorithm stops at the same point in any units")
	func geneticAlgorithm() throws {
		let config = GeneticAlgorithmConfig(populationSize: 30, generations: 200, seed: 7_304)
		let reference = try GeneticAlgorithm<VectorN<Double>>(config: config, searchSpace: Self.space)
			.optimizeDetailed(objective: Self.bowl)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let run = try GeneticAlgorithm<VectorN<Double>>(config: config, searchSpace: Self.space)
				.optimizeDetailed(objective: { p in factor * Self.bowl(p) })
			let runBits = Self.bits(run.solution)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.generations == reference.generations, "factor \(factor): \(run.convergenceReason)")
		}
	}

	@Test("Simulated annealing stops at the same point in any units")
	func simulatedAnnealing() {
		let start = VectorN([1.5, 1.5])
		let reference = SimulatedAnnealing<VectorN<Double>>(
			config: SimulatedAnnealingConfig(seed: 7_305), searchSpace: Self.space)
			.optimizeDetailed(objective: Self.bowl, initialSolution: start)
		let referenceBits = Self.bits(reference.solution)
		for factor in Self.factors {
			let initialT: Double = 100.0 * factor
			let finalT: Double = 0.001 * factor
			let config = SimulatedAnnealingConfig(initialTemperature: initialT, finalTemperature: finalT, seed: 7_305)
			let run = SimulatedAnnealing<VectorN<Double>>(config: config, searchSpace: Self.space)
				.optimizeDetailed(objective: { p in factor * Self.bowl(p) }, initialSolution: start)
			let runBits = Self.bits(run.solution)
			#expect(runBits == referenceBits, "factor \(factor): \(run.convergenceReason)")
			#expect(run.iterations == reference.iterations, "factor \(factor): \(run.convergenceReason)")
		}
	}
}
