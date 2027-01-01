//
//  AdjacencyKernels.swift
//  BusinessMath
//
//  One kernel per algorithm, generic over the adjacency. The WeightedGraph entries run them over
//  the graph itself (which cannot fail, so no `try`); the `adjacency:` entries run them over a
//  MeteredAdjacency, which checks cancellation and the deadline as it reads.
//
//  Every addition a stored metric record depends on is made in the order the WeightedGraph entry
//  made it before the protocol existed, so stored records keep their bits (the golden measures and
//  AdjacencyAgreementTests check it). Validation of parameters and the mapping of results to nodes
//  stay in the entries.
//
//  Everything here is inlinable, so a caller in another module (a graph database's adjacency)
//  gets the kernels compiled for its own type rather than run through generic metadata on every
//  edge (ADR-011's addendum measured that at twelve times on another toolkit).
//

import Foundation

/// How a power iteration ended, with its iterate.
@usableFromInline
struct IterationRun: Sendable {
	@usableFromInline let iterations: Int
	@usableFromInline let converged: Bool
	@usableFromInline let residual: Double
	@usableFromInline let scores: [Double]

	@inlinable
	init(iterations: Int, converged: Bool, residual: Double, scores: [Double]) {
		self.iterations = iterations
		self.converged = converged
		self.residual = residual
		self.scores = scores
	}

	/// Nothing to iterate.
	@usableFromInline static let empty = IterationRun(iterations: 0, converged: true, residual: 0, scores: [])
}

@usableFromInline
enum AdjacencyKernels {

	// MARK: - Degree

	/// The outgoing strength (weighted) or neighbour count of each node in `range`.
	@inlinable
	static func degreeRows<G: GraphAdjacency>(
		_ graph: G, _ range: Range<Int>, weighted: Bool
	) throws(G.ReadFailure) -> [Double] {
		var scores: [Double] = []
		scores.reserveCapacity(range.count)
		for node in range {
			let degree = try graph.degree(of: node, direction: .outgoing)
			scores.append(weighted ? degree.weight : Double(degree.count))
		}
		return scores
	}

	/// Each node's outgoing strength (weighted) or neighbour count.
	@inlinable
	static func degree<G: GraphAdjacency>(_ graph: G, weighted: Bool) throws(G.ReadFailure) -> [Double] {
		try degreeRows(graph, 0..<graph.nodeCount, weighted: weighted)
	}

	/// ``degree(_:weighted:)`` on up to `tasks` tasks.
	@inlinable
	static func degree<Base: GraphAdjacency>(
		_ graph: MeteredAdjacency<Base>, weighted: Bool, tasks: Int
	) async throws(AlgorithmError) -> [Double] {
		try await ParallelRows.map(count: graph.nodeCount, tasks: tasks) { range throws(AlgorithmError) in
			try degreeRows(graph, range, weighted: weighted)
		}
	}

	// MARK: - Eigenvector

	/// The number of weakly connected components read through ties of positive weight.
	@inlinable
	static func positiveTieComponentCount<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> Int {
		try positiveTieComponents(graph).count
	}

	/// The weakly connected components read through ties of positive weight, each as its nodes in
	/// ascending order, ordered by their lowest node. A node with no such tie is a component of one.
	@inlinable
	static func positiveTieComponents<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [[Int]] {
		let count = graph.nodeCount
		var seen = [Bool](repeating: false, count: count)
		var groups: [[Int]] = []
		let directions: [AdjacencyDirection] = graph.isDirected ? [.outgoing, .incoming] : [.outgoing]
		for start in 0..<count where !seen[start] {
			seen[start] = true
			var members = [start]
			var head = 0
			while head < members.count {
				let node = members[head]
				head += 1
				for direction in directions {
					try graph.forEachNeighbour(of: node, direction: direction) { neighbour, weight in
						if weight > 0 && !seen[neighbour] {
							seen[neighbour] = true
							members.append(neighbour)
						}
						return true
					}
				}
			}
			groups.append(members.sorted())
		}
		return groups
	}

	/// One pass of the shifted iteration for the nodes in `range`: `shift · x_i + Σ w · x_j` over the
	/// node's incoming neighbours `j`, added in neighbour order.
	@inlinable
	static func eigenvectorRows<G: GraphAdjacency>(
		_ graph: G, _ range: Range<Int>, shift: Double, current: [Double]
	) throws(G.ReadFailure) -> [Double] {
		var out: [Double] = []
		out.reserveCapacity(range.count)
		for index in range {
			var value = current[index] * shift
			try graph.forEachNeighbour(of: index, direction: .incoming) { neighbour, weight in
				value += weight * current[neighbour]
				return true
			}
			out.append(value)
		}
		return out
	}

	/// Normalises a pass and measures its change: the serial reduction after each pass, in node order.
	/// Returns `nil` when the pass underflowed to zero (weights near 1e-300), where there is nothing to
	/// normalise and the uniform start stands.
	@inlinable
	static func normalise(_ next: inout [Double], against current: [Double]) -> Double? {
		let norm = sqrt(next.reduce(0) { $0 + $1 * $1 })
		guard norm > 0 else { return nil }
		for index in next.indices { next[index] /= norm }
		var delta = 0.0
		for index in next.indices { delta += abs(next[index] - current[index]) }
		return delta
	}

	/// The iterate scaled so its largest entry is one (zero everywhere if none is positive).
	@inlinable
	static func scaledToPeak(_ run: IterationRun) -> IterationRun {
		let peak = run.scores.max() ?? 0
		return IterationRun(iterations: run.iterations, converged: run.converged, residual: run.residual,
							scores: run.scores.map { peak > 0 ? $0 / peak : 0 })
	}

	/// Shifted power iteration on `A + shift·I`, score pulled along incoming edges, L2-normalised
	/// each pass, stopping on the L1 change; the iterate scaled so its largest entry is one.
	///
	/// The caller has checked that the graph is connected.
	@inlinable
	static func eigenvector<G: GraphAdjacency>(
		_ graph: G, shift: Double, maxIterations: Int, tolerance: Double
	) throws(G.ReadFailure) -> IterationRun {
		let count = graph.nodeCount
		// Division safety: the entries answer an empty graph before calling; this keeps the kernel safe alone.
		guard count > 0 else { return .empty }
		var current = [Double](repeating: 1 / Double(count), count: count)
		var iterations = 0
		var converged = false
		var residual = 0.0
		for _ in 0..<max(1, maxIterations) {
			var next = try eigenvectorRows(graph, 0..<count, shift: shift, current: current)
			iterations += 1
			guard let delta = normalise(&next, against: current) else {
				converged = true
				residual = 0
				break
			}
			current = next
			residual = delta
			if delta < tolerance {
				converged = true
				break
			}
		}
		return scaledToPeak(IterationRun(iterations: iterations, converged: converged, residual: residual, scores: current))
	}

	/// ``eigenvector(_:shift:maxIterations:tolerance:)`` with each pass on up to `tasks` tasks; the
	/// same bits at any number of tasks.
	@inlinable
	static func eigenvector<Base: GraphAdjacency>(
		_ graph: MeteredAdjacency<Base>, shift: Double, maxIterations: Int, tolerance: Double, tasks: Int
	) async throws(AlgorithmError) -> IterationRun {
		let count = graph.nodeCount
		guard count > 0 else { return .empty }
		var current = [Double](repeating: 1 / Double(count), count: count)
		var iterations = 0
		var converged = false
		var residual = 0.0
		for _ in 0..<max(1, maxIterations) {
			let previous = current
			var next = try await ParallelRows.map(count: count, tasks: tasks) { range throws(AlgorithmError) in
				try eigenvectorRows(graph, range, shift: shift, current: previous)
			}
			iterations += 1
			guard let delta = normalise(&next, against: current) else {
				converged = true
				residual = 0
				break
			}
			current = next
			residual = delta
			if delta < tolerance {
				converged = true
				break
			}
		}
		return scaledToPeak(IterationRun(iterations: iterations, converged: converged, residual: residual, scores: current))
	}

	// MARK: - PageRank

	/// What every node starts a pass with (teleport plus the spread dangling mass), and each node's
	/// share of its score per unit of outgoing weight. Serial, in node order.
	@inlinable
	static func pageRankPass(
		current: [Double], degrees: [Double], damping: Double, teleport: Double
	) -> (base: Double, shares: [Double]) {
		let count = current.count
		// Division safety: the kernels call this only for a graph with nodes.
		guard count > 0 else { return (teleport, []) }
		var danglingMass = 0.0
		for index in 0..<count where degrees[index] <= 0 {
			danglingMass += current[index]
		}
		let spread = damping * danglingMass / Double(count)
		var base = teleport
		base += spread
		var shares = [Double](repeating: 0, count: count)
		for index in 0..<count where degrees[index] > 0 {
			shares[index] = damping * current[index] / degrees[index]
		}
		return (base, shares)
	}

	/// One pass for the nodes in `range`, pulled along incoming edges in neighbour order from every
	/// neighbour with outgoing weight.
	///
	/// For each node this adds the same terms in the same order as pushing each node's share along
	/// its outgoing edges in node order (the loop stored records were made with), so the bits are
	/// the same; and no node's value depends on another's, so the pass can be split across tasks.
	@inlinable
	static func pageRankRows<G: GraphAdjacency>(
		_ graph: G, _ range: Range<Int>, base: Double, shares: [Double], degrees: [Double]
	) throws(G.ReadFailure) -> [Double] {
		var out: [Double] = []
		out.reserveCapacity(range.count)
		for index in range {
			var value = base
			try graph.forEachNeighbour(of: index, direction: .incoming) { neighbour, weight in
				if degrees[neighbour] > 0 { value += shares[neighbour] * weight }
				return true
			}
			out.append(value)
		}
		return out
	}

	/// The L1 change between passes, in node order.
	@inlinable
	static func change(_ next: [Double], _ current: [Double]) -> Double {
		var delta = 0.0
		for index in next.indices { delta += abs(next[index] - current[index]) }
		return delta
	}

	/// Each node's outgoing strength, in node order.
	@inlinable
	static func outgoingStrengths<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		var degrees: [Double] = []
		degrees.reserveCapacity(graph.nodeCount)
		for index in 0..<graph.nodeCount { degrees.append(try graph.degree(of: index, direction: .outgoing).weight) }
		return degrees
	}

	/// Power iteration moving each node's score along its outgoing edges in proportion to weight,
	/// dangling mass spread uniformly, stopping on the L1 change. The caller has checked the damping.
	@inlinable
	static func pageRank<G: GraphAdjacency>(
		_ graph: G, damping: Double, maxIterations: Int, tolerance: Double
	) throws(G.ReadFailure) -> IterationRun {
		let count = graph.nodeCount
		// Division safety: the entries answer an empty graph before calling; this keeps the kernel safe alone.
		guard count > 0 else { return .empty }
		let teleport = (1 - damping) / Double(count)
		var current = [Double](repeating: 1 / Double(count), count: count)
		let degrees = try outgoingStrengths(graph)
		var iterations = 0
		var converged = false
		var residual = 0.0
		for _ in 0..<max(1, maxIterations) {
			let pass = pageRankPass(current: current, degrees: degrees, damping: damping, teleport: teleport)
			let next = try pageRankRows(graph, 0..<count, base: pass.base, shares: pass.shares, degrees: degrees)
			let delta = change(next, current)
			current = next
			iterations += 1
			residual = delta
			if delta < tolerance {
				converged = true
				break
			}
		}
		return IterationRun(iterations: iterations, converged: converged, residual: residual, scores: current)
	}

	/// ``pageRank(_:damping:maxIterations:tolerance:)`` with each pass on up to `tasks` tasks; the
	/// same bits at any number of tasks.
	@inlinable
	static func pageRank<Base: GraphAdjacency>(
		_ graph: MeteredAdjacency<Base>, damping: Double, maxIterations: Int, tolerance: Double, tasks: Int
	) async throws(AlgorithmError) -> IterationRun {
		let count = graph.nodeCount
		guard count > 0 else { return .empty }
		let teleport = (1 - damping) / Double(count)
		var current = [Double](repeating: 1 / Double(count), count: count)
		let degrees = try await degree(graph, weighted: true, tasks: tasks)
		var iterations = 0
		var converged = false
		var residual = 0.0
		for _ in 0..<max(1, maxIterations) {
			let pass = pageRankPass(current: current, degrees: degrees, damping: damping, teleport: teleport)
			let next = try await ParallelRows.map(count: count, tasks: tasks) { range throws(AlgorithmError) in
				try pageRankRows(graph, range, base: pass.base, shares: pass.shares, degrees: degrees)
			}
			let delta = change(next, current)
			current = next
			iterations += 1
			residual = delta
			if delta < tolerance {
				converged = true
				break
			}
		}
		return IterationRun(iterations: iterations, converged: converged, residual: residual, scores: current)
	}

	// MARK: - Shortest-path measures (hops)

	/// The sources a measure is computed from: every node, or `pivots` of them drawn without
	/// replacement by SplitMix64(`seed`), in the order drawn. Callers send `pivots >= nodeCount` down
	/// the exact path instead, so a draw is always a proper sample.
	@inlinable
	static func sources(count: Int, sampling: PivotSampling) -> [Int] {
		guard case .pivots(let pivots, let seed) = sampling, pivots < count else { return Array(0..<count) }
		// A partial Fisher-Yates shuffle: position i takes a uniformly drawn node of those left.
		var pool = Array(0..<count)
		var generator = SplitMix64(seed: seed)
		for position in 0..<pivots {
			let pick = position + generator.uniform(below: count - position)
			pool.swapAt(position, pick)
		}
		return Array(pool[0..<pivots])
	}

	/// Brandes' accumulation over `sources`, by hop count along outgoing edges: each node's summed
	/// dependency, unscaled. On an undirected graph every pair is counted from both ends.
	@inlinable
	static func betweenness<G: GraphAdjacency>(_ graph: G, sources: [Int]) throws(G.ReadFailure) -> [Double] {
		let count = graph.nodeCount
		var centrality = [Double](repeating: 0, count: count)
		for source in sources {
			var stack: [Int] = []
			var predecessors: [[Int]] = Array(repeating: [], count: count)
			var pathCount = [Double](repeating: 0, count: count)
			var distance = [Int](repeating: -1, count: count)
			pathCount[source] = 1
			distance[source] = 0

			var queue = [source]
			var head = 0
			while head < queue.count {
				let node = queue[head]
				head += 1
				stack.append(node)
				try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in
					if distance[neighbour] < 0 {
						distance[neighbour] = distance[node] + 1
						queue.append(neighbour)
					}
					if distance[neighbour] == distance[node] + 1 {
						pathCount[neighbour] += pathCount[node]
						predecessors[neighbour].append(node)
					}
					return true
				}
			}

			var dependency = [Double](repeating: 0, count: count)
			for node in stack.reversed() {
				for predecessor in predecessors[node] {
					// pathCount is zero only for unreachable nodes, which never enter the stack.
					guard pathCount[node] > 0 else { continue }
					dependency[predecessor] +=
						(pathCount[predecessor] / pathCount[node]) * (1 + dependency[node])
				}
				if node != source { centrality[node] += dependency[node] }
			}
		}
		return centrality
	}

	/// Hop distances from `source` along `direction`, -1 where unreachable.
	@inlinable
	static func hops<G: GraphAdjacency>(
		_ graph: G, from source: Int, direction: AdjacencyDirection
	) throws(G.ReadFailure) -> [Int] {
		var distance = [Int](repeating: -1, count: graph.nodeCount)
		distance[source] = 0
		var queue = [source]
		var head = 0
		while head < queue.count {
			let node = queue[head]
			head += 1
			try graph.forEachNeighbour(of: node, direction: direction) { neighbour, _ in
				if distance[neighbour] < 0 {
					distance[neighbour] = distance[node] + 1
					queue.append(neighbour)
				}
				return true
			}
		}
		return distance
	}

	/// Wasserman-Faust closeness by hop count along outgoing edges: `(reached / (n - 1)) / mean
	/// distance`, zero for a node that reaches nobody. The caller has checked there are two nodes.
	@inlinable
	static func closeness<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		let count = graph.nodeCount
		var scores = [Double](repeating: 0, count: count)
		for source in 0..<count {
			var distance = [Int](repeating: -1, count: count)
			distance[source] = 0
			var queue = [source]
			var head = 0
			var total = 0
			var reached = 0
			while head < queue.count {
				let node = queue[head]
				head += 1
				try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in
					if distance[neighbour] < 0 {
						distance[neighbour] = distance[node] + 1
						total += distance[neighbour]
						reached += 1
						queue.append(neighbour)
					}
					return true
				}
			}
			guard reached > 0, total > 0 else { continue }
			let reachedCount = Double(reached)
			let meanDistance = Double(total) / reachedCount
			let others = Double(count - 1)
			guard meanDistance > 0, others > 0 else { continue }
			scores[source] = (reachedCount / others) / meanDistance
		}
		return scores
	}

	/// Harmonic centrality by hop count along outgoing edges: the sum of `1 / d` over reachable
	/// nodes, divided by `n - 1`. The caller has checked there are two nodes.
	@inlinable
	static func harmonic<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		let count = graph.nodeCount
		var scores = [Double](repeating: 0, count: count)
		for source in 0..<count {
			var distance = [Int](repeating: -1, count: count)
			distance[source] = 0
			var queue = [source]
			var head = 0
			var total = 0.0
			while head < queue.count {
				let node = queue[head]
				head += 1
				try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in
					if distance[neighbour] < 0 {
						distance[neighbour] = distance[node] + 1
						let hops = Double(distance[neighbour])
						// Distances out of a breadth-first search start at one.
						if hops > 0 {
							total += 1.0 / hops
							queue.append(neighbour)
						}
					}
					return true
				}
			}
			let others = Double(count - 1)
			guard others > 0 else { continue }
			scores[source] = total / others
		}
		return scores
	}

	/// Closeness and harmonic centrality estimated from `pivots`: a BFS from each pivot along
	/// incoming edges gives every node's hop distance *to* the pivot, and each node's measure is
	/// taken over the pivots other than itself as if they were all the other nodes (Eppstein-Wang).
	@inlinable
	static func sampledDistances<G: GraphAdjacency>(
		_ graph: G, pivots: [Int]
	) throws(G.ReadFailure) -> (closeness: [Double], harmonic: [Double]) {
		let count = graph.nodeCount
		var reached = [Int](repeating: 0, count: count)
		var total = [Int](repeating: 0, count: count)
		var inverse = [Double](repeating: 0, count: count)
		var others = [Int](repeating: pivots.count, count: count)
		for pivot in pivots {
			others[pivot] -= 1
			let distance = try hops(graph, from: pivot, direction: .incoming)
			for node in 0..<count where node != pivot && distance[node] > 0 {
				reached[node] += 1
				total[node] += distance[node]
				inverse[node] += 1.0 / Double(distance[node])
			}
		}
		var closeness = [Double](repeating: 0, count: count)
		var harmonic = [Double](repeating: 0, count: count)
		for node in 0..<count where others[node] > 0 {
			let sampled = Double(others[node])
			harmonic[node] = inverse[node] / sampled
			guard reached[node] > 0, total[node] > 0 else { continue }
			let reachedCount = Double(reached[node])
			let meanDistance = Double(total[node]) / reachedCount
			closeness[node] = (reachedCount / sampled) / meanDistance
		}
		return (closeness, harmonic)
	}

	// MARK: - Neighbourhood measures (undirected)

	/// The neighbours of `node`, in order.
	@inlinable
	static func neighbours<G: GraphAdjacency>(_ graph: G, of node: Int) throws(G.ReadFailure) -> [(Int, Double)] {
		var row: [(Int, Double)] = []
		try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, weight in
			row.append((neighbour, weight))
			return true
		}
		return row
	}

	/// The local clustering coefficient, by counting each triangle once.
	///
	/// Nodes are ordered by (neighbour count, number); each node keeps only its neighbours later in
	/// that order, and a triangle is found once, from its earliest corner. A node in `t` triangles
	/// has `2t` tied ordered pairs among its `d` neighbours, so its coefficient is `2t / (d(d-1))`:
	/// the same integer ratio as counting the pairs directly, in `O(m^1.5)` rather than
	/// `O(Σ d²)`. A zero-weight tie counts as a neighbour.
	@inlinable
	static func clustering<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		let count = graph.nodeCount
		var degree: [Int] = []
		degree.reserveCapacity(count)
		for node in 0..<count { degree.append(try graph.degree(of: node, direction: .outgoing).count) }
		func before(_ a: Int, _ b: Int) -> Bool { degree[a] != degree[b] ? degree[a] < degree[b] : a < b }

		// Each node's later neighbours, in one shared array.
		var offsets = [Int](repeating: 0, count: count + 1)
		var later: [Int32] = []
		for node in 0..<count {
			try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in
				if before(node, neighbour) { later.append(Int32(truncatingIfNeeded: neighbour)) }
				return true
			}
			offsets[node + 1] = later.count
		}

		var triangles = [Int](repeating: 0, count: count)
		var mark = [Int](repeating: -1, count: count)
		for u in 0..<count {
			for slot in offsets[u]..<offsets[u + 1] { mark[Int(later[slot])] = u }
			for slot in offsets[u]..<offsets[u + 1] {
				let v = Int(later[slot])
				for inner in offsets[v]..<offsets[v + 1] where mark[Int(later[inner])] == u {
					triangles[u] += 1
					triangles[v] += 1
					triangles[Int(later[inner])] += 1
				}
			}
		}

		var scores = [Double](repeating: 0, count: count)
		for node in 0..<count {
			let neighbours = degree[node]
			guard neighbours > 1 else { continue }
			let possible = Double(neighbours * (neighbours - 1))
			guard possible > 0 else { continue }
			scores[node] = Double(2 * triangles[node]) / possible
		}
		return scores
	}

	/// Burt's constraint for each node with a tie of positive weight; `nil` for the others.
	@inlinable
	static func constraint<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double?] {
		let count = graph.nodeCount
		var scores = [Double?](repeating: nil, count: count)
		guard count > 0 else { return scores }
		let strengths = try outgoingStrengths(graph)

		var direct = [Double](repeating: 0, count: count)
		var indirect = [Double](repeating: 0, count: count)
		var stamp = [Int](repeating: -1, count: count)
		for i in 0..<count {
			let strength = strengths[i]
			guard strength > 0 else { continue }
			let contacts = try neighbours(graph, of: i)
			for (j, weight) in contacts where weight > 0 {
				stamp[j] = i
				direct[j] = weight / strength
				indirect[j] = 0
			}
			for (q, weightIQ) in contacts where weightIQ > 0 {
				let share = direct[q]
				let strengthQ = strengths[q]
				try graph.forEachNeighbour(of: q, direction: .outgoing) { j, weightQJ in
					if j != i && stamp[j] == i {
						indirect[j] += share * (weightQJ / strengthQ)
					}
					return true
				}
			}
			var total = 0.0
			for (j, weight) in contacts where weight > 0 {
				let investment = direct[j] + indirect[j]
				total += investment * investment
			}
			scores[i] = total
		}
		return scores
	}

	// MARK: - Components and cores

	/// Weakly connected components, numbered in order of their lowest node; every edge connects,
	/// whatever its weight.
	@inlinable
	static func connectedComponents<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Int] {
		let count = graph.nodeCount
		var component = [Int](repeating: -1, count: count)
		var next = 0
		let directions: [AdjacencyDirection] = graph.isDirected ? [.outgoing, .incoming] : [.outgoing]
		for start in 0..<count where component[start] < 0 {
			component[start] = next
			var queue = [start]
			var head = 0
			while head < queue.count {
				let node = queue[head]
				head += 1
				for direction in directions {
					try graph.forEachNeighbour(of: node, direction: direction) { neighbour, _ in
						if component[neighbour] < 0 {
							component[neighbour] = next
							queue.append(neighbour)
						}
						return true
					}
				}
			}
			next += 1
		}
		return component
	}

	/// Core numbers by Batagelj and Zaversnik's bucket algorithm, `O(m)`: nodes are kept sorted by
	/// remaining degree in buckets, and removing the node of least degree moves each neighbour with a
	/// higher degree down one bucket. Weights ignored. A node's core number is unique, so this gives
	/// what peeling the least-degree node repeatedly gives.
	@inlinable
	static func kCore<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Int] {
		let count = graph.nodeCount
		guard count > 0 else { return [] }
		var degree: [Int] = []
		degree.reserveCapacity(count)
		for node in 0..<count { degree.append(try graph.degree(of: node, direction: .outgoing).count) }
		let largest = degree.max() ?? 0

		// bucketStart[d]: where the nodes of degree d begin in `order`.
		var bucketStart = [Int](repeating: 0, count: largest + 1)
		for d in degree { bucketStart[d] += 1 }
		var start = 0
		for d in 0...largest {
			let size = bucketStart[d]
			bucketStart[d] = start
			start += size
		}
		var position = [Int](repeating: 0, count: count)
		var order = [Int](repeating: 0, count: count)
		for node in 0..<count {
			position[node] = bucketStart[degree[node]]
			order[position[node]] = node
			bucketStart[degree[node]] += 1
		}
		for d in stride(from: largest, to: 0, by: -1) { bucketStart[d] = bucketStart[d - 1] }
		bucketStart[0] = 0

		for index in 0..<count {
			let node = order[index]
			let own = degree[node]
			try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in
				let theirs = degree[neighbour]
				if theirs > own {
					// Swap the neighbour with the first node of its bucket, then shrink the bucket past it.
					let first = bucketStart[theirs]
					let firstNode = order[first]
					if firstNode != neighbour {
						let at = position[neighbour]
						position[neighbour] = first
						order[first] = neighbour
						position[firstNode] = at
						order[at] = firstNode
					}
					bucketStart[theirs] += 1
					degree[neighbour] -= 1
				}
				return true
			}
		}
		return degree
	}

	// MARK: - Modularity and Louvain

	/// Modularity of a partition numbered densely `0..<communityCount`, at `resolution`, scaled by
	/// `total` (the graph's total edge weight): `Σ_c (in_c / 2) / m - γ (deg_c / 2m)²`, communities
	/// with an internal tie first in ascending order, then those without. Zero when `total` is not
	/// positive.
	@inlinable
	static func modularity<G: GraphAdjacency>(
		_ graph: G, communities: [Int], communityCount: Int, total: Double, resolution: Double
	) throws(G.ReadFailure) -> Double {
		guard total > 0 else { return 0 }
		var internalWeight = [Double](repeating: 0, count: communityCount)
		var hasInternal = [Bool](repeating: false, count: communityCount)
		var degreeSum = [Double](repeating: 0, count: communityCount)
		var hasDegree = [Bool](repeating: false, count: communityCount)
		for index in 0..<graph.nodeCount {
			let community = communities[index]
			degreeSum[community] += try graph.degree(of: index, direction: .outgoing).weight
			hasDegree[community] = true
			try graph.forEachNeighbour(of: index, direction: .outgoing) { neighbour, weight in
				if communities[neighbour] == community {
					internalWeight[community] += weight
					hasInternal[community] = true
				}
				return true
			}
		}
		var score = 0.0
		for community in 0..<communityCount where hasInternal[community] {
			// inside counts each internal edge twice, hence the halving.
			score += (internalWeight[community] / 2) / total
				- resolution * pow(degreeSum[community] / (2 * total), 2)
		}
		for community in 0..<communityCount where hasDegree[community] && !hasInternal[community] {
			score -= resolution * pow(degreeSum[community] / (2 * total), 2)
		}
		return score
	}

	/// One level of Louvain's graph: rows ascending by neighbour, and each node's self-loop weight.
	@usableFromInline
	struct LouvainLevel {
		@usableFromInline var offsets: [Int]
		@usableFromInline var targets: [Int]
		@usableFromInline var weights: [Double]
		@usableFromInline var selfLoops: [Double]

		@inlinable
		init(offsets: [Int], targets: [Int], weights: [Double], selfLoops: [Double]) {
			self.offsets = offsets
			self.targets = targets
			self.weights = weights
			self.selfLoops = selfLoops
		}

		@inlinable var count: Int { selfLoops.count }

		/// The level after collapsing each node into `compact[node]` (`0..<newCount`): a pair's weights
		/// added in node order then row order, rows ascending by target; ties inside a community become
		/// its self-loop, each internal edge met from both ends so halved.
		@inlinable
		func collapsed(into compact: [Int], newCount: Int) -> LouvainLevel {
			var selfLoops = [Double](repeating: 0, count: newCount)
			var sizes = [Int](repeating: 0, count: newCount + 1)
			for node in 0..<count {
				for slot in offsets[node]..<offsets[node + 1] where compact[targets[slot]] != compact[node] {
					sizes[compact[node] + 1] += 1
				}
			}
			for community in 0..<newCount { sizes[community + 1] += sizes[community] }
			// Entries grouped by source community, in encounter order.
			var fill = sizes
			var entryTarget = [Int](repeating: 0, count: sizes[newCount])
			var entryWeight = [Double](repeating: 0, count: sizes[newCount])
			for node in 0..<count {
				let source = compact[node]
				// The node's own self-loop first, then its row: the order the sums were always made in.
				selfLoops[source] += self.selfLoops[node]
				for slot in offsets[node]..<offsets[node + 1] {
					let target = compact[targets[slot]]
					if target == source {
						selfLoops[source] += weights[slot] / 2
					} else {
						entryTarget[fill[source]] = target
						entryWeight[fill[source]] = weights[slot]
						fill[source] += 1
					}
				}
			}
			var newOffsets = [Int](repeating: 0, count: newCount + 1)
			var newTargets: [Int] = []
			var newWeights: [Double] = []
			for source in 0..<newCount {
				// Stable: equal targets keep their encounter order, so their weights add in it.
				let run = (sizes[source]..<sizes[source + 1]).sorted {
					entryTarget[$0] != entryTarget[$1] ? entryTarget[$0] < entryTarget[$1] : $0 < $1
				}
				var previous = -1
				for entry in run {
					if entryTarget[entry] == previous, let last = newWeights.indices.last {
						newWeights[last] += entryWeight[entry]
					} else {
						newTargets.append(entryTarget[entry])
						newWeights.append(0 + entryWeight[entry])
						previous = entryTarget[entry]
					}
				}
				newOffsets[source + 1] = newTargets.count
			}
			return LouvainLevel(offsets: newOffsets, targets: newTargets, weights: newWeights, selfLoops: selfLoops)
		}
	}

	/// Louvain with a fixed visiting order: nodes in number order, candidate communities ascending,
	/// a move only for a gain above 1e-12; communities numbered in order of their lowest node.
	/// `total` is the graph's total edge weight; at or below zero every node is its own community.
	/// Each level's rows are ascending, so every sum is made in the same order on every run.
	@inlinable
	static func louvain<G: GraphAdjacency>(
		_ graph: G, resolution: Double, maxPasses: Int, total: Double
	) throws(G.ReadFailure) -> [Int] {
		let count = graph.nodeCount
		guard count > 0 else { return [] }
		guard total > 0 else { return Array(0..<count) }

		var assignment = Array(0..<count)
		var offsets = [Int](repeating: 0, count: count + 1)
		var targets: [Int] = []
		var weights: [Double] = []
		for node in 0..<count {
			try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, weight in
				targets.append(neighbour)
				weights.append(weight)
				return true
			}
			offsets[node + 1] = targets.count
		}
		var level = LouvainLevel(offsets: offsets, targets: targets, weights: weights,
								 selfLoops: [Double](repeating: 0, count: count))

		for _ in 0..<max(1, maxPasses) {
			let levelCount = level.count
			var community = Array(0..<levelCount)
			var degrees = [Double](repeating: 0, count: levelCount)
			for index in 0..<levelCount {
				var strength = 0.0
				for slot in level.offsets[index]..<level.offsets[index + 1] { strength += level.weights[slot] }
				degrees[index] = strength + 2 * level.selfLoops[index]
			}
			let totalWeight = degrees.reduce(0, +) / 2
			guard totalWeight > 0 else { break }
			var communityTotal = degrees

			// The weight from the node being moved to each neighbouring community, and which were touched.
			var weightTo = [Double](repeating: 0, count: levelCount)
			var touched = [Bool](repeating: false, count: levelCount)
			var candidates: [Int] = []

			var improved = false
			var moved = true
			var sweeps = 0
			while moved && sweeps < 50 {
				moved = false
				sweeps += 1
				for index in 0..<levelCount {
					let own = community[index]
					for slot in level.offsets[index]..<level.offsets[index + 1] {
						let target = community[level.targets[slot]]
						if !touched[target] {
							touched[target] = true
							weightTo[target] = 0
							candidates.append(target)
						}
						weightTo[target] += level.weights[slot]
					}
					communityTotal[own] -= degrees[index]

					var bestCommunity = own
					var bestGain = (touched[own] ? weightTo[own] : 0)
						- resolution * communityTotal[own] * degrees[index] / (2 * totalWeight)
					// Ascending, so ties go the same way on every run.
					candidates.sort()
					for candidate in candidates where candidate != own {
						let gain = weightTo[candidate]
							- resolution * communityTotal[candidate] * degrees[index] / (2 * totalWeight)
						if gain > bestGain + 1e-12 {
							bestGain = gain
							bestCommunity = candidate
						}
					}
					for candidate in candidates { touched[candidate] = false }
					candidates.removeAll(keepingCapacity: true)

					communityTotal[bestCommunity] += degrees[index]
					if bestCommunity != own {
						community[index] = bestCommunity
						moved = true
						improved = true
					}
				}
			}
			guard improved else { break }

			// Renumber in first-appearance order over the node sequence, then collapse.
			var renumbered = [Int](repeating: -1, count: levelCount)
			var newCount = 0
			for value in community where renumbered[value] < 0 {
				renumbered[value] = newCount
				newCount += 1
			}
			let compact = community.map { renumbered[$0] }
			for index in 0..<count {
				assignment[index] = compact[assignment[index]]
			}
			guard newCount < levelCount else { break }
			level = level.collapsed(into: compact, newCount: newCount)
		}
		return assignment
	}
}
