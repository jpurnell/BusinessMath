//
//  AdjacencyAlgorithms.swift
//  BusinessMath
//
//  The `adjacency:` entries: every algorithm over any GraphAdjacency, with limits. They run the
//  kernels the WeightedGraph entries run, so on a WeightedGraph (or a CSRGraph built from one)
//  they give the WeightedGraph entries' numbers to the bit. Results are indexed by node number.
//

import Foundation

/// The convergence report the metric registry builds, for the same run.
private func report(_ run: IterationRun, tolerance: Double, maxIterations: Int) -> ConvergenceReport {
	ConvergenceReport(iterations: run.iterations, converged: run.converged, residual: run.residual,
					  tolerance: tolerance, maxIterations: max(1, maxIterations))
}

/// Refuses a directed adjacency for a measure defined on undirected graphs.
private func requireUndirected<G: GraphAdjacency>(_ graph: G, _ measure: String) throws(AlgorithmError) {
	guard !graph.isDirected else {
		throw AlgorithmError.invalidParameter("\(measure) is defined on an undirected adjacency")
	}
}

/// Refuses an adjacency whose node numbers do not fit the 32-bit results.
private func requireInt32Nodes<G: GraphAdjacency>(_ graph: G) throws(AlgorithmError) {
	guard graph.nodeCount <= Int(Int32.max) else {
		throw AlgorithmError.invalidParameter(
			"\(graph.nodeCount) nodes do not fit a 32-bit community or core number")
	}
}

extension Centrality {

	/// Each node's degree over an adjacency: its outgoing strength, or its number of neighbours.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 2), (from: 0, to: 2, weight: 1)],
	///                          directed: false)
	/// print(try await Centrality.degree(adjacency: graph))                   // [3.0, 2.0, 1.0]
	/// print(try await Centrality.degree(adjacency: graph, weighted: false))  // [2.0, 1.0, 1.0]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - weighted: Whether to sum weights (`true`) or count neighbours.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node.
	/// - Throws: ``AlgorithmError``: cancellation, the deadline, or the adjacency's own failure.
	public static func degree<G: GraphAdjacency>(
		adjacency graph: G, weighted: Bool = true, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double] {
		try AdjacencyKernels.degree(MeteredAdjacency(graph, limits: limits), weighted: weighted)
	}

	/// PageRank over an adjacency, with how the iteration ended.
	///
	/// The iteration ``pageRankConvergence(_:damping:maxIterations:tolerance:)`` runs: each node's
	/// score is pushed along its outgoing edges in proportion to their weights, the mass of a node
	/// with no outgoing weight is spread uniformly, and the loop stops when the L1 change between
	/// passes falls below `tolerance`. On an undirected adjacency every edge carries score both ways.
	///
	/// ```swift
	/// // a → b: the fixed point is 20/57 and 37/57.
	/// let graph = try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 1, weight: 1)], directed: true)
	/// let run = try await Centrality.pageRank(adjacency: graph)
	/// print(run.scores)                    // [0.3508..., 0.6491...]
	/// print(run.convergence.converged)     // true
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - damping: Probability of following an edge rather than teleporting, in `[0, 1)`.
	///   - maxIterations: Iteration ceiling; never fewer than one pass.
	///   - tolerance: Threshold on the L1 change per pass.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: A score per node, summing to one, and the convergence report.
	/// - Throws: ``AlgorithmError/measure(_:)`` with ``GraphMeasureError/invalidDamping(_:)``, checked
	///   first; cancellation, the deadline, or the adjacency's own failure.
	public static func pageRank<G: GraphAdjacency>(
		adjacency graph: G, damping: Double = 0.85, maxIterations: Int = 200, tolerance: Double = 1e-12,
		limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> (scores: [Double], convergence: ConvergenceReport) {
		guard damping.isFinite, damping >= 0, damping < 1 else {
			throw AlgorithmError.measure(.invalidDamping(damping))
		}
		let metered = try MeteredAdjacency(graph, limits: limits)
		guard graph.nodeCount > 0 else {
			return ([], report(IterationRun(iterations: 0, converged: true, residual: 0, scores: []),
							   tolerance: tolerance, maxIterations: maxIterations))
		}
		let run = try AdjacencyKernels.pageRank(
			metered, damping: damping, maxIterations: maxIterations, tolerance: tolerance)
		return (run.scores, report(run, tolerance: tolerance, maxIterations: maxIterations))
	}

	/// Eigenvector centrality over an adjacency, with how the iteration ended.
	///
	/// The iteration ``eigenvectorConvergence(_:maxIterations:tolerance:)`` runs: power iteration on
	/// `A + sI`, with `s` the mean strength, scores scaled so the largest is one. On a directed
	/// adjacency score flows along each edge from its source to its target, so this is the leading
	/// eigenvector of the transposed adjacency matrix, as ``Graph/eigenvectorCentrality(tolerance:maxIterations:)``.
	///
	/// ```swift
	/// let path = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
	///                         directed: false)
	/// let run = try await Centrality.eigenvector(adjacency: path)
	/// print(run.scores)   // [0.7071..., 1.0, 0.7071...]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency. It must be connected (weakly, if directed) through ties of
	///     positive weight.
	///   - maxIterations: Iteration ceiling; never fewer than one pass.
	///   - tolerance: Threshold on the L1 change per pass.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: A score per node, the largest one, and the convergence report.
	/// - Throws: ``AlgorithmError/measure(_:)`` with ``GraphMeasureError/disconnectedGraph(components:)``;
	///   cancellation, the deadline, or the adjacency's own failure.
	public static func eigenvector<G: GraphAdjacency>(
		adjacency graph: G, maxIterations: Int = 200, tolerance: Double = 1e-10, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> (scores: [Double], convergence: ConvergenceReport) {
		let metered = try MeteredAdjacency(graph, limits: limits)
		let count = graph.nodeCount
		guard count > 1 else {
			let run = IterationRun(iterations: 0, converged: true, residual: 0, scores: count == 1 ? [1] : [])
			return (run.scores, report(run, tolerance: tolerance, maxIterations: maxIterations))
		}
		let components = try AdjacencyKernels.positiveTieComponentCount(metered)
		guard components == 1 else { throw AlgorithmError.measure(.disconnectedGraph(components: components)) }
		let total = try metered.totalEdgeWeight()
		let shift = (graph.isDirected ? total : 2 * total) / Double(count)
		let run = try AdjacencyKernels.eigenvector(
			metered, shift: shift, maxIterations: maxIterations, tolerance: tolerance)
		return (run.scores, report(run, tolerance: tolerance, maxIterations: maxIterations))
	}

	/// Betweenness over an adjacency, by Brandes' algorithm on hop counts along outgoing edges.
	///
	/// Weights are ignored (they record strength, not distance). On an undirected adjacency each
	/// pair is counted once; on a directed one each ordered pair.
	///
	/// ```swift
	/// let path = try CSRGraph(nodeCount: 5, edges: (0..<4).map { (from: $0, to: $0 + 1, weight: 1.0) },
	///                         directed: false)
	/// print(try await Centrality.betweenness(adjacency: path, normalized: false))   // [0.0, 3.0, 4.0, 3.0, 0.0]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - normalized: Divide by the number of pairs not involving the node, `(n-1)(n-2)/2`
	///     undirected or `(n-1)(n-2)` directed.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node; all zero on a graph of at most two nodes.
	/// - Throws: Cancellation, the deadline, or the adjacency's own failure.
	public static func betweenness<G: GraphAdjacency>(
		adjacency graph: G, normalized: Bool = true, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double] {
		let metered = try MeteredAdjacency(graph, limits: limits)
		let count = graph.nodeCount
		guard count > 2 else { return [Double](repeating: 0, count: count) }
		let raw = try AdjacencyKernels.betweenness(metered)
		let pairs = Double((count - 1) * (count - 2))
		guard !graph.isDirected else {
			return raw.map { normalized && pairs > 0 ? $0 / pairs : $0 }
		}
		return raw.map { sum in
			// Each undirected pair was counted from both ends.
			var value = sum / 2
			if normalized, pairs > 0 { value /= (pairs / 2) }
			return value
		}
	}

	/// Closeness over an adjacency: Wasserman-Faust, `(reached / (n - 1)) / mean hop distance`
	/// along outgoing edges. Zero for a node that reaches nobody.
	///
	/// ```swift
	/// let path = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
	///                         directed: false)
	/// print(try await Centrality.closeness(adjacency: path))   // [0.666..., 1.0, 0.666...]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node; all zero on a graph of at most one node.
	/// - Throws: Cancellation, the deadline, or the adjacency's own failure.
	public static func closeness<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double] {
		let metered = try MeteredAdjacency(graph, limits: limits)
		guard graph.nodeCount > 1 else { return [Double](repeating: 0, count: graph.nodeCount) }
		return try AdjacencyKernels.closeness(metered)
	}

	/// Harmonic centrality over an adjacency: the sum of reciprocal hop distances along outgoing
	/// edges, divided by `n - 1`. Unreachable nodes add nothing.
	///
	/// ```swift
	/// let path = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
	///                         directed: false)
	/// print(try await Centrality.harmonic(adjacency: path))   // [0.75, 1.0, 0.75]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node; all zero on a graph of at most one node.
	/// - Throws: Cancellation, the deadline, or the adjacency's own failure.
	public static func harmonic<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double] {
		let metered = try MeteredAdjacency(graph, limits: limits)
		guard graph.nodeCount > 1 else { return [Double](repeating: 0, count: graph.nodeCount) }
		return try AdjacencyKernels.harmonic(metered)
	}

	/// The local clustering coefficient over an undirected adjacency: the fraction of a node's
	/// neighbour pairs that are themselves tied. Zero for fewer than two neighbours; a zero-weight
	/// tie counts as a neighbour.
	///
	/// ```swift
	/// let triangle = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1),
	///                                                   (from: 0, to: 2, weight: 1)], directed: false)
	/// print(try await Centrality.clustering(adjacency: triangle))   // [1.0, 1.0, 1.0]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; must be undirected.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a directed adjacency; cancellation, the
	///   deadline, or the adjacency's own failure.
	public static func clustering<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double] {
		try requireUndirected(graph, "clustering")
		return try AdjacencyKernels.clustering(MeteredAdjacency(graph, limits: limits))
	}
}

extension Community {

	/// Louvain community detection over an undirected adjacency, with the partition's modularity.
	///
	/// The search ``louvain(_:resolution:maxPasses:)`` runs: nodes visited in number order,
	/// candidate communities in ascending order, a move only for a gain above 1e-12.
	///
	/// ```swift
	/// // Two triangles joined by one edge.
	/// let graph = try CSRGraph(
	///     nodeCount: 6,
	///     edges: [(0, 1), (1, 2), (0, 2), (3, 4), (4, 5), (3, 5), (2, 3)].map { (from: $0.0, to: $0.1, weight: 1.0) },
	///     directed: false)
	/// let found = try await Community.louvain(adjacency: graph)
	/// print(found.communities)   // [0, 0, 0, 1, 1, 1]
	/// print(found.modularity)    // 0.357... (5/14)
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; must be undirected.
	///   - resolution: Above 1 favours smaller communities, below 1 larger.
	///   - maxPasses: Ceiling on collapse rounds; below one is run as one.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: Each node's community, numbered in order of the lowest node each contains, and the
	///   modularity of that partition at `resolution`. With no edge weight every node is its own
	///   community and the modularity is zero.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a directed adjacency or more nodes than
	///   32-bit numbers hold; cancellation, the deadline, or the adjacency's own failure.
	public static func louvain<G: GraphAdjacency>(
		adjacency graph: G, resolution: Double = 1.0, maxPasses: Int = 20, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> (communities: [Int32], modularity: Double) {
		try requireUndirected(graph, "Louvain")
		try requireInt32Nodes(graph)
		let metered = try MeteredAdjacency(graph, limits: limits)
		let total = try metered.totalEdgeWeight()
		let assignment = try AdjacencyKernels.louvain(metered, resolution: resolution, maxPasses: maxPasses, total: total)
		let communityCount = (assignment.max() ?? -1) + 1
		let quality = try AdjacencyKernels.modularity(
			metered, communities: assignment, communityCount: communityCount, total: total, resolution: resolution)
		return (assignment.map { Int32(truncatingIfNeeded: $0) }, quality)
	}

	/// The modularity of a partition of an undirected adjacency, at a resolution.
	///
	/// `Σ_c (in_c / 2m) - γ (deg_c / 2m)²`, with `m` the total edge weight. At resolution one this is
	/// ``modularity(_:partition:)``, to the bit on the same graph and partition.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 1, weight: 1), (from: 2, to: 3, weight: 1),
	///                                                (from: 1, to: 2, weight: 1)], directed: false)
	/// print(try await Community.modularity(adjacency: graph, of: [0, 0, 1, 1]))   // 0.1666...
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; must be undirected.
	///   - communities: Each node's community, any non-negative numbers.
	///   - resolution: The weight of the expected term; one is the standard modularity.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: The modularity; zero for a graph with no edge weight.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a directed adjacency, a partition whose
	///   length is not the node count, or a negative community; cancellation, the deadline, or the
	///   adjacency's own failure.
	public static func modularity<G: GraphAdjacency>(
		adjacency graph: G, of communities: [Int32], resolution: Double = 1.0, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> Double {
		try requireUndirected(graph, "modularity")
		guard communities.count == graph.nodeCount else {
			throw AlgorithmError.invalidParameter(
				"the partition has \(communities.count) entries for \(graph.nodeCount) nodes")
		}
		guard communities.allSatisfy({ $0 >= 0 }) else {
			throw AlgorithmError.invalidParameter("a community number is negative")
		}
		let metered = try MeteredAdjacency(graph, limits: limits)
		// Renumber densely, keeping the ascending order the sums are added in.
		let distinct = Set(communities).sorted()
		var rank: [Int32: Int] = [:]
		rank.reserveCapacity(distinct.count)
		for (offset, community) in distinct.enumerated() { rank[community] = offset }
		let dense = communities.map { rank[$0] ?? 0 }
		return try AdjacencyKernels.modularity(
			metered, communities: dense, communityCount: distinct.count,
			total: metered.totalEdgeWeight(), resolution: resolution)
	}

	/// Core numbers over an undirected adjacency: the largest `k` for which a node survives
	/// repeatedly removing every node with fewer than `k` neighbours. Weights are ignored.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1),
	///                                                (from: 0, to: 2, weight: 1), (from: 2, to: 3, weight: 1)],
	///                          directed: false)
	/// print(try await Community.kCore(adjacency: graph))   // [2, 2, 2, 1]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; must be undirected.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One core number per node.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a directed adjacency or more nodes than
	///   32-bit numbers hold; cancellation, the deadline, or the adjacency's own failure.
	public static func kCore<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Int32] {
		try requireUndirected(graph, "k-core")
		try requireInt32Nodes(graph)
		return try AdjacencyKernels.kCore(MeteredAdjacency(graph, limits: limits)).map { Int32(truncatingIfNeeded: $0) }
	}

	/// Connected components over an adjacency, weakly connected if directed: every edge connects,
	/// whatever its weight.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 1, to: 0, weight: 1)], directed: true)
	/// print(try await Community.connectedComponents(adjacency: graph))   // [0, 0, 1]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: Each node's component, numbered in order of the lowest node each contains.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for more nodes than 32-bit numbers hold;
	///   cancellation, the deadline, or the adjacency's own failure.
	public static func connectedComponents<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Int32] {
		try requireInt32Nodes(graph)
		return try AdjacencyKernels.connectedComponents(MeteredAdjacency(graph, limits: limits))
			.map { Int32(truncatingIfNeeded: $0) }
	}
}

extension Brokerage {

	/// Burt's constraint over an undirected adjacency: ``constraint(_:)``, by node number.
	///
	/// ```swift
	/// let star = try CSRGraph(nodeCount: 4, edges: (1...3).map { (from: 0, to: $0, weight: 1.0) }, directed: false)
	/// print(try await Brokerage.constraint(adjacency: star))   // [Optional(0.333...), Optional(1.0), ...]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; must be undirected.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: One value per node, `nil` for a node with no tie of positive weight.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a directed adjacency; cancellation, the
	///   deadline, or the adjacency's own failure.
	public static func constraint<G: GraphAdjacency>(
		adjacency graph: G, limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> [Double?] {
		try requireUndirected(graph, "Burt's constraint")
		return try AdjacencyKernels.constraint(MeteredAdjacency(graph, limits: limits))
	}
}

extension DiffusionGraph {

	/// Flattens an adjacency's outgoing rows, as ``init(_:)`` flattens a ``WeightedGraph``.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
	///                          directed: false)
	/// let flat = DiffusionGraph(adjacency: graph)
	/// print(flat.neighbours(of: 1).count)   // 2
	/// ```
	///
	/// - Parameter graph: The adjacency.
	/// - Throws: What the adjacency's reads throw; nothing for an in-memory graph.
	public init<G: GraphAdjacency>(adjacency graph: G) throws(G.ReadFailure) {
		let n = graph.nodeCount
		var offsets = [Int](repeating: 0, count: n + 1)
		var targets: [Int] = []
		var weights: [Double] = []
		var degrees = [Double](repeating: 0, count: n)
		var largest = 0.0
		for node in 0..<n {
			try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, weight in
				targets.append(neighbour)
				weights.append(weight)
				degrees[node] += weight
				largest = max(largest, weight)
				return true
			}
			offsets[node + 1] = targets.count
		}
		self.init(nodeCount: n, offsets: offsets, targets: targets, weights: weights,
				  weightedDegree: degrees, maxWeight: largest)
	}
}
