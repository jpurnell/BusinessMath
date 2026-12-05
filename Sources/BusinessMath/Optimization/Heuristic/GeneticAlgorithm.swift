//
//  GeneticAlgorithm.swift
//  BusinessMath
//
//  Created by Justin Purnell on 12/26/25.
//

import Foundation
import Numerics

#if canImport(Metal)
import Metal
#endif

/// Genetic algorithm optimizer with automatic GPU acceleration.
///
/// Implements evolutionary optimization using genetic operators (selection, crossover, mutation).
/// **Transparently accelerates** population operations on GPU for large populations (≥ 1000 individuals).
///
/// ## Overview
///
/// Genetic algorithms solve optimization problems by mimicking natural evolution:
/// 1. **Initialization**: Create random population of candidate solutions
/// 2. **Selection**: Choose better individuals for reproduction (GPU-accelerated)
/// 3. **Crossover**: Combine pairs of parents to create offspring (GPU-accelerated)
/// 4. **Mutation**: Randomly modify offspring for exploration (GPU-accelerated)
/// 5. **Elitism**: Preserve best individuals unchanged
/// 6. **Repeat**: Iterate until convergence or maximum generations
///
/// ## When to Use
///
/// Genetic algorithms excel at:
/// - **Global optimization**: Finding global minimum (not just local)
/// - **Non-differentiable functions**: No gradient required
/// - **Multimodal landscapes**: Multiple local minima
/// - **Constrained problems**: Via penalty method (equality + inequality constraints)
/// - **Large-scale problems**: GPU handles populations of 10,000+ efficiently
///
/// ## Usage Example
///
/// ```swift
/// // Define search space
/// let searchSpace = [(-10.0, 10.0), (-10.0, 10.0)]
///
/// // Create optimizer (GPU accelerates automatically for large populations)
/// let optimizer = GeneticAlgorithm<VectorN<Double>>(
///     config: GeneticAlgorithmConfig(
///         populationSize: 2000,  // GPU threshold: ≥ 1000
///         generations: 100
///     ),
///     searchSpace: searchSpace
/// )
///
/// // Minimize Rosenbrock function
/// let rosenbrock = { @Sendable (v: VectorN<Double>) -> Double in
///     let x = v[0], y = v[1]
///     return (1 - x) * (1 - x) + 100 * (y - x * x) * (y - x * x)
/// }
///
/// let result = try optimizer.minimize(rosenbrock, from: VectorN([0.0, 0.0]))
/// print("Solution: \(result.solution)")        // Near [1, 1]
/// print("Fitness: \(result.value)")            // Near 0
/// print("Generations: \(result.iterations)")   // Number of generations run
/// ```
///
/// ## Constrained Optimization
///
/// Use the penalty method for constrained problems:
///
/// ```swift
/// let optimizer = GeneticAlgorithm<VectorN<Double>>(config: .default, searchSpace: [(-10.0, 10.0), (-10.0, 10.0)])
/// // Minimize x² + y² subject to x + y = 1
/// let objective = { @Sendable (v: VectorN<Double>) -> Double in v.dot(v) }
/// let constraint = MultivariateConstraint<VectorN<Double>>.equality { v in
///     v[0] + v[1] - 1.0  // x + y = 1
/// }
///
/// let result = try optimizer.minimize(
///     objective,
///     from: VectorN([0.0, 0.0]),
///     constraints: [constraint]
/// )
/// // Solution near (0.5, 0.5) - minimum of x²+y² on line x+y=1
/// ```
///
/// ## Configuration
///
/// Adjust parameters via ``GeneticAlgorithmConfig``:
///
/// ```swift
/// let config = GeneticAlgorithmConfig(
///     populationSize: 2000,   // GPU activates at ≥ 1000
///     generations: 200,       // More = better convergence
///     crossoverRate: 0.8,     // Higher = more exploitation
///     mutationRate: 0.1,      // Higher = more exploration
///     mutationStrength: 0.2,  // Larger mutations
///     eliteCount: 5,          // Preserve top 5 unchanged
///     tournamentSize: 3       // Selection pressure (3-5 typical)
/// )
/// ```
///
/// ## GPU Acceleration
///
/// GPU acceleration is **automatic and transparent** when beneficial:
///
/// - **CPU Mode** (population < 1000): Avoids GPU overhead, runs entirely on CPU
/// - **GPU Mode** (population ≥ 1000): Offloads selection/crossover/mutation to GPU
/// - **Automatic fallback**: Uses CPU if Metal unavailable (non-macOS, older hardware)
/// - **Performance**: 10-100× speedup for large populations on Apple Silicon
///
/// **Benchmark (Apple M1, 2000 individuals × 30 generations × 10D)**:
/// - GPU: ~1.0s (60,000 evals/sec)
/// - CPU: ~15-30s (2,000-4,000 evals/sec)
///
/// ## Performance Notes
///
/// - **Small problems** (population < 1000): CPU is faster (GPU overhead dominates)
/// - **Large problems** (population ≥ 1000): GPU provides 10-100× speedup
/// - **Deterministic testing**: Use `seed` parameter in config
/// - **Fitness evaluation**: Always on CPU (provides flexibility for arbitrary functions)
///
/// ## Limitations
///
/// - **Constraint handling**: Uses penalty method (approximate, not exact)
/// - **Initial guess**: Ignored (population randomly initialized within search space)
/// - **Minimization only**: For maximization, negate the objective function
/// - **GPU requirements**: Requires Metal (macOS/iOS), VectorN<Double> type
///
/// ## Topics
///
/// ### Creating Optimizers
/// - ``init(config:searchSpace:)``
///
/// ### Minimization
/// - ``minimize(_:from:constraints:)``
/// - ``minimize(_:from:)``
///
/// ### Configuration
/// - ``GeneticAlgorithmConfig``
/// - ``GeneticAlgorithmResult``
public struct GeneticAlgorithm<V: VectorSpace>: MultivariateOptimizer where V.Scalar: Real & BinaryFloatingPoint {

    // MARK: - Properties

    /// Configuration for the genetic algorithm.
    private let config: GeneticAlgorithmConfig

    /// Search space bounds for each dimension: [(min, max), ...].
    ///
    /// Each tuple defines the lower and upper bounds for one gene.
    /// Mutations are clamped to stay within these bounds.
    private let searchSpace: [(lower: V.Scalar, upper: V.Scalar)]

    /// Random number generator (seeded if config.seed is set).
    ///
    /// Using a class wrapper to allow mutation without marking the entire optimizer as mutating.
    private let rng: RNGWrapper

    // MARK: - Initialization

    /// Create a genetic algorithm optimizer.
    ///
    /// - Parameters:
    ///   - config: Algorithm configuration (population size, mutation rate, etc.)
    ///   - searchSpace: Bounds for each dimension: `[(min, max), ...]`
    ///
    /// ## Usage Example
    ///
    /// ```swift
    /// // 2D problem with bounds [-10, 10] for both dimensions
    /// let optimizer = GeneticAlgorithm<VectorN<Double>>(
    ///     config: .default,
    ///     searchSpace: [(-10.0, 10.0), (-10.0, 10.0)]
    /// )
    /// ```
    public init(
        config: GeneticAlgorithmConfig = .default,
        searchSpace: [(lower: V.Scalar, upper: V.Scalar)]
    ) {
        self.config = config
        self.searchSpace = searchSpace

        // Initialize RNG with seed if provided
        if let seed = config.seed {
            self.rng = RNGWrapper(generator: SeededRandomNumberGenerator(seed: seed))
        } else {
            self.rng = RNGWrapper(generator: SystemRandomNumberGenerator()) // stochastic:exempt — the documented unseeded path; set `config.seed` for reproducibility
        }
    }

    // MARK: - MultivariateOptimizer Conformance

    /// Minimize an objective function using genetic algorithm.
    ///
    /// - Parameters:
    ///   - objective: Function to minimize: `f: V → ℝ`
    ///   - initialGuess: Ignored (population is randomly initialized)
    ///   - constraints: Must be empty (GA does not support constraints)
    ///
    /// - Returns: Optimization result with best solution, fitness, and convergence history
    ///
    /// - Throws: ``OptimizationError/unsupportedConstraints(_:)`` if constraints provided
    ///
    /// ## Usage Example
    ///
    /// ```swift
    /// let optimizer = GeneticAlgorithm<VectorN<Double>>(config: .default, searchSpace: [(-10.0, 10.0), (-10.0, 10.0)])
    /// let sphere = { @Sendable (v: VectorN<Double>) -> Double in v.dot(v) }
    /// let result = try optimizer.minimize(sphere, from: VectorN([5.0, 5.0]))
    /// ```
    public func minimize(
        _ objective: @escaping @Sendable (V) -> V.Scalar,
        from initialGuess: V,
        constraints: [MultivariateConstraint<V>] = []
    ) throws -> MultivariateOptimizationResult<V> {

        // If constraints provided, use penalty method
        if !constraints.isEmpty {
            return try minimizeWithPenalty(objective, constraints: constraints)
        }

        // Run unconstrained optimization
        let gaResult = try optimize(objective: objective)

        // Convert to MultivariateOptimizationResult
        // GA doesn't use gradients, so gradientNorm is 0
        return MultivariateOptimizationResult(
            solution: gaResult.solution,
            value: gaResult.fitness,
            iterations: gaResult.generations,
            converged: gaResult.converged,
            gradientNorm: V.Scalar.zero,
            history: nil
        )
    }

    /// Minimize with constraints using penalty method.
    ///
    /// Transforms constrained optimization into unconstrained by adding penalty
    /// terms for constraint violations. This approach allows genetic algorithms
    /// to handle constraints without specialized operators.
    ///
    /// - Parameters:
    ///   - objective: Original objective function
    ///   - constraints: Constraints to enforce
    /// - Returns: Optimization result
    ///
    /// ## How It Works
    ///
    /// The penalized objective is:
    /// ```
    /// f_penalty(x) = f(x) + penalty * Σ max(0, g(x))²
    /// ```
    /// where g(x) are constraint violations.
    /// Minimise subject to constraints.
    ///
    /// Delegates to ``penaltyConstrainedSolve(objective:constraints:options:minimise:)``, which
    /// this and four sibling optimizers each used to carry a copy of. The copies agreed on the
    /// penalty formula and on the defect: none of them checked whether the point they returned
    /// satisfied the constraints, so `converged` reported that the *unconstrained* search had
    /// settled and an infeasible answer was indistinguishable from a feasible one.
    private func minimizeWithPenalty(
        _ objective: @escaping @Sendable (V) -> V.Scalar,
        constraints: [MultivariateConstraint<V>]
    ) throws -> MultivariateOptimizationResult<V> {
        try penaltyConstrainedSolve(
            objective: objective,
            constraints: constraints,
            options: PenaltySolveOptions(initialWeight: V.Scalar(config.constraintPenaltyWeight))
        ) { penalised in
            let detailed = try optimizeDetailed(objective: penalised)
            return (detailed.solution, detailed.generations, detailed.converged)
        }
    }

    // MARK: - Core Optimization

    /// Run genetic algorithm optimization with detailed result.
    ///
    /// This method returns the full `GeneticAlgorithmResult` with convergence and diversity history,
    /// unlike ``minimize(_:from:constraints:)`` which returns the standard ``MultivariateOptimizationResult``.
    ///
    /// - Parameter objective: Function to minimize: `f: V → ℝ`
    /// - Returns: Detailed genetic algorithm result including history
    ///
    /// ## Usage Example
    ///
    /// ```swift
    /// let optimizer = GeneticAlgorithm<VectorN<Double>>(config: .default, searchSpace: [(-10.0, 10.0), (-10.0, 10.0)])
    /// let sphere = { @Sendable (v: VectorN<Double>) -> Double in v.dot(v) }
    /// let result = try optimizer.optimizeDetailed(objective: sphere)
    ///
    /// // Access GA-specific information
    /// print("Convergence history: \(result.convergenceHistory)")
    /// print("Diversity history: \(result.diversityHistory)")
    /// ```
    public func optimizeDetailed(objective: @escaping @Sendable (V) -> V.Scalar) throws -> GeneticAlgorithmResult<V> {
        return try optimize(objective: objective)
    }

    /// Run genetic algorithm optimization (internal implementation).
    ///
    /// - Parameter objective: Function to minimize
    /// - Returns: Detailed genetic algorithm result with history
    internal func optimize(objective: @escaping @Sendable (V) -> V.Scalar) throws -> GeneticAlgorithmResult<V> {

        // Initialize population
        var population = initializePopulation()

        // Storage for history
        var convergenceHistory: [V.Scalar] = []
        var diversityHistory: [V.Scalar] = []

        var bestFitness = V.Scalar.infinity
        var bestIndividual: Individual<V>?
        var evaluationCount = 0

        // Evolution loop
        for generation in 0..<config.generations {

            // Evaluate fitness for unevaluated individuals
            for i in 0..<population.count {
                if population[i].fitness == nil {
                    population[i].fitness = objective(population[i].genes)
                    evaluationCount += 1
                }
            }

            // Track best individual - safe comparison with nil handling
            if let best = population.min(by: { ($0.fitness ?? .infinity) < ($1.fitness ?? .infinity) }),
               let fitness = best.fitness,
               fitness < bestFitness {
                bestFitness = fitness
                bestIndividual = best
            }

            // Record history
            convergenceHistory.append(bestFitness)
            diversityHistory.append(calculateDiversity(population))

            // Check convergence (fitness improvement < threshold for 10 generations)
            // A plateau of ten generations is ordinary in a genetic algorithm and is not evidence
            // that the search is finished — the old window fired at generation 10 of a configured
            // 100, on every seed, so  had no effect at all: 100, 400 and 1600 all
            // returned the same answer after the same 1,006 evaluations.
            //
            // A quarter of the configured run, floored at twenty. Swept before it was chosen: at
            // 25 the default budget reaches 1.24e-3, and at 50 or above it runs to completion for
            // 1.11e-3 — an 11% gain for nearly four times the evaluations, so the early exit is
            // worth keeping at this window.
            // A plateau of ten generations is ordinary in a genetic algorithm and is not
            // evidence that the search has finished. The old window fired at generation 10 of a
            // configured 100, on every seed, so `generations` had no effect whatsoever: 100, 400
            // and 1600 all returned the same answer after the same 1,006 evaluations.
            //
            // A quarter of the configured run, floored at twenty. Swept before it was chosen: at
            // 25 the default budget reaches 1.24e-3 on matyas, and at 50 or above the run goes to
            // completion for 1.11e-3 — an 11% gain for nearly four times the evaluations, so the
            // early exit earns its place at this window.
            let patience = Swift.max(20, config.generations / 4)
            if generation >= patience, let bestInd = bestIndividual {
                let recentImprovement = convergenceHistory[generation - patience] - bestFitness
                let threshold = V.Scalar(1) / V.Scalar(1_000_000)  // 1e-6
                if recentImprovement < threshold {
                    return GeneticAlgorithmResult(
                        solution: bestInd.genes,
                        fitness: bestFitness,
                        generations: generation + 1,
                        evaluations: evaluationCount,
                        converged: true,
                        convergenceReason: "Fitness improvement < 1e-6 for \(patience) generations",
                        convergenceHistory: convergenceHistory,
                        diversityHistory: diversityHistory
                    )
                }
            }

            // Create next generation.
            //
            // The mutation width is a *schedule*, not a constant. A fixed width cannot both
            // travel and refine: at the shipped `mutationStrength` of 0.1 the step is a tenth of
            // the search range — two units on a [-10, 10] axis — so once the population is within
            // two units of the optimum every mutation is a jump past it, and the run plateaus at
            // whatever crossover alone can reach. Measured on matyas, whose optimum is 0, the
            // plateau sat at 1.3e-2 and no number of generations moved it.
            //
            // Geometric decay to a hundredth of the initial width over the configured run, which
            // is the same shape as annealing's `√(T/T₀)`: wide early so the population explores,
            // narrow late so it can settle. The floor keeps the width non-zero, because a
            // population that cannot mutate at all is a population that can only lose diversity.
            population = try evolvePopulation(population, mutationStrength: mutationWidth(at: generation))
        }

        // Return final result - use best individual if found, else first population member
        // Note: This should never fail since population is always non-empty after initializePopulation()
        guard let finalIndividual = bestIndividual ?? population.first else {
            // This should never happen with a valid population
            throw OptimizationError.invalidInput(message: "Genetic algorithm failed: empty population")
        }
        let finalSolution = finalIndividual.genes

        return GeneticAlgorithmResult(
            solution: finalSolution,
            fitness: bestFitness,
            generations: config.generations,
            evaluations: evaluationCount,
            converged: false,
            convergenceReason: "Maximum generations reached",
            convergenceHistory: convergenceHistory,
            diversityHistory: diversityHistory
        )
    }

    // MARK: - Population Initialization

    /// Initialize population with random individuals.
    private func initializePopulation() -> [Individual<V>] {
        var population: [Individual<V>] = []

        for _ in 0..<config.populationSize {
            let genes = randomIndividual()
            population.append(Individual(genes: genes))
        }

        return population
    }

    /// Create a random individual within search space bounds.
    private func randomIndividual() -> V {
        let dimension = searchSpace.count
        var values: [V.Scalar] = []

        for i in 0..<dimension {
            let (lower, upper) = searchSpace[i]
            // Generate random number in [0, 1]
            let randomU64 = rng.next()
            // Fixed: Divide by 2^32 for proper [0, 1) range (was UInt32.max = 2^32-1)
            let randomFraction = V.Scalar(Int(randomU64 >> 32)) / V.Scalar(Int(1 << 32))
            let value = lower + randomFraction * (upper -  lower)
            values.append(value)
        }

        guard let result = V.fromArray(values) else {
            return V.fromArray(Array(repeating: V.Scalar.zero, count: searchSpace.count)) ?? V.zero
        }
        return result
    }

    // MARK: - Genetic Operators

    /// Evolve population to create next generation.
    ///
    /// Automatically uses GPU acceleration if:
    /// - Metal is available on the system
    /// - Population size ≥ 1000 (GPU overhead amortized)
    /// - Vector type is VectorN<Double> (GPU kernels use Float internally)
    ///
    /// Process:
    /// 1. Sort by fitness
    /// 2. Preserve elite individuals
    /// 3. Generate offspring via selection, crossover, mutation
    /// The mutation width to use at a given generation, as a fraction of the search range.
    ///
    /// Decays geometrically from ``GeneticAlgorithmConfig/mutationStrength`` to a hundredth of it
    /// across the configured run. See the call site for why a constant width cannot work.
    ///
    /// - Parameter generation: The zero-based generation index.
    /// - Returns: The width for this generation, never below a hundredth of the configured value.
    private func mutationWidth(at generation: Int) -> Double {
        let halfLife = Double(Self.mutationHalfLifeInGenerations)
        // Stated rather than assumed. The half-life is a constant today, so this cannot fire —
        // but a zero would make the exponent infinite and collapse the width to its floor on the
        // first generation, which is a silent change of algorithm rather than an obvious failure.
        // If the half-life is ever made configurable, this is already the right behaviour.
        guard halfLife > 0 else { return config.mutationStrength }
        let decay = Foundation.pow(0.5, Double(generation) / halfLife)
        return config.mutationStrength * Swift.max(0.01, decay)
    }

    /// Generations over which the mutation width halves.
    ///
    /// A **characteristic scale**, not a fraction of the configured run, and the distinction is
    /// what makes the schedule safe at both ends. The first version of this decayed to a
    /// hundredth of the initial width across `config.generations`, which meant a thirty-generation
    /// run narrowed exactly as fast as a sixteen-hundred-generation one — so a short run went
    /// narrow before it had travelled anywhere. It was caught by the existing ten-dimensional
    /// benchmark, which starts at `‖x‖² = 250` with thirty generations to cross it and came back
    /// at 17.4 against a bar of 5.0.
    ///
    /// With a half-life instead, the depth of the decay follows the length of the run: thirty
    /// generations halve the width less than twice, a hundred halve it four times, and the floor
    /// at a hundredth of the configured strength catches the rest.
    ///
    /// Twenty-five was chosen by measurement across both cases, not by taste.
    private static var mutationHalfLifeInGenerations: Int { 25 }

    private func evolvePopulation(_ population: [Individual<V>], mutationStrength: Double) throws -> [Individual<V>] {
        // Check if GPU acceleration should be used
        #if canImport(Metal)
        if shouldUseGPU() {
            // The GPU path draws its kernel seeds from `rng` before the first operation
            // that can fail — buffer allocation, pipeline construction, acquiring a
            // command buffer — so abandoning it partway leaves the generator advanced by
            // one draw per individual. Falling back to the CPU from there resumes the
            // stream somewhere no seed predicts, which is why a seeded run reproduced
            // only when the GPU happened to succeed both times.
            // `shouldUseGPU()` above has already decided the GPU applies, so everything
            // inside the attempt is either a result or an abort — see GPUAttempt.swift
            // for why that distinction is the whole defect.
            switch rng.attemptGPU(seeded: config.seed != nil, { try evolvePopulationGPU(population, mutationStrength: mutationStrength) }) {
            case .completed(let gpuResult):
                return gpuResult

            case .abandoned(let abandonment):
                // A caller who set a seed asked for reproducibility, and quietly running a
                // different implementation — the CPU kernels compute in Double where the
                // GPU computes in Float — does not deliver it. Unseeded runs keep the
                // fallback, because there resilience is worth more than a promise nobody
                // made.
                if abandonment.seedPromiseBroken {
                    throw OptimizationError.invalidInput(
                        message: """
                            GPU evolution failed on a seeded run and falling back to the CPU \
                            path would return a different answer for the same seed. Underlying \
                            error: \(abandonment.underlying.map(String.init(describing:)) ?? "no result")
                            """
                    )
                }
            }
        }
        #endif

        // CPU path (default and fallback)
        return evolvePopulationCPU(population, mutationStrength: mutationStrength)
    }

    /// Determine if GPU acceleration should be used for this optimization.
    private func shouldUseGPU() -> Bool {
        #if canImport(Metal)
        // Only use GPU for VectorN<Double> (GPU uses Float32)
        guard V.self == VectorN<Double>.self else {
            return false
        }

        // Delegate to MetalDevice for capability and size check
        return MetalDevice.shouldUseGPU(populationSize: config.populationSize)
        #else
        return false
        #endif
    }

    /// CPU-based population evolution (baseline implementation).
    private func evolvePopulationCPU(_ population: [Individual<V>], mutationStrength: Double) -> [Individual<V>] {
        var newPopulation: [Individual<V>] = []

        // Sort by fitness (best first)
        let sorted = population.sorted { ($0.fitness ?? .infinity) < ($1.fitness ?? .infinity) }

        // Elitism: preserve best individuals
        newPopulation.append(contentsOf: sorted.prefix(config.eliteCount))

        // Generate offspring to fill population
        while newPopulation.count < config.populationSize {
            let parent1 = tournamentSelection(population)
            let parent2 = tournamentSelection(population)

            var offspring: Individual<V>

            // Crossover
            let crossoverRand = Double(rng.next()) / Double(UInt64.max) // fp-safety:disable — divisor is UInt64.max
            if crossoverRand < config.crossoverRate {
                offspring = crossover(parent1, parent2)
            } else {
                offspring = parent1
            }

            // Mutation
            let mutationRand = Double(rng.next()) / Double(UInt64.max) // fp-safety:disable — divisor is UInt64.max
            if mutationRand < config.mutationRate {
                offspring = mutate(offspring, strength: mutationStrength)
            }

            newPopulation.append(offspring)
        }

        // Ensure exact population size
        return Array(newPopulation.prefix(config.populationSize))
    }

    #if canImport(Metal)
    /// GPU-accelerated population evolution.
    ///
    /// Uses Metal compute shaders to parallelize selection, crossover, and mutation.
    /// Falls back to CPU if any GPU operation fails.
    ///
    /// - Parameter population: Current population
    /// - Returns: Evolved population, or nil if GPU operations fail
    private func evolvePopulationGPU(_ population: [Individual<V>], mutationStrength: Double) throws -> [Individual<V>]? {
        // GPU only works for VectorN<Double>
        guard V.self == VectorN<Double>.self else {
            return nil
        }

        // Get Metal device
        guard let metalDevice = MetalDevice.shared else {
            return nil
        }

        let dimension = searchSpace.count

        // Draw the GPU's RNG state from this optimizer's generator, so a configured
        // `seed` reaches the kernels. This mirrors DifferentialEvolution's GPU path,
        // and is why the seed reproduces a 1000-individual run and not only a 999-
        // individual one: the seeds are the only randomness the kernels have.
        var seedValues = [UInt32]()
        seedValues.reserveCapacity(config.populationSize)
        for _ in 0..<config.populationSize {
            seedValues.append(UInt32(rng.next() & 0xFFFFFFFF))
        }

        // Create buffers
        let buffers = try MetalBuffers(
            device: metalDevice.device,
            populationSize: config.populationSize,
            dimension: dimension,
            randomSeeds: seedValues
        )

        // Convert population to Float array for GPU
        var populationData: [Float] = []
        for individual in population {
            for gene in individual.genes.toArray() {
                populationData.append(Float(gene))
            }
        }

        // Upload population to GPU
        buffers.uploadPopulation(populationData, to: buffers.populationA)

        // Upload fitness to GPU
        let fitnessData: [Float] = population.compactMap { individual -> Float? in
            guard let fitness = individual.fitness else { return nil }
            return Float(fitness)
        }
        buffers.uploadFitness(fitnessData)

        // Get compute pipelines
        let selectionPipeline = try metalDevice.getSelectionPipeline()
        let crossoverPipeline = try metalDevice.getCrossoverPipeline()
        let mutationPipeline = try metalDevice.getMutationPipeline()

        // Create command buffer.
        //
        // This throws rather than returning nil, and the distinction is the whole point:
        // a nil return means "the GPU was never applicable" and is only reachable above,
        // before this function has drawn from `rng` or touched the population. By here
        // the seeds are drawn and the buffers are filled, so failing is a mid-flight
        // abort — the same event the caller's `catch` treats as fatal for a seeded run.
        // Returning nil from here would route it to the silent CPU fallback instead,
        // where the answer differs because the CPU kernels compute in Double against the
        // GPU's Float. The RNG restore makes that fallback seed-consistent, which is
        // exactly what makes it hard to see: both runs agree on every draw and still
        // disagree on the result.
        //
        // A queue that cannot vend a command buffer is transient resource exhaustion,
        // which is why this surfaced only under a full parallel test run.
        guard let commandBuffer = metalDevice.commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw OptimizationError.invalidInput(
                message: "Metal command queue could not vend a command buffer for GA evolution"
            )
        }

        // Exactly one thread per individual — see MetalDispatch.swift.

        // 1. Tournament Selection (popA → popB)
        encoder.setComputePipelineState(selectionPipeline)
        encoder.setBuffer(buffers.populationA, offset: 0, index: 0)
        encoder.setBuffer(buffers.fitness, offset: 0, index: 1)
        encoder.setBuffer(buffers.populationB, offset: 0, index: 2)
        encoder.setBuffer(buffers.randomSeeds, offset: 0, index: 3)
        var dimInt = Int32(dimension)
        var tournSize = Int32(config.tournamentSize)
        var popSize = Int32(config.populationSize)
        encoder.setBytes(&dimInt, length: MemoryLayout<Int32>.stride, index: 4)
        encoder.setBytes(&tournSize, length: MemoryLayout<Int32>.stride, index: 5)
        encoder.setBytes(&popSize, length: MemoryLayout<Int32>.stride, index: 6)
        encoder.dispatchExactly(config.populationSize)

        // 2. Crossover (popB → popA)
        encoder.setComputePipelineState(crossoverPipeline)
        encoder.setBuffer(buffers.populationB, offset: 0, index: 0)  // parent1
        encoder.setBuffer(buffers.populationB, offset: 0, index: 1)  // parent2 (simplified)
        encoder.setBuffer(buffers.populationA, offset: 0, index: 2)  // offspring
        encoder.setBuffer(buffers.randomSeeds, offset: 0, index: 3)
        encoder.setBytes(&dimInt, length: MemoryLayout<Int32>.stride, index: 4)
        var crossRate = Float(config.crossoverRate)
        encoder.setBytes(&crossRate, length: MemoryLayout<Float>.stride, index: 5)
        encoder.setBytes(&popSize, length: MemoryLayout<Int32>.stride, index: 6)
        encoder.dispatchExactly(config.populationSize)

        // 3. Mutation (popA in-place)
        encoder.setComputePipelineState(mutationPipeline)
        encoder.setBuffer(buffers.populationA, offset: 0, index: 0)
        encoder.setBuffer(buffers.randomSeeds, offset: 0, index: 1)
        encoder.setBytes(&dimInt, length: MemoryLayout<Int32>.stride, index: 2)
        var mutRate = Float(config.mutationRate)
        // The scheduled width, not the configured one — otherwise a GPU run and a CPU run of
        // the same problem anneal differently and stop being comparable.
        var mutStrength = Float(mutationStrength)
        encoder.setBytes(&mutRate, length: MemoryLayout<Float>.stride, index: 3)
        encoder.setBytes(&mutStrength, length: MemoryLayout<Float>.stride, index: 4)

        // Convert search space to float2 array for GPU
        var searchSpaceGPU: [SIMD2<Float>] = searchSpace.map { bounds in
            SIMD2<Float>(Float(bounds.lower), Float(bounds.upper))
        }
        encoder.setBytes(&searchSpaceGPU, length: searchSpaceGPU.count * MemoryLayout<SIMD2<Float>>.stride, index: 5)
        encoder.setBytes(&popSize, length: MemoryLayout<Int32>.stride, index: 6)
        encoder.dispatchExactly(config.populationSize)

        // Execute GPU work
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        // `waitUntilCompleted()` returns when the command buffer reaches a terminal
        // state, and `.error` is one of them. Without this check the download below
        // proceeds regardless and reads whatever the shared buffer happens to hold —
        // for a failed dispatch, the population as it stood before the kernels ran, or
        // partial output from the kernels that did. The result is a plausible-looking
        // population that no seed predicts, returned with no error raised anywhere.
        //
        // A command buffer fails here under GPU resource pressure, which is why two
        // seeded runs of the same population agreed in isolation and disagreed inside a
        // full parallel test run.
        if commandBuffer.status == .error {
            throw OptimizationError.invalidInput(
                message: """
                    GPU evolution did not complete: \
                    \(commandBuffer.error?.localizedDescription ?? "unknown Metal failure")
                    """
            )
        }

        // Download results from GPU
        let resultData = buffers.downloadPopulation(from: buffers.populationA)

        // Convert back to population
        var newPopulation: [Individual<V>] = []
        for i in 0..<config.populationSize {
            let offset = i * dimension
            var genes: [V.Scalar] = []
            for j in 0..<dimension {
                genes.append(V.Scalar(resultData[offset + j]))
            }

            guard let vector = V.fromArray(genes) else { continue }
            newPopulation.append(Individual(genes: vector))
        }

        // Handle elitism on CPU (simpler than GPU sort)
        let sorted = population.sorted { ($0.fitness ?? .infinity) < ($1.fitness ?? .infinity) }
        for i in 0..<min(config.eliteCount, newPopulation.count) {
            newPopulation[i] = sorted[i]
        }

        return newPopulation
    }
    #endif

    /// Tournament selection: choose best of k random individuals.
    ///
    /// - Parameter population: Current population
    /// - Returns: Winner of tournament
    private func tournamentSelection(_ population: [Individual<V>]) -> Individual<V> {
        var best: Individual<V>?

        for _ in 0..<config.tournamentSize {
            // Select random individual
            let randomIndex = Int(rng.next() % UInt64(population.count))
            let candidate = population[randomIndex]

            // Compare fitness safely
            let candidateFitness = candidate.fitness ?? .infinity
            let bestFitness = best?.fitness ?? .infinity
            if candidateFitness < bestFitness {
                best = candidate
            }
        }

        // Return best or first population member as fallback
        return best ?? population[0]
    }

    /// Uniform crossover: each gene randomly from parent1 or parent2.
    ///
    /// - Parameters:
    ///   - parent1: First parent
    ///   - parent2: Second parent
    /// - Returns: Offspring with genes from both parents
    private func crossover(_ parent1: Individual<V>, _ parent2: Individual<V>) -> Individual<V> {
        let genes1 = parent1.genes.toArray()
        let genes2 = parent2.genes.toArray()

        var childGenes: [V.Scalar] = []

        for i in 0..<genes1.count {
            // Uniform crossover: 50/50 chance for each gene
            let crossoverChoice = Double(rng.next()) / Double(UInt64.max) // fp-safety:disable — divisor is UInt64.max
            if crossoverChoice < 0.5 {
                childGenes.append(genes1[i])
            } else {
                childGenes.append(genes2[i])
            }
        }

        guard let childVector = V.fromArray(childGenes) else { return parent1 }
        return Individual(genes: childVector)
    }

    /// Gaussian mutation: add random perturbation to genes.
    ///
    /// - Parameter individual: Individual to mutate
    /// - Returns: Mutated individual
    private func mutate(_ individual: Individual<V>, strength: Double) -> Individual<V> {
        var genes = individual.genes.toArray()

        for i in 0..<genes.count {
            let mutationCheck = Double(rng.next()) / Double(UInt64.max) // fp-safety:disable — divisor is UInt64.max
            if mutationCheck < config.mutationRate {
                let (lower, upper) = searchSpace[i]
                let range = upper - lower

                // Gaussian mutation via the package's shared Box-Muller transform.
                //
                // The uniforms are unchanged — the top 32 bits of a draw over 2^32,
                // the half-open [0, 1) this file already got right. What the shared
                // routine adds is a pole guard, which this site had none of: u1 is
                // exactly 0 whenever those 32 bits are all zero, one draw in 2^32,
                // and log(0) is -infinity. The gaussian then came out non-finite and
                // was clamped to a search-space bound below, so a mutation that was
                // meant to be a small perturbation silently became "jump to the edge".
                //
                // `z2` is the cosine branch, the one this site computed, so every
                // other draw is unchanged.
                let u1 = Double(Int(rng.next() >> 32)) / Double(Int(1 << 32)) // fp-safety:disable — divisor is the constant 2^32
                let u2 = Double(Int(rng.next() >> 32)) / Double(Int(1 << 32)) // fp-safety:disable — divisor is the constant 2^32
                let (_, gaussian): (V.Scalar, V.Scalar) = boxMullerSeed(u1, u2)

                // Convert mutation strength from Double to V.Scalar
                let strengthInt = Int(strength * 1_000_000)
                let mutationStrengthScalar = V.Scalar(strengthInt) / V.Scalar(1_000_000)
                let mutation = gaussian * mutationStrengthScalar * range
                let newValue = genes[i] + mutation

                // Clamp to bounds
                genes[i] = max(lower, min(upper, newValue))
            }
        }

        guard let mutatedVector = V.fromArray(genes) else { return individual }
        return Individual(genes: mutatedVector)
    }

    // MARK: - Diversity Calculation

    /// Calculate population diversity (variance of fitness values).
    ///
    /// - Parameter population: Current population
    /// - Returns: Variance of fitness values
    private func calculateDiversity(_ population: [Individual<V>]) -> V.Scalar {
        let fitnesses = population.compactMap { $0.fitness }

        guard !fitnesses.isEmpty else { return V.Scalar.zero }

        let mean = fitnesses.reduce(V.Scalar.zero, +) / V.Scalar(fitnesses.count)
        let variance = fitnesses
            .map { ($0 - mean) * ($0 - mean) }
            .reduce(V.Scalar.zero, +) / V.Scalar(fitnesses.count)

        return variance
    }
}

// MARK: - Random Number Generation Helpers

/// Wrapper class for RandomNumberGenerator to allow mutation without mutating the containing struct.
internal final class RNGWrapper {
    private var generator: any RandomNumberGenerator

    init(generator: any RandomNumberGenerator) {
        self.generator = generator
    }

    func next() -> UInt64 {
        return generator.next()
    }

    /// The generator's current state, for restoring after an abandoned attempt.
    ///
    /// Every generator behind this wrapper is a value type, so handing one out copies it
    /// rather than aliasing the live stream.
    func snapshot() -> any RandomNumberGenerator {
        return generator
    }

    /// Rewinds to a previously taken ``snapshot()``.
    ///
    /// Needed because work that draws from the stream can still fail afterwards. Without
    /// this, an abandoned attempt leaves the generator advanced by however many values it
    /// happened to consume before giving up, and the retry — or the fallback — continues
    /// from somewhere no seed predicts.
    func restore(_ snapshot: any RandomNumberGenerator) {
        generator = snapshot
    }
}

/// Seeded random number generator for deterministic testing.
///
/// Uses a simple Linear Congruential Generator (LCG) for reproducibility.
///
/// - Warning: This RNG is NOT cryptographically secure and should only be used
///   for testing and reproducible benchmarks. For production use, prefer
///   `SystemRandomNumberGenerator` or a cryptographically secure generator.
//@available(*, deprecated, message: "Seeded RNG is for testing only - not suitable for production")
internal struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        // Knuth's MMIX linear congruential parameters (TAOCP vol. 2, §3.3.4).
        // Widely republished, including by Numerical Recipes, which is where this
        // comment used to point; the constants are Knuth's.
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
