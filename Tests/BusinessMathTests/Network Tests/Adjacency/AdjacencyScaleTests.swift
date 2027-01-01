//
//  AdjacencyScaleTests.swift
//  BusinessMath
//
//  Step g2: parallel passes that give the same bits at any number of tasks, Dijkstra, pivot
//  sampling, the O(m) k-core and triangle-counting clustering checked against the plain
//  definitions, and eigenvector centrality by component over an adjacency.
//

import Foundation
import SwiftDeterminism
import Testing
@testable import BusinessMath

/// A connected random graph: a ring of `count` nodes plus `chords` random edges, weights in (0, 2].
private func randomGraph(count: Int, chords: Int, seed: UInt64, directed: Bool = false) throws -> CSRGraph {
	var generator = SplitMix64(seed: seed)
	var edges: [(from: Int, to: Int, weight: Double)] = (0..<count).map {
		(from: $0, to: ($0 + 1) % count, weight: 1.0)
	}
	for _ in 0..<chords {
		let from = generator.uniform(below: count)
		let to = generator.uniform(below: count)
		let weight = Double(generator.uniform(below: 1_000) + 1) / 500
		edges.append((from: from, to: to, weight: weight))
	}
	return try CSRGraph(nodeCount: count, edges: edges, directed: directed)
}

private func bits(_ values: [Double]) -> [UInt64] { values.map(\.bitPattern) }

@Suite("Parallel passes: the same bits at any number of tasks")
struct ParallelDeterminismTests {

	@Test("PageRank, eigenvector and degree at 1, 2 and 6 tasks, undirected and directed")
	func sameBits() async throws {
		for directed in [false, true] {
			let graph = try randomGraph(count: 20_000, chords: 60_000, seed: 7, directed: directed)
			var pageRanks: [[UInt64]] = []
			var eigenvectors: [[UInt64]] = []
			var degrees: [[UInt64]] = []
			for tasks in [1, 2, 6] {
				let limits = AlgorithmLimits(maxParallelism: tasks)
				pageRanks.append(bits(try await Centrality.pageRank(adjacency: graph, limits: limits).scores))
				eigenvectors.append(bits(try await Centrality.eigenvector(adjacency: graph, limits: limits).scores))
				degrees.append(bits(try await Centrality.degree(adjacency: graph, limits: limits)))
			}
			#expect(pageRanks[1] == pageRanks[0] && pageRanks[2] == pageRanks[0], "PageRank, directed \(directed)")
			#expect(eigenvectors[1] == eigenvectors[0] && eigenvectors[2] == eigenvectors[0], "eigenvector, directed \(directed)")
			#expect(degrees[1] == degrees[0] && degrees[2] == degrees[0], "degree, directed \(directed)")
		}
	}

	@Test("Parallel PageRank on a graph big enough to split still sums to one")
	func sumsToOne() async throws {
		let graph = try randomGraph(count: 20_000, chords: 60_000, seed: 11)
		let run = try await Centrality.pageRank(adjacency: graph, limits: AlgorithmLimits(maxParallelism: 4))
		#expect(abs(run.scores.reduce(0, +) - 1) < 1e-9)
		#expect(run.convergence.converged)
	}

	@Test("maxParallelism below one is refused")
	func refused() async throws {
		let graph = try randomGraph(count: 10, chords: 5, seed: 1)
		await #expect(throws: AlgorithmError.self) {
			try await Centrality.pageRank(adjacency: graph, limits: AlgorithmLimits(maxParallelism: 0))
		}
	}
}

@Suite("Dijkstra")
struct DijkstraTests {

	/// CLRS (3rd ed.) figure 24.6: s, t, x, y, z as 0 to 4.
	static func clrs() throws -> CSRGraph {
		let edges: [(Int, Int, Double)] = [(0, 1, 10), (0, 3, 5), (1, 2, 1), (1, 3, 2), (3, 1, 3), (3, 2, 9),
										   (3, 4, 2), (2, 4, 4), (4, 2, 6), (4, 0, 7)]
		return try CSRGraph(nodeCount: 5, edges: edges.map { (from: $0.0, to: $0.1, weight: $0.2) }, directed: true)
	}

	@Test("CLRS figure 24.6 from s: s 0, t 8, x 9, y 5, z 7, with the book's tree")
	func clrsDistances() async throws {
		let tree = try await WeightedPaths.shortestDistances(adjacency: Self.clrs(), from: 0)
		#expect(tree.distance == [0, 8, 9, 5, 7])
		// t via y, x via t, y via s, z via y.
		#expect(tree.predecessor == [-1, 3, 1, 0, 3])
		let route = try #require(try await WeightedPaths.shortestPath(adjacency: Self.clrs(), from: 0, to: 2))
		#expect(route.path == [0, 3, 1, 2])
		#expect(route.length == 9)
	}

	@Test("Backwards: distances to s along incoming edges")
	func incoming() async throws {
		// Into s only z → s (7): z 7, y 9 (y → z → s), x 11, t 11 (t → y → z → s).
		let tree = try await WeightedPaths.shortestDistances(adjacency: Self.clrs(), from: 0, direction: .incoming)
		#expect(tree.distance == [0, 11, 11, 9, 7])
	}

	@Test("Unreachable nodes are infinitely far with no predecessor, and have no path")
	func unreachable() async throws {
		let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1)], directed: true)
		let tree = try await WeightedPaths.shortestDistances(adjacency: graph, from: 0)
		#expect(tree.distance[2] == .infinity)
		#expect(tree.predecessor[2] == -1)
		#expect(try await WeightedPaths.shortestPath(adjacency: graph, from: 0, to: 2) == nil)
		let same = try #require(try await WeightedPaths.shortestPath(adjacency: graph, from: 1, to: 1))
		#expect(same.path == [1])
		#expect(same.length == 0)
	}

	@Test("Equal lengths go to the smaller predecessor, zero-length edges included")
	func ties() async throws {
		// 0 → 2 → 3 and 0 → 1 → 3, both length 2: node 3's predecessor is 1.
		let square = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 2, weight: 1), (from: 2, to: 3, weight: 1),
														(from: 0, to: 1, weight: 1), (from: 1, to: 3, weight: 1)],
								  directed: true)
		#expect(try await WeightedPaths.shortestDistances(adjacency: square, from: 0).predecessor[3] == 1)
		// 0 → 2 (1), 0 → 3 (1), 3 → 1 (0), 2 → 1 (0)... node 1 at length 1 through 2 or 3: 2 wins.
		let zero = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 3, weight: 1), (from: 0, to: 2, weight: 1),
													  (from: 3, to: 1, weight: 0), (from: 2, to: 1, weight: 0)],
								directed: true)
		#expect(try await WeightedPaths.shortestDistances(adjacency: zero, from: 0).predecessor[1] == 2)
		let route = try #require(try await WeightedPaths.shortestPath(adjacency: zero, from: 0, to: 1))
		#expect(route.path == [0, 2, 1])
	}

	@Test("On a random graph every edge satisfies the triangle inequality, and a path's length is its edges' sum")
	func triangleInequality() async throws {
		let graph = try randomGraph(count: 500, chords: 2_000, seed: 3, directed: true)
		let tree = try await WeightedPaths.shortestDistances(adjacency: graph, from: 0)
		for node in 0..<graph.nodeCount where tree.distance[node].isFinite {
			graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, weight in
				#expect(tree.distance[neighbour] <= tree.distance[node] + weight + 1e-12)
				return true
			}
		}
		let route = try #require(try await WeightedPaths.shortestPath(adjacency: graph, from: 0, to: 250))
		var length = 0.0
		for (from, to) in zip(route.path, route.path.dropFirst()) {
			var step = Double.infinity
			graph.forEachNeighbour(of: Int(from), direction: .outgoing) { neighbour, weight in
				if neighbour == Int(to) { step = weight }
				return true
			}
			length += step
		}
		#expect(abs(length - route.length) < 1e-12)
		#expect(abs(route.length - tree.distance[250]) < 1e-12)
	}

	@Test("Refused: a source or target outside the nodes; an adjacency that reports a negative length")
	func refusals() async throws {
		await #expect(throws: AlgorithmError.self) { try await WeightedPaths.shortestDistances(adjacency: Self.clrs(), from: 5) }
		await #expect(throws: AlgorithmError.self) { try await WeightedPaths.shortestPath(adjacency: Self.clrs(), from: 0, to: -1) }
		await #expect(throws: AlgorithmError.self) { try await WeightedPaths.shortestDistances(adjacency: NegativeEdge(), from: 0) }
	}
}

/// An adjacency that breaks the protocol's promise with a negative weight.
private struct NegativeEdge: GraphAdjacency {
	var nodeCount: Int { 2 }
	var isDirected: Bool { true }
	func forEachNeighbour(of node: Int, direction: AdjacencyDirection, _ body: (Int, Double) -> Bool) {
		if node == 0 && direction == .outgoing { _ = body(1, -1) }
	}
}

@Suite("Pivot sampling")
struct PivotSamplingTests {

	@Test("A sample as large as the graph is exact, to the bit")
	func fullSampleIsExact() async throws {
		let graph = try randomGraph(count: 200, chords: 600, seed: 5)
		let sample = PivotSampling.pivots(200, seed: 9)
		#expect(bits(try await Centrality.betweenness(adjacency: graph, sampling: sample))
				== bits(try await Centrality.betweenness(adjacency: graph)))
		#expect(bits(try await Centrality.closeness(adjacency: graph, sampling: sample))
				== bits(try await Centrality.closeness(adjacency: graph)))
		#expect(bits(try await Centrality.harmonic(adjacency: graph, sampling: sample))
				== bits(try await Centrality.harmonic(adjacency: graph)))
	}

	@Test("The same seed draws the same pivots; another seed draws others")
	func seeded() async throws {
		let graph = try randomGraph(count: 400, chords: 1_200, seed: 5)
		let first = try await Centrality.betweenness(adjacency: graph, sampling: .pivots(40, seed: 1))
		let again = try await Centrality.betweenness(adjacency: graph, sampling: .pivots(40, seed: 1))
		let other = try await Centrality.betweenness(adjacency: graph, sampling: .pivots(40, seed: 2))
		#expect(bits(first) == bits(again))
		#expect(bits(first) != bits(other))
		#expect(AdjacencyKernels.sources(count: 400, sampling: .pivots(40, seed: 1)).count == 40)
		#expect(Set(AdjacencyKernels.sources(count: 400, sampling: .pivots(40, seed: 1))).count == 40)
	}

	/// Brandes and Pich's estimator is unbiased: each seed's error is noise around the exact values,
	/// so averaging seeds shrinks it by the square root of their number. Measured on this graph
	/// (2027-01-01): about 0.27 relative L1 error per seed at 256 pivots, 0.068 for the mean of 16
	/// (0.27 / 4), each seed's total within 0.8% of the exact total. The bounds leave room for the
	/// spread between seeds, not for a biased estimator: scaling by anything but n / pivots moves
	/// every seed's total, and pivots that did not change with the seed would stop the mean improving.
	@Test("256 pivots of 2,000 nodes: unbiased betweenness (averaging seeds shrinks the error as 1/√seeds), harmonic within 0.02")
	func accuracy() async throws {
		let graph = try randomGraph(count: 2_000, chords: 3_000, seed: 13)
		let exact = try await Centrality.betweenness(adjacency: graph)
		let total = exact.reduce(0, +)
		let seeds: [UInt64] = Array(1...16)
		var mean = [Double](repeating: 0, count: exact.count)
		var errors: [Double] = []
		for seed in seeds {
			let sampled = try await Centrality.betweenness(adjacency: graph, sampling: .pivots(256, seed: seed))
			errors.append(zip(exact, sampled).map { abs($0 - $1) }.reduce(0, +) / total)
			let ratio = sampled.reduce(0, +) / total
			#expect(abs(ratio - 1) < 0.02, "seed \(seed): total \(ratio) of the exact")
			for index in mean.indices { mean[index] += sampled[index] / Double(seeds.count) }
		}
		let single = errors.reduce(0, +) / Double(errors.count)
		let averaged = zip(exact, mean).map { abs($0 - $1) }.reduce(0, +) / total
		#expect(single < 0.35, "mean single-seed error \(single)")
		// 1/√16 = 0.25 of the single-seed error if unbiased; a bias would keep it near 1.
		#expect(averaged < 0.4 * single, "error of the mean \(averaged) against \(single) per seed")

		let harmonic = try await Centrality.harmonic(adjacency: graph)
		let estimate = try await Centrality.harmonic(adjacency: graph, sampling: .pivots(256, seed: 17))
		let worst = zip(harmonic, estimate).map { abs($0 - $1) }.max() ?? .infinity
		#expect(worst < 0.02, "largest harmonic error \(worst)")
	}

	@Test("Fewer than one pivot is refused")
	func refused() async throws {
		let graph = try randomGraph(count: 10, chords: 5, seed: 1)
		await #expect(throws: AlgorithmError.self) {
			try await Centrality.betweenness(adjacency: graph, sampling: .pivots(0, seed: 1))
		}
	}
}

@Suite("k-core and clustering against their definitions")
struct CoreAndClusteringDefinitionTests {

	/// Core numbers by peeling the least-degree node repeatedly, the definition, O(n²).
	static func peel(_ graph: CSRGraph) -> [Int32] {
		let count = graph.nodeCount
		var degree = (0..<count).map { graph.degree(of: $0, direction: .outgoing).count }
		var core = [Int32](repeating: 0, count: count)
		var removed = [Bool](repeating: false, count: count)
		var level = 0
		for _ in 0..<count {
			guard let next = (0..<count).filter({ !removed[$0] }).min(by: { degree[$0] < degree[$1] }) else { break }
			level = max(level, degree[next])
			core[next] = Int32(level)
			removed[next] = true
			graph.forEachNeighbour(of: next, direction: .outgoing) { neighbour, _ in
				if !removed[neighbour] { degree[neighbour] -= 1 }
				return true
			}
		}
		return core
	}

	/// The clustering coefficient by checking every pair of neighbours.
	static func pairs(_ graph: CSRGraph) -> [Double] {
		(0..<graph.nodeCount).map { node in
			var around: [Int] = []
			graph.forEachNeighbour(of: node, direction: .outgoing) { neighbour, _ in around.append(neighbour); return true }
			guard around.count > 1 else { return 0 }
			var tied = 0
			for (offset, a) in around.enumerated() {
				for b in around[(offset + 1)...] {
					var adjacent = false
					graph.forEachNeighbour(of: a, direction: .outgoing) { neighbour, _ in
						if neighbour == b { adjacent = true }
						return !adjacent
					}
					if adjacent { tied += 2 }
				}
			}
			return Double(tied) / Double(around.count * (around.count - 1))
		}
	}

	@Test("On random graphs, dense and sparse", arguments: [(300, 300, UInt64(1)), (300, 3_000, 2), (60, 1_500, 3)])
	func agree(_ shape: (Int, Int, UInt64)) async throws {
		let graph = try randomGraph(count: shape.0, chords: shape.1, seed: shape.2)
		#expect(try await Community.kCore(adjacency: graph) == Self.peel(graph))
		#expect(bits(try await Centrality.clustering(adjacency: graph)) == bits(Self.pairs(graph)))
	}
}

@Suite("Eigenvector by component over an adjacency")
struct AdjacencyByComponentTests {

	@Test("Agrees with eigenvectorByComponent on every golden fixture", arguments: GoldenMeasureData.cases.map(\.name))
	func agrees(_ name: String) async throws {
		let golden = try #require(GoldenMeasureData.cases.first { $0.name == name })
		let graph = try WeightedGraph(edges: golden.edges, isolatedNodes: golden.isolated)
		let expected = try Centrality.eigenvectorByComponent(graph)
		let actual = try await Centrality.eigenvector(adjacency: graph, byComponent: true)
		var worst = 0.0
		for (index, node) in graph.nodes.enumerated() {
			let want = try #require(expected.scores[node])
			worst = max(worst, abs(actual.scores[index] - want))
		}
		#expect(worst < 1e-12, "\(name): largest difference \(worst)")
		#expect(actual.convergence.converged == expected.convergence.converged)
	}

	@Test("Without byComponent a disconnected adjacency is still refused")
	func refused() async throws {
		let graph = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 1, weight: 1), (from: 2, to: 3, weight: 1)],
								 directed: false)
		await #expect(throws: AlgorithmError.measure(.disconnectedGraph(components: 2))) {
			try await Centrality.eigenvector(adjacency: graph)
		}
		let split = try await Centrality.eigenvector(adjacency: graph, byComponent: true)
		#expect(split.scores == [1, 1, 1, 1])
	}
}
