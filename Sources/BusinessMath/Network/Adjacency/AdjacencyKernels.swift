//
//  AdjacencyKernels.swift
//  BusinessMath
//
//  One kernel per algorithm, generic over the adjacency. The WeightedGraph entries run them over
//  the graph itself (which cannot fail, so no `try`); the `adjacency:` entries run them over a
//  MeteredAdjacency, which checks cancellation and the deadline as it reads.
//
//  Each kernel is the loop the WeightedGraph entry ran before the protocol existed, transcribed
//  with every addition in the same order, so stored metric records keep their bits (the golden
//  measures and AdjacencyAgreementTests check it). Validation of parameters and the mapping of
//  results to nodes stay in the entries.
//

import Foundation

/// How a power iteration ended, with its iterate.
struct IterationRun: Sendable {
	let iterations: Int
	let converged: Bool
	let residual: Double
	let scores: [Double]
}

enum AdjacencyKernels {

	// MARK: - Degree

	/// Each node's outgoing strength (weighted) or neighbour count.
	static func degree<G: GraphAdjacency>(_ graph: G, weighted: Bool) throws(G.ReadFailure) -> [Double] {
		var scores: [Double] = []
		scores.reserveCapacity(graph.nodeCount)
		for node in 0..<graph.nodeCount {
			let degree = try graph.degree(of: node, direction: .outgoing)
			scores.append(weighted ? degree.weight : Double(degree.count))
		}
		return scores
	}

	// MARK: - Eigenvector

	/// The number of weakly connected components read through ties of positive weight.
	static func positiveTieComponentCount<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> Int {
		let count = graph.nodeCount
		var seen = [Bool](repeating: false, count: count)
		var components = 0
		let directions: [AdjacencyDirection] = graph.isDirected ? [.outgoing, .incoming] : [.outgoing]
		for start in 0..<count where !seen[start] {
			components += 1
			seen[start] = true
			var queue = [start]
			var head = 0
			while head < queue.count {
				let node = queue[head]
				head += 1
				for direction in directions {
					try graph.forEachNeighbour(of: node, direction: direction) { neighbour, weight in
						if weight > 0 && !seen[neighbour] {
							seen[neighbour] = true
							queue.append(neighbour)
						}
						return true
					}
				}
			}
		}
		return components
	}

	/// Shifted power iteration on `A + shift·I`, score pulled along incoming edges, L2-normalised
	/// each pass, stopping on the L1 change; the iterate scaled so its largest entry is one.
	///
	/// The caller has checked that there are at least two nodes and that the graph is connected.
	static func eigenvector<G: GraphAdjacency>(
		_ graph: G, shift: Double, maxIterations: Int, tolerance: Double
	) throws(G.ReadFailure) -> IterationRun {
		let count = graph.nodeCount
		// Division safety: the entries answer an empty graph before calling; this keeps the kernel safe alone.
		guard count > 0 else { return IterationRun(iterations: 0, converged: true, residual: 0, scores: []) }
		var current = [Double](repeating: 1 / Double(count), count: count)
		var iterations = 0
		var converged = false
		var residual = 0.0
		for _ in 0..<max(1, maxIterations) {
			var next = current.map { $0 * shift }
			for index in 0..<count {
				try graph.forEachNeighbour(of: index, direction: .incoming) { neighbour, weight in
					next[index] += weight * current[neighbour]
					return true
				}
			}
			let norm = sqrt(next.reduce(0) { $0 + $1 * $1 })
			// Reached only if the products underflow (weights near 1e-300): `next` is zero, there is
			// nothing to normalise, and the uniform start stands (see Centrality.eigenvector).
			guard norm > 0 else {
				iterations += 1
				converged = true
				residual = 0
				break
			}
			for index in 0..<count { next[index] /= norm }

			var delta = 0.0
			for index in 0..<count { delta += abs(next[index] - current[index]) }
			current = next
			iterations += 1
			residual = delta
			if delta < tolerance {
				converged = true
				break
			}
		}
		let peak = current.max() ?? 0
		let scores = current.map { peak > 0 ? $0 / peak : 0 }
		return IterationRun(iterations: iterations, converged: converged, residual: residual, scores: scores)
	}

	// MARK: - PageRank

	/// Power iteration pushing each node's score along its outgoing edges in proportion to weight,
	/// dangling mass spread uniformly, stopping on the L1 change. The caller has checked the damping
	/// and that there is at least one node.
	static func pageRank<G: GraphAdjacency>(
		_ graph: G, damping: Double, maxIterations: Int, tolerance: Double
	) throws(G.ReadFailure) -> IterationRun {
		let count = graph.nodeCount
		// Division safety: the entries answer an empty graph before calling; this keeps the kernel safe alone.
		guard count > 0 else { return IterationRun(iterations: 0, converged: true, residual: 0, scores: []) }
		let teleport = (1 - damping) / Double(count)
		var current = [Double](repeating: 1 / Double(count), count: count)
		var degrees: [Double] = []
		degrees.reserveCapacity(count)
		for index in 0..<count { degrees.append(try graph.degree(of: index, direction: .outgoing).weight) }
		var iterations = 0
		var converged = false
		var residual = 0.0

		for _ in 0..<max(1, maxIterations) {
			var next = [Double](repeating: teleport, count: count)
			var danglingMass = 0.0
			for index in 0..<count where degrees[index] <= 0 {
				danglingMass += current[index]
			}
			let spread = damping * danglingMass / Double(count)
			for index in 0..<count { next[index] += spread }

			for index in 0..<count {
				let degree = degrees[index]
				guard degree > 0 else { continue }
				let share = damping * current[index] / degree
				try graph.forEachNeighbour(of: index, direction: .outgoing) { neighbour, weight in
					next[neighbour] += share * weight
					return true
				}
			}

			var delta = 0.0
			for index in 0..<count { delta += abs(next[index] - current[index]) }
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

	/// Brandes' accumulation over every source, by hop count along outgoing edges: each node's
	/// summed dependency, unscaled. On an undirected graph every pair is counted from both ends.
	static func betweenness<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		let count = graph.nodeCount
		var centrality = [Double](repeating: 0, count: count)
		for source in 0..<count {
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

	/// Wasserman-Faust closeness by hop count along outgoing edges: `(reached / (n - 1)) / mean
	/// distance`, zero for a node that reaches nobody. The caller has checked there are two nodes.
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

	// MARK: - Neighbourhood measures (undirected)

	/// The neighbours of `node`, in order.
	static func neighbours<G: GraphAdjacency>(_ graph: G, of node: Int) throws(G.ReadFailure) -> [(Int, Double)] {
		var row: [(Int, Double)] = []
		try graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, weight in
			row.append((neighbour, weight))
			return true
		}
		return row
	}

	/// The local clustering coefficient: tied pairs among a node's neighbours over all pairs.
	static func clustering<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double] {
		var scores = [Double](repeating: 0, count: graph.nodeCount)
		for index in 0..<graph.nodeCount {
			let around = try neighbours(graph, of: index).map(\.0)
			let degree = around.count
			guard degree > 1 else { continue }
			let aroundSet = Set(around)
			var links = 0
			for neighbour in around {
				try graph.forEachNeighbour(of: neighbour, direction: .outgoing) { other, _ in
					if other != index && aroundSet.contains(other) { links += 1 }
					return true
				}
			}
			// Each link inside the neighbourhood was counted from both ends.
			let possible = Double(degree * (degree - 1))
			guard possible > 0 else { continue }
			scores[index] = Double(links) / possible
		}
		return scores
	}

	/// Burt's constraint for each node with a tie of positive weight; `nil` for the others.
	static func constraint<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Double?] {
		let count = graph.nodeCount
		var scores = [Double?](repeating: nil, count: count)
		guard count > 0 else { return scores }
		var strengths: [Double] = []
		strengths.reserveCapacity(count)
		for node in 0..<count { strengths.append(try graph.degree(of: node, direction: .outgoing).weight) }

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

	/// Core numbers by repeatedly removing a node of least remaining degree (the lowest numbered
	/// among ties); weights ignored. O(n²): replaced by the bucket algorithm in step g2.
	static func kCore<G: GraphAdjacency>(_ graph: G) throws(G.ReadFailure) -> [Int] {
		let count = graph.nodeCount
		var degree: [Int] = []
		degree.reserveCapacity(count)
		for node in 0..<count { degree.append(try graph.degree(of: node, direction: .outgoing).count) }
		var core = [Int](repeating: 0, count: count)
		var removed = [Bool](repeating: false, count: count)
		for _ in 0..<count {
			var next = -1
			var lowest = Int.max
			for index in 0..<count where !removed[index] && degree[index] < lowest {
				lowest = degree[index]
				next = index
			}
			guard next >= 0 else { break }
			core[next] = lowest
			removed[next] = true
			try graph.forEachNeighbour(of: next, direction: .outgoing) { neighbour, _ in
				if !removed[neighbour] && degree[neighbour] > lowest { degree[neighbour] -= 1 }
				return true
			}
		}
		return core
	}

	// MARK: - Modularity and Louvain

	/// Modularity of a partition numbered densely `0..<communityCount`, at `resolution`, scaled by
	/// `total` (the graph's total edge weight): `Σ_c (in_c / 2) / m - γ (deg_c / 2m)²`, communities
	/// with an internal tie first in ascending order, then those without. Zero when `total` is not
	/// positive.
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

	/// Louvain with a fixed visiting order: nodes in number order, candidate communities ascending,
	/// a move only for a gain above 1e-12; communities numbered in order of their lowest node.
	/// `total` is the graph's total edge weight; at or below zero every node is its own community.
	static func louvain<G: GraphAdjacency>(
		_ graph: G, resolution: Double, maxPasses: Int, total: Double
	) throws(G.ReadFailure) -> [Int] {
		let count = graph.nodeCount
		guard count > 0 else { return [] }
		guard total > 0 else { return Array(0..<count) }

		var assignment = Array(0..<count)
		var levelNodes = Array(0..<count)
		var levelAdjacency: [[(Int, Double)]] = []
		levelAdjacency.reserveCapacity(count)
		for node in 0..<count { levelAdjacency.append(try neighbours(graph, of: node)) }
		var levelSelfLoops = [Double](repeating: 0, count: count)

		for _ in 0..<max(1, maxPasses) {
			let levelCount = levelNodes.count
			var community = Array(0..<levelCount)
			let degrees = (0..<levelCount).map { index in
				levelAdjacency[index].reduce(0) { $0 + $1.1 } + 2 * levelSelfLoops[index]
			}
			let totalWeight = degrees.reduce(0, +) / 2
			guard totalWeight > 0 else { break }
			var communityTotal = degrees

			var improved = false
			var moved = true
			var sweeps = 0
			while moved && sweeps < 50 {
				moved = false
				sweeps += 1
				for index in 0..<levelCount {
					let own = community[index]
					var weightTo: [Int: Double] = [:]
					for (neighbour, weight) in levelAdjacency[index] {
						weightTo[community[neighbour], default: 0] += weight
					}
					communityTotal[own] -= degrees[index]

					var bestCommunity = own
					var bestGain = (weightTo[own] ?? 0)
						- resolution * communityTotal[own] * degrees[index] / (2 * totalWeight)
					// Sorted, not dictionary order: Swift seeds its hasher per process.
					for candidate in weightTo.keys.sorted() where candidate != own {
						let weight = weightTo[candidate] ?? 0
						let gain = weight
							- resolution * communityTotal[candidate] * degrees[index] / (2 * totalWeight)
						if gain > bestGain + 1e-12 {
							bestGain = gain
							bestCommunity = candidate
						}
					}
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
			var renumbered: [Int: Int] = [:]
			for value in community where renumbered[value] == nil {
				renumbered[value] = renumbered.count
			}
			let compact = community.map { renumbered[$0] ?? 0 }
			for index in 0..<count {
				assignment[index] = compact[assignment[index]]
			}

			let newCount = renumbered.count
			guard newCount < levelCount else { break }
			var newAdjacency: [[Int: Double]] = Array(repeating: [:], count: newCount)
			var newSelfLoops = [Double](repeating: 0, count: newCount)
			for index in 0..<levelCount {
				let source = compact[index]
				newSelfLoops[source] += levelSelfLoops[index]
				for (neighbour, weight) in levelAdjacency[index] {
					let target = compact[neighbour]
					if source == target {
						newSelfLoops[source] += weight / 2
					} else {
						newAdjacency[source][target, default: 0] += weight
					}
				}
			}
			levelNodes = Array(0..<newCount)
			levelAdjacency = newAdjacency.map { Array($0) }
			levelSelfLoops = newSelfLoops
		}
		return assignment
	}
}
