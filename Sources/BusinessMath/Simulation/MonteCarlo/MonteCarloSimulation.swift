//
//  MonteCarloSimulation.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

/// A Monte Carlo simulation engine for modeling uncertainty in complex systems.
///
/// MonteCarloSimulation provides a powerful framework for:
/// - Modeling systems with multiple uncertain variables
/// - Analyzing complex interdependencies between variables
/// - Quantifying risk and uncertainty in outcomes
/// - Making data-driven decisions under uncertainty
///
/// ## How It Works
///
/// 1. Define uncertain input variables using `SimulationInput`
/// 2. Define a model function that computes an outcome from inputs
/// 3. Run thousands of iterations, sampling from input distributions
/// 4. Analyze the distribution of outcomes using `SimulationResults`
///
/// ## Example - Simple Financial Model
///
/// ```swift
/// // Model: Profit = Revenue - Costs
/// var simulation = MonteCarloSimulation(iterations: 10_000) { inputs in
///     let revenue = inputs[0]
///     let costs = inputs[1]
///     return revenue - costs
/// }
///
/// // Define uncertain variables
/// simulation.addInput(SimulationInput(
///     name: "Revenue",
///     distribution: DistributionNormal(1_000_000, 100_000)
/// ))
///
/// simulation.addInput(SimulationInput(
///     name: "Costs",
///     distribution: DistributionNormal(700_000, 50_000)
/// ))
///
/// // Run simulation
/// let results = try simulation.run()
///
/// // Analyze results
/// print("Mean profit: $\(results.statistics.mean)")
/// print("95% confidence: [$\(results.percentiles.p5), $\(results.percentiles.p95)]")
/// print("Probability of loss: \(results.probabilityBelow(0) * 100)%")
/// ```
///
/// ## Example - Complex Project Model
///
/// ```swift
/// // Model: Project NPV with multiple uncertainties
/// var simulation = MonteCarloSimulation(iterations: 10_000) { inputs in
///     let initialCost = inputs[0]
///     let annualRevenue = inputs[1]
///     let growthRate = inputs[2]
///     let discountRate = inputs[3]
///     let years = 5.0
///
///     var npv = -initialCost
///     for year in 1...Int(years) {
///         let revenue = annualRevenue * pow(1 + growthRate, Double(year))
///         let pv = revenue / pow(1 + discountRate, Double(year))
///         npv += pv
///     }
///     return npv
/// }
///
/// simulation.addInput(SimulationInput(name: "InitialCost",
///     distribution: DistributionTriangular(low: 800_000, high: 1_200_000, base: 1_000_000)))
/// simulation.addInput(SimulationInput(name: "AnnualRevenue",
///     distribution: DistributionNormal(500_000, 50_000)))
/// simulation.addInput(SimulationInput(name: "GrowthRate",
///     distribution: DistributionUniform(0.05, 0.15)))
/// simulation.addInput(SimulationInput(name: "DiscountRate",
///     distribution: DistributionUniform(0.08, 0.12)))
///
/// let results = try simulation.run()
/// print("Expected NPV: $\(results.statistics.mean)")
/// print("P(NPV > 0): \(results.probabilityAbove(0) * 100)%")
/// ```
///
/// ## GPU Acceleration
///
/// For large simulations (≥1000 iterations), use `MonteCarloExpressionModel` for automatic GPU acceleration:
///
/// ```swift
/// let builder = ExpressionBuilder()
/// // Define model using expression builder (GPU-compatible)
/// let model = try MonteCarloExpressionModel { builder in
///     let revenue = builder[0]
///     let costs = builder[1]
///     return revenue - costs
/// }
///
/// // Create simulation with GPU acceleration
/// var simulation = MonteCarloSimulation(
///     iterations: 100_000,
///     enableGPU: true,
///     expressionModel: model
/// )
///
/// simulation.addInput(SimulationInput(name: "Revenue", distribution: DistributionNormal(1_000_000, 100_000)))
/// simulation.addInput(SimulationInput(name: "Costs", distribution: DistributionNormal(700_000, 50_000)))
///
/// let results = try simulation.run()
/// print("Executed on: \(results.usedGPU ? "GPU ⚡" : "CPU")")
/// ```
///
/// **Performance** (measured on Apple M-series chips):
/// - Simple models (2-5 operations): **2-3x speedup** for 100K+ iterations
/// - Complex models (10+ operations): **5-15x speedup** for 100K+ iterations
/// - Very large runs (1M+ iterations): **Up to 20x speedup** for complex models
///
/// *Note: GPU overhead (buffer allocation, data transfer) dominates for simple models. Use GPU for complex models or very large iteration counts.*
///
/// GPU execution automatically falls back to CPU when Metal is unavailable or for small simulations (< 1000 iterations).
public struct MonteCarloSimulation: Sendable {

	// MARK: - Properties

	/// The number of iterations to run
	///
	/// More iterations provide more accurate results but take longer to compute.
	/// Typical values:
	/// - 1,000: Quick analysis
	/// - 10,000: Standard analysis
	/// - 100,000+: High-precision analysis
	public let iterations: Int

	/// The model function that computes outcomes from inputs
	///
	/// The function receives an array of sampled values (one per input variable)
	/// and returns a single outcome value.
	///
	/// - Parameter inputs: Array of sampled values in the order inputs were added
	/// - Returns: The computed outcome for this iteration
	private let model: @Sendable ([Double]) -> Double

	/// The uncertain input variables
	public private(set) var inputs: [SimulationInput]

	/// Whether GPU acceleration is enabled
	///
	/// When `true`, the simulation will use GPU acceleration for large simulations
	/// (≥ 1000 iterations) if Metal is available and the model is GPU-compatible.
	/// Automatically falls back to CPU if GPU is unavailable or model is not supported.
	public let enableGPU: Bool

	/// Optional expression model for GPU acceleration
	///
	/// When present, the simulation can compile the model to GPU bytecode.
	/// Expression models provide automatic GPU acceleration for large simulations.
	private let expressionModel: MonteCarloExpressionModel?

	/// Optional correlation matrix for input variables
	///
	/// When set, inputs are sampled with correlation using the Iman-Conover method.
	/// Correlation forces CPU execution (GPU doesn't support correlated sampling).
	///
	/// The matrix must be n×n where n = inputs.count, symmetric, positive semi-definite,
	/// with 1.0 on the diagonal and values in [-1, 1] off-diagonal.
	public var correlationMatrix: [[Double]]?

	/// Optional seed for reproducible runs.
	///
	/// When set, the same seed (with the same inputs, iteration count, and execution
	/// path) reproduces identical results: the GPU kernel derives its per-thread RNG
	/// states from this seed, and the CPU path samples every input through a
	/// ``Xoshiro256StarStar`` generator initialized with it.
	///
	/// Determinism is guaranteed *per execution path* — a seeded GPU run and a seeded
	/// CPU run produce different (each internally reproducible) streams, and a GPU
	/// failure still falls back to the seeded CPU path (recorded in
	/// `SimulationResults.executionNotes`).
	///
	/// Seeded runs require every input to support seeding
	/// (``SimulationInput/supportsSeeding``); custom-closure inputs throw
	/// `SimulationError.seedingUnsupported` rather than silently losing determinism.
	/// `nil` (the default) preserves non-deterministic behavior.
	///
	/// Correlated runs (``correlationMatrix``) honor the seed as well: both the
	/// independent draws and the correlated ranks that reorder them come from one
	/// seeded generator, so the induced correlation is reproduced along with the values.
	public var seed: UInt64?

	/// How sample points are placed. Defaults to ``SamplingMethod/pseudoRandom``.
	///
	/// Pseudo-random draws clump, and the clumping is what holds Monte Carlo error at
	/// `1/√n`. A stratified or low-discrepancy method removes it by construction and
	/// can converge substantially faster for the same iteration count.
	///
	/// ## What a quasi-random run requires
	///
	/// Every input must be able to state a quantile — that is, its distribution must
	/// conform to ``ContinuousDistribution`` or ``DiscreteDistribution``. A point set
	/// hands each input one coordinate of a jointly chosen point, and only an inverse
	/// transform turns a chosen coordinate into a draw; a sampler can only be asked for
	/// its next value.
	///
	/// A run that cannot honour the request throws
	/// ``SimulationError/quasiRandomUnsupported(inputName:details:)`` naming the input.
	/// It never reverts to pseudo-random, because the numbers would look right and be
	/// the wrong scheme.
	///
	/// ``SamplingMethod/latinHypercube`` and the scrambled sequences also require
	/// ``seed``, and throw ``SimulationError/seedingUnsupported(inputName:details:)``
	/// without one.
	///
	/// Quasi-random runs execute on the CPU. The GPU kernels generate their own
	/// randomness on-device and have no way to consume a host-supplied point set; the
	/// reason is recorded in ``SimulationResults/executionNotes``.
	public var samplingMethod: SamplingMethod = .pseudoRandom

	/// How often the asynchronous quasi-random loop yields and checks for cancellation.
	///
	/// Yielding on every iteration would dominate the run; never yielding would let a
	/// long simulation monopolise a cooperative thread. Matching the existing async
	/// path, this is a batch size rather than a tuned constant — any value in the low
	/// thousands trades the same way.
	private static let cooperativeYieldInterval = 1_000

	#if canImport(Metal)
	/// GPU device manager for Metal acceleration
	private let gpuDevice: MonteCarloGPUDevice?
	#endif

	// MARK: - Initialization

	/// Creates a new Monte Carlo simulation.
	///
	/// - Parameters:
	///   - iterations: Number of iterations to run (must be > 0)
	///   - enableGPU: Enable GPU acceleration for large simulations (default: true)
	///   - seed: Optional seed for reproducible runs (default: nil — non-deterministic). See ``seed``.
	///   - model: The model function that computes outcomes from sampled inputs
	///
	/// ## Example
	///
	/// ```swift
	/// let sim = MonteCarloSimulation(iterations: 10_000) { inputs in
	///     // Your model logic here
	///     return inputs[0] * inputs[1]
	/// }
	/// ```
	///
	/// ## GPU Acceleration
	///
	/// When `enableGPU` is `true` and iterations ≥ 1000:
	/// - Automatically uses GPU (Metal) if available
	/// - Falls back to CPU if GPU unavailable or model not supported
	/// - Typical speedup: 2-15x depending on model complexity (see class documentation for details)
	public init(iterations: Int, enableGPU: Bool = true, seed: UInt64? = nil, model: @escaping @Sendable ([Double]) -> Double) {
		self.iterations = iterations
		self.enableGPU = enableGPU
		self.seed = seed
		self.model = model
		self.inputs = []
		self.expressionModel = nil  // Closure-based models don't have expression representation

		#if canImport(Metal)
		// Use shared GPU device for optimal performance (buffer pooling, compilation cache, etc.)
		if enableGPU {
			self.gpuDevice = MonteCarloGPUDevice.shared
		} else {
			self.gpuDevice = nil
		}
		#endif
	}

	/// Creates a new Monte Carlo simulation with an expression-based model.
	///
	/// Expression models provide automatic GPU acceleration for large simulations
	/// (≥ 1000 iterations) when Metal is available. The model is automatically
	/// compiled to GPU bytecode for efficient parallel execution.
	///
	/// - Parameters:
	///   - iterations: Number of iterations to run (must be > 0)
	///   - enableGPU: Enable GPU acceleration (default: true)
	///   - seed: Optional seed for reproducible runs (default: nil — non-deterministic). See ``seed``.
	///   - expressionModel: Expression-based model for GPU acceleration
	///
	/// ## Example - GPU-Accelerated Simulation
	///
	/// ```swift
	/// let builder = ExpressionBuilder()
	/// // Define model using expression builder
	/// let model = try MonteCarloExpressionModel { builder in
	///     let revenue = builder[0]
	///     let costs = builder[1]
	///     return revenue - costs
	/// }
	///
	/// // Create simulation with GPU acceleration
	/// var simulation = MonteCarloSimulation(
	///     iterations: 100_000,
	///     enableGPU: true,
	///     expressionModel: model
	/// )
	///
	/// // Add inputs
	/// simulation.addInput(SimulationInput(
	///     name: "Revenue",
	///     distribution: DistributionNormal(1_000_000, 100_000)
	/// ))
	/// simulation.addInput(SimulationInput(
	///     name: "Costs",
	///     distribution: DistributionNormal(700_000, 50_000)
	/// ))
	///
	/// // Run on GPU (if available) or CPU (fallback)
	/// let results = try simulation.run()
	///
	/// // Check execution path
	/// print("Executed on: \(results.usedGPU ? "GPU ⚡" : "CPU")")
	/// ```
	///
	/// ## Automatic Fallback
	///
	/// GPU execution automatically falls back to CPU when:
	/// - Metal is unavailable (older Macs, non-Apple platforms)
	/// - Iterations < 1000 (CPU is faster for small simulations)
	/// - GPU execution fails (rare)
	///
	/// Results are statistically equivalent regardless of execution path.
	public init(iterations: Int, enableGPU: Bool = true, seed: UInt64? = nil, expressionModel: MonteCarloExpressionModel) {
		self.iterations = iterations
		self.enableGPU = enableGPU
		self.seed = seed
		self.expressionModel = expressionModel
		self.model = expressionModel.toClosure()  // Store closure for CPU fallback
		self.inputs = []

		#if canImport(Metal)
		// Use shared GPU device for optimal performance (buffer pooling, compilation cache, etc.)
		if enableGPU {
			self.gpuDevice = MonteCarloGPUDevice.shared
		} else {
			self.gpuDevice = nil
		}
		#endif
	}

	/// Creates a new Monte Carlo simulation with default parameters.
	///
	/// This initializer is useful when using the `runCorrelated` method
	/// which accepts all parameters directly.
	///
	/// ## Example
	///
	/// ```swift
	/// let sim = MonteCarloSimulation()
	/// let input1 = SimulationInput(name: "Revenue", distribution: DistributionNormal(1_000_000, 100_000))
	/// let input2 = SimulationInput(name: "Costs", distribution: DistributionNormal(700_000, 50_000))
	/// let correlation = [[1.0, 0.7], [0.7, 1.0]]
	/// let results = try sim.runCorrelated(
	///     inputs: [input1, input2],
	///     correlationMatrix: correlation,
	///     iterations: 10_000
	/// ) { samples in
	///     return samples[0] - samples[1]
	/// }
	/// ```
	public init() {
		self.iterations = 0
		self.enableGPU = false
		self.seed = nil
		self.model = { _ in 0.0 }
		self.inputs = []
		self.expressionModel = nil

		#if canImport(Metal)
		self.gpuDevice = nil
		#endif
	}

	// MARK: - Input Management

	/// Adds an uncertain input variable to the simulation.
	///
	/// Inputs are stored in the order they are added. The model function receives
	/// sampled values in this same order.
	///
	/// - Parameter input: The input variable to add
	///
	/// ## Example
	///
	/// ```swift
	/// var simulation = MonteCarloSimulation(iterations: 10_000) { inputs in
	///     return inputs[0] + inputs[1]  // inputs[0] is Revenue, inputs[1] is Costs
	/// }
	///
	/// simulation.addInput(SimulationInput(name: "Revenue",
	///     distribution: DistributionNormal(1_000_000, 100_000)))
	/// simulation.addInput(SimulationInput(name: "Costs",
	///     distribution: DistributionNormal(700_000, 50_000)))
	/// ```
	public mutating func addInput(_ input: SimulationInput) {
		inputs.append(input)
	}

	/// Sets the correlation matrix for input variables
	///
	/// Enables correlated sampling using the Iman-Conover rank correlation method.
	/// When correlation is set, the simulation executes on CPU (GPU doesn't support
	/// correlated sampling).
	///
	/// ## Requirements
	///
	/// - Matrix must be n×n where n = inputs.count
	/// - Symmetric: matrix[i][j] == matrix[j][i]
	/// - Diagonal values must be 1.0
	/// - Off-diagonal values in range [-1, 1]
	/// - Positive semi-definite
	///
	/// ## Example - Correlated Revenue and Costs
	///
	/// ```swift
	/// let builder = ExpressionBuilder()
	/// let model = try MonteCarloExpressionModel { builder in
	///     let revenue = builder[0]
	///     let costs = builder[1]
	///     return revenue - costs
	/// }
	///
	/// var simulation = MonteCarloSimulation(
	///     iterations: 10_000,
	///     enableGPU: true,
	///     expressionModel: model
	/// )
	///
	/// simulation.addInput(SimulationInput(name: "Revenue", distribution: DistributionNormal(1_000_000, 100_000)))
	/// simulation.addInput(SimulationInput(name: "Costs", distribution: DistributionNormal(700_000, 50_000)))
	///
	/// // Revenue and costs are 70% correlated (they tend to move together)
	/// try simulation.setCorrelationMatrix([
	///     [1.0, 0.7],
	///     [0.7, 1.0]
	/// ])
	///
	/// let results = try simulation.run()
	/// // Note: usedGPU will be false due to correlation
	/// ```
	///
	/// - Parameter matrix: Correlation matrix (n×n where n = inputs.count)
	/// - Throws: `SimulationError` if matrix is invalid
	public mutating func setCorrelationMatrix(_ matrix: [[Double]]) throws {
		// Validate dimensions match inputs
		guard matrix.count == inputs.count else {
			throw SimulationError.correlationDimensionMismatch
		}

		// Validate matrix properties
		guard isValidCorrelationMatrix(matrix) else {
			throw SimulationError.invalidCorrelationMatrix
		}

		self.correlationMatrix = matrix
	}

	// MARK: - Execution

	/// Runs the Monte Carlo simulation and returns comprehensive results.
	///
	/// This method:
	/// 1. Validates that iterations > 0 and at least one input exists
	/// 2. Runs the specified number of iterations
	/// 3. For each iteration, samples from all input distributions
	/// 4. Passes sampled values to the model function
	/// 5. Collects all outcomes
	/// 6. Computes statistics and percentiles
	///
	/// - Returns: Complete simulation results including statistics, percentiles, and probabilities
	/// - Throws: `SimulationError` if validation fails or model produces invalid results
	///
	/// ## Example
	///
	/// ```swift
	/// var simulation = MonteCarloSimulation(iterations: 10_000) { inputs in
	///     return inputs[0] - inputs[1]
	/// }
	///
	/// simulation.addInput(SimulationInput(name: "Revenue",
	///     distribution: DistributionNormal(1_000_000, 100_000)))
	/// simulation.addInput(SimulationInput(name: "Costs",
	///     distribution: DistributionNormal(700_000, 50_000)))
	///
	/// do {
	///     let results = try simulation.run()
	///     print("Expected profit: $\(results.statistics.mean)")
	///     print("Risk of loss: \(results.probabilityBelow(0) * 100)%")
	/// } catch {
	///     print("Simulation failed: \(error)")
	/// }
	/// ```
	public func run() throws -> SimulationResults {
		// Validate inputs
		guard iterations > 0 else {
			throw SimulationError.insufficientIterations
		}

		guard !inputs.isEmpty else {
			throw SimulationError.noInputs
		}

		// If correlation matrix is set, use correlated sampling (CPU only)
		if let corrMatrix = correlationMatrix {
			return try runCorrelated(
				inputs: inputs,
				correlationMatrix: corrMatrix,
				iterations: iterations,
				seed: seed,
				calculation: model
			)
		}

		var executionNotes: [String] = []

		if samplingMethod.isQuasiRandom {
			let plan = try resolveQuantilePlan()
			let grid = try quasiRandomPoints(count: iterations)
			executionNotes.append("Sampled with \(samplingMethod); GPU not used because quasi-random points are generated on the host.")

			var outcomes: [Double] = []
			outcomes.reserveCapacity(iterations)
			for (iteration, point) in grid.enumerated() {
				let sampledValues = zip(plan, point).map { $0($1) }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
			return SimulationResults(values: outcomes, usedGPU: false, executionNotes: executionNotes)
		}

		#if canImport(Metal)
		if let gpuResults = attemptGPUExecution(notes: &executionNotes) {
			return gpuResults
		}
		#endif

		// CPU path
		var outcomes: [Double] = []
		outcomes.reserveCapacity(iterations)

		if let seed {
			let samplers = try resolveSeededSamplers()
			var generator = Xoshiro256StarStar(seed: seed)
			for iteration in 0..<iterations {
				let sampledValues = samplers.map { $0(&generator) }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
		} else {
			for iteration in 0..<iterations {
				let sampledValues = inputs.map { $0.sample() }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
		}

		// Create and return results
		return SimulationResults(values: outcomes, usedGPU: false, executionNotes: executionNotes)
	}

	/// Runs the Monte Carlo simulation without blocking the calling thread.
	///
	/// Identical decision logic and results to the synchronous ``run()`` — same
	/// GPU eligibility, fallback, and ``seed`` semantics — but the GPU completion is
	/// awaited through a completion handler instead of a blocking wait, and the CPU
	/// loop periodically yields and honors task cancellation (throwing
	/// `CancellationError`).
	///
	/// Prefer this overload in async contexts (Swift selects it automatically):
	/// blocking the cooperative thread pool with the synchronous variant can starve
	/// unrelated tasks.
	///
	/// - Returns: Complete simulation results with statistics and percentiles
	/// - Throws: `SimulationError` if validation fails or the model produces invalid
	///   results, `CancellationError` if the surrounding task is cancelled
	public func run() async throws -> SimulationResults {
		// Validate inputs
		guard iterations > 0 else {
			throw SimulationError.insufficientIterations
		}

		guard !inputs.isEmpty else {
			throw SimulationError.noInputs
		}

		// If correlation matrix is set, use correlated sampling (CPU only)
		if let corrMatrix = correlationMatrix {
			return try runCorrelated(
				inputs: inputs,
				correlationMatrix: corrMatrix,
				iterations: iterations,
				seed: seed,
				calculation: model
			)
		}

		var executionNotes: [String] = []

		if samplingMethod.isQuasiRandom {
			let plan = try resolveQuantilePlan()
			let grid = try quasiRandomPoints(count: iterations)
			executionNotes.append("Sampled with \(samplingMethod); GPU not used because quasi-random points are generated on the host.")

			var outcomes: [Double] = []
			outcomes.reserveCapacity(iterations)
			for (iteration, point) in grid.enumerated() {
				// The synchronous path is a tight loop; this one yields so a long run
				// cannot monopolise the cooperative pool, and honours cancellation.
				if iteration % Self.cooperativeYieldInterval == 0 {
					try Task.checkCancellation()
					await Task.yield()
				}
				let sampledValues = zip(plan, point).map { $0($1) }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
			return SimulationResults(values: outcomes, usedGPU: false, executionNotes: executionNotes)
		}


		#if canImport(Metal)
		if let gpuResults = try await attemptGPUExecutionAsync(notes: &executionNotes) {
			return gpuResults
		}
		#endif

		// CPU path: same sampling as the sync variant, with cooperative
		// cancellation and scheduling checkpoints every 1,024 iterations.
		var outcomes: [Double] = []
		outcomes.reserveCapacity(iterations)

		if let seed {
			let samplers = try resolveSeededSamplers()
			var generator = Xoshiro256StarStar(seed: seed)
			for iteration in 0..<iterations {
				if iteration % 1024 == 0 {
					try Task.checkCancellation()
					await Task.yield()
				}
				let sampledValues = samplers.map { $0(&generator) }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
		} else {
			for iteration in 0..<iterations {
				if iteration % 1024 == 0 {
					try Task.checkCancellation()
					await Task.yield()
				}
				let sampledValues = inputs.map { $0.sample() }
				outcomes.append(try validatedOutcome(from: sampledValues, iteration: iteration))
			}
		}

		return SimulationResults(values: outcomes, usedGPU: false, executionNotes: executionNotes)
	}

	// MARK: - Shared Execution Helpers

	/// Validates a model outcome, throwing `invalidModel` for NaN or infinite results.
	private func validatedOutcome(from sampledValues: [Double], iteration: Int) throws -> Double {
		let outcome = model(sampledValues)
		guard outcome.isFinite else {
			throw SimulationError.invalidModel(
				iteration: iteration,
				details: outcome.isNaN ? "NaN result" : "Infinite result"
			)
		}
		return outcome
	}

	/// The per-input quantile functions a quasi-random run evaluates.
	///
	/// Throws on the *first* input that cannot supply one, naming it. The alternative —
	/// dropping back to pseudo-random for that input, or for the whole run — would
	/// produce a result nothing downstream could distinguish from the one that was
	/// asked for.
	private func resolveQuantilePlan() throws -> [@Sendable (Double) -> Double] {
		try inputs.map { input in
			guard let quantile = input.quantile else {
				throw SimulationError.quasiRandomUnsupported(
					inputName: input.name,
					details: "its distribution does not conform to ContinuousDistribution or DiscreteDistribution, so it has no quantile to evaluate at a chosen point")
			}
			return quantile
		}
	}

	/// The point set for this run's ``samplingMethod``.
	///
	/// One point per iteration, one coordinate per input.
	private func quasiRandomPoints(count: Int) throws -> [[Double]] {
		if samplingMethod.requiresSeed, seed == nil {
			throw SimulationError.seedingUnsupported(
				inputName: "\(samplingMethod)",
				details: "this sampling method randomises its point set, so without a seed the run is reproducible in its coverage but not in its values — which reads as reproducible and is not")
		}

		let pointSet: any QuasiRandomPointSet
		switch samplingMethod {
		case .pseudoRandom:
			return []
		case .latinHypercube:
			pointSet = LatinHypercubeSampler(dimension: inputs.count, seed: seed ?? 0)
		case .sobol(let scrambled):
			pointSet = try SobolSequence(dimension: inputs.count,
										 scrambleSeed: scrambled ? seed : nil)
		case .halton(let scrambled):
			pointSet = try HaltonSequence(dimension: inputs.count,
										  scrambleSeed: scrambled ? seed : nil)
		}
		return pointSet.points(count: count)
	}

	/// Resolves every input's seeded sampler, throwing when any input cannot honor the seed.
	private func resolveSeededSamplers() throws -> [@Sendable (inout Xoshiro256StarStar) -> Double] {
		try Self.resolveSeededSamplers(for: inputs)
	}

	/// Resolves seeded samplers for an arbitrary input list.
	///
	/// ``runCorrelated(inputs:correlationMatrix:iterations:seed:calculation:)`` takes its
	/// inputs as a parameter rather than reading ``inputs``, so the resolution rule lives
	/// here where both callers can reach it and neither can drift from the other.
	private static func resolveSeededSamplers(
		for inputs: [SimulationInput]
	) throws -> [@Sendable (inout Xoshiro256StarStar) -> Double] {
		try inputs.map { input in
			guard let sampler = input.seededSampler else {
				throw SimulationError.seedingUnsupported(
					inputName: input.name,
					details: "Input uses a custom sampler or a distribution that does not conform to SeedableDistribution"
				)
			}
			return sampler
		}
	}

	#if canImport(Metal)
	/// Attempts GPU execution, returning `nil` (with a note) when the GPU path
	/// is ineligible or fails — the caller then falls through to the CPU path.
	private func attemptGPUExecution(notes: inout [String]) -> SimulationResults? {
		guard enableGPU && iterations >= 1000, let gpu = gpuDevice else { return nil }
		guard let distributionConfigs = getGPUDistributionConfigs() else {
			notes.append("Inputs are not GPU-compatible (unsupported distributions or correlation matrix). Using CPU execution.")
			return nil
		}
		guard let modelBytecode = compileModelForGPU() else {
			notes.append("Could not compile model for GPU (unsupported operations or closure-based). Using CPU execution.")
			return nil
		}
		do {
			let gpuResults = try gpu.runSimulation(
				distributions: distributionConfigs,
				modelBytecode: modelBytecode,
				iterations: iterations,
				seed: seed
			)
			return SimulationResults(values: gpuResults.map { Double($0) }, usedGPU: true)
		} catch { // logging: GPU failed, fall back to CPU
			notes.append("GPU execution failed: \(error). Fell back to CPU execution.")
			return nil
		}
	}

	/// Async twin of ``attemptGPUExecution(notes:)`` — awaits GPU completion
	/// without blocking the calling thread.
	private func attemptGPUExecutionAsync(notes: inout [String]) async throws -> SimulationResults? {
		guard enableGPU && iterations >= 1000, let gpu = gpuDevice else { return nil }
		guard let distributionConfigs = getGPUDistributionConfigs() else {
			notes.append("Inputs are not GPU-compatible (unsupported distributions or correlation matrix). Using CPU execution.")
			return nil
		}
		guard let modelBytecode = compileModelForGPU() else {
			notes.append("Could not compile model for GPU (unsupported operations or closure-based). Using CPU execution.")
			return nil
		}
		do {
			let gpuResults = try await gpu.runSimulation(
				distributions: distributionConfigs,
				modelBytecode: modelBytecode,
				iterations: iterations,
				seed: seed
			)
			return SimulationResults(values: gpuResults.map { Double($0) }, usedGPU: true)
		} catch is CancellationError {
			throw CancellationError()
		} catch { // logging: GPU failed, fall back to CPU
			notes.append("GPU execution failed: \(error). Fell back to CPU execution.")
			return nil
		}
	}
	#endif

	// MARK: - Correlated Variables

	/// Runs a Monte Carlo simulation with correlated input variables.
	///
	/// This method allows you to model dependencies between uncertain variables
	/// using a correlation matrix. It uses Cholesky decomposition to generate
	/// correlated random samples that preserve the specified correlation structure.
	///
	/// ## Correlation Matrix Requirements
	///
	/// The correlation matrix must:
	/// - Be square (n×n for n inputs)
	/// - Be symmetric: matrix[i][j] == matrix[j][i]
	/// - Have unit diagonal: matrix[i][i] == 1.0
	/// - Have bounded values: -1.0 ≤ matrix[i][j] ≤ 1.0
	/// - Be positive semi-definite
	///
	/// ## Example
	///
	/// ```swift
	/// // Model revenue with positively correlated costs
	/// let revenue = SimulationInput(name: "Revenue",
	///     distribution: DistributionNormal(1_000_000, 100_000))
	/// let costs = SimulationInput(name: "Costs",
	///     distribution: DistributionNormal(700_000, 50_000))
	///
	/// // 70% correlation between revenue and costs
	/// let correlation = [
	///     [1.0, 0.7],
	///     [0.7, 1.0]
	/// ]
	///
	/// let simulation = MonteCarloSimulation()
	/// let results = try simulation.runCorrelated(
	///     inputs: [revenue, costs],
	///     correlationMatrix: correlation,
	///     iterations: 10_000
	/// ) { samples in
	///     return samples[0] - samples[1]  // Profit = Revenue - Costs
	/// }
	/// ```
	///
	/// ## Determinism
	///
	/// Pass `seed` to make the run reproducible. Both randomness sources — the independent
	/// draws from each input's distribution and the correlated normals that rank them — are
	/// taken from a single seeded ``Xoshiro256StarStar``, in that order, so the same seed
	/// reproduces the whole sample. Every input's distribution must conform to
	/// ``SeedableDistribution``; an input built from a custom sampler throws
	/// `SimulationError.seedingUnsupported` rather than silently losing determinism, which
	/// is the same rule the uncorrelated path applies.
	///
	/// - Parameters:
	///   - inputs: Array of uncertain input variables
	///   - correlationMatrix: n×n correlation matrix where n = inputs.count
	///   - iterations: Number of simulation iterations to run
	///   - seed: Optional seed making the run reproducible; `nil` draws from the system source
	///   - calculation: Function that computes outcome from correlated samples
	/// - Returns: Complete simulation results with statistics and percentiles
	/// - Throws: `SimulationError` if validation fails, an input cannot honor `seed`, or the
	///   calculation produces invalid results
	public func runCorrelated(
		inputs: [SimulationInput],
		correlationMatrix: [[Double]],
		iterations: Int,
		seed: UInt64? = nil,
		calculation: @Sendable ([Double]) -> Double
	) throws -> SimulationResults {
		// Validate parameters
		guard iterations > 0 else {
			throw SimulationError.insufficientIterations
		}

		guard !inputs.isEmpty else {
			throw SimulationError.noInputs
		}

		// Validate correlation matrix dimensions
		guard correlationMatrix.count == inputs.count else {
			throw SimulationError.correlationDimensionMismatch
		}

		// Validate correlation matrix properties
		guard isValidCorrelationMatrix(correlationMatrix) else {
			throw SimulationError.invalidCorrelationMatrix
		}

		// Use Iman-Conover method to induce correlation:
		// 1. Generate independent samples from each distribution
		// 2. Generate correlated ranks using CorrelatedNormals
		// 3. Reorder samples according to correlated ranks

		// Seeded runs resolve every input up front, so an input that cannot honor the
		// seed fails before any sampling rather than producing a half-deterministic run.
		// `nil` here is what selects the unseeded path below.
		let seededSamplers = seed == nil
			? nil
			: try Self.resolveSeededSamplers(for: inputs)

		// Both randomness sources below draw from this one generator, in a fixed order
		// (all independent samples, then all correlated ranks), which is what makes the
		// whole run reproducible from `seed` alone. Unused when `seededSamplers` is nil.
		var generator = Xoshiro256StarStar(seed: seed ?? 0)

		// Step 1: Generate independent samples for each input
		var independentSamples: [[Double]] = []
		for (inputIndex, input) in inputs.enumerated() {
			var samples: [Double] = []
			samples.reserveCapacity(iterations)
			for _ in 0..<iterations {
				if let seededSamplers {
					samples.append(seededSamplers[inputIndex](&generator))
				} else {
					samples.append(input.sample())
				}
			}
			// Sort samples to enable rank-based reordering
			samples.sort()
			independentSamples.append(samples)
		}

		// Step 2: Generate correlated ranks
		let means = Array(repeating: 0.0, count: inputs.count)
		let correlatedNormals = try CorrelatedNormals(
			means: means,
			correlationMatrix: correlationMatrix
		)

		// Generate correlated uniform values for ranking
		var correlatedRanks: [[Double]] = Array(repeating: [], count: inputs.count)
		for i in 0..<inputs.count {
			correlatedRanks[i].reserveCapacity(iterations)
		}

		for _ in 0..<iterations {
			// Seeded runs continue the same stream the independent samples came from, so
			// the ranks that induce the correlation are reproducible too — seeding only
			// step 1 would give a deterministic sample set in a non-deterministic order.
			let correlatedSample = seededSamplers == nil
				? correlatedNormals.sample()
				: correlatedNormals.sample(using: &generator)
			for i in 0..<inputs.count {
				// Convert standard normal to uniform [0,1]
				let uniformValue = normalCDF(x: correlatedSample[i])
				correlatedRanks[i].append(uniformValue)
			}
		}

		// Step 3: Reorder samples and run calculations
		var outcomes: [Double] = []
		outcomes.reserveCapacity(iterations)

		for iteration in 0..<iterations {
			var sampledValues: [Double] = []
			sampledValues.reserveCapacity(inputs.count)

			for i in 0..<inputs.count {
				// Use the correlated rank to select from sorted samples
				let uniformRank = correlatedRanks[i][iteration]
				let index = Int(uniformRank * Double(iterations - 1))
				let clampedIndex = min(max(index, 0), iterations - 1)
				sampledValues.append(independentSamples[i][clampedIndex])
			}

			// Run calculation
			let outcome = calculation(sampledValues)

			// Validate outcome
			guard outcome.isFinite else {
				throw SimulationError.invalidModel(
					iteration: iteration,
					details: outcome.isNaN ? "NaN result" : "Infinite result"
				)
			}

			outcomes.append(outcome)
		}

		return SimulationResults(values: outcomes)
	}

	// MARK: - GPU Support

	#if canImport(Metal)
	/// Checks if the simulation inputs are GPU-compatible
	///
	/// GPU-compatible distributions:
	/// - DistributionNormal
	/// - DistributionUniform
	/// - DistributionTriangular
	/// - DistributionExponential
	/// - DistributionLogNormal
	///
	/// - Returns: true if all inputs are GPU-compatible
	private func areInputsGPUCompatible() -> Bool {
		for input in inputs {
			guard let dist = input.originalDistribution else {
				return false  // Custom sampler, not GPU-compatible
			}
			// Check if distribution is one of the supported types
			if !(dist is DistributionNormal<Double> ||
				 dist is DistributionUniform<Double> ||
				 dist is DistributionTriangular<Double> ||
				 dist is DistributionExponential<Double> ||
				 dist is DistributionLogNormal<Double>) {
				return false
			}

			// A triangular whose parameters the CPU sampler refuses is not GPU-compatible
			// either, and saying so here is what keeps the two backends agreeing.
			//
			// `triangularDistribution(low:high:base:)` returns NaN for transposed bounds or a
			// mode outside the range. The Metal kernel has no such check — it computes
			// `fc = (mode - min) / (max - min)` and branches on it, so transposed bounds send
			// the `u < fc` arm to `min + sqrt(u * (max - min) * (mode - min))`, which lands
			// *above* the upper bound, and a mode outside the range makes `fc > 1` so that arm
			// is taken every time. That is the defect `Distribution.triangular` was fixed for
			// in `BusinessMathDSL`, in a shader no Swift precondition can reach.
			//
			// `DistributionTriangular.init` stores its parameters without validating, and its
			// own `pdf` already guards `b > a, c >= a, c <= b` and returns NaN — so the type
			// states the requirement in one place and not the other. Declining here routes the
			// model to the CPU sampler, which refuses it loudly, instead of to a kernel that
			// answers quietly and wrongly.
			if let triangular = dist as? DistributionTriangular<Double> {
				guard triangular.low.isFinite, triangular.high.isFinite, triangular.base.isFinite,
					  triangular.low <= triangular.high,
					  triangular.base >= triangular.low,
					  triangular.base <= triangular.high else {
					return false
				}
			}
		}
		return true
	}

	/// Extracts GPU distribution configurations from inputs
	///
	/// Maps SimulationInput distributions to GPU-compatible format:
	/// - Normal(mean, stdDev) → (type: 0, params: (mean, stdDev, 0))
	/// - Uniform(min, max) → (type: 1, params: (min, max, 0))
	/// - Triangular(min, max, mode) → (type: 2, params: (min, max, mode))
	/// - Exponential(λ) → (type: 3, params: (λ, 0, 0))
	/// - LogNormal(mean, stdDev) → (type: 4, params: (mean, stdDev, 0))
	///
	/// - Returns: Array of (type, params) tuples for GPU
	private func getGPUDistributionConfigs() -> [(type: Int32, params: (Float, Float, Float))]? {
		guard areInputsGPUCompatible() else { return nil }

		var configs: [(type: Int32, params: (Float, Float, Float))] = []

		for input in inputs {
			guard let dist = input.originalDistribution else {
				return nil  // Custom sampler
			}

			if let normal = dist as? DistributionNormal<Double> {
				// Normal distribution: type = 0
				configs.append((type: 0, params: (Float(normal.mean), Float(normal.stdDev), 0.0)))
			} else if let uniform = dist as? DistributionUniform<Double> {
				// Uniform distribution: type = 1
				configs.append((type: 1, params: (Float(uniform.min), Float(uniform.max), 0.0)))
			} else if let triangular = dist as? DistributionTriangular<Double> {
				// Triangular distribution: type = 2
				configs.append((type: 2, params: (Float(triangular.low), Float(triangular.high), Float(triangular.base))))
			} else if let exponential = dist as? DistributionExponential<Double> {
				// Exponential distribution: type = 3
				configs.append((type: 3, params: (Float(exponential.λ), 0.0, 0.0)))
			} else if let lognormal = dist as? DistributionLogNormal<Double> {
				// Lognormal distribution: type = 4
				configs.append((type: 4, params: (Float(lognormal.logMean), Float(lognormal.logStdDev), 0.0)))
			} else {
				return nil  // Unsupported distribution
			}
		}

		return configs
	}

	/// Compiles the model function into GPU bytecode
	///
	/// If an expression model is present, returns its pre-compiled GPU bytecode.
	/// For closure-based models, returns nil (triggers CPU fallback).
	///
	/// - Returns: Array of bytecode operations or nil if not GPU-compatible
	private func compileModelForGPU() -> [(opcode: Int32, arg1: Int32, arg2: Float)]? {
		// If we have an expression model, use its pre-compiled bytecode
		guard let expressionModel = self.expressionModel else {
			// Closure-based model - cannot compile to GPU bytecode
			return nil
		}

		// Get GPU-compatible bytecode from expression model
		let bytecode = expressionModel.gpuBytecode()

		// Validate bytecode is not empty
		guard !bytecode.isEmpty else {
			return nil
		}

		return bytecode
	}
	#endif
}
